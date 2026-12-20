import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'session.dart';

/// A Sendspin client that connects out to the webserver of Music Assistant (`/sendspin`, beside its `/ws` API) and signs in with the access token of the app. The connection goes wherever the API connection goes: through a reverse proxy, over a VPN, remote access or Home Assistant Ingress, where a speaker announced on the local network cannot be found and the port of the Sendspin server, which only mDNS announces, cannot be reached.
///
/// Music Assistant binds the player to the API connections of the app. With the product name "Mobile Application" ([SendspinConfig.productName]) it is the player of the app, hidden from everyone else and set up by the sign-in alone; with any other name it is an ordinary speaker, which an operator approves or pairs once.
///
/// [run] keeps the connection up, and reconnects after [retryDelay] when it drops, until [close].
class SendspinWebserverConnection {
  SendspinWebserverConnection({
    required this.baseUrl,
    required this.token,
    required this.config,
    required this.output,
    this.retryDelay = const Duration(seconds: 5),
    this.connect = _connect,
    this.onStatus,
  });

  final void Function(SendspinStatus status)? onStatus;

  /// The address of Music Assistant, as the app signs in to it.
  final Uri baseUrl;
  final String token;
  final SendspinConfig config;
  final SendspinAudioOutput output;
  final Duration retryDelay;
  final Future<WebSocket> Function(Uri uri) connect;

  bool _closed = false;
  SendspinSession? _session;
  Completer<void>? _wait;

  static Future<WebSocket> _connect(Uri uri) =>
      WebSocket.connect(uri.toString()).timeout(const Duration(seconds: 10));

  /// The Sendspin route of the webserver at [baseUrl], beside its `/ws` API.
  static Uri endpoint(Uri baseUrl) {
    final path = baseUrl.path.endsWith('/')
        ? baseUrl.path.substring(0, baseUrl.path.length - 1)
        : baseUrl.path;
    return baseUrl.replace(
      scheme: baseUrl.scheme == 'https' ? 'wss' : 'ws',
      path: '$path/sendspin',
    );
  }

  Future<void> run() async {
    while (!_closed) {
      try {
        await _runOnce();
      } on Object catch (e) {
        // A refused sign-in or a lost network ends this attempt; the next one comes after the delay. The reason shows meanwhile.
        final problem = e is WebSocketException
            ? await _refusal(endpoint(baseUrl))
            : _describe(e);
        if (!_closed) onStatus?.call(SendspinStatus(problem: problem));
      }
      if (_closed) return;
      _wait = Completer();
      final timer = Timer(retryDelay, () => _wait?.complete());
      await _wait!.future;
      timer.cancel();
      _wait = null;
    }
  }

  Future<void> _runOnce() async {
    final socket = await connect(endpoint(baseUrl));
    if (_closed) {
      await socket.close();
      return;
    }
    socket.pingInterval = const Duration(seconds: 10);
    final messages = socket.asBroadcastStream();
    socket.add(jsonEncode({'type': 'auth', 'token': token}));
    final Object? reply;
    try {
      reply = await messages.first.timeout(const Duration(seconds: 10));
    } on StateError {
      // Music Assistant closes the socket with its reason, such as "Invalid or expired token".
      throw SendspinProtocolException(_closeOf(socket));
    }
    if (reply is! String || (jsonDecode(reply) as Map)['type'] != 'auth_ok') {
      await socket.close();
      throw SendspinProtocolException(
        'unexpected reply to the sign-in: $reply',
      );
    }
    final session = SendspinSession(
      socket,
      config,
      output,
      incoming: messages,
      // Connected, paired, the group and what plays: the speaker settings show it.
      onStatus: onStatus,
    );
    _session = session;
    // Records backing an open paired connection are never evicted.
    config.pairing.inUse = () => {
      if (session.paired && session.serverId != null) session.serverId!,
    };
    try {
      await session.run();
    } finally {
      _session = null;
    }
    // A session that never connected failed in the handshake; one that did was dropped. Either way the close says what it can.
    throw SendspinProtocolException(_closeOf(socket));
  }

  Future<void> close() async {
    _closed = true;
    _wait?.complete();
    await _session?.close();
  }
}

/// The close of [socket], with the code and reason the other side gave.
String _closeOf(WebSocket socket) => [
  'connection closed',
  if (socket.closeCode case final code?) '($code)',
  if (socket.closeReason case final reason? when reason.isNotEmpty) reason,
].join(' ');

/// Why the webserver refused to upgrade [uri] to a WebSocket: Dart does not say, so a plain request asks for the HTTP status, such as a 404 from a proxy that does not forward `/sendspin`.
Future<String> _refusal(Uri uri) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
  try {
    final request = await client.getUrl(
      uri.replace(scheme: uri.scheme == 'wss' ? 'https' : 'http'),
    );
    final response = await request.close().timeout(const Duration(seconds: 10));
    await response.drain<void>();
    return 'HTTP ${response.statusCode} at ${uri.path}';
  } on Object catch (e) {
    return _describe(e);
  } finally {
    client.close(force: true);
  }
}

String _describe(Object e) => switch (e) {
  SendspinProtocolException(:final message) => message,
  WebSocketException(:final message) => message,
  TimeoutException() => 'no answer from Music Assistant',
  SocketException(:final message, :final osError) => [
    message,
    ?osError?.message,
  ].join(': '),
  _ => '$e',
};
