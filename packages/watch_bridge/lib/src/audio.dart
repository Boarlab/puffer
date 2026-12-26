import 'dart:async';
import 'dart:convert';

import 'bindings.dart';

/// A song in the queue of the player: where to stream it from and what Now Playing shows.
class QueueEntry {
  const QueueEntry({
    required this.url,
    required this.title,
    this.artist,
    this.album,
    this.duration,
    this.artwork,
  });

  final Uri url;
  final String title;
  final String? artist;
  final String? album;
  final Duration? duration;

  /// The cover Now Playing shows, fetched by the native side.
  final Uri? artwork;

  Map<String, Object?> toJson() => {
    'url': url.toString(),
    'title': title,
    'artist': artist,
    'album': album,
    'duration': duration?.inSeconds,
    'artwork': artwork?.toString(),
  };
}

/// A flag of the native snapshot, which Objective-C may write as a boolean or as 0 and 1.
bool _flag(Object? value) => value == true || (value is num && value != 0);

/// Whether the audio session may play: watchOS asks for headphones the first time, and refuses when the person cancels.
enum AudioSession { inactive, pending, active, failed }

/// The state of the player at one moment. [positionAt] extrapolates the position from it, so nothing has to tick while a song plays.
class AudioSnapshot {
  const AudioSnapshot({
    this.index = 0,
    this.playing = false,
    this.buffering = false,
    this.advancing = false,
    this.ended = false,
    this.position = Duration.zero,
    required this.at,
    this.session = AudioSession.inactive,
    this.error,
  });

  factory AudioSnapshot.fromJson(Map<String, dynamic> json) => AudioSnapshot(
    index: json['index'] as int? ?? 0,
    playing: _flag(json['playing']),
    buffering: _flag(json['buffering']),
    advancing: _flag(json['advancing']),
    ended: _flag(json['ended']),
    position: Duration(
      milliseconds: (((json['position'] as num?) ?? 0) * 1000).round(),
    ),
    at: DateTime.fromMillisecondsSinceEpoch(json['at'] as int? ?? 0),
    session:
        AudioSession.values.asNameMap()[json['session']] ??
        AudioSession.inactive,
    error: json['error'] as String?,
  );

  /// The song of the queue that plays or would play.
  final int index;

  /// Whether the person asked it to play: true while it waits for the network or the headphones too.
  final bool playing;

  /// Whether it waits for data while it should play.
  final bool buffering;

  /// Whether the position moves now.
  final bool advancing;

  /// Whether the queue played to its end.
  final bool ended;

  final Duration position;

  /// When [position] was read.
  final DateTime at;

  final AudioSession session;
  final String? error;

  Duration positionAt(DateTime now) =>
      advancing ? position + now.difference(at) : position;
}

/// The player the watch app drives; [NativeAudio] on the watch, [SilentAudio] elsewhere.
abstract interface class AudioBackend {
  AudioSnapshot get current;

  /// A new snapshot each time the player changes.
  Stream<AudioSnapshot> get changes;

  void setQueue(List<QueueEntry> entries, int startIndex);
  void play();
  void pause();
  void skipTo(int index);
  void stop();
}

/// The AVQueuePlayer of the watch, through [WatchBridge].
class NativeAudio implements AudioBackend {
  NativeAudio(this._bridge) : _current = _read(_bridge) {
    _changes = _bridge.audioChanges.map((_) => _current = _read(_bridge));
  }

  final WatchBridge _bridge;
  AudioSnapshot _current;
  late final Stream<AudioSnapshot> _changes;

  static AudioSnapshot _read(WatchBridge bridge) => AudioSnapshot.fromJson(
    jsonDecode(bridge.audioState()) as Map<String, dynamic>,
  );

  @override
  AudioSnapshot get current => _current;

  @override
  Stream<AudioSnapshot> get changes => _changes;

  @override
  void setQueue(List<QueueEntry> entries, int startIndex) => _bridge.setQueue(
    jsonEncode([for (final e in entries) e.toJson()]),
    startIndex,
  );

  @override
  void play() => _bridge.play();

  @override
  void pause() => _bridge.pause();

  @override
  void skipTo(int index) => _bridge.skipTo(index);

  @override
  void stop() => _bridge.stop();
}

/// A player that plays nothing but keeps the state a real one would, for the app on Linux during development and for tests. Songs never end by themselves.
class SilentAudio implements AudioBackend {
  SilentAudio({DateTime Function()? clock}) : _clock = clock ?? DateTime.now {
    _current = AudioSnapshot(at: _clock());
  }

  final DateTime Function() _clock;
  final _controller = StreamController<AudioSnapshot>.broadcast(sync: true);
  late AudioSnapshot _current;
  int _length = 0;

  /// What [setQueue] received last.
  List<QueueEntry> queue = const [];

  @override
  AudioSnapshot get current => _current;

  @override
  Stream<AudioSnapshot> get changes => _controller.stream;

  void _emit({
    int? index,
    bool? playing,
    Duration position = Duration.zero,
    bool ended = false,
  }) {
    final now = _clock();
    final isPlaying = playing ?? _current.playing;
    _current = AudioSnapshot(
      index: index ?? _current.index,
      playing: isPlaying,
      advancing: isPlaying,
      ended: ended,
      position: position,
      at: now,
      session: _length > 0 ? AudioSession.active : AudioSession.inactive,
    );
    _controller.add(_current);
  }

  @override
  void setQueue(List<QueueEntry> entries, int startIndex) {
    queue = List.unmodifiable(entries);
    _length = entries.length;
    _emit(index: startIndex, playing: true);
  }

  @override
  void play() {
    if (_length == 0) return;
    _emit(playing: true, position: _current.positionAt(_clock()));
  }

  @override
  void pause() =>
      _emit(playing: false, position: _current.positionAt(_clock()));

  @override
  void skipTo(int index) {
    if (index < 0 || index >= _length) return;
    _emit(index: index, playing: true);
  }

  @override
  void stop() {
    queue = const [];
    _length = 0;
    _emit(index: 0, playing: false);
  }
}
