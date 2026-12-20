import 'dart:async';
import 'dart:convert';

import 'package:bonsoir/bonsoir.dart';
import 'package:pcm_player/pcm_player.dart';

import 'listener.dart';
import 'noise.dart';
import 'pairing.dart';
import 'pcm_output.dart';
import 'session.dart';
import 'system_volume.dart';
import 'webserver_connection.dart';

/// [PcmDevice] on the native output of the pcm_player plugin.
class NativePcmDevice implements PcmDevice {
  final _player = PcmPlayer.instance;

  @override
  bool open({
    required int sampleRate,
    required int channels,
    required int capacityFrames,
  }) => _player.open(
    sampleRate: sampleRate,
    channels: channels,
    capacityFrames: capacityFrames,
  );
  @override
  void close() => _player.close();
  @override
  int write(samples) => _player.write(samples);
  @override
  int get writePosition => _player.writePosition;
  @override
  int get readPosition => _player.readPosition;
  @override
  int get latencyFrames => _player.latencyFrames;
  @override
  int get nowNs => _player.nowNs;
  @override
  void clear() => _player.clear();
  @override
  set volume(double amplitude) => _player.volume = amplitude;
  @override
  (int, int)? lastCallback() => _player.lastCallback();
}

/// The phone as a Sendspin speaker. Signed in to Music Assistant ([webserver]), it connects out to the webserver of Music Assistant, which reaches it through a reverse proxy or a VPN; otherwise it is the WebSocket endpoint servers connect to, announced on the local network as `_sendspin._tcp` (spec: "Server Initiated Connections"). A client that connects out must not announce itself, so it is one or the other.
class SendspinService {
  SendspinService({
    required this.name,
    required this.identity,
    required this.pairing,
    this.onPlaybackStarted,
    this.systemVolume,
    this.webserver,
  });

  /// The address of Music Assistant and the access token of the app, when the app is signed in to it.
  final ({Uri baseUrl, String token})? webserver;

  static const port = 8928;
  static const path = '/sendspin';

  final String name;
  final StaticKey identity;
  final PairingStore pairing;
  final void Function()? onPlaybackStarted;

  /// The volume of the device, which Music Assistant sets; null where the speaker scales its samples.
  final SystemVolume? systemVolume;

  /// The token the operator pastes into Music Assistant to pair with this speaker.
  String get pairingToken =>
      encodePairingToken(identity.publicKey, pairing.pairingPsk);

  final _status = StreamController<SendspinStatus>.broadcast();
  SendspinStatus status = const SendspinStatus();
  SendspinListener? _listener;
  BonsoirBroadcast? _broadcast;
  SendspinWebserverConnection? _outbound;

  Stream<SendspinStatus> get statusStream => _status.stream;

  Future<void> start() async {
    final output = ScheduledPcmOutput(
      NativePcmDevice(),
      onPlaybackStarted: onPlaybackStarted,
    );
    final config = SendspinConfig(
      identity: identity,
      name: name,
      pairing: pairing,
      systemVolume: systemVolume,
    );
    void report(SendspinStatus s) {
      status = s;
      if (!_status.isClosed) _status.add(s);
    }

    if (webserver case final w?) {
      _outbound = SendspinWebserverConnection(
        baseUrl: w.baseUrl,
        token: w.token,
        config: config,
        output: output,
        onStatus: report,
      );
      unawaited(_outbound!.run());
      return;
    }
    _listener = SendspinListener(
      config: config,
      output: output,
      port: port,
      path: path,
      onStatus: report,
    );
    await _listener!.start();
    _broadcast = BonsoirBroadcast(
      service: BonsoirService(
        name: name,
        type: '_sendspin._tcp',
        port: port,
        attributes: {'path': path, 'name': name},
      ),
    );
    await _broadcast!.initialize();
    await _broadcast!.start();
  }

  Future<void> stop() async {
    await _outbound?.close();
    _outbound = null;
    await _broadcast?.stop();
    _broadcast = null;
    await _listener?.stop();
    _listener = null;
    await _status.close();
  }

  /// The identity is the device's long-lived key pair, stored as base64.
  static Future<StaticKey> identityFrom(String? stored) async => stored == null
      ? await StaticKey.generate()
      : await StaticKey.fromPrivate(base64Decode(stored));

  static String encodeIdentity(StaticKey key) => base64Encode(key.privateKey);
}
