import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_watch_link/flutter_watch_link.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:puffer/app/providers.dart';
import 'package:puffer/app/watch_sync.dart';
import 'package:puffer/core/secret_store.dart';
import 'package:puffer/data/subsonic/subsonic_client.dart';
import 'package:puffer/watch/companion_link.dart';
import 'package:puffer/watch/watch_providers.dart';
import 'package:watch_bridge/watch_bridge.dart';

const _phoneServer = ServerCredentials(
  baseUrl: 'https://music.example',
  username: 'me',
  token: 'tok',
  salt: 'salt',
);
const _otherServer = ServerCredentials(
  baseUrl: 'https://other.example',
  username: 'me',
  apiKey: 'key',
);

class _MemoryStore implements SecretStore {
  final values = <String, String>{};

  @override
  Future<String?> read({required String key}) async => values[key];

  @override
  Future<void> write({required String key, required String value}) async =>
      values[key] = value;

  @override
  Future<void> delete({required String key}) async => values.remove(key);
}

/// A WatchConnectivity session with a paired watch, or without one.
class _FakeBackend implements WatchLinkBackend {
  _FakeBackend({this.supported = true, this.installed = true});

  bool supported;
  bool installed;
  bool activated = false;
  Map<String, Object?>? sent;
  Map<String, Object?>? receivedContext;
  int updates = 0;
  final states_ = StreamController<WatchLinkState>.broadcast();
  final messages_ = StreamController<WatchLinkMessage>.broadcast();

  WatchLinkState get _state => WatchLinkState(
    activated: activated,
    reachable: false,
    counterpartInstalled: installed,
    counterpartPaired: true,
  );

  void install() {
    installed = true;
    states_.add(_state);
  }

  @override
  Future<bool> isSupported() async => supported;

  @override
  Future<void> activate() async {
    activated = true;
    scheduleMicrotask(() => states_.add(_state));
  }

  @override
  Future<WatchLinkState> readState() async => _state;

  @override
  Future<void> updateApplicationContext(Map<String, Object?> payload) async {
    if (!activated) throw StateError('not activated');
    updates++;
    sent = jsonDecode(jsonEncode(payload)) as Map<String, Object?>;
  }

  @override
  Future<Map<String, Object?>?> sentApplicationContext() async => sent;

  @override
  Future<Map<String, Object?>?> receivedApplicationContext() async =>
      receivedContext;

  @override
  Stream<WatchLinkMessage> get messages => messages_.stream;

  @override
  Stream<WatchLinkState> get states => states_.stream;

  @override
  Stream<String> get errors => const Stream.empty();

  @override
  Stream<WatchLinkFile> get files => const Stream.empty();

  @override
  Future<void> dispose() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}

/// A [CompanionLink] the test drives by hand.
class _FakeLink implements CompanionLink {
  Map<String, Object?>? last;
  final shared = <Map<String, Object?>>[];
  final contexts_ = StreamController<Map<String, Object?>>.broadcast();
  final installed_ = StreamController<bool>.broadcast();

  @override
  Future<Map<String, Object?>?> received() async => last;

  @override
  Stream<Map<String, Object?>> get contexts => contexts_.stream;

  @override
  Stream<bool> get counterpartInstalled => installed_.stream;

  @override
  Future<void> share(Map<String, Object?> context) async => shared.add(context);
}

class _Credentials extends CredentialsNotifier {
  void set(ServerCredentials? credentials) => state = credentials;
}

ProviderContainer _watch(_MemoryStore store, _FakeLink link) =>
    ProviderContainer(
      overrides: [
        watchSecretStoreProvider.overrideWithValue(store),
        watchAudioProvider.overrideWithValue(SilentAudio()),
        watchHttpClientProvider.overrideWithValue(
          MockClient(
            (request) async => http.Response(
              '{"subsonic-response":{"status":"ok","version":"1.16.1"}}',
              200,
            ),
          ),
        ),
        watchCompanionLinkProvider.overrideWithValue(link),
      ],
    );

/// Lets the futures and stream events the providers started run.
Future<void> _settle() => Future<void>.delayed(Duration.zero);

void main() {
  test('the context carries the server without a password', () {
    final context = companionContext(_phoneServer);
    expect(serverFromContext(context)!.toJson(), _phoneServer.toJson());
    expect(jsonEncode(context), isNot(contains('password')));
    expect(serverFromContext(companionContext(null)), isNull);
    expect(serverFromContext({'server': 'garbage'}), isNull);
    expect(serverFromContext(null), isNull);
  });

  group('WatchConnectivityLink', () {
    tearDown(() => WatchLink.backendOverride = null);

    test(
      'shares once the session is activated, and only what changed',
      () async {
        final backend = _FakeBackend();
        WatchLink.backendOverride = backend;
        final link = WatchConnectivityLink();

        await link.share(companionContext(_phoneServer));
        await link.share(companionContext(_phoneServer));

        expect(backend.activated, isTrue);
        expect(backend.updates, 1);
        expect(serverFromContext(backend.sent)!.username, 'me');
      },
    );

    test('shares nothing without a watch app, or on an iPad', () async {
      final noApp = _FakeBackend(installed: false);
      WatchLink.backendOverride = noApp;
      await WatchConnectivityLink().share(companionContext(_phoneServer));
      expect(noApp.updates, 0);

      final iPad = _FakeBackend(supported: false);
      WatchLink.backendOverride = iPad;
      final link = WatchConnectivityLink();
      await link.share(companionContext(_phoneServer));
      expect(iPad.activated, isFalse);
      expect(await link.received(), isNull);
    });
  });

  group('the watch', () {
    test(
      'signs in with the server the iPhone shared before it started',
      () async {
        final store = _MemoryStore();
        final link = _FakeLink()..last = companionContext(_phoneServer);
        final container = _watch(store, link);
        addTearDown(container.dispose);

        container.read(watchPhoneSyncProvider);
        await container.read(watchSessionProvider.future);
        await _settle();

        expect(
          container.read(watchSessionProvider).value!.toJson(),
          _phoneServer.toJson(),
        );
        expect(jsonDecode(store.values[watchCredentialsKey]!), {
          ..._phoneServer.toJson(),
          'fromPhone': true,
        });
      },
    );

    test('follows the iPhone to another server', () async {
      final store = _MemoryStore();
      final link = _FakeLink()..last = companionContext(_phoneServer);
      final container = _watch(store, link);
      addTearDown(container.dispose);
      container.read(watchPhoneSyncProvider);
      await container.read(watchSessionProvider.future);
      await _settle();

      link.contexts_.add(companionContext(_otherServer));
      await _settle();
      await _settle();

      expect(container.read(watchSessionProvider).value!.apiKey, 'key');
    });

    test('keeps a server someone signed in to on the watch', () async {
      final store = _MemoryStore();
      final link = _FakeLink();
      final container = _watch(store, link);
      addTearDown(container.dispose);
      container.read(watchPhoneSyncProvider);
      await container.read(watchSessionProvider.future);
      await container
          .read(watchSessionProvider.notifier)
          .signIn(server: 'own.example', username: 'me', password: 'secret');

      link.contexts_.add(companionContext(_phoneServer));
      await _settle();
      await _settle();

      expect(
        container.read(watchSessionProvider).value!.baseUrl,
        'https://own.example',
      );
    });

    test('stays signed in when the iPhone signs out', () async {
      final store = _MemoryStore();
      final link = _FakeLink()..last = companionContext(_phoneServer);
      final container = _watch(store, link);
      addTearDown(container.dispose);
      container.read(watchPhoneSyncProvider);
      await container.read(watchSessionProvider.future);
      await _settle();

      link.contexts_.add(companionContext(null));
      await _settle();

      expect(container.read(watchSessionProvider).value, isNotNull);
    });
  });

  group('the iPhone', () {
    test('shares its server at start-up, on sign-in and sign-out, and when the watch app arrives', () async {
      final link = _FakeLink();
      final container = ProviderContainer(
        overrides: [
          credentialsProvider.overrideWith(_Credentials.new),
          companionLinkProvider.overrideWithValue(link),
        ],
      );
      addTearDown(container.dispose);

      container.listen(watchSyncProvider, (_, _) {});
      await _settle();
      expect(link.shared.map(serverFromContext), [null]);

      final credentials =
          container.read(credentialsProvider.notifier) as _Credentials;
      credentials.set(_phoneServer);
      await _settle();
      link.installed_.add(true);
      await _settle();
      credentials.set(null);
      await _settle();

      expect(link.shared.map((c) => serverFromContext(c)?.username), [
        null,
        'me',
        'me',
        null,
      ]);
    });

    test('shares nothing on other devices', () {
      final container = ProviderContainer(
        overrides: [credentialsProvider.overrideWith(_Credentials.new)],
      );
      addTearDown(container.dispose);
      expect(() => container.read(watchSyncProvider), returnsNormally);
    });
  });
}
