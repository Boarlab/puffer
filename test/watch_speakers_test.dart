import 'dart:convert';
import 'dart:io';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:puffer/core/secret_store.dart';
import 'package:puffer/data/subsonic/models.dart';
import 'package:puffer/data/subsonic/subsonic_client.dart';
import 'package:puffer/watch/companion_link.dart';
import 'package:puffer/watch/watch_ma.dart';
import 'package:puffer/watch/watch_providers.dart';
import 'package:puffer/watch/watch_speakers.dart';
import 'package:watch_bridge/watch_bridge.dart';

String _fixture(String name) =>
    File('test/fixtures/watch/$name').readAsStringSync();

final _ma = WatchMaCredentials(
  baseUrl: Uri.parse('http://ma.local:8095'),
  token: 'ma-token',
  subsonicInstance: 'opensubsonic--a1b2',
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

/// Music Assistant over HTTP, answering from the recorded fixtures and keeping each command it receives.
class _Server {
  final commands = <Map<String, Object?>>[];
  final headers = <Map<String, String>>[];

  late final client = MockClient((request) async {
    if (request.url.path != '/api') return http.Response('not found', 404);
    headers.add(request.headers);
    final body = jsonDecode(request.body) as Map<String, Object?>;
    commands.add(body);
    final args = body['args'] as Map<String, Object?>? ?? const {};
    return switch (body['command']) {
      'players/all' => http.Response(_fixture('ma_players_all.json'), 200),
      'players/get' => http.Response(
        jsonEncode(
          (jsonDecode(_fixture('ma_players_all.json')) as List).firstWhere(
            (p) => (p as Map)['player_id'] == args['player_id'],
          ),
        ),
        200,
      ),
      'player_queues/get' when args['queue_id'] == 'kitchen' => http.Response(
        _fixture('ma_queue_kitchen.json'),
        200,
      ),
      'player_queues/get' => http.Response(
        '{"message_id":"x","error_code":1,"details":"No queue"}',
        400,
      ),
      _ => http.Response('null', 200),
    };
  });

  List<String> get names => [for (final c in commands) c['command'] as String];
}

ProviderContainer _container(_Server server, {_MemoryStore? store}) {
  final s = store ?? _MemoryStore();
  s.values[watchMaCredentialsKey] = jsonEncode(_ma.toJson());
  s.values[watchCredentialsKey] = jsonEncode(
    const ServerCredentials(
      baseUrl: 'https://music.example',
      username: 'me',
      token: 'tok',
      salt: 'salt',
    ).toJson(),
  );
  return ProviderContainer(
    overrides: [
      watchSecretStoreProvider.overrideWithValue(s),
      watchAudioProvider.overrideWithValue(SilentAudio()),
      watchHttpClientProvider.overrideWithValue(server.client),
    ],
  );
}

Track _track(String id) => Track({'id': id, 'title': id});

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('asks Music Assistant over HTTP with its token', () async {
    final server = _Server();
    final client = WatchMaClient(_ma, server.client);

    await client.command('players/all');

    expect(server.headers.single['Authorization'], 'Bearer ma-token');
    expect(server.commands.single['command'], 'players/all');
    expect(server.commands.single['message_id'], isNotEmpty);
  });

  test('reports the details of an error answer', () async {
    final server = _Server();
    final client = WatchMaClient(_ma, server.client);
    await expectLater(
      client.command('player_queues/get', {'queue_id': 'attic'}),
      throwsA(
        isA<WatchMaException>()
            .having((e) => e.message, 'message', 'No queue')
            .having((e) => e.status, 'status', 400),
      ),
    );
  });

  test('lists the speakers a person can choose, by name', () async {
    final server = _Server();
    final players = await WatchMaClient(_ma, server.client).players();
    expect(players.map((p) => p.name), ['attic', 'Kitchen', 'Living room']);
    expect(players[1].mediaTitle, 'Low Water');
    expect(
      players[1].mediaImage(_ma.baseUrl),
      Uri.parse('http://ma.local:8095/imageproxy/cover-1?size=256'),
    );
  });

  test('sets the volume of a group for all its members, and unmutes', () async {
    final server = _Server();
    final client = WatchMaClient(_ma, server.client);
    final players = {for (final p in await client.players()) p.id: p};
    server.commands.clear();

    await client.setVolume(players['living']!, 50);
    await client.setVolume(players['attic']!, 20);
    await client.setVolume(players['attic']!, 0);

    expect(server.names, [
      'players/cmd/group_volume',
      'players/cmd/volume_set',
      'players/cmd/volume_mute',
      'players/cmd/volume_set',
    ]);
    expect(server.commands[2]['args'], {'player_id': 'attic', 'muted': false});
  });

  test(
    'plays songs as Music Assistant URIs, from a later song as the phone does',
    () async {
      final server = _Server();
      final client = WatchMaClient(_ma, server.client);
      final subsonic = SubsonicClient(
        const ServerCredentials(
          baseUrl: 'https://music.example',
          username: 'me',
          token: 'tok',
          salt: 'salt',
        ),
      );
      final tracks = [_track('tr-1'), _track('tr-2')];

      await client.playTracks('kitchen', tracks, subsonic: subsonic);
      expect(server.commands.last['args'], {
        'queue_id': 'kitchen',
        'media': [
          'opensubsonic--a1b2://track/tr-1',
          'opensubsonic--a1b2://track/tr-2',
        ],
        'option': 'replace',
        'shuffle': false,
      });

      server.commands.clear();
      await client.playTracks('kitchen', tracks, subsonic: subsonic, index: 1);
      expect(server.names, [
        'player_queues/clear',
        'player_queues/play_media',
        'player_queues/play_index',
      ]);
      expect((server.commands.last['args'] as Map)['index'], 1);
    },
  );

  test('without a Subsonic provider, sends stream URLs', () async {
    final server = _Server();
    final client = WatchMaClient(
      WatchMaCredentials(baseUrl: _ma.baseUrl, token: _ma.token),
      server.client,
    );
    final subsonic = SubsonicClient(
      const ServerCredentials(
        baseUrl: 'https://music.example',
        username: 'me',
        token: 'tok',
        salt: 'salt',
      ),
    );
    await client.playTracks('kitchen', [_track('tr-1')], subsonic: subsonic);
    final media = (server.commands.last['args'] as Map)['media'] as List;
    expect(media.single, startsWith('https://music.example/rest/stream'));
  });

  test(
    'a speaker refreshes every 2 s while it shows, and stops once it closes',
    () {
      fakeAsync((async) {
        final server = _Server();
        final container = _container(server);
        final sub = container.listen(
          watchSpeakerProvider('kitchen'),
          (_, _) {},
        );
        async.flushMicrotasks();

        final speaker = container.read(watchSpeakerProvider('kitchen')).value!;
        expect(speaker.title, 'Low Water');
        expect(speaker.artist, 'Harbour Choir');
        expect(speaker.playing, isTrue);
        expect(server.names, ['players/get', 'player_queues/get']);

        async.elapse(const Duration(seconds: 6));
        expect(server.names.length, 2 + 3 * 2);

        sub.close();
        async.flushMicrotasks();
        async.elapse(const Duration(seconds: 1));
        final count = server.commands.length;
        async.elapse(const Duration(seconds: 10));
        expect(server.commands.length, count);
        container.dispose();
      });
    },
  );

  test('a command refreshes at once, and volume changes go one at a time with only the latest waiting', () {
    fakeAsync((async) {
      final server = _Server();
      final container = _container(server);
      container.listen(watchSpeakerProvider('kitchen'), (_, _) {});
      async.flushMicrotasks();
      final notifier = container.read(watchSpeakerProvider('kitchen').notifier);
      server.commands.clear();

      notifier.playPause();
      async.flushMicrotasks();
      expect(server.names, [
        'player_queues/play_pause',
        'players/get',
        'player_queues/get',
      ]);

      server.commands.clear();
      for (final level in [31, 32, 33, 34]) {
        notifier.setVolume(level);
      }
      async.flushMicrotasks();
      final volumes = [
        for (final c in server.commands)
          if (c['command'] == 'players/cmd/volume_set')
            (c['args'] as Map)['volume_level'],
      ];
      expect(volumes, [31, 34]);
      container.dispose();
    });
  });

  test(
    'the watch takes Music Assistant from the iPhone, and signs out with it',
    () async {
      final server = _Server();
      final store = _MemoryStore();
      final container = ProviderContainer(
        overrides: [
          watchSecretStoreProvider.overrideWithValue(store),
          watchAudioProvider.overrideWithValue(SilentAudio()),
          watchHttpClientProvider.overrideWithValue(server.client),
        ],
      );
      addTearDown(container.dispose);
      final session = container.read(watchMaSessionProvider.notifier);

      await session.adoptFromPhone(
        musicAssistantFromContext(companionContext(null, musicAssistant: _ma)),
      );
      expect(container.read(watchMaClientProvider)?.baseUrl, _ma.baseUrl);
      expect(store.values[watchMaCredentialsKey], contains('ma-token'));

      await session.adoptFromPhone(
        musicAssistantFromContext(companionContext(null)),
      );
      expect(container.read(watchMaClientProvider), isNull);
      expect(store.values.containsKey(watchMaCredentialsKey), isFalse);
    },
  );
}
