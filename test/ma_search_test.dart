import 'package:flutter_test/flutter_test.dart';
import 'package:puffer/data/music_assistant/ma_models.dart';

/// A `music/search` answer in the shape of `SearchResults` of music_assistant_models: full items with provider mappings and metadata images, and an item mapping with its own `image`.
final _answer = <String, dynamic>{
  'artists': [
    {
      'uri': 'spotify--a://artist/1',
      'name': 'Artist',
      'media_type': 'artist',
      'provider': 'spotify--a',
      'image': {'path': 'http://x/a.jpg', 'provider': 'spotify--a'},
    },
  ],
  'albums': [
    {
      'uri': 'opensubsonic--n://album/9',
      'name': 'Only on Subsonic',
      'media_type': 'album',
      'provider_mappings': [
        {'provider_instance': 'opensubsonic--n', 'item_id': '9'},
      ],
    },
    {
      'uri': 'library://album/3',
      'name': 'On both',
      'media_type': 'album',
      'provider_mappings': [
        {'provider_instance': 'opensubsonic--n', 'item_id': '3'},
        {'provider_instance': 'tidal--t', 'item_id': '77'},
      ],
    },
  ],
  'tracks': [
    {
      'uri': 'tidal--t://track/5',
      'name': 'Song',
      'media_type': 'track',
      'artists': [
        {'name': 'One'},
        {'name': 'Two'},
      ],
      'album': {
        'name': 'Record',
        'metadata': {
          'images': [
            {'type': 'fanart', 'path': 'fan', 'provider': 'tidal--t'},
            {'type': 'thumb', 'path': 'thumb', 'provider': 'tidal--t'},
          ],
        },
      },
      'provider_mappings': [
        {'provider_instance': 'tidal--t', 'item_id': '5'},
      ],
    },
    {'name': 'No URI', 'media_type': 'track'},
  ],
  'podcasts': [
    {
      'uri': 'podcastfeed--p://podcast/1',
      'name': 'Show',
      'media_type': 'podcast',
      'publisher': 'Network',
      'provider': 'podcastfeed--p',
    },
  ],
  'audiobooks': [
    {
      'uri': 'audible--b://audiobook/1',
      'name': 'Book',
      'media_type': 'audiobook',
      'authors': [
        'Writer',
        {'name': 'Other'},
      ],
      'provider': 'audible--b',
    },
  ],
  'sound_effects': [
    {
      'uri': 'sfx--s://sound_effect/rain',
      'name': 'Rain',
      'media_type': 'sound_effect',
      'provider': 'sfx--s',
    },
  ],
  'radio': [
    {
      'uri': 'radiobrowser--r://radio/1',
      'name': 'Station',
      'media_type': 'radio',
      'provider': 'radiobrowser--r',
    },
  ],
};

void main() {
  test('reads each kind of item, and leaves out items without a URI', () {
    final r = MaSearchResults.fromJson(_answer);
    expect(r[MaMediaType.artist].single.type, MaMediaType.artist);
    expect(r[MaMediaType.album], hasLength(2));
    expect(r[MaMediaType.track].single.uri, 'tidal--t://track/5');
    expect(r[MaMediaType.playlist], isEmpty);
    expect(r[MaMediaType.radio].single.name, 'Station');
    expect(r[MaMediaType.podcast].single.type, MaMediaType.podcast);
    expect(r[MaMediaType.soundEffect].single.type, MaMediaType.soundEffect);
    expect(r.isEmpty, isFalse);
  });

  test(
    'a track names its artists and album, and takes the thumb of its album',
    () {
      final track = MaSearchResults.fromJson(_answer)[MaMediaType.track].single;
      expect(track.artist, 'One, Two');
      expect(track.album, 'Record');
      expect(track.image?.path, 'thumb');
    },
  );

  test('an item mapping has its own image and provider', () {
    final artist = MaSearchResults.fromJson(_answer)[MaMediaType.artist].single;
    expect(artist.image?.path, 'http://x/a.jpg');
    expect(artist.providers, {'spotify--a'});
  });

  test('a podcast names its publisher, an audiobook its authors', () {
    final r = MaSearchResults.fromJson(_answer);
    expect(r[MaMediaType.podcast].single.publisher, 'Network');
    expect(r[MaMediaType.audiobook].single.artist, 'Writer, Other');
  });

  test('without the Subsonic provider, items only it has are left out', () {
    final r = MaSearchResults.fromJson(_answer).without('opensubsonic--n');
    expect(r[MaMediaType.album].map((a) => a.name), ['On both']);
    expect(r[MaMediaType.track], hasLength(1));
    expect(r[MaMediaType.artist], hasLength(1));
    expect(r[MaMediaType.radio], hasLength(1));
  });

  test('without a Subsonic provider, every item stays', () {
    final r = MaSearchResults.fromJson(_answer);
    expect(identical(r.without(null), r), isTrue);
  });

  test('an answer with nothing found is empty', () {
    expect(MaSearchResults.fromJson(const {}).isEmpty, isTrue);
  });
}
