// Renders the screenshots of the stores and the README from a made-up library with painted covers: `make screenshots`, which runs `flutter test screenshots/store_test.dart` and copies them into the store listings. Full-size PNGs land in screenshots/out/, the README copies in docs/screenshots/.
import 'dart:convert';
import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:drift/native.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:puffer/app/app.dart';
import 'package:puffer/app/playback_providers.dart';
import 'package:puffer/app/providers.dart';
import 'package:puffer/data/db/database.dart';
import 'package:puffer/data/subsonic/models.dart';
import 'package:puffer/data/subsonic/subsonic_client.dart';
import 'package:puffer/app/sendspin_providers.dart';
import 'package:puffer/playback/player_handler.dart';
import 'package:puffer/playback/playback_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'library.dart';

/// The screens rendered: a large iPhone (1290×2796) and a desktop window (2880×1800, the largest size the Mac App Store takes). The README gets each at [readme] times the logical size.
const _devices = {
  'phone': (size: Size(430, 932), ratio: 3.0, readme: 1.0),
  'desktop': (size: Size(1440, 900), ratio: 2.0, readme: 1.0),
};

/// The screens the README and the Flathub listing show.
const _readmeScreens = {
  'home',
  'now-playing',
  'lyrics',
  'album',
  'artist',
  'search',
};

var _device = 'phone';
Size get _size => _devices[_device]!.size;
double get _ratio => _devices[_device]!.ratio;

/// The theme being rendered, which names the folder of the screenshots.
var _theme = 'dark';

Future<void> _loadFonts() async {
  Future<void> family(String name, List<String> files) async {
    final loader = FontLoader(name);
    for (final f in files) {
      loader.addFont(rootBundle.load(f));
    }
    await loader.load();
  }

  await family('Noto Sans', [
    for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold', 'ExtraBold'])
      'assets/fonts/NotoSans-$w.ttf',
  ]);
  await family('LibreFranklin', ['assets/fonts/LibreFranklin-SemiBold.ttf']);
  final sdk = File(Platform.resolvedExecutable).parent.parent.parent.parent;
  final icons = File(
    '${sdk.path}/artifacts/material_fonts/MaterialIcons-Regular.otf',
  );
  final loader = FontLoader('MaterialIcons')
    ..addFont(Future.value(ByteData.sublistView(icons.readAsBytesSync())));
  await loader.load();
}

http.Client _server() => MockClient((request) async {
  final endpoint = request.url.pathSegments.last.replaceAll('.view', '');
  final body = respond(endpoint, request.url.queryParameters);
  if (body == null) return http.Response('', 404);
  return http.Response(
    jsonEncode({
      'subsonic-response': {
        'status': 'ok',
        'version': '1.16.1',
        'type': 'navidrome',
        'openSubsonic': true,
        ...body,
      },
    }),
    200,
    headers: {'content-type': 'application/json; charset=utf-8'},
  );
});

Future<void> _shoot(WidgetTester tester, String name) async {
  // Real time for the cover files to load and decode, and frames to show them.
  for (var i = 0; i < 8; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 150)),
    );
    await tester.pump(const Duration(milliseconds: 400));
  }
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(const ValueKey('shot')),
  );
  // JPEG, which keeps the repository small and has no alpha channel, which the App Store refuses.
  Future<void> write(double ratio, String path, int quality) async {
    final image = await boundary.toImage(pixelRatio: ratio);
    final rgba = await image.toByteData();
    final jpeg = img.encodeJpg(
      img.Image.fromBytes(
        width: image.width,
        height: image.height,
        bytes: rgba!.buffer,
        numChannels: 4,
      ),
      quality: quality,
    );
    final file = File(path)..createSync(recursive: true);
    await file.writeAsBytes(jpeg);
  }

  await tester.runAsync(() async {
    await write(_ratio, 'screenshots/out/$_device-$_theme/$name.jpg', 90);
    // The README and Flathub copy, without the number that orders the store listing.
    final screen = name.substring(3);
    if (_readmeScreens.contains(screen)) {
      await write(
        _devices[_device]!.readme,
        'docs/screenshots/$_device-$_theme-$screen.jpg',
        85,
      );
    }
  });
}

NowPlaying _nowPlaying() {
  final track = Track(playingSong());
  final queue = playingQueue();
  return NowPlaying(
    track: track,
    title: track.title,
    artist: track.artist,
    album: track.album,
    coverArt: track.coverArt,
    duration: track.duration,
    position: const Duration(seconds: 74),
    positionAt: DateTime.now(),
    playing: false,
    index: 1,
    queue: [
      for (final s in queue)
        QueueEntry(
          id: 'q-${s['id']}',
          trackId: s['id']! as String,
          title: s['title']! as String,
          artist: s['artist'] as String?,
          coverArt: s['coverArt'] as String?,
        ),
    ],
  );
}

class _Handler extends Mock implements PlayerHandler {}

class _Controller extends Mock implements PlaybackController {}

void main() {
  setUpAll(() async {
    await _loadFonts();
  });

  for (final device in _devices.keys) {
    for (final theme in ['dark', 'light']) {
      testWidgets('store screenshots, $device, $theme', (tester) async {
        _device = device;
        _theme = theme;
        await _render(tester);
      });
    }
  }
}

Future<void> _render(WidgetTester tester) async {
  {
    final support = Directory.systemTemp.createTempSync('puffer-shots');
    final artwork = Directory('${support.path}/artwork')..createSync();
    await tester.runAsync(() => paintCovers(artwork));

    tester.view
      ..physicalSize = _size * _ratio
      ..devicePixelRatio = _ratio;
    addTearDown(tester.view.reset);

    // ignore: invalid_use_of_visible_for_testing_member
    SharedPreferences.setMockInitialValues({
      'themeMode': _theme,
      'experience.greeting': true,
      'experience.continueListening': true,
    });
    final prefs = await SharedPreferences.getInstance();
    const credentials = ServerCredentials(
      baseUrl: 'https://music.example.org',
      username: 'demo',
      apiKey: 'demo',
    );
    final client = SubsonicClient(credentials, httpClient: _server())
      // What the app learns at sign-in from getOpenSubsonicExtensions.
      ..extensions = {'songLyrics', 'songWaveform', 'transcodeOffset'};
    final handler = _Handler();
    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        supportDirectoryProvider.overrideWithValue(support),
        initialCredentialsProvider.overrideWithValue(credentials),
        databaseProvider.overrideWithValue(
          AppDatabase(NativeDatabase.memory()),
        ),
        clientProvider.overrideWithValue(client),
        connectivityProvider.overrideWithValue(
          const AsyncData([ConnectivityResult.wifi]),
        ),
        maClientProvider.overrideWithValue(null),
        nowPlayingProvider.overrideWithValue(AsyncData(_nowPlaying())),
        playerHandlerProvider.overrideWithValue(handler),
        playbackProvider.overrideWithValue(handler),
        playbackControllerProvider.overrideWithValue(_Controller()),
        sendspinServiceProvider.overrideWithValue(const AsyncData(null)),
        startupSyncProvider.overrideWithValue(const AsyncData(null)),
        downloadManagerProvider.overrideWithValue(null),
        for (final p in [
          queuePersistenceProvider,
          followSpeakerProvider,
          maRestProvider,
          maEagerReconnectProvider,
          maResyncProvider,
          remoteMediaSessionProvider,
          maCrossfadeProvider,
          endlessRadioRunnerProvider,
          maScrobbleRunnerProvider,
          playbackReportRunnerProvider,
          scrobbleFlushProvider,
          sleepTimerRunnerProvider,
        ])
          p.overrideWith((ref) {}),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      RepaintBoundary(
        key: const ValueKey('shot'),
        child: UncontrolledProviderScope(
          container: container,
          child: const App(),
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 2));
    await _shoot(tester, '01-home');

    final router = container.read(routerProvider);
    Future<void> go(String path, String name) async {
      router.go(path);
      await tester.pump(const Duration(seconds: 1));
      await _shoot(tester, name);
    }

    await go('/album/al01', '03-album');
    await go('/library', '07-library');
    await go('/library/albums', '08-albums');
    await go('/artist/ar-marlowvance', '04-artist');
    await go('/playlist/pl2', '05-playlist');
    router.go('/search');
    await tester.pump(const Duration(seconds: 1));
    await tester.enterText(find.byType(TextField).first, 'night');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pump(const Duration(seconds: 1));
    await _shoot(tester, '06-search');

    router.go('/home');
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text('Low Tide Hymn').last);
    await tester.pump(const Duration(seconds: 2));
    await _shoot(tester, '02-now-playing');
    await container.read(lyricsShownProvider.notifier).set(true);
    await tester.pump(const Duration(seconds: 1));
    await _shoot(tester, '09-lyrics');
  }
}
