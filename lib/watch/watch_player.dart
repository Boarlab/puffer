import 'dart:async';
import 'dart:math';

import 'package:watch_bridge/watch_bridge.dart';

import '../data/subsonic/models.dart';
import '../data/subsonic/subsonic_client.dart';

/// What the watch plays: the queue, the state of the player, and the modes of the big player of the phone.
class WatchNowPlaying {
  const WatchNowPlaying(
    this.queue,
    this.audio, {
    this.shuffle = false,
    this.repeat = AudioRepeat.off,
    this.radio = false,
    this.starred = const {},
  });

  final List<Track> queue;
  final AudioSnapshot audio;
  final bool shuffle;
  final AudioRepeat repeat;

  /// Endless radio: songs like the last one join the queue as it runs out.
  final bool radio;

  /// Hearts changed on the watch since the songs loaded, by song.
  final Map<String, bool> starred;

  Track? get track => audio.index >= 0 && audio.index < queue.length
      ? queue[audio.index]
      : null;

  bool get hasNext =>
      repeat != AudioRepeat.off || audio.index + 1 < queue.length;

  bool isStarred(Track track) => starred[track.id] ?? track.starred;
}

/// The first [count] songs of [mix] that are not in the queue already, as endless radio on the phone adds them.
List<Track> songsToAdd(
  List<Track> mix,
  Iterable<String> queued, {
  int count = 20,
}) {
  final skip = queued.toSet();
  return mix.where((t) => skip.add(t.id)).take(count).toList();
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

  /// The queue in the order it came, which turning shuffle off goes back to.
  List<Track> _original = const [];
  bool _shuffle = false;
  AudioRepeat _repeat = AudioRepeat.off;
  bool _radio = false;

  /// The length of the queue endless radio last added to, so one end of the queue asks once.
  int? _radioAt;
  final _starred = <String, bool>{};

  // The song being reported: which one (by the serial of the player, so a repeat counts again), since when, how long it played before the current stretch, and since when it plays without a pause.
  int? _reportedSerial;
  DateTime? _listenStarted;
  Duration _listened = Duration.zero;
  DateTime? _advancingSince;
  bool _submitted = false;
  Timer? _scrobbleTimer;

  WatchNowPlaying get current => _now(_audio.current);

  WatchNowPlaying _now(AudioSnapshot audio) => WatchNowPlaying(
    _queue,
    audio,
    shuffle: _shuffle,
    repeat: _repeat,
    radio: _radio,
    starred: Map.unmodifiable(_starred),
  );

  void _emit() => _controller.add(current);

  Stream<WatchNowPlaying> get changes => _controller.stream;

  /// Plays [tracks] from [start], or all of them in a random order with [shuffle].
  void playTracks(List<Track> tracks, {int start = 0, bool shuffle = false}) {
    if (tracks.isEmpty) return;
    _original = List.unmodifiable(tracks);
    _shuffle = shuffle;
    _radioAt = null;
    final queue = shuffle ? ([...tracks]..shuffle(_random)) : tracks;
    _queue = List.unmodifiable(queue);
    _resetReport();
    _audio.setQueue(
      _entries(),
      shuffle ? 0 : start.clamp(0, _queue.length - 1),
    );
  }

  List<QueueEntry> _entries() {
    final client = _client();
    return [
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
    ];
  }

  /// Sends the queue to the player while the song plays on, as song [index].
  void _replaceQueue(List<Track> queue, int index) {
    _queue = List.unmodifiable(queue);
    _audio.updateQueue(_entries(), index);
    _emit();
  }

  /// Plays song [index] of the queue.
  void skipTo(int index) {
    if (index >= 0 && index < _queue.length) _audio.skipTo(index);
  }

  /// Shuffles the songs after the one that plays, which plays on; off, the queue goes back to its order, from that song.
  void setShuffle(bool on) {
    if (on == _shuffle) return;
    _shuffle = on;
    final i = _audio.current.index;
    if (_queue.isEmpty || i < 0 || i >= _queue.length) {
      _emit();
      return;
    }
    final song = _queue[i];
    if (on) {
      final rest = _queue.sublist(i + 1)..shuffle(_random);
      _replaceQueue([..._queue.sublist(0, i + 1), ...rest], i);
    } else {
      var at = _original.indexWhere((t) => identical(t, song));
      if (at < 0) at = _original.indexWhere((t) => t.id == song.id);
      if (at < 0) {
        _original = _queue;
        _emit();
        return;
      }
      _replaceQueue(_original, at);
    }
  }

  /// Off, the queue once, the queue again and again, or the song again and again, as the repeat button of the phone cycles.
  void setRepeat(AudioRepeat repeat) {
    _repeat = repeat;
    _audio.setRepeat(repeat);
    _emit();
    _maybeExtend(_audio.current);
  }

  /// Endless radio: on, songs like the last one join the queue as it runs out. A queue that repeats never runs out, so radio waits while repeat is on.
  void setRadio(bool on) {
    _radio = on;
    _radioAt = null;
    _emit();
    _maybeExtend(_audio.current);
  }

  /// Replaces the songs after the one that plays with songs that sound like it, which plays on, as the instant mix of the phone does. Returns false when the server found none.
  Future<bool> instantMix() async {
    final song = current.track;
    if (song == null) return false;
    final mix = await _mix(song);
    final rest = [
      for (final t in mix)
        if (t.id != song.id) t,
    ];
    final i = _audio.current.index;
    if (rest.isEmpty || current.track?.id != song.id) return false;
    _shuffle = false;
    _radioAt = null;
    final queue = [..._queue.sublist(0, i + 1), ...rest];
    _original = List.unmodifiable(queue);
    _replaceQueue(queue, i);
    return true;
  }

  /// The songs that sound like [song], or, when the server finds none, as for a song it has not analysed, songs similar to its artist.
  Future<List<Track>> _mix(Track song) async {
    final client = _client();
    var mix = const <Track>[];
    try {
      mix = await client.getSonicSimilarTracks(song.id);
    } on Object {
      // The artist may still lead somewhere.
    }
    if (mix.any((t) => t.id != song.id)) return mix;
    final artist = song.artistId;
    if (artist == null) return mix;
    try {
      return await client.getSimilarSongs2(artist);
    } on Object {
      return mix;
    }
  }

  /// Adds songs like the last one when endless radio is on and the last song of a queue that does not repeat plays.
  void _maybeExtend(AudioSnapshot audio) {
    if (!_radio || _repeat != AudioRepeat.off || _queue.isEmpty) return;
    if (audio.index < _queue.length - 1 && !audio.ended) return;
    if (_radioAt == _queue.length) return;
    _radioAt = _queue.length;
    final seed = _queue.last;
    unawaited(() async {
      final add = songsToAdd(await _mix(seed), _queue.map((t) => t.id));
      // The queue changed meanwhile, or radio went off.
      if (add.isEmpty || !_radio || _radioAt != _queue.length) return;
      final ended = _audio.current.ended;
      final i = _audio.current.index;
      final queue = [..._queue, ...add];
      _original = List.unmodifiable([..._original, ...add]);
      _replaceQueue(queue, i);
      if (ended) _audio.skipTo(i + 1);
    }());
  }

  /// Adds the song to the library or removes it, as the heart of the phone does; the heart changes at once and goes back if the server refuses.
  Future<void> toggleStar(Track track) async {
    final on = !current.isStarred(track);
    _starred[track.id] = on;
    _emit();
    try {
      final client = _client();
      await (on
          ? client.star(trackId: track.id)
          : client.unstar(trackId: track.id));
    } on Object {
      _starred[track.id] = !on;
      _emit();
    }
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
    if (index + 1 < _queue.length) {
      _audio.skipTo(index + 1);
    } else if (_repeat != AudioRepeat.off && _queue.isNotEmpty) {
      _audio.skipTo(0);
    }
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
    _original = const [];
    _radioAt = null;
    _resetReport();
    _audio.stop();
  }

  void _onAudio(AudioSnapshot audio) {
    _trackListening(audio);
    _controller.add(_now(audio));
    _maybeExtend(audio);
  }

  void _resetReport() {
    _scrobbleTimer?.cancel();
    _scrobbleTimer = null;
    _reportedSerial = null;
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
    // A new song, or the same one started again: by repeat, or by [previous], which forgets the report.
    if (audio.serial != _reportedSerial) {
      _resetReport();
      _reportedSerial = audio.serial;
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
