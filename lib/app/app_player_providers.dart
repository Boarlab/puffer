import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/music_assistant/ma_client.dart';
import '../data/music_assistant/ma_models.dart';
import '../sendspin/webserver_connection.dart';
import '../sendspin/noise.dart';
import '../sendspin/pairing.dart';
import '../sendspin/pcm_output.dart';
import '../sendspin/sendspin_service.dart';
import '../sendspin/session.dart';
import '../sendspin/system_volume_channel.dart';
import 'playback_providers.dart';
import 'providers.dart';
import 'sendspin_providers.dart';

const _identityKey = 'sendspin.appIdentity';

/// The key pair of the player of the app, apart from that of the speaker, so the two are two players of Music Assistant. It persists, so Music Assistant gives the player the same id each time.
final appPlayerIdentityProvider = FutureProvider<StaticKey>((ref) async {
  final stored = await secureStorage.read(key: _identityKey);
  final identity = await SendspinService.identityFrom(stored);
  if (stored == null) {
    await secureStorage.write(
      key: _identityKey,
      value: SendspinService.encodeIdentity(identity),
    );
  }
  return identity;
});

/// The id of the player of the app in Music Assistant, its Sendspin client id, or null until its key pair is loaded.
final appPlayerIdProvider = Provider<String?>(
  (ref) => ref.watch(appPlayerIdentityProvider).value?.id,
);

/// Whether a play asked for the player of the app before it was the output. The output keeps it connected afterwards.
class AppPlayerRequestNotifier extends Notifier<bool> {
  @override
  bool build() => false;

  void set(bool requested) => state = requested;
}

final appPlayerRequestProvider =
    NotifierProvider<AppPlayerRequestNotifier, bool>(
      AppPlayerRequestNotifier.new,
    );

/// The connection of the player of the app, up while a play asks for it or while it is the output, and only while the app is connected to Music Assistant. Otherwise nothing connects, so it costs nothing while the app plays its own queue.
final appPlayerConnectionProvider = Provider<void>((ref) {
  final client = ref.watch(maClientProvider);
  final id = ref.watch(appPlayerIdProvider);
  if (client == null || id == null) return;
  final connected =
      ref.watch(maStatusProvider).value == MaConnectionStatus.connected;
  final wanted =
      ref.watch(appPlayerRequestProvider) || ref.watch(outputProvider) == id;
  if (!connected || !wanted) return;
  final identity = ref.read(appPlayerIdentityProvider).requireValue;
  final name = ref.read(sendspinNameProvider);
  final player = SendspinWebserverConnection(
    baseUrl: client.baseUrl,
    token: client.token,
    config: SendspinConfig(
      identity: identity,
      name: name,
      // The app player never pairs: Music Assistant trusts it through the sign-in of the app.
      pairing: PairingStore(pairingPsk: randomKey()),
      systemVolume: platformSystemVolume(),
      productName: 'Mobile Application',
    ),
    output: ScheduledPcmOutput(
      NativePcmDevice(),
      // Music Assistant taking over the phone pauses what plays on it itself.
      onPlaybackStarted: () => ref.read(playerHandlerProvider).pause(),
    ),
  );
  unawaited(player.run());
  ref.onDispose(() => unawaited(player.close()));
});

/// Starts the player of the app on demand, from the provider's own [Ref], so a widget can ask for it and close before it shows up.
class AppPlayerStarter {
  AppPlayerStarter(this._ref);

  final Ref _ref;

  /// Connects the player of the app and waits until Music Assistant lists it, for at most [timeout]. Returns the player, or null when it did not show up.
  Future<MaPlayer?> start({
    Duration timeout = const Duration(seconds: 15),
  }) async {
    final id =
        _ref.read(appPlayerIdProvider) ??
        (await _ref.read(appPlayerIdentityProvider.future)).id;
    MaPlayer? listed() {
      for (final p
          in _ref.read(maAllPlayersProvider).value ?? const <MaPlayer>[]) {
        if (p.id == id && p.available) return p;
      }
      return null;
    }

    _ref.read(appPlayerRequestProvider.notifier).set(true);
    final found = Completer<MaPlayer?>();
    final subscription = _ref.listen(maAllPlayersProvider, (_, _) {
      if (listed() case final p? when !found.isCompleted) found.complete(p);
    });
    if (listed() case final p? when !found.isCompleted) found.complete(p);
    final timer = Timer(timeout, () {
      if (!found.isCompleted) found.complete(null);
    });
    try {
      final player = await found.future;
      // Once the player is the output, the output keeps it connected; a player that never showed up is not kept.
      if (player == null) {
        _ref.read(appPlayerRequestProvider.notifier).set(false);
      }
      return player;
    } finally {
      timer.cancel();
      subscription.close();
    }
  }
}

final appPlayerStarterProvider = Provider<AppPlayerStarter>(
  AppPlayerStarter.new,
);

/// Clears the request once the player of the app is the output, which keeps it connected from then on, so leaving it for another output disconnects it.
final appPlayerReleaseProvider = Provider<void>((ref) {
  ref.listen(outputProvider, (previous, output) {
    final id = ref.read(appPlayerIdProvider);
    if (id != null && output == id) {
      ref.read(appPlayerRequestProvider.notifier).set(false);
    }
  });
});
