import 'dart:async';
import 'dart:math';

import 'package:watch_bridge/watch_bridge.dart';

import '../data/subsonic/models.dart';
import '../data/subsonic/subsonic_client.dart';

/// What the watch plays: the queue and the state of the player.
class WatchNowPlaying {
  const WatchNowPlaying(this.queue, this.audio);

  final List<Track> queue;
  final AudioSnapshot audio;

  Track? get track => audio.index >= 0 && audio.index < queue.length
      ? queue[audio.index]
      : null;

  bool get hasNext => audio.index + 1 < queue.length;
}

/// The songs the watch streams: transcoded to MP3 at 128 kbit/s, which every Subsonic server offers and the watch decodes, at a rate a watch on LTE can keep up with.
const watchStreamFormat = 'mp3';
const watchStreamBitRate = 128;

/// The stream of song [id] for the watch. AVPlayer reads a stream by byte ranges, which a transcoded stream of unknown length cannot answer, so the server estimates the length (`estimateContentLength`, Subsonic API 1.8.0).
Uri watchStreamUri(SubsonicClient client, String id) {
  final uri = client.streamUri(
    id,
    format: watchStreamFormat,
    maxBitRate: watchStreamBitRate,
  );
  return uri.replace(
    queryParameters: {...uri.queryParameters, 'estimateContentLength': 'true'},
  );
}

/// The edge of the cover Now Playing shows, in pixels.
const watchNowPlayingArtworkSize = 300;

/// Plays a queue of songs on the watch and reports them to the server.
///
/// A song counts as played after half its length or four minutes, whichever comes first, as Last.fm counts it. One timer waits for that moment while the song plays, so nothing ticks.
class WatchPlayer {
  WatchPlayer({
    required this._audio,
    required this._client,
    DateTime Function()? clock,
    Random? random,
  }) : _clock = clock ?? DateTime.now,
       _random = random ?? Random() {
    _subscription = _audio.changes.listen(_onAudio);
  }

  final AudioBackend _audio;
  final SubsonicClient Function() _client;
  final DateTime Function() _clock;
  final Random _random;
  late final StreamSubscription<AudioSnapshot> _subscription;
  final _controller = StreamController<WatchNowPlaying>.broadcast(sync: true);

  List<Track> _queue = const [];

  // The song being reported: which one, since when, how long it played before the current stretch, and since when it plays without a pause.
  String? _reportedId;
  int? _reportedIndex;
  DateTime? _listenStarted;
  Duration _listened = Duration.zero;
  DateTime? _advancingSince;
  bool _submitted = false;
  Timer? _scrobbleTimer;

  WatchNowPlaying get current => WatchNowPlaying(_queue, _audio.current);

  Stream<WatchNowPlaying> get changes => _controller.stream;

  /// Plays [tracks] from [start], or all of them in a random order with [shuffle].
  void playTracks(List<Track> tracks, {int start = 0, bool shuffle = false}) {
    if (tracks.isEmpty) return;
    final queue = shuffle ? ([...tracks]..shuffle(_random)) : tracks;
    _queue = List.unmodifiable(queue);
    _resetReport();
    final client = _client();
    _audio.setQueue([
      for (final t in _queue)
        QueueEntry(
          url: watchStreamUri(client, t.id),
          title: t.title,
          artist: t.artist,
          album: t.album,
          duration: t.duration,
          artwork: t.coverArt == null
              ? null
              : client.coverArtUri(
                  t.coverArt!,
                  size: watchNowPlayingArtworkSize,
                ),
        ),
    ], shuffle ? 0 : start.clamp(0, _queue.length - 1));
  }

  void togglePlay() {
    if (_audio.current.playing) {
      _audio.pause();
    } else {
      _audio.play();
    }
  }

  void next() {
    final index = _audio.current.index;
    if (index + 1 < _queue.length) _audio.skipTo(index + 1);
  }

  /// Back to the start of the song after its first three seconds, as the system player does, and to the song before otherwise.
  void previous() {
    final audio = _audio.current;
    final restart =
        audio.index == 0 ||
        audio.positionAt(_clock()) > const Duration(seconds: 3);
    if (restart) _resetReport();
    _audio.skipTo(restart ? audio.index : audio.index - 1);
  }

  void stop() {
    _queue = const [];
    _resetReport();
    _audio.stop();
  }

  void _onAudio(AudioSnapshot audio) {
    _trackListening(audio);
    _controller.add(WatchNowPlaying(_queue, audio));
  }

  void _resetReport() {
    _scrobbleTimer?.cancel();
    _scrobbleTimer = null;
    _reportedId = null;
    _reportedIndex = null;
    _listenStarted = null;
    _listened = Duration.zero;
    _advancingSince = null;
    _submitted = false;
  }

  void _trackListening(AudioSnapshot audio) {
    final now = _clock();
    final track = audio.index < _queue.length ? _queue[audio.index] : null;
    if (track == null) {
      _resetReport();
      return;
    }
    // A new song, or the same one started again ([previous] forgets the report).
    if (audio.index != _reportedIndex || track.id != _reportedId) {
      _resetReport();
      _reportedId = track.id;
      _reportedIndex = audio.index;
      _listenStarted = now;
      _report(() => _client().scrobble(track.id, submission: false));
    }
    if (audio.advancing) {
      _advancingSince ??= now;
    } else if (_advancingSince case final since?) {
      _listened += now.difference(since);
      _advancingSince = null;
    }
    _scheduleScrobble(track, now);
  }

  void _scheduleScrobble(Track track, DateTime now) {
    _scrobbleTimer?.cancel();
    _scrobbleTimer = null;
    if (_submitted || track.duration <= const Duration(seconds: 30)) return;
    final since = _advancingSince;
    if (since == null) return;
    final half = track.duration ~/ 2;
    final needed = half < const Duration(minutes: 4)
        ? half
        : const Duration(minutes: 4);
    final remaining = needed - _listened - now.difference(since);
    final started = _listenStarted ?? now;
    _scrobbleTimer = Timer(
      remaining.isNegative ? Duration.zero : remaining,
      () {
        _submitted = true;
        _report(
          () => _client().scrobble(track.id, submission: true, time: started),
        );
      },
    );
  }

  /// Reports to the server and forgets a failure: a lost report costs less than a retry queue on a watch.
  void _report(Future<void> Function() call) {
    unawaited(call().catchError((Object _) {}));
  }

  void dispose() {
    _scrobbleTimer?.cancel();
    unawaited(_subscription.cancel());
    unawaited(_controller.close());
  }
}
