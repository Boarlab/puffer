import 'dart:convert';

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
}
