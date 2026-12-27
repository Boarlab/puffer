import 'dart:convert';
import 'dart:math';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:puffer/data/subsonic/models.dart';
import 'package:puffer/data/subsonic/subsonic_client.dart';
import 'package:puffer/watch/watch_player.dart';
import 'package:watch_bridge/watch_bridge.dart';

Track _track(String id, {int seconds = 200}) => Track({
  'id': id,
  'title': 'Song $id',
  'artist': 'Artist',
  'album': 'Album',
  'coverArt': 'al-1',
  'duration': seconds,
});

const _ok = '{"subsonic-response":{"status":"ok","version":"1.16.1"}}';

void main() {
  late List<Uri> requests;
  late SubsonicClient client;

  setUp(() {
    requests = [];
    client = SubsonicClient(
      const ServerCredentials(
        baseUrl: 'https://music.example',
        username: 'u',
        token: 't',
        salt: 's',
      ),
      httpClient: MockClient((request) async {
        requests.add(request.url);
        return http.Response(_ok, 200);
      }),
    );
  });

  List<Map<String, String>> scrobbles() => [
    for (final uri in requests)
      if (uri.path.endsWith('/scrobble')) uri.queryParameters,
  ];

  test('streams MP3 at 128 kbit/s and gives Now Playing the cover', () {
    final audio = SilentAudio();
    final player = WatchPlayer(audio: audio, client: () => client);
    player.playTracks([_track('a'), _track('b')], start: 1);

    expect(audio.current.index, 1);
    expect(audio.queue, hasLength(2));
    final url = audio.queue.first.url;
    expect(url.path, '/rest/stream');
    expect(url.queryParameters['id'], 'a');
    expect(url.queryParameters['format'], watchStreamFormat);
    expect(url.queryParameters['maxBitRate'], '$watchStreamBitRate');
    expect(url.queryParameters['estimateContentLength'], 'true');
    expect(audio.queue.first.artwork?.queryParameters['size'], '300');
    expect(jsonEncode(audio.queue.first.toJson()), contains('"duration":200'));
  });

  test('shuffle keeps every song and starts at the first of the new order', () {
    final audio = SilentAudio();
    final player = WatchPlayer(audio: audio, client: () => client);
    final tracks = [for (var i = 0; i < 10; i++) _track('$i')];
    player.playTracks(tracks, start: 5, shuffle: true);

    expect(audio.current.index, 0);
    expect(audio.queue.map((e) => e.url.queryParameters['id']).toSet(), {
      for (var i = 0; i < 10; i++) '$i',
    });
  });

  test('reports a song as playing, then as played after half its length', () {
    fakeAsync((async) {
      final clock = async.getClock(DateTime(2026, 12, 26));
      final audio = SilentAudio(clock: clock.now);
      final player = WatchPlayer(
        audio: audio,
        client: () => client,
        clock: clock.now,
      );
      player.playTracks([_track('a', seconds: 200)]);
      async.flushMicrotasks();
      expect(scrobbles(), [containsPair('submission', 'false')]);

      async.elapse(const Duration(seconds: 99));
      expect(scrobbles(), hasLength(1));
      async.elapse(const Duration(seconds: 1));
      expect(scrobbles(), hasLength(2));
      expect(scrobbles().last, containsPair('submission', 'true'));
      expect(scrobbles().last['id'], 'a');
    });
  });

  test('a pause stops the count towards a play', () {
    fakeAsync((async) {
      final clock = async.getClock(DateTime(2026, 12, 26));
      final audio = SilentAudio(clock: clock.now);
      final player = WatchPlayer(
        audio: audio,
        client: () => client,
        clock: clock.now,
      );
      player.playTracks([_track('a', seconds: 200)]);
      async.elapse(const Duration(seconds: 60));
      player.togglePlay();
      async.elapse(const Duration(minutes: 10));
      expect(scrobbles(), hasLength(1));

      player.togglePlay();
      async.elapse(const Duration(seconds: 39));
      expect(scrobbles(), hasLength(1));
      async.elapse(const Duration(seconds: 1));
      expect(scrobbles(), hasLength(2));
    });
  });

  test(
    'previous restarts the song after three seconds and goes back before',
    () {
      fakeAsync((async) {
        final clock = async.getClock(DateTime(2026, 12, 26));
        final audio = SilentAudio(clock: clock.now);
        final player = WatchPlayer(
          audio: audio,
          client: () => client,
          clock: clock.now,
        );
        player.playTracks([_track('a'), _track('b')], start: 1);
        async.elapse(const Duration(seconds: 10));
        player.previous();
        expect(audio.current.index, 1);
        expect(audio.current.position, Duration.zero);

        async.elapse(const Duration(seconds: 1));
        player.previous();
        expect(audio.current.index, 0);
      });
    },
  );

  test('next stops at the end of the queue', () {
    final audio = SilentAudio();
    final player = WatchPlayer(audio: audio, client: () => client);
    player.playTracks([_track('a'), _track('b')]);
    player.next();
    expect(audio.current.index, 1);
    expect(player.current.hasNext, isFalse);
    player.next();
    expect(audio.current.index, 1);
  });

  group('the modes of the big player', () {
    late List<Uri> calls;
    late bool refuseStar;

    SubsonicClient server() => SubsonicClient(
      const ServerCredentials(
        baseUrl: 'https://music.example',
        username: 'u',
        token: 't',
        salt: 's',
      ),
      httpClient: MockClient((request) async {
        calls.add(request.url);
        final endpoint = request.url.pathSegments.last;
        Map<String, Object?> song(String id) => _track(id).json;
        final body = switch (endpoint) {
          'getSonicSimilarTracks' => {
            'sonicMatch': [
              for (final id in ['m1', 'b', 'm2'])
                {'entry': song(id), 'similarity': 0.9},
            ],
          },
          'getSimilarSongs2' => {
            'similarSongs2': {
              'song': [song('s1'), song('s2')],
            },
          },
          'star' || 'unstar' when refuseStar => null,
          _ => <String, Object?>{},
        };
        if (body == null) {
          return http.Response(
            '{"subsonic-response":{"status":"failed","error":{"code":50,"message":"no"}}}',
            200,
          );
        }
        return http.Response(
          jsonEncode({
            'subsonic-response': {'status': 'ok', 'version': '1.16.1', ...body},
          }),
          200,
        );
      }),
    );

    setUp(() {
      calls = [];
      refuseStar = false;
    });

    List<String> ids(SilentAudio audio) => [
      for (final e in audio.queue) e.url.queryParameters['id']!,
    ];

    test('shuffle mixes only what follows the song, and off goes back to the order from it', () {
      final audio = SilentAudio();
      final player = WatchPlayer(
        audio: audio,
        client: server,
        random: Random(1),
      );
      final tracks = [for (var i = 0; i < 8; i++) _track('$i')];
      player.playTracks(tracks, start: 2);

      player.setShuffle(true);
      expect(player.current.shuffle, isTrue);
      expect(ids(audio).take(3), ['0', '1', '2']);
      expect(ids(audio).skip(3).toSet(), {'3', '4', '5', '6', '7'});
      expect(audio.current.index, 2);

      audio.skipTo(5);
      final playing = player.current.track!.id;
      player.setShuffle(false);
      expect(ids(audio), [for (var i = 0; i < 8; i++) '$i']);
      expect(player.current.track!.id, playing);
    });

    test('repeat one plays the song again and counts it again', () {
      fakeAsync((async) {
        final audio = SilentAudio(
          clock: () => async.getClock(DateTime(2026)).now(),
        );
        final player = WatchPlayer(
          audio: audio,
          client: server,
          clock: () => async.getClock(DateTime(2026)).now(),
        );
        player.playTracks([_track('a'), _track('b')]);
        player.setRepeat(AudioRepeat.one);
        expect(audio.repeat, AudioRepeat.one);
        expect(player.current.hasNext, isTrue);

        async.elapse(const Duration(seconds: 101));
        audio.finishSong();
        async.elapse(const Duration(seconds: 101));
        async.flushMicrotasks();

        expect(audio.current.index, 0);
        final played = [
          for (final uri in calls)
            if (uri.path.endsWith('/scrobble') &&
                uri.queryParameters['submission'] == 'true')
              uri.queryParameters['id'],
        ];
        expect(played, ['a', 'a']);
      });
    });

    test('repeat all goes from the last song to the first', () {
      final audio = SilentAudio();
      final player = WatchPlayer(audio: audio, client: server);
      player.playTracks([_track('a'), _track('b')], start: 1);
      player.setRepeat(AudioRepeat.all);

      player.next();
      expect(audio.current.index, 0);
      audio.skipTo(1);
      audio.finishSong();
      expect(audio.current.index, 0);
      expect(audio.current.ended, isFalse);
    });

    test('endless radio adds songs like the last one, once, and waits while repeat is on', () {
      fakeAsync((async) {
        final audio = SilentAudio();
        final player = WatchPlayer(audio: audio, client: server);
        player.playTracks([_track('a'), _track('b')]);
        player.setRadio(true);
        async.flushMicrotasks();
        expect(ids(audio), ['a', 'b'], reason: 'not at the last song yet');

        player.setRepeat(AudioRepeat.all);
        audio.skipTo(1);
        async.flushMicrotasks();
        expect(ids(audio), ['a', 'b'], reason: 'a repeating queue never ends');

        player.setRepeat(AudioRepeat.off);
        async.flushMicrotasks();
        expect(ids(audio), ['a', 'b', 'm1', 'm2']);
        expect(audio.current.index, 1, reason: 'the song plays on');

        audio.skipTo(3);
        async.flushMicrotasks();
        final asked = calls
            .where((u) => u.path.endsWith('/getSonicSimilarTracks'))
            .length;
        expect(asked, 2);
      });
    });

    test('instant mix replaces what follows the song, which plays on', () {
      fakeAsync((async) {
        final audio = SilentAudio();
        final player = WatchPlayer(audio: audio, client: server);
        player.playTracks([_track('a'), _track('b'), _track('c')], start: 1);
        player.setShuffle(true);

        bool? found;
        player.instantMix().then((v) => found = v);
        async.flushMicrotasks();

        expect(found, isTrue);
        expect(ids(audio), ['a', 'b', 'm1', 'm2']);
        expect(audio.current.index, 1);
        expect(player.current.shuffle, isFalse);
      });
    });

    test(
      'the heart changes at once, and goes back when the server refuses',
      () {
        fakeAsync((async) {
          final audio = SilentAudio();
          final player = WatchPlayer(audio: audio, client: server);
          final song = _track('a');
          player.playTracks([song]);

          player.toggleStar(song);
          expect(player.current.isStarred(song), isTrue);
          async.flushMicrotasks();
          expect(calls.last.path, '/rest/star');
          expect(player.current.isStarred(song), isTrue);

          refuseStar = true;
          player.toggleStar(song);
          expect(player.current.isStarred(song), isFalse);
          async.flushMicrotasks();
          expect(player.current.isStarred(song), isTrue);
        });
      },
    );
  });
}
