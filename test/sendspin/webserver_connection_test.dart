import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:puffer/sendspin/webserver_connection.dart';
import 'package:puffer/sendspin/noise.dart';
import 'package:puffer/sendspin/pairing.dart';
import 'package:puffer/sendspin/session.dart';

class SilentOutput implements SendspinAudioOutput {
  @override
  void start(AudioFormat format) {}
  @override
  void chunk(int localTimestamp, Uint8List pcm) {}
  @override
  void clear() {}
  @override
  void stop() {}
  @override
  void setVolume(int volume, {required bool muted}) {}
  @override
  int get latencyMs => 0;
}

/// The webserver of Music Assistant at `/sendspin`: it takes the sign-in, then records what the Sendspin client sends.
Future<(HttpServer, Stream<Object?>)> webserver({required bool accept}) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  final received = StreamController<Object?>();
  server.listen((request) async {
    if (request.uri.path != '/sendspin') {
      request.response.statusCode = HttpStatus.notFound;
      await request.response.close();
      return;
    }
    final socket = await WebSocketTransformer.upgrade(request);
    var signedIn = false;
    socket.listen((m) {
      if (!signedIn) {
        final auth = jsonDecode(m as String) as Map;
        received.add(auth);
        if (accept && auth['token'] == 'TOKEN') {
          signedIn = true;
          socket.add('{"type": "auth_ok"}');
        } else {
          socket.close(4001, 'Invalid or expired token');
        }
        return;
      }
      received.add(jsonDecode(m as String));
    });
  });
  return (server, received.stream.asBroadcastStream());
}

Future<SendspinConfig> config() async => SendspinConfig(
  identity: await StaticKey.generate(),
  name: 'Phone',
  pairing: PairingStore(pairingPsk: randomKey()),
  productName: 'Mobile Application',
);

void main() {
  test('the Sendspin route sits beside the API of Music Assistant', () {
    expect(
      SendspinWebserverConnection.endpoint(Uri.parse('http://ma.local:8095'))
          .toString(),
      'ws://ma.local:8095/sendspin',
    );
    expect(
      SendspinWebserverConnection.endpoint(
        Uri.parse('https://home.example/music/'),
      ).toString(),
      'wss://home.example/music/sendspin',
    );
  });

  test(
    'the app player signs in with the token of the app, then starts Sendspin',
    () async {
      final (server, received) = await webserver(accept: true);
      addTearDown(() => server.close(force: true));
      final c = await config();
      final player = SendspinWebserverConnection(
        baseUrl: Uri.parse('http://127.0.0.1:${server.port}'),
        token: 'TOKEN',
        config: c,
        output: SilentOutput(),
      );
      final messages = received.take(2).toList();
      unawaited(player.run());
      final [auth, init] = await messages.timeout(const Duration(seconds: 5));
      await player.close();
      expect(auth, {'type': 'auth', 'token': 'TOKEN'});
      expect((init as Map)['type'], 'client/init');
      expect((init['payload'] as Map)['client_id'], c.identity.id);
    },
  );

  test('a refused sign-in is tried again after the delay', () async {
    final (server, received) = await webserver(accept: false);
    addTearDown(() => server.close(force: true));
    final player = SendspinWebserverConnection(
      baseUrl: Uri.parse('http://127.0.0.1:${server.port}'),
      token: 'WRONG',
      config: await config(),
      output: SilentOutput(),
      retryDelay: const Duration(milliseconds: 50),
    );
    final attempts = received.take(2).toList();
    unawaited(player.run());
    expect(await attempts.timeout(const Duration(seconds: 5)), hasLength(2));
    await player.close();
  });

  test('a refused sign-in shows the reason Music Assistant gave', () async {
    final (server, _) = await webserver(accept: false);
    addTearDown(() => server.close(force: true));
    final problem = Completer<String>();
    final player = SendspinWebserverConnection(
      baseUrl: Uri.parse('http://127.0.0.1:${server.port}'),
      token: 'WRONG',
      config: await config(),
      output: SilentOutput(),
      onStatus: (s) {
        if (s.problem case final p? when !problem.isCompleted) {
          problem.complete(p);
        }
      },
    );
    unawaited(player.run());
    expect(
      await problem.future.timeout(const Duration(seconds: 5)),
      'connection closed (4001) Invalid or expired token',
    );
    await player.close();
  });

  test(
    'a proxy that does not forward the route shows its HTTP status',
    () async {
      final (server, _) = await webserver(accept: true);
      addTearDown(() => server.close(force: true));
      final problem = Completer<String>();
      final player = SendspinWebserverConnection(
        baseUrl: Uri.parse('http://127.0.0.1:${server.port}/elsewhere'),
        token: 'TOKEN',
        config: await config(),
        output: SilentOutput(),
        onStatus: (s) {
          if (s.problem case final p? when !problem.isCompleted) {
            problem.complete(p);
          }
        },
      );
      unawaited(player.run());
      expect(
        await problem.future.timeout(const Duration(seconds: 5)),
        contains('404'),
      );
      await player.close();
    },
  );
}
