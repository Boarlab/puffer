import 'package:flutter_test/flutter_test.dart';
import 'package:puffer/data/music_assistant/ma_models.dart';
import 'package:puffer/playback/ma_playback_controller.dart';
import 'package:puffer/playback/playback_controller.dart';

MaQueueItem item(MaJson media, {MaJson? streamdetails}) => MaQueueItem({
  'queue_item_id': 'q1',
  'name': 'Queue name',
  'duration': 3600,
  'media_item': media,
  'streamdetails': ?streamdetails,
});

void main() {
  test('a podcast episode names its podcast as the artist', () {
    final episode = item({
      'media_type': 'podcast_episode',
      'name': 'Episode 12',
      'podcast': {'name': 'The Show', 'media_type': 'podcast'},
      'metadata': {
        'chapters': [
          {'position': 2, 'name': 'News', 'start': 600.5},
          {'position': 1, 'name': 'Intro', 'start': 0},
        ],
      },
    });
    expect(episode.title, 'Episode 12');
    expect(episode.artist, 'The Show');
    expect(episode.album, isNull);
    expect(episode.chapters, [
      (name: 'Intro', start: Duration.zero),
      (name: 'News', start: const Duration(milliseconds: 600500)),
    ]);
  });

  test('an audiobook names its authors, as objects or plain names', () {
    final book = item({
      'media_type': 'audiobook',
      'name': 'The Book',
      'year': 1999,
      'authors': [
        {'name': 'Ada Writer'},
        'Bo Coauthor',
      ],
    });
    expect(book.artist, 'Ada Writer, Bo Coauthor');
    expect(book.year, 1999);
  });

  test('a radio station shows the song it plays, and itself as the album', () {
    final radio = item(
      {'media_type': 'radio', 'name': 'Radio One'},
      streamdetails: {
        'stream_metadata': {'title': 'A Song', 'artist': 'A Band'},
      },
    );
    expect(radio.title, 'A Song');
    expect(radio.artist, 'A Band');
    expect(radio.album, 'Radio One');
    // Without stream metadata the station is the title.
    final quiet = item({'media_type': 'radio', 'name': 'Radio One'});
    expect(quiet.title, 'Radio One');
    expect(quiet.album, isNull);
  });

  test('a track keeps its artists, album and the year of its album', () {
    final track = item({
      'media_type': 'track',
      'name': 'Song',
      'artists': [
        {'name': 'One'},
        {'name': 'Two'},
      ],
      'album': {'name': 'Record', 'year': 2004},
    });
    expect(track.artist, 'One, Two');
    expect(track.album, 'Record');
    expect(track.year, 2004);
  });

  test('the chapter at a position is the last one started', () {
    final chapters = [
      (name: 'Intro', start: Duration.zero),
      (name: 'One', start: const Duration(minutes: 5)),
    ];
    expect(chapterAt(chapters, const Duration(minutes: 4))?.name, 'Intro');
    expect(chapterAt(chapters, const Duration(minutes: 5))?.name, 'One');
    expect(chapterAt(const [], Duration.zero), isNull);
  });

  test('the badge of an item comes from the format Music Assistant reads', () {
    MaQueueItem reading(MaJson format) => item(
      {'media_type': 'podcast_episode', 'name': 'E'},
      streamdetails: {'audio_format': format},
    );
    expect(maItemFormat(reading({'content_type': 'mp3', 'bit_rate': 128})), (
      codec: 'MP3',
      quality: '128 kbps',
    ));
    expect(
      maItemFormat(
        reading({
          'content_type': 'flac',
          'sample_rate': 44100,
          'bit_depth': 16,
        }),
      ),
      (codec: 'FLAC', quality: '16/44.1'),
    );
    expect(
      maItemFormat(item({'media_type': 'audiobook', 'name': 'B'})),
      isNull,
    );
  });
}
