// Audio playback and HTTP for the Apple Watch app of Puffer, called from Dart over dart:ffi.
//
// Audio: an AVQueuePlayer holds the current song and the next, so the next one loads while the current one plays. The long-form audio session routes the sound to headphones and keeps it playing with the wrist down. Now Playing and the remote commands let the system player, the crown and the headphone buttons control it.
//
// HTTP: watchOS allows sockets only during an active audio session, so Dart's HttpClient cannot browse a library before anything plays. Requests go through URLSession instead.
//
// Nothing polls: KVO, notifications and URLSession completions call the one Dart callback, and Dart reads what changed.

#import "watch_bridge_ffi.h"

#import <AVFoundation/AVFoundation.h>
#import <Foundation/Foundation.h>
#import <MediaPlayer/MediaPlayer.h>
#import <UIKit/UIKit.h>
#import <math.h>
#import <objc/runtime.h>
#import <os/lock.h>
#import <stdatomic.h>
#import <stdlib.h>
#import <string.h>

static _Atomic(wb_signal) wb_callback = NULL;

static void wb_signal_dart(int64_t value) {
  wb_signal callback = atomic_load(&wb_callback);
  if (callback != NULL) callback(value);
}

static char *wb_copy_json(id object) {
  NSData *data = [NSJSONSerialization dataWithJSONObject:object options:0 error:nil];
  if (data == nil) return NULL;
  char *result = malloc(data.length + 1);
  memcpy(result, data.bytes, data.length);
  result[data.length] = 0;
  return result;
}

static id wb_parse_json(const char *text) {
  if (text == NULL) return nil;
  NSData *data = [NSData dataWithBytes:text length:strlen(text)];
  return [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
}

static int64_t wb_now_ms(void) {
  return (int64_t)([[NSDate date] timeIntervalSince1970] * 1000.0);
}

// ---------------------------------------------------------------- audio

static const void *kWBIndexKey = &kWBIndexKey;
static void *kWBObserverContext = &kWBObserverContext;

@interface WBAudio : NSObject
@property(nonatomic, strong) AVQueuePlayer *player;
@property(nonatomic, copy) NSArray<NSDictionary *> *queue;
@property(nonatomic) NSInteger index;
@property(nonatomic) BOOL wantsPlay;
@property(nonatomic) BOOL ended;
@property(nonatomic) NSInteger repeatMode;  // 0 off, 1 all, 2 one
@property(nonatomic) NSInteger serial;      // goes up with each song that starts, a repeat of the same one included
@property(nonatomic, copy) NSString *session;  // inactive, pending, active, failed
@property(nonatomic, copy) NSString *error;
@property(nonatomic, strong) NSURLSessionDataTask *artworkTask;
@property(nonatomic, strong) MPMediaItemArtwork *artwork;
@end

@implementation WBAudio {
  os_unfair_lock _lock;
  NSDictionary *_snapshot;
}

+ (instancetype)shared {
  static WBAudio *audio;
  static dispatch_once_t once;
  dispatch_once(&once, ^{
    audio = [[WBAudio alloc] init];
  });
  return audio;
}

- (instancetype)init {
  if ((self = [super init])) {
    _lock = OS_UNFAIR_LOCK_INIT;
    _queue = @[];
    _index = 0;
    _session = @"inactive";
    _snapshot = @{@"index" : @0, @"playing" : @NO, @"buffering" : @NO, @"ended" : @NO, @"position" : @0, @"at" : @(wb_now_ms()), @"session" : @"inactive"};
  }
  return self;
}

// Main queue only, from here to the end of the audio section.

- (void)ensurePlayer {
  if (self.player != nil) return;
  self.player = [[AVQueuePlayer alloc] init];
  self.player.actionAtItemEnd = AVPlayerActionAtItemEndAdvance;
  [self.player addObserver:self forKeyPath:@"currentItem" options:NSKeyValueObservingOptionNew context:kWBObserverContext];
  [self.player addObserver:self forKeyPath:@"timeControlStatus" options:NSKeyValueObservingOptionNew context:kWBObserverContext];
  [self.player addObserver:self forKeyPath:@"currentItem.status" options:NSKeyValueObservingOptionNew context:kWBObserverContext];
  [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(itemFailed:) name:AVPlayerItemFailedToPlayToEndTimeNotification object:nil];
  [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(interrupted:) name:AVAudioSessionInterruptionNotification object:nil];
  [self setUpRemoteCommands];
}

- (void)setUpRemoteCommands {
  MPRemoteCommandCenter *center = [MPRemoteCommandCenter sharedCommandCenter];
  __weak WBAudio *weakSelf = self;
  [center.playCommand addTargetWithHandler:^MPRemoteCommandHandlerStatus(MPRemoteCommandEvent *event) {
    [weakSelf play];
    return MPRemoteCommandHandlerStatusSuccess;
  }];
  [center.pauseCommand addTargetWithHandler:^MPRemoteCommandHandlerStatus(MPRemoteCommandEvent *event) {
    [weakSelf pause];
    return MPRemoteCommandHandlerStatusSuccess;
  }];
  [center.togglePlayPauseCommand addTargetWithHandler:^MPRemoteCommandHandlerStatus(MPRemoteCommandEvent *event) {
    WBAudio *strongSelf = weakSelf;
    if (strongSelf.wantsPlay) {
      [strongSelf pause];
    } else {
      [strongSelf play];
    }
    return MPRemoteCommandHandlerStatusSuccess;
  }];
  [center.nextTrackCommand addTargetWithHandler:^MPRemoteCommandHandlerStatus(MPRemoteCommandEvent *event) {
    WBAudio *strongSelf = weakSelf;
    if (strongSelf.index + 1 >= (NSInteger)strongSelf.queue.count) return MPRemoteCommandHandlerStatusNoSuchContent;
    [strongSelf startAt:strongSelf.index + 1];
    return MPRemoteCommandHandlerStatusSuccess;
  }];
  [center.previousTrackCommand addTargetWithHandler:^MPRemoteCommandHandlerStatus(MPRemoteCommandEvent *event) {
    [weakSelf previous];
    return MPRemoteCommandHandlerStatusSuccess;
  }];
}

- (void)activate {
  if ([self.session isEqualToString:@"active"] || [self.session isEqualToString:@"pending"]) return;
  AVAudioSession *audioSession = [AVAudioSession sharedInstance];
  NSError *categoryError = nil;
  [audioSession setCategory:AVAudioSessionCategoryPlayback mode:AVAudioSessionModeDefault routeSharingPolicy:AVAudioSessionRouteSharingPolicyLongFormAudio options:0 error:&categoryError];
  if (categoryError != nil) {
    self.session = @"failed";
    self.error = categoryError.localizedDescription;
    [self publish];
    return;
  }
  self.session = @"pending";
  [self publish];
  // watchOS asks the person to pick headphones when none are connected, and calls back once they did or cancelled.
  [audioSession activateWithOptions:0 completionHandler:^(BOOL activated, NSError *activationError) {
    dispatch_async(dispatch_get_main_queue(), ^{
      if (activated) {
        self.session = @"active";
        self.error = nil;
        if (self.wantsPlay) [self.player play];
      } else {
        self.session = @"failed";
        self.wantsPlay = NO;
        self.error = activationError.localizedDescription;
      }
      [self publish];
    });
  }];
}

- (AVPlayerItem *)itemAt:(NSInteger)index {
  NSDictionary *entry = self.queue[index];
  NSURL *url = [NSURL URLWithString:entry[@"url"]];
  if (url == nil) return nil;
  AVPlayerItem *item = [AVPlayerItem playerItemWithURL:url];
  objc_setAssociatedObject(item, kWBIndexKey, @(index), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
  return item;
}

- (void)setQueue:(NSArray<NSDictionary *> *)queue startAt:(NSInteger)index {
  self.queue = queue;
  [self startAt:index];
}

- (void)startAt:(NSInteger)index {
  if (index < 0 || index >= (NSInteger)self.queue.count) return;
  [self ensurePlayer];
  self.index = index;
  self.ended = NO;
  self.error = nil;
  self.wantsPlay = YES;
  [self.player removeAllItems];
  AVPlayerItem *item = [self itemAt:index];
  if (item != nil) [self.player insertItem:item afterItem:nil];
  [self enqueueNext];
  [self updateArtwork];
  if ([self.session isEqualToString:@"active"]) {
    [self.player play];
  } else {
    [self activate];
  }
  [self publish];
}

// The song that follows the current one: the same one with repeat one, the first after the last with repeat all, none after the last otherwise.
- (NSInteger)nextIndex {
  NSInteger count = (NSInteger)self.queue.count;
  if (count == 0) return -1;
  if (self.repeatMode == 2) return self.index;
  NSInteger next = self.index + 1;
  if (next < count) return next;
  return self.repeatMode == 1 ? 0 : -1;
}

// Keeps the song after the current one in the player, so it loads before the current one ends.
- (void)enqueueNext {
  NSInteger next = [self nextIndex];
  if (next < 0) return;
  AVPlayerItem *current = self.player.currentItem;
  for (AVPlayerItem *queued in self.player.items) {
    if (queued == current) continue;
    NSNumber *queuedIndex = objc_getAssociatedObject(queued, kWBIndexKey);
    if (queuedIndex.integerValue == next) return;
  }
  AVPlayerItem *item = [self itemAt:next];
  if (item != nil && [self.player canInsertItem:item afterItem:self.player.items.lastObject]) {
    [self.player insertItem:item afterItem:self.player.items.lastObject];
  }
}

// Drops the song loaded after the current one, which the queue or the repeat mode no longer puts next, and loads the one it does.
- (void)requeueNext {
  AVPlayerItem *current = self.player.currentItem;
  for (AVPlayerItem *queued in [self.player.items copy]) {
    if (queued != current) [self.player removeItem:queued];
  }
  if (current != nil) [self enqueueNext];
}

// Replaces the queue while the song plays on: it becomes song [index] of the new queue.
- (void)updateQueue:(NSArray<NSDictionary *> *)queue currentAt:(NSInteger)index {
  if (index < 0 || index >= (NSInteger)queue.count) return;
  self.queue = queue;
  self.index = index;
  AVPlayerItem *current = self.player.currentItem;
  if (current != nil) {
    objc_setAssociatedObject(current, kWBIndexKey, @(index), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
  }
  [self requeueNext];
  [self publish];
}

- (void)setRepeat:(NSInteger)mode {
  self.repeatMode = mode;
  [self requeueNext];
  [self publish];
}

- (void)play {
  if (self.queue.count == 0) return;
  self.wantsPlay = YES;
  if (self.ended) {
    [self startAt:0];
    return;
  }
  if ([self.session isEqualToString:@"active"]) {
    [self.player play];
  } else {
    [self activate];
  }
  [self publish];
}

- (void)pause {
  self.wantsPlay = NO;
  [self.player pause];
  [self publish];
}

- (void)previous {
  double position = CMTimeGetSeconds(self.player.currentTime);
  if (position > 3.0 || self.index == 0) {
    [self.player seekToTime:kCMTimeZero];
    [self publish];
  } else {
    [self startAt:self.index - 1];
  }
}

- (void)stop {
  self.wantsPlay = NO;
  [self.player pause];
  [self.player removeAllItems];
  self.queue = @[];
  self.index = 0;
  self.ended = NO;
  [MPNowPlayingInfoCenter defaultCenter].nowPlayingInfo = nil;
  [[AVAudioSession sharedInstance] setActive:NO error:nil];
  self.session = @"inactive";
  [self publish];
}

- (void)observeValueForKeyPath:(NSString *)keyPath ofObject:(id)object change:(NSDictionary *)change context:(void *)context {
  if (context != kWBObserverContext) {
    [super observeValueForKeyPath:keyPath ofObject:object change:change context:context];
    return;
  }
  // KVO can call on any thread.
  dispatch_async(dispatch_get_main_queue(), ^{
    if ([keyPath isEqualToString:@"currentItem"]) {
      AVPlayerItem *item = self.player.currentItem;
      if (item == nil) {
        // The last song ended.
        if (self.queue.count > 0 && self.wantsPlay) {
          self.ended = YES;
          self.wantsPlay = NO;
        }
      } else {
        self.serial += 1;
        NSNumber *itemIndex = objc_getAssociatedObject(item, kWBIndexKey);
        if (itemIndex != nil && itemIndex.integerValue != self.index) {
          self.index = itemIndex.integerValue;
          [self updateArtwork];
        }
        [self enqueueNext];
      }
    } else if ([keyPath isEqualToString:@"timeControlStatus"]) {
      // A song plays, so an error of an earlier one no longer applies.
      if (self.player.timeControlStatus == AVPlayerTimeControlStatusPlaying) self.error = nil;
    } else if ([keyPath isEqualToString:@"currentItem.status"]) {
      AVPlayerItem *item = self.player.currentItem;
      if (item.status == AVPlayerItemStatusFailed) {
        self.error = item.error.localizedDescription ?: @"failed";
      }
    }
    [self publish];
  });
}

- (void)itemFailed:(NSNotification *)notification {
  NSError *error = notification.userInfo[AVPlayerItemFailedToPlayToEndTimeErrorKey];
  dispatch_async(dispatch_get_main_queue(), ^{
    self.error = error.localizedDescription ?: @"failed";
    [self publish];
  });
}

- (void)interrupted:(NSNotification *)notification {
  NSUInteger type = [notification.userInfo[AVAudioSessionInterruptionTypeKey] unsignedIntegerValue];
  dispatch_async(dispatch_get_main_queue(), ^{
    if (type == AVAudioSessionInterruptionTypeBegan) {
      self.wantsPlay = NO;
    } else {
      NSUInteger options = [notification.userInfo[AVAudioSessionInterruptionOptionKey] unsignedIntegerValue];
      if (options & AVAudioSessionInterruptionOptionShouldResume) {
        self.wantsPlay = YES;
        [self.player play];
      }
    }
    [self publish];
  });
}

- (void)updateArtwork {
  [self.artworkTask cancel];
  self.artworkTask = nil;
  self.artwork = nil;
  NSDictionary *entry = self.queue.count > 0 ? self.queue[self.index] : nil;
  NSString *artworkURL = [entry[@"artwork"] isKindOfClass:[NSString class]] ? entry[@"artwork"] : nil;
  NSURL *url = artworkURL != nil ? [NSURL URLWithString:artworkURL] : nil;
  if (url == nil) return;
  NSInteger index = self.index;
  self.artworkTask = [[NSURLSession sharedSession] dataTaskWithURL:url completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
    UIImage *image = data != nil ? [UIImage imageWithData:data] : nil;
    if (image == nil) return;
    dispatch_async(dispatch_get_main_queue(), ^{
      if (self.index != index) return;
      self.artwork = [[MPMediaItemArtwork alloc] initWithBoundsSize:image.size requestHandler:^UIImage *(CGSize size) {
        return image;
      }];
      [self updateNowPlaying];
    });
  }];
  [self.artworkTask resume];
}

- (void)updateNowPlaying {
  if (self.queue.count == 0) {
    [MPNowPlayingInfoCenter defaultCenter].nowPlayingInfo = nil;
    return;
  }
  NSDictionary *entry = self.queue[self.index];
  NSMutableDictionary *info = [NSMutableDictionary dictionary];
  if ([entry[@"title"] isKindOfClass:[NSString class]]) info[MPMediaItemPropertyTitle] = entry[@"title"];
  if ([entry[@"artist"] isKindOfClass:[NSString class]]) info[MPMediaItemPropertyArtist] = entry[@"artist"];
  if ([entry[@"album"] isKindOfClass:[NSString class]]) info[MPMediaItemPropertyAlbumTitle] = entry[@"album"];
  if ([entry[@"duration"] isKindOfClass:[NSNumber class]]) info[MPMediaItemPropertyPlaybackDuration] = entry[@"duration"];
  double position = CMTimeGetSeconds(self.player.currentTime);
  info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = @(isnan(position) ? 0 : position);
  info[MPNowPlayingInfoPropertyPlaybackRate] = @(self.player.rate);
  info[MPNowPlayingInfoPropertyPlaybackQueueIndex] = @(self.index);
  info[MPNowPlayingInfoPropertyPlaybackQueueCount] = @(self.queue.count);
  if (self.artwork != nil) info[MPMediaItemPropertyArtwork] = self.artwork;
  [MPNowPlayingInfoCenter defaultCenter].nowPlayingInfo = info;
}

// Records the state for Dart, updates Now Playing and wakes Dart.
- (void)publish {
  double position = self.player != nil ? CMTimeGetSeconds(self.player.currentTime) : 0;
  AVPlayerTimeControlStatus status = self.player != nil ? self.player.timeControlStatus : AVPlayerTimeControlStatusPaused;
  NSMutableDictionary *snapshot = [@{
    @"index" : @(self.index),
    @"playing" : @(self.wantsPlay),
    // A C comparison is an int, which JSON would write as 0 or 1; the casts make them booleans.
    @"buffering" : @((BOOL)(self.wantsPlay && status == AVPlayerTimeControlStatusWaitingToPlayAtSpecifiedRate)),
    @"advancing" : @((BOOL)(status == AVPlayerTimeControlStatusPlaying)),
    @"ended" : @(self.ended),
    @"serial" : @(self.serial),
    @"position" : @(isnan(position) ? 0 : position),
    @"at" : @(wb_now_ms()),
    @"session" : self.session,
  } mutableCopy];
  if (self.error != nil) snapshot[@"error"] = self.error;
  os_unfair_lock_lock(&_lock);
  _snapshot = snapshot;
  os_unfair_lock_unlock(&_lock);
  [self updateNowPlaying];
  wb_signal_dart(0);
}

// Any thread.
- (char *)copySnapshot {
  os_unfair_lock_lock(&_lock);
  NSDictionary *snapshot = _snapshot;
  os_unfair_lock_unlock(&_lock);
  return wb_copy_json(snapshot);
}

@end

// ---------------------------------------------------------------- HTTP

@interface WBResponse : NSObject
@property(nonatomic, strong) NSURLSessionDataTask *task;
@property(nonatomic, copy) NSDictionary *head;
@property(nonatomic, strong) NSData *body;
@end

@implementation WBResponse
@end

static NSMutableDictionary<NSNumber *, WBResponse *> *wb_requests(void) {
  static NSMutableDictionary *requests;
  static dispatch_once_t once;
  dispatch_once(&once, ^{
    requests = [NSMutableDictionary dictionary];
  });
  return requests;
}

static os_unfair_lock wb_requests_lock = OS_UNFAIR_LOCK_INIT;

static NSURLSession *wb_session(void) {
  static NSURLSession *session;
  static dispatch_once_t once;
  dispatch_once(&once, ^{
    NSURLSessionConfiguration *configuration = [NSURLSessionConfiguration defaultSessionConfiguration];
    // The app caches what it needs; a second cache in URLSession would only take memory.
    configuration.URLCache = nil;
    configuration.requestCachePolicy = NSURLRequestReloadIgnoringLocalCacheData;
    configuration.waitsForConnectivity = NO;
    session = [NSURLSession sessionWithConfiguration:configuration];
  });
  return session;
}

// ---------------------------------------------------------------- exports

void wb_set_callback(wb_signal callback) {
  atomic_store(&wb_callback, callback);
}

void wb_audio_activate(void) {
  dispatch_async(dispatch_get_main_queue(), ^{
    [[WBAudio shared] ensurePlayer];
    [[WBAudio shared] activate];
  });
}

void wb_audio_set_queue(const char *queue_json, int32_t start_index) {
  id parsed = wb_parse_json(queue_json);
  NSArray *queue = [parsed isKindOfClass:[NSArray class]] ? parsed : @[];
  dispatch_async(dispatch_get_main_queue(), ^{
    [[WBAudio shared] setQueue:queue startAt:start_index];
  });
}

void wb_audio_play(void) {
  dispatch_async(dispatch_get_main_queue(), ^{
    [[WBAudio shared] play];
  });
}

void wb_audio_pause(void) {
  dispatch_async(dispatch_get_main_queue(), ^{
    [[WBAudio shared] pause];
  });
}

void wb_audio_update_queue(const char *queue_json, int32_t current_index) {
  id parsed = wb_parse_json(queue_json);
  NSArray *queue = [parsed isKindOfClass:[NSArray class]] ? parsed : @[];
  dispatch_async(dispatch_get_main_queue(), ^{
    [[WBAudio shared] updateQueue:queue currentAt:current_index];
  });
}

void wb_audio_set_repeat(int32_t mode) {
  dispatch_async(dispatch_get_main_queue(), ^{
    [[WBAudio shared] setRepeat:mode];
  });
}

void wb_audio_skip_to(int32_t index) {
  dispatch_async(dispatch_get_main_queue(), ^{
    [[WBAudio shared] startAt:index];
  });
}

void wb_audio_stop(void) {
  dispatch_async(dispatch_get_main_queue(), ^{
    [[WBAudio shared] stop];
  });
}

char *wb_audio_state(void) {
  return [[WBAudio shared] copySnapshot];
}

void wb_http_start(int64_t request_id, const char *method, const char *url, const char *headers_json, const uint8_t *body, int64_t body_length, double timeout_seconds) {
  NSURL *requestURL = [NSURL URLWithString:[NSString stringWithUTF8String:url]];
  WBResponse *response = [[WBResponse alloc] init];
  NSNumber *key = @(request_id);
  if (requestURL == nil) {
    response.head = @{@"error" : @"Invalid URL"};
    os_unfair_lock_lock(&wb_requests_lock);
    wb_requests()[key] = response;
    os_unfair_lock_unlock(&wb_requests_lock);
    wb_signal_dart(request_id);
    return;
  }
  NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:requestURL];
  request.HTTPMethod = [NSString stringWithUTF8String:method];
  if (timeout_seconds > 0) request.timeoutInterval = timeout_seconds;
  NSDictionary *headers = wb_parse_json(headers_json);
  if ([headers isKindOfClass:[NSDictionary class]]) {
    [headers enumerateKeysAndObjectsUsingBlock:^(id name, id value, BOOL *stop) {
      if ([name isKindOfClass:[NSString class]] && [value isKindOfClass:[NSString class]]) [request setValue:value forHTTPHeaderField:name];
    }];
  }
  if (body != NULL && body_length > 0) request.HTTPBody = [NSData dataWithBytes:body length:(NSUInteger)body_length];
  NSURLSessionDataTask *task = [wb_session() dataTaskWithRequest:request completionHandler:^(NSData *data, NSURLResponse *urlResponse, NSError *error) {
    os_unfair_lock_lock(&wb_requests_lock);
    WBResponse *entry = wb_requests()[key];
    os_unfair_lock_unlock(&wb_requests_lock);
    if (entry == nil) return;  // Cancelled and forgotten.
    if (error != nil) {
      entry.head = @{@"error" : error.localizedDescription ?: @"failed", @"cancelled" : @(error.code == NSURLErrorCancelled)};
    } else {
      NSHTTPURLResponse *http = (NSHTTPURLResponse *)urlResponse;
      NSMutableDictionary *responseHeaders = [NSMutableDictionary dictionary];
      [http.allHeaderFields enumerateKeysAndObjectsUsingBlock:^(id name, id value, BOOL *stop) {
        responseHeaders[[[name description] lowercaseString]] = [value description];
      }];
      entry.body = data ?: [NSData data];
      entry.head = @{@"status" : @(http.statusCode), @"headers" : responseHeaders};
    }
    entry.task = nil;
    wb_signal_dart(request_id);
  }];
  response.task = task;
  os_unfair_lock_lock(&wb_requests_lock);
  wb_requests()[key] = response;
  os_unfair_lock_unlock(&wb_requests_lock);
  [task resume];
}

void wb_http_cancel(int64_t request_id) {
  os_unfair_lock_lock(&wb_requests_lock);
  WBResponse *entry = wb_requests()[@(request_id)];
  [wb_requests() removeObjectForKey:@(request_id)];
  os_unfair_lock_unlock(&wb_requests_lock);
  [entry.task cancel];
}

char *wb_http_take_head(int64_t request_id) {
  os_unfair_lock_lock(&wb_requests_lock);
  NSDictionary *head = wb_requests()[@(request_id)].head;
  os_unfair_lock_unlock(&wb_requests_lock);
  return head != nil ? wb_copy_json(head) : NULL;
}

uint8_t *wb_http_take_body(int64_t request_id, int64_t *length) {
  os_unfair_lock_lock(&wb_requests_lock);
  WBResponse *entry = wb_requests()[@(request_id)];
  [wb_requests() removeObjectForKey:@(request_id)];
  os_unfair_lock_unlock(&wb_requests_lock);
  NSData *body = entry.body;
  *length = (int64_t)body.length;
  if (body.length == 0) return NULL;
  uint8_t *result = malloc(body.length);
  memcpy(result, body.bytes, body.length);
  return result;
}

void wb_free(void *pointer) {
  free(pointer);
}
