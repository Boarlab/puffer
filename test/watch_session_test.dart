import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:puffer/core/secret_store.dart';
import 'package:puffer/l10n/l10n.dart';
import 'package:puffer/watch/watch_providers.dart';
import 'package:watch_bridge/watch_bridge.dart';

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

ProviderContainer _container(_MemoryStore store, String body) =>
    ProviderContainer(
      overrides: [
        watchSecretStoreProvider.overrideWithValue(store),
        watchAudioProvider.overrideWithValue(SilentAudio()),
        watchHttpClientProvider.overrideWithValue(
          MockClient((request) async => http.Response(body, 200)),
        ),
      ],
    );

void main() {
  test('signs in once the server answers, and keeps no password', () async {
    final store = _MemoryStore();
    final container = _container(
      store,
      '{"subsonic-response":{"status":"ok","version":"1.16.1"}}',
    );
    addTearDown(container.dispose);
    expect(await container.read(watchSessionProvider.future), isNull);

    final error = await container
        .read(watchSessionProvider.notifier)
        .signIn(server: 'music.example/', username: ' me ', password: 'secret');

    expect(error, isNull);
    final credentials = container.read(watchSessionProvider).value!;
    expect(credentials.baseUrl, 'https://music.example');
    expect(credentials.username, 'me');
    final stored = store.values[watchCredentialsKey]!;
    expect(stored, isNot(contains('secret')));
    expect(jsonDecode(stored), containsPair('username', 'me'));
    expect(container.read(watchClientProvider), isNotNull);
  });

  test('a wrong password signs nobody in', () async {
    final store = _MemoryStore();
    final container = _container(
      store,
      '{"subsonic-response":{"status":"failed","error":{"code":40,"message":"Wrong username or password"}}}',
    );
    addTearDown(container.dispose);
    await container.read(watchSessionProvider.future);

    final error = await container
        .read(watchSessionProvider.notifier)
        .signIn(server: 'music.example', username: 'me', password: 'nope');

    expect(error, l10n.wrongUsernamePassword2);
    expect(container.read(watchSessionProvider).value, isNull);
    expect(store.values, isEmpty);
  });

  test('signing out forgets the server', () async {
    final store = _MemoryStore();
    final container = _container(
      store,
      '{"subsonic-response":{"status":"ok","version":"1.16.1"}}',
    );
    addTearDown(container.dispose);
    await container.read(watchSessionProvider.future);
    await container
        .read(watchSessionProvider.notifier)
        .signIn(server: 'music.example', username: 'me', password: 'secret');

    await container.read(watchSessionProvider.notifier).signOut();

    expect(container.read(watchSessionProvider).value, isNull);
    expect(store.values, isEmpty);
  });
}
