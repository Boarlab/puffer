import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:puffer/app/playback_providers.dart';
import 'package:puffer/app/providers.dart';
import 'package:puffer/app/sendspin_providers.dart';
import 'package:puffer/data/music_assistant/ma_client.dart';
import 'package:puffer/data/music_assistant/ma_models.dart';
import 'package:puffer/data/subsonic/models.dart';
import 'package:puffer/playback/ma_playback_controller.dart';
import 'package:puffer/playback/playback_controller.dart';
import 'package:puffer/sendspin/session.dart';
import 'package:puffer/playback/player_handler.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

MaPlayer player(
  String id, {
  String? syncedTo,
  bool hidden = false,
  List<String> protocols = const [],
  List<String> ownProtocols = const [],
}) => MaPlayer({
  'player_id': id,
  'name': id,
  'available': true,
  'hide_in_ui': hidden,
  'synced_to': ?syncedTo,
  'output_protocols': [
    for (final p in protocols)
      {
        'output_protocol_id': p,
        'name': 'Sendspin',
        'protocol_domain': 'sendspin',
      },
  ],
  'protocols': [
    for (final p in ownProtocols)
      {
        'protocol_id': p,
        'domain': 'sendspin',
        'provider': 'sendspin',
        'role': 'native',
      },
  ],
});

Future<(ProviderContainer, StreamController<SendspinStatus>)> setUp(
  List<MaPlayer> players,
) async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final status = StreamController<SendspinStatus>();
  final c = ProviderContainer(
    overrides: [
      sharedPreferencesProvider.overrideWithValue(prefs),
      ownSpeakerIdProvider.overrideWithValue('phone'),
      maPlayersProvider.overrideWithValue(
        AsyncData([
          for (final p in players)
            if (p.usable) p,
        ]),
      ),
      maAllPlayersProvider.overrideWithValue(AsyncData(players)),
      maStatusProvider.overrideWithValue(
        const AsyncData(MaConnectionStatus.connected),
      ),
      sendspinStatusProvider.overrideWith((ref) => status.stream),
    ],
  );
  c.listen(followSpeakerProvider, (_, _) {});
  return (c, status);
}

Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 20));

void main() {
  controllerTests();
  ownPlayerTests();
  test(
    'music starting on the phone as a speaker shows in the player',
    () async {
      final (c, status) = await setUp([player('phone'), player('kitchen')]);
      status.add(const SendspinStatus(connected: true));
      await settle();
      expect(c.read(outputProvider), isNull);

      status.add(const SendspinStatus(connected: true, playing: true));
      await settle();
      expect(c.read(outputProvider), 'phone');
    },
  );

  test('a phone playing in a group follows the leader of the group', () async {
    final (c, status) = await setUp([
      player('phone', syncedTo: 'kitchen'),
      player('kitchen'),
    ]);
    status.add(const SendspinStatus(connected: true, playing: true));
    await settle();
    expect(c.read(outputProvider), 'kitchen');
  });

  test('a phone joined to a group from outside shows that group, even over a '
      'picked speaker; a speaker picked afterwards stays picked', () async {
    final (c, status) = await setUp([
      player('phone', syncedTo: 'living'),
      player('kitchen'),
      player('living'),
    ]);
    c.read(outputProvider.notifier).select('kitchen');
    // Music Assistant starts the group with the phone in it.
    status.add(const SendspinStatus(connected: true, playing: true));
    await settle();
    expect(c.read(outputProvider), 'living');

    // The person picks another speaker while the phone keeps playing: no pull back.
    c.read(outputProvider.notifier).select('kitchen');
    status.add(const SendspinStatus(connected: true, playing: true));
    await settle();
    expect(c.read(outputProvider), 'kitchen');
  });

  test(
    'a player that Music Assistant merged over the phone counts as the phone',
    () async {
      final (c, status) = await setUp([
        player('phone', hidden: true),
        player('up_puffer', protocols: ['phone']),
        player('kitchen'),
      ]);
      expect(c.read(ownPlayerIdsProvider), {'phone', 'up_puffer'});
      status.add(const SendspinStatus(connected: true, playing: true));
      await settle();
      expect(c.read(outputProvider), 'up_puffer');
    },
  );

  test(
    'a player whose native protocol is the phone counts as the phone',
    () async {
      // Music Assistant mints the player id and lists the Sendspin client only among the protocols; output_protocols says "native".
      final (c, status) = await setUp([
        player('pl_3f9a', protocols: ['native'], ownProtocols: ['phone']),
        player('kitchen'),
      ]);
      expect(c.read(ownPlayerIdsProvider), {'phone', 'pl_3f9a'});
      status.add(const SendspinStatus(connected: true, playing: true));
      await settle();
      expect(c.read(outputProvider), 'pl_3f9a');
    },
  );
}

class _Handler extends Mock implements PlayerHandler {}

class _Kitchen extends OutputNotifier {
  @override
  String? build() => 'kitchen';
}

class _Phone extends OutputNotifier {
  @override
  String? build() => 'phone';
}

void controllerTests() {
  test('a change in the players, such as a volume step, keeps the playback controller', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final players = StreamController<List<MaPlayer>>();
    final client = MusicAssistantClient(Uri.parse('http://ma:8095'), 't');
    final c = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        playbackProvider.overrideWithValue(_Handler()),
        outputProvider.overrideWith(_Kitchen.new),
        maClientProvider.overrideWithValue(client),
        maSubsonicInstanceProvider.overrideWithValue(null),
        ownSpeakerIdProvider.overrideWithValue('phone'),
        maAllPlayersProvider.overrideWith((ref) => players.stream),
      ],
    );
    addTearDown(c.dispose);
    c.listen(playbackControllerProvider, (_, _) {});
    players.add([player('kitchen'), player('phone')]);
    await settle();
    final before = c.read(playbackControllerProvider);
    players.add([
      MaPlayer({'player_id': 'kitchen', 'name': 'kitchen', 'volume_level': 40}),
      player('phone'),
    ]);
    await settle();
    expect(identical(c.read(playbackControllerProvider), before), isTrue);
  });

  test('songs played from the library on the phone as a speaker leave Music Assistant and play on this device', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final handler = _Handler();
    // The streams of a plain handler stand in for those of the player.
    final streams = BaseAudioHandler();
    when(() => handler.mediaItem).thenAnswer((_) => streams.mediaItem);
    when(() => handler.playbackState).thenAnswer((_) => streams.playbackState);
    when(() => handler.queue).thenAnswer((_) => streams.queue);
    when(() => handler.bufferedChanges).thenAnswer((_) => const Stream.empty());
    when(
      () => handler.playTracks(
        any(),
        index: any(named: 'index'),
        shuffle: any(named: 'shuffle'),
      ),
    ).thenAnswer((_) async {});
    // Not connected, so stopping the player of the phone fails quietly.
    final client = MusicAssistantClient(Uri.parse('http://ma:8095'), 't');
    final c = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        playbackProvider.overrideWithValue(handler),
        outputProvider.overrideWith(_Phone.new),
        maClientProvider.overrideWithValue(client),
        maSubsonicInstanceProvider.overrideWithValue(null),
        ownSpeakerIdProvider.overrideWithValue('phone'),
        maAllPlayersProvider.overrideWithValue(AsyncData([player('phone')])),
      ],
    );
    addTearDown(c.dispose);
    c.listen(playbackControllerProvider, (_, _) {});
    expect(
      c.read(playbackControllerProvider),
      isA<MusicAssistantPlaybackController>(),
    );
    const album = [
      Track({'id': '1', 'title': 'One'}),
      Track({'id': '2', 'title': 'Two'}),
    ];
    await c.read(playbackControllerProvider).playTracks(album, index: 1);
    expect(c.read(outputProvider), isNull);
    expect(c.read(playbackControllerProvider), isA<LocalPlaybackController>());
    verify(() => handler.playTracks(album, index: 1, shuffle: false)).called(1);
  });

  test('songs played from the library on the phone leading a group play through Music Assistant, on the group', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final handler = _Handler();
    // The streams of a plain handler stand in for those of the player.
    final streams = BaseAudioHandler();
    when(() => handler.mediaItem).thenAnswer((_) => streams.mediaItem);
    when(() => handler.playbackState).thenAnswer((_) => streams.playbackState);
    when(() => handler.queue).thenAnswer((_) => streams.queue);
    when(() => handler.bufferedChanges).thenAnswer((_) => const Stream.empty());
    when(
      () => handler.playTracks(
        any(),
        index: any(named: 'index'),
        shuffle: any(named: 'shuffle'),
      ),
    ).thenAnswer((_) async {});
    // Not connected, so stopping the player of the phone fails quietly.
    final client = MusicAssistantClient(Uri.parse('http://ma:8095'), 't');
    client.players = {
      'phone': MaPlayer({
        'player_id': 'phone',
        'name': 'phone',
        'available': true,
        'group_members': ['phone', 'kitchen'],
      }),
    };
    final c = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        playbackProvider.overrideWithValue(handler),
        outputProvider.overrideWith(_Phone.new),
        maClientProvider.overrideWithValue(client),
        maSubsonicInstanceProvider.overrideWithValue('opensubsonic--a'),
        ownSpeakerIdProvider.overrideWithValue('phone'),
        maAllPlayersProvider.overrideWithValue(AsyncData([player('phone')])),
      ],
    );
    addTearDown(c.dispose);
    c.listen(playbackControllerProvider, (_, _) {});
    expect(
      c.read(playbackControllerProvider),
      isA<MusicAssistantPlaybackController>(),
    );
    const album = [
      Track({'id': '1', 'title': 'One'}),
      Track({'id': '2', 'title': 'Two'}),
    ];
    // Not connected, so Music Assistant refuses the queue, which shows it went there.
    await expectLater(
      c.read(playbackControllerProvider).playTracks(album, index: 1),
      throwsA(isA<MaException>()),
    );
    expect(c.read(outputProvider), 'phone');
    verifyNever(
      () => handler.playTracks(
        any(),
        index: any(named: 'index'),
        shuffle: any(named: 'shuffle'),
      ),
    );
  });
}

void ownPlayerTests() {
  test('Music Assistant items play on the shown player of the phone, not on the hidden protocol player under it', () async {
    final (c, _) = await setUp([
      player('phone', hidden: true),
      player('phone-device', ownProtocols: ['phone']),
      player('kitchen'),
    ]);
    addTearDown(c.dispose);
    expect(c.read(ownMaPlayerProvider)?.id, 'phone-device');
  });

  test('nothing plays Music Assistant items here while Music Assistant does not list the phone', () async {
    final (c, _) = await setUp([player('kitchen')]);
    addTearDown(c.dispose);
    expect(c.read(ownMaPlayerProvider), isNull);
  });
}
