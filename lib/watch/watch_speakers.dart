import 'dart:async';
import 'dart:convert';

import 'package:flutter/widgets.dart'
    show AppLifecycleListener, AppLifecycleState, WidgetsBinding;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/music_assistant/ma_models.dart';
import '../data/subsonic/models.dart';
import 'watch_ma.dart';
import 'watch_providers.dart';

const watchMaCredentialsKey = 'music_assistant';

/// How often the speaker screen asks Music Assistant what plays, while it shows with the wrist raised. The HTTP API sends no events, so a change made elsewhere shows within this time; a command on the watch refreshes at once.
const watchSpeakerRefresh = Duration(seconds: 2);

/// The Music Assistant server the iPhone handed over, null without one. The watch has no sign-in of its own for it and follows the iPhone, signing out with it.
final watchMaSessionProvider =
    AsyncNotifierProvider<WatchMaSessionNotifier, WatchMaCredentials?>(
      WatchMaSessionNotifier.new,
    );

class WatchMaSessionNotifier extends AsyncNotifier<WatchMaCredentials?> {
  @override
  Future<WatchMaCredentials?> build() async {
    final raw = await ref
        .read(watchSecretStoreProvider)
        .read(key: watchMaCredentialsKey);
    if (raw == null) return null;
    try {
      return WatchMaCredentials.fromJson(jsonDecode(raw));
    } on Object {
      return null;
    }
  }

  /// Takes what the iPhone handed over; null signs the watch out of Music Assistant too.
  Future<void> adoptFromPhone(WatchMaCredentials? phone) async {
    final current = await future;
    if (jsonEncode(current?.toJson()) == jsonEncode(phone?.toJson())) return;
    final store = ref.read(watchSecretStoreProvider);
    if (phone == null) {
      await store.delete(key: watchMaCredentialsKey);
    } else {
      await store.write(
        key: watchMaCredentialsKey,
        value: jsonEncode(phone.toJson()),
      );
    }
    state = AsyncData(phone);
  }
}

final watchMaClientProvider = Provider<WatchMaClient?>((ref) {
  final credentials = ref.watch(watchMaSessionProvider).value;
  if (credentials == null) return null;
  return WatchMaClient(credentials, ref.watch(watchHttpClientProvider));
});

WatchMaClient _requireMa(Ref ref) =>
    ref.watch(watchMaClientProvider) ??
    (throw StateError('No Music Assistant'));

/// The speakers a person can choose, asked when the list opens.
final watchSpeakersProvider = FutureProvider.autoDispose<List<MaPlayer>>((
  ref,
) async {
  await ref.watch(watchMaSessionProvider.future);
  return _requireMa(ref).players();
});

/// Whether the watch app is in front with the wrist raised. Lowering the wrist makes it inactive, which stops the refresh.
class WatchActiveNotifier extends Notifier<bool> {
  @override
  bool build() {
    final listener = AppLifecycleListener(
      onStateChange: (s) => state = s == AppLifecycleState.resumed,
    );
    ref.onDispose(listener.dispose);
    final s = WidgetsBinding.instance.lifecycleState;
    return s == null || s == AppLifecycleState.resumed;
  }
}

final watchActiveProvider = NotifierProvider<WatchActiveNotifier, bool>(
  WatchActiveNotifier.new,
);

/// A speaker and its queue, as Music Assistant last answered.
class WatchSpeaker {
  const WatchSpeaker(this.player, this.queue);

  final MaPlayer player;
  final MaQueue? queue;

  String? get title => queue?.currentItem?.title ?? player.mediaTitle;
  String? get artist => queue?.currentItem?.artist ?? player.mediaArtist;

  bool get playing => (queue?.state ?? player.state) == MaPlaybackState.playing;

  Uri? image(Uri base) =>
      queue?.currentItem?.image?.url(base, size: 256) ??
      player.mediaImage(base);
}

/// One speaker, refreshed every [watchSpeakerRefresh] while its screen shows and the watch is active, and at once after each command. Nothing runs once the screen closes.
final watchSpeakerProvider = AsyncNotifierProvider.autoDispose
    .family<WatchSpeakerNotifier, WatchSpeaker, String>(
      WatchSpeakerNotifier.new,
    );

class WatchSpeakerNotifier extends AsyncNotifier<WatchSpeaker> {
  WatchSpeakerNotifier(this.playerId);

  final String playerId;
  Timer? _timer;
  bool _fetching = false;

  /// The volume asked for while a change is under way, sent once the one before has gone.
  int? _pendingVolume;
  bool _sendingVolume = false;

  @override
  Future<WatchSpeaker> build() async {
    ref.onDispose(() => _timer?.cancel());
    ref.listen(watchActiveProvider, (_, active) => _schedule(active));
    _schedule(ref.read(watchActiveProvider));
    // The stored server loads once, before the first speaker shows.
    await ref.watch(watchMaSessionProvider.future);
    return _fetch();
  }

  void _schedule(bool active) {
    _timer?.cancel();
    _timer = active
        ? Timer.periodic(watchSpeakerRefresh, (_) => refresh())
        : null;
    if (active && state.hasValue) refresh();
  }

  Future<WatchSpeaker> _fetch() async {
    final client = _requireMa(ref);
    final (player, queue) = await (
      client.player(playerId),
      client.queue(playerId),
    ).wait;
    if (player == null) throw StateError('Speaker $playerId is gone');
    return WatchSpeaker(player, queue);
  }

  /// Asks Music Assistant again, unless an answer is on its way. A failure keeps what shows until the next answer.
  Future<void> refresh() async {
    if (_fetching) return;
    _fetching = true;
    try {
      state = AsyncData(await _fetch());
    } on Object catch (e, s) {
      if (!state.hasValue) state = AsyncError(e, s);
    } finally {
      _fetching = false;
    }
  }

  Future<void> _then(
    Future<void> Function(WatchMaClient, WatchSpeaker) run,
  ) async {
    final speaker = state.value;
    if (speaker == null) return;
    await run(_requireMa(ref), speaker);
    await refresh();
  }

  Future<void> playPause() => _then((c, s) => c.playPause(s.player, s.queue));

  Future<void> next() => _then((c, s) => c.next(playerId));

  Future<void> previous() => _then((c, s) => c.previous(playerId));

  /// Sets the volume. The crown turns the wheel faster than Music Assistant answers, so at most one change is under way and only the latest waits.
  Future<void> setVolume(int volume) async {
    _pendingVolume = volume;
    if (_sendingVolume) return;
    _sendingVolume = true;
    try {
      for (var level = _pendingVolume; level != null; level = _pendingVolume) {
        _pendingVolume = null;
        final speaker = state.value;
        if (speaker == null) break;
        await _requireMa(ref).setVolume(speaker.player, level);
      }
    } finally {
      _sendingVolume = false;
    }
    await refresh();
  }

  /// Plays [tracks] on this speaker.
  Future<void> playTracks(
    List<Track> tracks, {
    int index = 0,
    bool shuffle = false,
  }) async {
    final subsonic = ref.read(watchClientProvider);
    if (subsonic == null) return;
    await _requireMa(ref).playTracks(
      playerId,
      tracks,
      subsonic: subsonic,
      index: index,
      shuffle: shuffle,
    );
    await refresh();
  }
}
