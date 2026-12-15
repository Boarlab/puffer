import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:puffer/app/playback_providers.dart';
import 'package:puffer/app/providers.dart';
import 'package:puffer/data/music_assistant/ma_models.dart';
import 'package:puffer/features/music_assistant/ma_item_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Each kind of page with what it lists, as `contents` loads it.
final _pages = <String, MaContents>{
  'album': MaContents(
    const MaMediaItem({
      'uri': 'tidal--t://album/1',
      'name': 'Record',
      'media_type': 'album',
      'year': 1999,
      'artists': [
        {'name': 'Band', 'uri': 'tidal--t://artist/7'},
      ],
    }),
    tracks: [
      for (var i = 1; i <= 3; i++)
        MaMediaItem({
          'uri': 'tidal--t://track/$i',
          'name': 'Track $i',
          'media_type': 'track',
          'track_number': i,
          'duration': 200,
        }),
    ],
  ),
  'artist': const MaContents(
    MaMediaItem({
      'uri': 'tidal--t://artist/7',
      'name': 'Band',
      'media_type': 'artist',
    }),
    albums: [
      MaMediaItem({
        'uri': 'tidal--t://album/1',
        'name': 'Record',
        'media_type': 'album',
      }),
    ],
    tracks: [
      MaMediaItem({
        'uri': 'tidal--t://track/1',
        'name': 'Hit',
        'media_type': 'track',
      }),
    ],
  ),
  'podcast': const MaContents(
    MaMediaItem({
      'uri': 'podcastfeed--p://podcast/p',
      'name': 'Show',
      'media_type': 'podcast',
      'publisher': 'Network',
      'metadata': {'description': 'About things.'},
    }),
    tracks: [
      MaMediaItem({
        'uri': 'podcastfeed--p://podcast_episode/2',
        'name': 'Second',
        'media_type': 'podcast_episode',
        'duration': 1800,
        'resume_position_ms': 600000,
        'metadata': {'release_date': '2026-12-01T06:00:00+00:00'},
      }),
      MaMediaItem({
        'uri': 'podcastfeed--p://podcast_episode/1',
        'name': 'First',
        'media_type': 'podcast_episode',
        'duration': 1500,
        'fully_played': true,
      }),
    ],
  ),
  'audiobook': const MaContents(
    MaMediaItem({
      'uri': 'audible--a://audiobook/b',
      'name': 'Book',
      'media_type': 'audiobook',
      'authors': ['Writer'],
      'duration': 150,
      'metadata': {
        'chapters': [
          {'position': 1, 'name': 'Opening', 'start': 0.0, 'end': 60.0},
          {'position': 2, 'name': 'Middle', 'start': 60.0, 'end': 150.0},
        ],
      },
    }),
  ),
};

void main() {
  Future<void> show(WidgetTester tester, String kind) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final contents = _pages[kind]!;
    // A tall phone, so the rows below the header are built.
    tester.view
      ..physicalSize = const Size(400, 2000)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          nowPlayingProvider.overrideWithValue(const AsyncData(null)),
          maClientProvider.overrideWithValue(null),
          isOfflineProvider.overrideWithValue(true),
          maContentsProvider.overrideWith((ref, uri) async => contents),
        ],
        child: MaterialApp(home: MaItemPage(contents.item.uri)),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('an album lists its numbered tracks', (tester) async {
    await show(tester, 'album');
    expect(find.text('Record'), findsWidgets);
    expect(find.text('Band'), findsOneWidget);
    expect(find.text('Track 3'), findsOneWidget);
    expect(find.text('3'), findsOneWidget);
    expect(find.byTooltip('Shuffle'), findsOneWidget);
  });

  testWidgets('an artist lists its top songs and its albums', (tester) async {
    await show(tester, 'artist');
    expect(find.text('Top songs'), findsOneWidget);
    expect(find.text('Hit'), findsOneWidget);
    expect(find.text('Albums'), findsOneWidget);
  });

  testWidgets('a podcast lists its episodes with what is left of each', (
    tester,
  ) async {
    await show(tester, 'podcast');
    expect(find.text('Network'), findsOneWidget);
    expect(find.text('About things.'), findsOneWidget);
    expect(find.text('Episodes'), findsOneWidget);
    expect(find.textContaining('20 min left'), findsOneWidget);
    expect(find.text('Played'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    // A podcast is not shuffled.
    expect(find.byTooltip('Shuffle'), findsNothing);
  });

  testWidgets('an audiobook lists its chapters', (tester) async {
    await show(tester, 'audiobook');
    expect(find.text('Writer'), findsOneWidget);
    expect(find.text('Chapters'), findsOneWidget);
    expect(find.text('Middle'), findsOneWidget);
    expect(find.text('1:30'), findsOneWidget);
  });
}
