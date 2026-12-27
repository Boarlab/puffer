// Renders the screens of the Apple Watch app from the made-up library of the store screenshots: `flutter test screenshots/watch_test.dart`. The PNGs land in screenshots/out/watch/, at the size of a 46 mm watch (208×248 points at 2×), with the rounded corners of its screen, and a contact sheet of them all beside.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';
import 'package:puffer/core/secret_store.dart';
import 'package:puffer/data/subsonic/subsonic_client.dart';
import 'package:puffer/watch/watch_app.dart';
import 'package:puffer/watch/watch_ma.dart';
import 'package:puffer/watch/watch_providers.dart';
import 'package:puffer/watch/watch_speakers.dart';
import 'package:puffer/watch/watch_widgets.dart';
import 'package:watch_bridge/watch_bridge.dart';

import 'library.dart';

const _size = Size(208, 248);
const _ratio = 2.0;

class _Store implements SecretStore {
  _Store(this.values);

  final Map<String, String> values;

  @override
  Future<String?> read({required String key}) async => values[key];

  @override
  Future<void> write({required String key, required String value}) async =>
      values[key] = value;

  @override
  Future<void> delete({required String key}) async => values.remove(key);
}

Future<void> _loadFonts() async {
  final noto = FontLoader('Noto Sans');
  for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
    noto.addFont(rootBundle.load('assets/fonts/NotoSans-$w.ttf'));
  }
  await noto.load();
  final sdk = File(Platform.resolvedExecutable).parent.parent.parent.parent;
  final icons = File(
    '${sdk.path}/artifacts/material_fonts/MaterialIcons-Regular.otf',
  );
  final loader = FontLoader('MaterialIcons')
    ..addFont(Future.value(ByteData.sublistView(icons.readAsBytesSync())));
  await loader.load();
}

/// The speakers of a made-up home, playing songs of the made-up library.
List<Map<String, Object?>> _players(Map<String, Object?> song) => [
  {
    'player_id': 'kitchen',
    'name': 'Kitchen',
    'available': true,
    'type': 'player',
    'playback_state': 'playing',
    'volume_level': 32,
    'group_members': <String>[],
    'current_media': {
      'title': song['title'],
      'artist': song['artist'],
      'image_url': 'imageproxy/${song['coverArt']}',
    },
  },
  {
    'player_id': 'living',
    'name': 'Living room',
    'available': true,
    'type': 'group',
    'playback_state': 'paused',
    'volume_level': 40,
    'group_volume': 45,
    'group_members': ['living', 'kitchen'],
  },
  {
    'player_id': 'study',
    'name': 'Study',
    'available': true,
    'type': 'player',
    'playback_state': 'idle',
    'volume_level': 18,
    'group_members': <String>[],
  },
];

http.Client _server(Directory covers, Map<String, Object?> song) =>
    MockClient((request) async {
      final path = request.url.path;
      if (path.startsWith('/imageproxy/') ||
          request.url.pathSegments.last.startsWith('getCoverArt')) {
        final id = path.startsWith('/imageproxy/')
            ? request.url.pathSegments.last
            : request.url.queryParameters['id']!;
        final file = File(
          '${covers.path}/${id.replaceAll(RegExp(r'[^\w\-]'), '_')}.img',
        );
        return file.existsSync()
            ? http.Response.bytes(file.readAsBytesSync(), 200)
            : http.Response('', 404);
      }
      if (path == '/api') {
        final body = jsonDecode(request.body) as Map<String, Object?>;
        final args = body['args'] as Map<String, Object?>? ?? const {};
        final players = _players(song);
        return http.Response(
          jsonEncode(switch (body['command']) {
            'players/all' => players,
            'players/get' => players.firstWhere(
              (p) => p['player_id'] == args['player_id'],
            ),
            'player_queues/get' when args['queue_id'] == 'kitchen' => {
              'queue_id': 'kitchen',
              'state': 'playing',
              'items': 12,
              'current_index': 3,
              'current_item': {
                'queue_item_id': 'q-4',
                'name': song['title'],
                'duration': song['duration'],
                'image': {
                  'path': song['coverArt'],
                  'provider': 'opensubsonic',
                  'proxy_id': song['coverArt'],
                },
                'media_item': {
                  'name': song['title'],
                  'media_type': 'track',
                  'artists': [
                    {'name': song['artist']},
                  ],
                },
              },
            },
            _ => null,
          }),
          200,
        );
      }
      final endpoint = request.url.pathSegments.last.replaceAll('.view', '');
      final body = respond(endpoint, request.url.queryParameters);
      if (body == null) return http.Response('', 404);
      return http.Response(
        jsonEncode({
          'subsonic-response': {
            'status': 'ok',
            'version': '1.16.1',
            'openSubsonic': true,
            ...body,
          },
        }),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    });

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('watch screens', (tester) async {
    await _loadFonts();
    final covers = Directory.systemTemp.createTempSync('watch-covers');
    await tester.runAsync(() => paintCovers(covers));
    tester.view
      ..physicalSize = _size * _ratio
      ..devicePixelRatio = _ratio
      // The rounded corners of the screen, which watchOS reports as the padding of the content.
      ..padding = const FakeViewPadding(top: 2 * 32, bottom: 2 * 8);
    addTearDown(tester.view.reset);

    final recent =
        (respond('getAlbumList2', {
                  'type': 'recent',
                  'size': '40',
                })!['albumList2']
                as Map)['album']
            as List;
    final album =
        respond('getAlbum', {
              'id': (recent.first as Map)['id'] as String,
            })!['album']
            as Map;
    final song = ((album['song'] as List)[1] as Map).cast<String, Object?>();

    final store = _Store({
      watchCredentialsKey: jsonEncode(
        const ServerCredentials(
          baseUrl: 'https://music.example',
          username: 'demo',
          token: 'token',
          salt: 'salt',
        ).toJson(),
      ),
      watchMaCredentialsKey: jsonEncode(
        WatchMaCredentials(
          baseUrl: Uri.parse('http://ma.local:8095'),
          token: 'token',
          subsonicInstance: 'opensubsonic',
        ).toJson(),
      ),
    });
    final shots = <String, img.Image>{};

    Future<void> shoot(String name) async {
      for (var i = 0; i < 6; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 120)),
        );
        await tester.pump(const Duration(milliseconds: 400));
      }
      final boundary = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(const ValueKey('shot')),
      );
      await tester.runAsync(() async {
        final image = await boundary.toImage(pixelRatio: _ratio);
        final rgba = await image.toByteData();
        final shot = img.Image.fromBytes(
          width: image.width,
          height: image.height,
          bytes: rgba!.buffer,
          numChannels: 4,
        );
        shots[name] = shot;
        File('screenshots/out/watch/$name.png')
          ..createSync(recursive: true)
          ..writeAsBytesSync(img.encodePng(shot));
      });
    }

    Future<void> tapRow(String title) async {
      await tester.tap(find.widgetWithText(WatchRow, title).first);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
    }

    Future<void> back() async {
      tester.state<NavigatorState>(find.byType(Navigator)).pop();
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
    }

    Widget app(SecretStore store) => RepaintBoundary(
      key: const ValueKey('shot'),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(40),
        child: ProviderScope(
          overrides: [
            watchSecretStoreProvider.overrideWithValue(store),
            watchHttpClientProvider.overrideWithValue(_server(covers, song)),
            watchAudioProvider.overrideWithValue(SilentAudio()),
          ],
          child: const PufferWatchApp(),
        ),
      ),
    );

    await tester.pumpWidget(app(store));
    await shoot('1-home');

    await tapRow('Recently added');
    await shoot('2-albums');

    await tapRow(album['name'] as String);
    await shoot('3-album');

    await tester.tap(find.byIcon(Icons.play_arrow).first);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await shoot('4-now-playing');

    await tester.tap(find.byIcon(Icons.queue_music_rounded));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await shoot('5-queue');
    await back();

    // The artist under the title opens the artist.
    await tester.tap(find.text(song['artist']! as String).last);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await shoot('6-artist');

    for (var i = 0; i < 4; i++) {
      await back();
    }
    await tester.scrollUntilVisible(
      find.widgetWithText(WatchRow, 'Speakers'),
      100,
    );
    await tester.pump(const Duration(seconds: 2));
    await tapRow('Speakers');
    await shoot('7-speakers');

    await tapRow('Kitchen');
    await shoot('8-speaker');

    // Everything on one sheet, to look at them side by side.
    final sheet = img.Image(
      width: shots.length * (416 + 24) + 24,
      height: 496 + 48,
    )..clear(img.ColorRgb8(40, 40, 40));
    var x = 24;
    for (final shot in shots.values) {
      img.compositeImage(sheet, shot, dstX: x, dstY: 24);
      x += 416 + 24;
    }
    File('screenshots/out/watch/sheet.png')
        .writeAsBytesSync(img.encodePng(sheet));
  });
}
