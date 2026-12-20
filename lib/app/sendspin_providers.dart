import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/device_name.dart';
import '../sendspin/noise.dart';
import '../sendspin/pairing.dart';
import '../sendspin/sendspin_service.dart';
import '../sendspin/system_volume_channel.dart';
import '../sendspin/session.dart';
import '../ui/messages.dart';
import 'playback_providers.dart';
import 'providers.dart';
import '../l10n/l10n.dart';

/// Whether the phone is a Sendspin speaker that Music Assistant can play on.
final sendspinEnabledProvider = NotifierProvider<BoolSettingNotifier, bool>(
  () => BoolSettingNotifier('sendspin.enabled', false),
);

/// The speaker name a person picked, or null for the default.
class SendspinNameNotifier extends Notifier<String?> {
  @override
  String? build() =>
      ref.read(sharedPreferencesProvider).getString('sendspin.name');

  /// Keeps [name]; an empty name goes back to the default.
  Future<void> set(String name) async {
    final prefs = ref.read(sharedPreferencesProvider);
    // The specification caps names at 64 bytes of UTF-8.
    final trimmed = name.trim().characters.take(40).toString();
    if (trimmed.isEmpty) {
      state = null;
      await prefs.remove('sendspin.name');
      return;
    }
    state = trimmed;
    await prefs.setString('sendspin.name', trimmed);
  }
}

final sendspinCustomNameProvider =
    NotifierProvider<SendspinNameNotifier, String?>(SendspinNameNotifier.new);

/// "Puffer" and the name of the device, asked of the system once.
final defaultSpeakerNameProvider = FutureProvider<String>(
  (ref) async => defaultSpeakerName(await deviceName()),
);

/// The name Music Assistant shows for this speaker: the one a person picked, else the default.
final sendspinNameProvider = Provider<String>(
  (ref) =>
      ref.watch(sendspinCustomNameProvider) ??
      ref.watch(defaultSpeakerNameProvider).value ??
      'Puffer',
);

const _identityKey = 'sendspin.identity';
const _pairingPskKey = 'sendspin.pairingPsk';
const _pairingsKey = 'sendspin.pairings';

/// The pairing PSK, made once per installation and kept across restarts, and the pairing records, saved after each change. Both live in secure storage.
Future<PairingStore> _loadPairing() async {
  final stored = await secureStorage.read(key: _pairingPskKey);
  final psk = stored == null ? randomKey() : base64UrlDecodeNoPad(stored);
  if (stored == null) {
    await secureStorage.write(key: _pairingPskKey, value: base64UrlNoPad(psk));
  }
  return PairingStore(
    pairingPsk: psk,
    records: PairingStore.decodeRecords(
      await secureStorage.read(key: _pairingsKey),
    ),
    onChanged: (records) => unawaited(
      secureStorage.write(
        key: _pairingsKey,
        value: PairingStore.encodeRecords(records),
      ),
    ),
  );
}

/// Runs the speaker while it is switched on. Its identity, a key pair, persists so Music Assistant recognises the phone across restarts.
final sendspinServiceProvider = FutureProvider<SendspinService?>((ref) async {
  if (!ref.watch(sendspinEnabledProvider)) return null;
  final String name =
      ref.watch(sendspinCustomNameProvider) ??
      await ref.watch(defaultSpeakerNameProvider.future);
  final stored = await secureStorage.read(key: _identityKey);
  final identity = await SendspinService.identityFrom(stored);
  if (stored == null) {
    await secureStorage.write(
      key: _identityKey,
      value: SendspinService.encodeIdentity(identity),
    );
  }
  final service = SendspinService(
    name: name,
    identity: identity,
    pairing: await _loadPairing(),
    systemVolume: platformSystemVolume(),
    // Signed in to Music Assistant, the speaker connects out through its webserver, the way the app reaches it.
    webserver: switch (ref.watch(maCredentialsProvider)) {
      final c? when !ref.watch(manualOfflineProvider) => (
        baseUrl: c.baseUrl,
        token: c.token,
      ),
      _ => null,
    },
    // Music Assistant taking over the speaker pauses what plays on the phone itself.
    onPlaybackStarted: () => ref.read(playerHandlerProvider).pause(),
  );
  try {
    await service.start();
  } on Exception catch (e) {
    showMessage(l10n.speakerCouldNotStartE(e));
    return null;
  }
  ref.onDispose(service.stop);
  return service;
});

/// The Music Assistant player of this phone as a speaker. Music Assistant names Sendspin players by their client id, the public key of the speaker.
final ownSpeakerIdProvider = Provider<String?>(
  (ref) => ref.watch(sendspinServiceProvider).value?.identity.id,
);

final sendspinStatusProvider = StreamProvider<SendspinStatus>((ref) async* {
  final service = await ref.watch(sendspinServiceProvider.future);
  if (service == null) {
    yield const SendspinStatus();
    return;
  }
  yield service.status;
  yield* service.statusStream;
});
