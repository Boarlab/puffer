// A made-up library for the store screenshots: the albums, songs, artists and playlists the fake server answers with, and the covers painted for them. Every name is invented.
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

typedef Json = Map<String, Object?>;

class _Album {
  const _Album(
    this.id,
    this.name,
    this.artist,
    this.year,
    this.genre,
    this.style,
    this.colours, {
    this.songs,
  });

  final String id;
  final String name;
  final String artist;
  final int year;
  final String genre;
  final int style;
  final List<int> colours;
  final List<String>? songs;

  String get artistId =>
      'ar-${artist.toLowerCase().replaceAll(RegExp(r'[^a-z]'), '')}';
}

const _albums = [
  _Album(
    'al01',
    'Low Tide Hymns',
    'Marlow Vance',
    2023,
    'Folk',
    0,
    [0xFF1B2A41, 0xFFE07A5F, 0xFFF2CC8F],
    songs: [
      'Salt on the Window',
      'Low Tide Hymn',
      'Harbour Lights',
      'The Long Way Round',
      'Driftwood',
      'Gulls at Dawn',
      'What the Water Keeps',
      'Lantern',
      'Undertow',
      'Coming Home Slowly',
    ],
  ),
  _Album('al02', 'Satellite Gardens', 'Glass Orchard', 2022, 'Indie', 1, [
    0xFF2D0F3F,
    0xFFF25F5C,
    0xFFFFE066,
  ]),
  _Album('al03', 'Night Ferry', 'Ines Kowalczyk Quartet', 2021, 'Jazz', 2, [
    0xFF0B132B,
    0xFF3A86FF,
    0xFFE0E1DD,
  ]),
  _Album('al04', 'Copper Season', 'Halden & Rue', 2024, 'Folk', 3, [
    0xFF5C2E1F,
    0xFFD98E04,
    0xFFF4E9D8,
  ]),
  _Album('al05', 'Afterglow Transit', 'Neon Pastoral', 2023, 'Electronic', 4, [
    0xFF10002B,
    0xFFFF4D9D,
    0xFF4CC9F0,
  ]),
  _Album('al06', 'Overtime', 'Okonkwo Brass', 2020, 'Afrobeat', 5, [
    0xFF1D3557,
    0xFFFFB703,
    0xFFE63946,
  ]),
  _Album('al07', 'Cartas al Mar', 'Sela Moreno', 2022, 'Latin', 0, [
    0xFF023E8A,
    0xFFFF8FAB,
    0xFFFFE5EC,
  ]),
  _Album('al08', 'Northern Études', 'Fjell Ensemble', 2019, 'Classical', 2, [
    0xFF1F2933,
    0xFF9FB3C8,
    0xFFF0F4F8,
  ]),
  _Album('al09', 'Polaroid Summer', 'The Velvet Static', 2024, 'Rock', 1, [
    0xFF3D0C02,
    0xFFFF7B00,
    0xFFFFF3B0,
  ]),
  _Album('al10', 'Small Hours', 'Juniper Fox', 2021, 'Singer-songwriter', 3, [
    0xFF283618,
    0xFFBC6C25,
    0xFFFEFAE0,
  ]),
  _Album('al11', 'Rain Loops', 'Kaito Mirai', 2023, 'Lo-fi', 5, [
    0xFF22223B,
    0xFF9A8C98,
    0xFFF2E9E4,
  ]),
  _Album('al12', 'Harmattan', 'Amara Diallo', 2020, 'World', 0, [
    0xFF6A040F,
    0xFFF48C06,
    0xFFFFE8D6,
  ]),
  _Album('al13', 'Pressure Systems', 'Deep Current', 2022, 'Electronic', 4, [
    0xFF001219,
    0xFF0A9396,
    0xFF94D2BD,
  ]),
  _Album('al14', 'Boulevard', 'Lune Rouge', 2018, 'Pop', 1, [
    0xFF370617,
    0xFFE85D04,
    0xFFFAA307,
  ]),
  _Album('al15', 'Long Exposure', 'Oslo Haze', 2024, 'Ambient', 2, [
    0xFF2B2D42,
    0xFF8D99AE,
    0xFFEDF2F4,
  ]),
  _Album('al16', 'Golden Static', 'Brightwater', 2021, 'Rock', 3, [
    0xFF3C1642,
    0xFFF7B32B,
    0xFF086375,
  ]),
  _Album('al17', 'Weather Diaries', 'Marlow Vance', 2020, 'Folk', 2, [
    0xFF14213D,
    0xFF7FB7BE,
    0xFFF1FAEE,
  ]),
  _Album('al18', 'Pump Organ Sessions', 'Marlow Vance', 2018, 'Folk', 5, [
    0xFF3A2E39,
    0xFFE9C46A,
    0xFFF4F1DE,
  ]),
];

const _words = [
  'Paper',
  'Moon',
  'Signal',
  'Orchard',
  'Silver',
  'Weather',
  'Echo',
  'Window',
  'River',
  'Static',
  'Glow',
  'Garden',
  'Velvet',
  'Ember',
  'Northern',
  'Hollow',
  'Copper',
  'Satellite',
  'Midnight',
  'Coastline',
];

const _endings = [
  'Song',
  'Lines',
  'Light',
  'Season',
  'Road',
  'Heart',
  'Dream',
  'Waltz',
  'Machine',
  'Weather',
];

class _Playlist {
  const _Playlist(this.id, this.name, this.comment, this.albums);
  final String id;
  final String name;
  final String comment;
  final List<int> albums;
}

const _playlists = [
  _Playlist('pl1', 'Sunday Morning', 'Slow coffee, open windows', [0, 6, 9, 3]),
  _Playlist('pl2', 'Late Night Drive', 'City lights and long roads', [
    4,
    12,
    2,
    10,
  ]),
  _Playlist('pl3', 'Deep Focus', 'Music to think to', [14, 7, 10, 2]),
  _Playlist('pl4', 'Kitchen Dance Party', 'Turn it up', [5, 13, 8, 1]),
];

final _created = DateTime.utc(2026, 11, 20);

List<String> _songTitles(int index) {
  final a = _albums[index];
  if (a.songs != null) return a.songs!;
  final count = 8 + index % 4;
  final first = index * 12;
  return [
    for (var g = first; g < first + count; g++)
      '${_words[g % _words.length]} ${_endings[(g ~/ _words.length + g) % _endings.length]}',
  ];
}

Json _albumJson(int index, {bool songs = false}) {
  final a = _albums[index];
  final titles = _songTitles(index);
  final tracks = [for (var i = 0; i < titles.length; i++) _songJson(index, i)];
  return {
    'id': a.id,
    'name': a.name,
    'artist': a.artist,
    'artistId': a.artistId,
    'coverArt': a.id,
    'songCount': titles.length,
    'duration': tracks.fold<int>(0, (s, t) => s + (t['duration']! as int)),
    'year': a.year,
    'genre': a.genre,
    'genres': [
      {'name': a.genre},
    ],
    'created': _created.subtract(Duration(days: index * 9)).toIso8601String(),
    'playCount': 40 - index * 2,
    if (index < 4) 'starred': _created.toIso8601String(),
    if (songs) 'song': tracks,
  };
}

Json _songJson(int album, int i) {
  final a = _albums[album];
  return {
    'id': '${a.id}-t${i + 1}',
    'parent': a.id,
    'title': _songTitles(album)[i],
    'album': a.name,
    'albumId': a.id,
    'artist': a.artist,
    'artistId': a.artistId,
    'track': i + 1,
    'discNumber': 1,
    'year': a.year,
    'genre': a.genre,
    'coverArt': a.id,
    'duration': 150 + (album * 37 + i * 53) % 170,
    'bitRate': 1024,
    'bitDepth': 24,
    'samplingRate': 96000,
    'channelCount': 2,
    'suffix': 'flac',
    'contentType': 'audio/flac',
    'type': 'music',
    'isDir': false,
    if (album == 0 && (i == 1 || i == 5)) 'starred': _created.toIso8601String(),
    'playCount': (album + i) % 9,
  };
}

List<String> get _artistNames =>
    {for (final a in _albums) a.artist}.toList()..sort();

Json _artistJson(String name) {
  final albums = [
    for (var i = 0; i < _albums.length; i++)
      if (_albums[i].artist == name) i,
  ];
  return {
    'id': _albums[albums.first].artistId,
    'name': name,
    'albumCount': albums.length,
    'coverArt': _albums[albums.first].artistId,
  };
}

Json _playlistJson(int index, {bool entries = false}) {
  final p = _playlists[index];
  final songs = [
    for (final a in p.albums)
      for (var i = 0; i < 3; i++) _songJson(a, (i * 2 + index) % 8),
  ];
  return {
    'id': p.id,
    'name': p.name,
    'comment': p.comment,
    'owner': 'demo',
    'public': true,
    'songCount': songs.length,
    'duration': songs.fold<int>(0, (s, t) => s + (t['duration']! as int)),
    'coverArt': 'pl-${p.id}',
    'created': _created.toIso8601String(),
    'changed': _created.toIso8601String(),
    if (entries) 'entry': songs,
  };
}

/// The song shown playing, and the album it belongs to as the queue.
Json playingSong() => _songJson(0, 1);
List<Json> playingQueue() => [
  for (var i = 0; i < _songTitles(0).length; i++) _songJson(0, i),
];

/// The body of the answer to [endpoint], or null for an unknown one.
Json? respond(String endpoint, Map<String, String> query) {
  switch (endpoint) {
    case 'ping':
    case 'scrobble':
    case 'star':
    case 'unstar':
    case 'setRating':
      return {};
    case 'getOpenSubsonicExtensions':
      return {
        'openSubsonicExtensions': [
          for (final e in [
            'songLyrics',
            'songWaveform',
            'transcodeOffset',
            'formPost',
          ])
            {
              'name': e,
              'versions': [1],
            },
        ],
      };
    case 'getUser':
      return {
        'user': {
          'username': 'demo',
          'adminRole': false,
          'scrobblingEnabled': true,
        },
      };
    case 'getScanStatus':
      return {
        'scanStatus': {'scanning': false, 'count': 1240},
      };
    case 'getAlbumList2':
      final type = query['type'] ?? 'newest';
      final size = int.tryParse(query['size'] ?? '') ?? 20;
      final offset = int.tryParse(query['offset'] ?? '') ?? 0;
      final order = List.generate(_albums.length, (i) => i);
      switch (type) {
        case 'newest':
          order.sort((a, b) => _albums[b].year.compareTo(_albums[a].year));
        case 'random':
          order.shuffle(math.Random(7));
        case 'frequent':
          break;
        case 'recent':
          order.setAll(0, [
            0,
            4,
            2,
            6,
            9,
            1,
            12,
            3,
            5,
            7,
            8,
            10,
            11,
            13,
            14,
            15,
          ]);
        case 'starred':
          order.removeWhere((i) => i >= 4);
        case 'alphabeticalByName':
          order.sort((a, b) => _albums[a].name.compareTo(_albums[b].name));
        case 'alphabeticalByArtist':
          order.sort((a, b) => _albums[a].artist.compareTo(_albums[b].artist));
        case 'byGenre':
          order.removeWhere((i) => _albums[i].genre != query['genre']);
        case 'byYear':
          order.sort((a, b) => _albums[b].year.compareTo(_albums[a].year));
      }
      return {
        'albumList2': {
          'album': [
            for (final i in order.skip(offset).take(size)) _albumJson(i),
          ],
        },
      };
    case 'getAlbum':
      final index = _albums.indexWhere((a) => a.id == query['id']);
      if (index < 0) return null;
      return {'album': _albumJson(index, songs: true)};
    case 'getSong':
      final id = query['id'] ?? '';
      final index = _albums.indexWhere((a) => id.startsWith('${a.id}-'));
      if (index < 0) return null;
      return {'song': _songJson(index, int.parse(id.split('-t').last) - 1)};
    case 'getArtists':
      final byLetter = <String, List<Json>>{};
      for (final name in _artistNames) {
        final key = name.replaceFirst('The ', '')[0];
        byLetter.putIfAbsent(key, () => []).add(_artistJson(name));
      }
      return {
        'artists': {
          'ignoredArticles': 'The',
          'index': [
            for (final e in byLetter.entries)
              {'name': e.key, 'artist': e.value},
          ],
        },
      };
    case 'getArtist':
      final name = _artistNames.firstWhere(
        (n) => _artistJson(n)['id'] == query['id'],
        orElse: () => '',
      );
      if (name.isEmpty) return null;
      return {
        'artist': {
          ..._artistJson(name),
          'album': [
            for (var i = 0; i < _albums.length; i++)
              if (_albums[i].artist == name) _albumJson(i),
          ],
        },
      };
    case 'getArtistInfo2':
      return {
        'artistInfo2': {
          'biography': 'A songwriter from the coast who records at home, with a nylon-string guitar, a pump organ and whatever the weather brings.',
        },
      };
    case 'getTopSongs':
    case 'getSimilarSongs2':
    case 'getRandomSongs':
      final songs = [for (var a = 0; a < 6; a++) _songJson(a, a % 5)];
      final key = switch (endpoint) {
        'getTopSongs' => 'topSongs',
        'getSimilarSongs2' => 'similarSongs2',
        _ => 'randomSongs',
      };
      return {
        key: {'song': songs},
      };
    case 'getPlaylists':
      return {
        'playlists': {
          'playlist': [
            for (var i = 0; i < _playlists.length; i++) _playlistJson(i),
          ],
        },
      };
    case 'getPlaylist':
      final index = _playlists.indexWhere((p) => p.id == query['id']);
      if (index < 0) return null;
      return {'playlist': _playlistJson(index, entries: true)};
    case 'getStarred2':
      return {
        'starred2': {
          'album': [for (var i = 0; i < 4; i++) _albumJson(i)],
          'song': [_songJson(0, 1), _songJson(0, 5)],
          'artist': [_artistJson(_albums[0].artist)],
        },
      };
    case 'getGenres':
      final genres = <String, int>{};
      for (final a in _albums) {
        genres[a.genre] = (genres[a.genre] ?? 0) + 1;
      }
      return {
        'genres': {
          'genre': [
            for (final e in genres.entries)
              {
                'value': e.key,
                'albumCount': e.value,
                'songCount': e.value * 10,
              },
          ],
        },
      };
    case 'search3':
      final q = (query['query'] ?? '').replaceAll('"', '').toLowerCase();
      bool hit(String s) => q.isEmpty || s.toLowerCase().contains(q);
      return {
        'searchResult3': {
          'artist': [
            for (final n in _artistNames)
              if (hit(n)) _artistJson(n),
          ],
          'album': [
            for (var i = 0; i < _albums.length; i++)
              if (hit(_albums[i].name) || hit(_albums[i].artist)) _albumJson(i),
          ],
          'song': [
            for (var a = 0; a < _albums.length; a++)
              for (var i = 0; i < _songTitles(a).length; i++)
                if (hit(_songTitles(a)[i]) || hit(_albums[a].artist))
                  _songJson(a, i),
          ].take(20).toList(),
        },
      };
    case 'getWaveform':
      final samples = int.tryParse(query['samples'] ?? '') ?? 200;
      return {
        'waveform': {'peaks': _peaks(query['id'] ?? '', samples)},
      };
    case 'getLyricsBySongId':
      return {
        'lyricsList': {
          'structuredLyrics': [
            {
              'lang': 'eng',
              'synced': true,
              'line': [
                for (final (i, l) in _lyrics.indexed)
                  {'start': 38000 + i * 9000, 'value': l},
              ],
            },
          ],
        },
      };
  }
  return {};
}

/// The loudness of a song in [samples] slices: a quiet intro, verses, two louder choruses, a bridge and a fade, with a little noise.
List<int> _peaks(String id, int samples) {
  final random = math.Random(id.hashCode);
  const sections = [
    (0.00, 0.25),
    (0.08, 0.55),
    (0.25, 0.85),
    (0.37, 0.58),
    (0.50, 0.92),
    (0.64, 0.40),
    (0.74, 0.95),
    (0.90, 0.30),
  ];
  double level(double t) {
    final next = sections.indexWhere((s) => s.$1 > t);
    final i = next < 0 ? sections.length - 1 : next - 1;
    if (next < 0) return sections[i].$2;
    // Eases into the next section over its last few percent.
    final span = sections[next].$1 - sections[i].$1;
    final into = ((t - sections[i].$1) / span - 0.85).clamp(0.0, 0.15) / 0.15;
    return sections[i].$2 + (sections[next].$2 - sections[i].$2) * into;
  }

  return List.generate(samples, (i) {
    final t = i / samples;
    final fade = t > 0.92 ? (1 - t) / 0.08 : 1.0;
    final phrase = 0.8 + 0.2 * math.sin(i * 0.45) * math.sin(i * 0.13);
    final hit = i % 4 == 0 ? 1.0 : 0.82;
    final v =
        level(t) * fade * phrase * hit * (0.7 + random.nextDouble() * 0.3);
    return (v * 255).round().clamp(0, 255);
  });
}

const _lyrics = [
  'The tide went out and left the stones',
  'Shining like the things we kept',
  'I wrote your name on the window glass',
  'And watched the morning take it back',
  'Sing me a low tide hymn',
  'Something slow enough to stay',
  'The harbour lights are going dim',
  'But I know the way',
];

// ------------------------------------------------------------ covers

/// Paints a cover for every album and playlist into [directory], in the layout of the app's artwork store.
Future<void> paintCovers(Directory directory) async {
  for (final a in _albums) {
    await _write(directory, a.id, _albumCover(a));
  }
  for (final p in _playlists) {
    await _write(directory, 'pl-${p.id}', _playlistCover(p));
  }
  for (final name in _artistNames) {
    final a = _albums.firstWhere((a) => a.artist == name);
    await _write(directory, a.artistId, _portrait(a));
  }
}

const _px = 600.0;

Future<void> _write(Directory directory, String id, ui.Picture picture) async {
  final image = await picture.toImage(_px.toInt(), _px.toInt());
  final png = await image.toByteData(format: ui.ImageByteFormat.png);
  await File('${directory.path}/${id.replaceAll(RegExp(r'[^\w\-]'), '_')}.img')
      .writeAsBytes(png!.buffer.asUint8List());
}

ui.Picture _albumCover(_Album a) {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  final c = [for (final v in a.colours) Color(v)];
  _paintArt(canvas, a.style, c, a.id.hashCode);
  _label(
    canvas,
    a.name,
    a.artist,
    c[2].computeLuminance() > 0.45 ? c[2] : const Color(0xFFF7F3EA),
  );
  return recorder.endRecording();
}

/// An abstract portrait: a head and shoulders against the colours of the artist's first album.
ui.Picture _portrait(_Album a) {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  final c = [for (final v in a.colours) Color(v)];
  canvas.drawRect(
    const Rect.fromLTWH(0, 0, _px, _px),
    Paint()
      ..shader = ui.Gradient.radial(
        const Offset(_px * 0.5, _px * 0.35),
        _px * 0.8,
        [Color.lerp(c[1], c[2], 0.3)!, c[0]],
      ),
  );
  final figure = Paint()
    ..color = Color.lerp(c[0], const Color(0xFF000000), 0.35)!;
  canvas
    ..drawCircle(const Offset(_px * 0.5, _px * 0.42), _px * 0.15, figure)
    ..drawOval(
      const Rect.fromLTWH(_px * 0.2, _px * 0.62, _px * 0.6, _px * 0.6),
      figure,
    );
  return recorder.endRecording();
}

ui.Picture _playlistCover(_Playlist p) {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  const half = _px / 2;
  for (final (i, index) in p.albums.indexed) {
    final a = _albums[index];
    canvas
      ..save()
      ..translate((i % 2) * half, (i ~/ 2) * half)
      ..scale(0.5)
      ..clipRect(const Rect.fromLTWH(0, 0, _px, _px));
    _paintArt(canvas, a.style, [
      for (final v in a.colours) Color(v),
    ], a.id.hashCode);
    canvas.restore();
  }
  return recorder.endRecording();
}

void _paintArt(Canvas canvas, int style, List<Color> c, int seed) {
  const rect = Rect.fromLTWH(0, 0, _px, _px);
  final random = math.Random(seed);
  canvas.drawRect(
    rect,
    Paint()
      ..shader = ui.Gradient.linear(Offset.zero, const Offset(_px, _px), [
        c[0],
        Color.lerp(c[0], c[1], 0.35)!,
      ]),
  );
  switch (style) {
    case 0: // A sun over a horizon.
      canvas.drawCircle(
        const Offset(_px * 0.5, _px * 0.52),
        _px * 0.26,
        Paint()
          ..shader = ui.Gradient.linear(
            const Offset(0, _px * 0.26),
            const Offset(0, _px * 0.78),
            [c[2], c[1]],
          ),
      );
      for (var i = 0; i < 6; i++) {
        final y = _px * (0.56 + i * 0.045);
        canvas.drawRect(
          Rect.fromLTWH(0, y, _px, 4.0 + i * 3),
          Paint()..color = c[0],
        );
      }
      canvas.drawRect(
        const Rect.fromLTWH(0, _px * 0.78, _px, _px * 0.22),
        Paint()..color = c[0],
      );
    case 1: // Diagonal bands.
      canvas
        ..save()
        ..translate(_px / 2, _px / 2)
        ..rotate(-math.pi / 5);
      for (var i = -6; i < 6; i++) {
        canvas.drawRect(
          Rect.fromLTWH(i * 70.0, -_px, 34, _px * 2),
          Paint()..color = (i.isEven ? c[1] : c[2]).withValues(alpha: 0.85),
        );
      }
      canvas.restore();
    case 2: // Rings.
      final centre = Offset(
        _px * (0.3 + random.nextDouble() * 0.4),
        _px * 0.42,
      );
      for (var r = 30.0; r < _px; r += 26) {
        canvas.drawCircle(
          centre,
          r,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 3
            ..color = Color.lerp(
              c[2],
              c[1],
              r / _px,
            )!.withValues(alpha: 1 - r / _px * 0.8),
        );
      }
    case 3: // Bauhaus blocks.
      const cell = _px / 3;
      for (var y = 0; y < 2; y++) {
        for (var x = 0; x < 3; x++) {
          final pick = random.nextInt(4);
          final origin = Offset(x * cell, y * cell);
          final paint = Paint()..color = c[1 + random.nextInt(2)];
          switch (pick) {
            case 0:
              canvas.drawCircle(
                origin + const Offset(cell / 2, cell / 2),
                cell * 0.4,
                paint,
              );
            case 1:
              canvas.drawArc(
                Rect.fromLTWH(origin.dx - cell, origin.dy, cell * 2, cell * 2),
                -math.pi / 2,
                math.pi / 2,
                true,
                paint,
              );
            case 2:
              canvas.drawRect(
                Rect.fromLTWH(origin.dx, origin.dy, cell, cell / 2),
                paint,
              );
          }
        }
      }
    case 4: // Glowing waves.
      for (var i = 0; i < 14; i++) {
        final path = Path();
        for (var x = 0.0; x <= _px; x += 6) {
          final y =
              _px * 0.45 +
              math.sin(x / 70 + i * 0.4) * (40 + i * 6) +
              (i - 7) * 10;
          x == 0 ? path.moveTo(x, y) : path.lineTo(x, y);
        }
        canvas.drawPath(
          path,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.5
            ..color = Color.lerp(c[1], c[2], i / 13)!,
        );
      }
    case 5: // Halftone dots.
      for (var y = 0; y < 14; y++) {
        for (var x = 0; x < 14; x++) {
          final centre = Offset(x * 44.0 + 22, y * 44.0 + 22);
          final d =
              (centre - const Offset(_px * 0.7, _px * 0.3)).distance / _px;
          canvas.drawCircle(
            centre,
            math.max(0, 18 * (1 - d * 1.2)),
            Paint()..color = y.isEven ? c[1] : c[2],
          );
        }
      }
  }
}

void _label(Canvas canvas, String title, String artist, Color colour) {
  canvas.drawRect(
    const Rect.fromLTWH(0, _px * 0.66, _px, _px * 0.34),
    Paint()
      ..shader = ui.Gradient.linear(
        const Offset(0, _px * 0.66),
        const Offset(0, _px),
        [const Color(0x00000000), const Color(0xE6000000)],
      ),
  );
  ui.Paragraph text(String s, double size, FontWeight weight) {
    final builder =
        ui.ParagraphBuilder(
            ui.ParagraphStyle(
              fontFamily: 'Noto Sans',
              fontSize: size,
              fontWeight: weight,
            ),
          )
          ..pushStyle(ui.TextStyle(color: colour, letterSpacing: size * 0.04))
          ..addText(s);
    return builder.build()
      ..layout(const ui.ParagraphConstraints(width: _px - 72));
  }

  final a = text(artist.toUpperCase(), 22, FontWeight.w600);
  final t = text(title, 46, FontWeight.w800);
  canvas
    ..drawParagraph(t, Offset(36, _px - 40 - t.height))
    ..drawParagraph(a, Offset(36, _px - 44 - t.height - a.height));
}
