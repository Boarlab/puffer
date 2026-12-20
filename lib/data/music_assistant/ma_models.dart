// Music Assistant objects, wrapping the server JSON with typed getters. Field names follow music_assistant_models.

typedef MaJson = Map<String, dynamic>;

enum MaPlaybackState { idle, paused, playing, unknown }

enum MaRepeatMode { off, one, all }

MaPlaybackState _state(Object? value) =>
    MaPlaybackState.values.asNameMap()[value] ?? MaPlaybackState.unknown;

class MaPlayer {
  const MaPlayer(this.json);

  final MaJson json;

  String get id => json['player_id'] as String;
  String get name => json['name'] as String? ?? id;
  bool get available => json['available'] as bool? ?? false;
  bool get enabled => json['enabled'] as bool? ?? true;
  bool get hidden => json['hide_in_ui'] as bool? ?? false;

  /// Music Assistant waits for an operator to set this player up, by pairing it or approving it, and sends it no audio meanwhile.
  bool get needsSetup => json['needs_setup'] as bool? ?? false;

  /// Belongs to a single client, such as a web browser, and is not offered as a playback target.
  bool get private => json['private'] as bool? ?? false;

  /// An ID from the shared Music Assistant icon set, such as `speaker`, `sonos` or `kitchen`.
  String get icon => json['icon'] as String? ?? 'speaker';
  String? get type => json['type'] as String?;
  MaPlaybackState get state => _state(json['playback_state']);
  int? get volume => json['volume_level'] as int?;
  bool get muted => json['volume_muted'] as bool? ?? false;

  /// The average volume of the members of a group, or the volume of a player on its own. Null when no member has volume control.
  int? get groupVolume => json['group_volume'] as int?;

  /// The volume a slider shows for this player: the group volume while it leads a group.
  int? get sliderVolume => isGroup ? groupVolume ?? volume : volume;

  /// The volume a slider shows: 0 while the player is muted, else [sliderVolume], or [volume] when [alone].
  int? shownVolume({bool alone = false}) {
    final level = alone ? volume : sliderVolume;
    return level != null && muted ? 0 : level;
  }

  String? get syncedTo => json['synced_to'] as String?;
  String? get activeGroup => json['active_group'] as String?;
  List<String> get groupMembers => [
    ...?(json['group_members'] as List?)?.cast<String>(),
  ];
  bool get isGroup => type == 'group' || groupMembers.length > 1;

  /// Players this player can be grouped with.
  Set<String> get canGroupWith => {
    ...?(json['can_group_with'] as List?)?.cast<String>(),
  };

  /// The domain of the provider of the player, such as `airplay`, `chromecast` or `sendspin`. Music Assistant names a provider instance after its domain, followed by `--` and a suffix when there are several.
  String? get providerDomain =>
      (json['provider'] as String?)?.split('--').first;

  /// Shown and able to play, whether or not it follows another player.
  bool get usable => available && enabled && !hidden && !private;

  /// Whether this player plays through the Sendspin client [clientId]. Music Assistant gives each device a player id of its own and names the Sendspin client among the player's `protocols`, and lists it in `output_protocols` when it is an extra output of the device (the native protocol shows there as `native`). Older servers used the client id as the player id.
  bool isBackedBy(String clientId) {
    if (id == clientId) return true;
    for (final p in (json['protocols'] as List?) ?? const []) {
      if (p is Map && p['protocol_id'] == clientId) return true;
    }
    for (final p in (json['output_protocols'] as List?) ?? const []) {
      if (p is Map && p['output_protocol_id'] == clientId) return true;
    }
    return false;
  }

  /// Players a person can pick as output: available, enabled, shown, and not a member following another player.
  bool get selectable => usable && syncedTo == null;
}

class MaImage {
  const MaImage(this.json);

  final MaJson json;

  String get path => json['path'] as String;
  String get provider => json['provider'] as String? ?? 'builtin';
  bool get remotelyAccessible => json['remotely_accessible'] as bool? ?? false;

  /// The id under which the image proxy of Music Assistant serves the image.
  String? get proxyId => json['proxy_id'] as String?;

  /// A URL for the image: through the image proxy of Music Assistant when it sent a proxy id, otherwise the path itself when the server says it is reachable. [size] must be one the proxy accepts (80, 160, 256, 512 or 1024).
  Uri? url(Uri serverBase, {int size = 512}) {
    final id = proxyId;
    if (id != null) {
      return serverBase.replace(
        path: '${serverBase.path}/imageproxy/$id',
        queryParameters: {'size': '$size'},
      );
    }
    return remotelyAccessible ? Uri.tryParse(path) : null;
  }
}

class MaQueueItem {
  const MaQueueItem(this.json);

  final MaJson json;

  String get id => json['queue_item_id'] as String;
  String get name => json['name'] as String? ?? '';
  Duration get duration =>
      Duration(seconds: (json['duration'] as num?)?.round() ?? 0);
  MaJson? get mediaItem => json['media_item'] as MaJson?;
  MaImage? get image =>
      json['image'] == null ? null : MaImage(json['image'] as MaJson);

  /// `track`, `podcast_episode`, `audiobook`, `radio` and the like.
  String? get mediaType => mediaItem?['media_type'] as String?;

  /// What a radio station plays now, as Music Assistant reads it from the stream.
  MaJson? get _streamMetadata =>
      (json['streamdetails'] as MaJson?)?['stream_metadata'] as MaJson?;

  /// The song a radio station plays, else the name of the item.
  String get title => switch (_streamMetadata?['title']) {
    final String t when mediaType == 'radio' && t.isNotEmpty => t,
    _ => mediaItem?['name'] as String? ?? name,
  };

  /// The artists of a track, the podcast of an episode, the authors of an audiobook, or the artist a radio station plays now.
  String? get artist => switch (mediaType) {
    'podcast_episode' => _names([(mediaItem?['podcast'])]),
    'audiobook' => _names(mediaItem?['authors'] as List?),
    'radio' => _streamMetadata?['artist'] as String?,
    _ => _names(mediaItem?['artists'] as List?),
  };

  /// The album of a track, or the station of a radio stream that names its song.
  String? get album => switch (mediaType) {
    'radio' when _streamMetadata?['title'] is String =>
      mediaItem?['name'] as String?,
    _ => (mediaItem?['album'] as MaJson?)?['name'] as String?,
  };

  /// The year of the item, or of the album of a track.
  int? get year =>
      (mediaItem?['year'] as num?)?.toInt() ??
      ((mediaItem?['album'] as MaJson?)?['year'] as num?)?.toInt();

  /// The chapters of an audiobook or a podcast episode, in order, from the metadata of the item.
  List<({String name, Duration start})> get chapters {
    final metadata = mediaItem?['metadata'] as MaJson?;
    return [
      for (final c in (metadata?['chapters'] as List?) ?? const [])
        if (c case {'name': final String name, 'start': final num start})
          (name: name, start: Duration(milliseconds: (start * 1000).round())),
    ]..sort((a, b) => a.start.compareTo(b.start));
  }

  /// Names from a list of artists, authors or a podcast, which Music Assistant gives as objects with a name or as plain names.
  static String? _names(List? items) {
    final names = [
      for (final a in items ?? const [])
        if (a case {'name': final String n} when n.isNotEmpty)
          n
        else if (a case final String n when n.isNotEmpty)
          n,
    ];
    return names.isEmpty ? null : names.join(', ');
  }

  /// How Music Assistant streams the item, once it has started it: Music Assistant fills this in for the item that plays and those played before.
  MaStreamDetails? get streamDetails => switch (json['streamdetails']) {
    final MaJson d => MaStreamDetails(d),
    _ => null,
  };

  /// The ID of the track at the given provider instance, from the provider mappings of the media item.
  String? itemIdAt(String providerInstance) {
    for (final m in (mediaItem?['provider_mappings'] as List?) ?? const []) {
      final mapping = m as MaJson;
      if (mapping['provider_instance'] == providerInstance) {
        return mapping['item_id'] as String?;
      }
    }
    return null;
  }

  /// The Subsonic track ID of an item sent as a Subsonic `stream` URL, read from the `id` parameter of that URL.
  String? get streamId {
    final candidates = [
      mediaItem?['uri'],
      for (final m in (mediaItem?['provider_mappings'] as List?) ?? const [])
        (m as MaJson)['item_id'],
    ];
    for (final candidate in candidates.whereType<String>()) {
      final uri = Uri.tryParse(candidate);
      if (uri == null || !uri.path.contains('/rest/stream')) continue;
      final id = uri.queryParameters['id'];
      if (id != null && id.isNotEmpty) return id;
    }
    return null;
  }
}

class MaQueue {
  const MaQueue(this.json);

  final MaJson json;

  String get id => json['queue_id'] as String;
  bool get active => json['active'] as bool? ?? false;
  MaPlaybackState get state => _state(json['state']);
  int? get currentIndex => json['current_index'] as int?;
  int get itemCount => json['items'] as int? ?? 0;
  bool get shuffle => json['shuffle_enabled'] as bool? ?? false;

  /// Whether Music Assistant adds similar songs when the queue runs out; older servers call it Don't Stop the Music.
  bool get autoplay =>
      json['autoplay_enabled'] as bool? ??
      json['dont_stop_the_music_enabled'] as bool? ??
      false;
  MaRepeatMode get repeat =>
      MaRepeatMode.values.asNameMap()[json['repeat_mode']] ?? MaRepeatMode.off;
  MaQueueItem? get currentItem => json['current_item'] == null
      ? null
      : MaQueueItem(json['current_item'] as MaJson);
  double get elapsed => (json['elapsed_time'] as num?)?.toDouble() ?? 0;

  /// UTC timestamp in seconds of [elapsed].
  double get elapsedUpdatedAt =>
      (json['elapsed_time_last_updated'] as num?)?.toDouble() ?? 0;

  /// The position now, advanced from [elapsed] while playing.
  Duration position(DateTime now) {
    var seconds = elapsed;
    if (state == MaPlaybackState.playing && elapsedUpdatedAt > 0) {
      seconds += now.millisecondsSinceEpoch / 1000 - elapsedUpdatedAt;
    }
    return Duration(milliseconds: (seconds * 1000).round().clamp(0, 1 << 40));
  }
}

class MaProvider {
  const MaProvider(this.json);

  final MaJson json;

  String get instanceId => json['instance_id'] as String;
  String get domain => json['domain'] as String;
  String get name => json['name'] as String? ?? instanceId;
  bool get available => json['available'] as bool? ?? false;
}

/// An audio format as Music Assistant describes it.
class MaAudioFormat {
  const MaAudioFormat(this.json);

  final MaJson json;

  /// The container or codec, such as `flac`, `mp3` or `pcm_s16le`.
  String? get contentType => json['content_type'] as String?;
  int? get sampleRate => (json['sample_rate'] as num?)?.toInt();
  int? get bitDepth => (json['bit_depth'] as num?)?.toInt();
  int? get channels => (json['channels'] as num?)?.toInt();

  /// The bit rate in kbit/s, for lossy formats.
  int? get bitRate => (json['bit_rate'] as num?)?.toInt();
}

/// What a player does to the audio before it plays it: an equaliser and gains, set per player in Music Assistant.
class MaDspDetails {
  const MaDspDetails(this.json);

  final MaJson json;

  /// `enabled`, `disabled`, or `disabled_by_unsupported_group` when the player plays in a group that cannot apply it.
  String? get state => json['state'] as String?;
  bool get enabled => state == 'enabled';
  double get inputGain => (json['input_gain'] as num?)?.toDouble() ?? 0;
  double get outputGain => (json['output_gain'] as num?)?.toDouble() ?? 0;

  /// The types of the filters turned on, such as `parametric_eq` or `tone_control`.
  List<String> get filters => [
    for (final f in (json['filters'] as List?) ?? const [])
      if (f is MaJson && f['enabled'] != false && f['type'] is String)
        f['type'] as String,
  ];

  /// The format the player receives.
  MaAudioFormat? get outputFormat => switch (json['output_format']) {
    final MaJson f => MaAudioFormat(f),
    _ => null,
  };
}

/// How Music Assistant streams a queue item: the format it reads, the loudness it measured and the gain it applies, and the DSP of each player.
class MaStreamDetails {
  const MaStreamDetails(this.json);

  final MaJson json;

  /// The instance of the provider Music Assistant reads the item from.
  String? get provider => json['provider'] as String?;

  /// The format Music Assistant reads from the provider.
  MaAudioFormat? get audioFormat => switch (json['audio_format']) {
    final MaJson f => MaAudioFormat(f),
    _ => null,
  };

  /// The integrated loudness of the song, in LUFS, as Music Assistant measured it.
  double? get loudness => (json['loudness'] as num?)?.toDouble();

  /// The integrated loudness of the album, in LUFS.
  double? get albumLoudness => (json['loudness_album'] as num?)?.toDouble();
  bool get prefersAlbumLoudness =>
      json['prefer_album_loudness'] as bool? ?? false;

  /// The loudness the normalisation aims at, in LUFS.
  double? get targetLoudness => (json['target_loudness'] as num?)?.toDouble();

  /// `disabled`, `dynamic`, `measurement_only`, `fixed_gain`, `fallback_fixed_gain` or `fallback_dynamic`.
  String? get normalizationMode => json['volume_normalization_mode'] as String?;

  /// The DSP of [playerId], or null when Music Assistant reports none.
  MaDspDetails? dspFor(String playerId) => switch (json['dsp']) {
    final MaJson all => switch (all[playerId]) {
      final MaJson d => MaDspDetails(d),
      _ => null,
    },
    _ => null,
  };
}

/// The kinds of media item a search of Music Assistant returns, all of which `player_queues/play_media` plays: an artist, album, playlist, genre, podcast or audiobook as the items it holds, the others alone. [name] is the `media_type` of Music Assistant, and [results] the field of its search results.
enum MaMediaType {
  artist('artist', 'artists'),
  album('album', 'albums'),
  track('track', 'tracks'),
  playlist('playlist', 'playlists'),
  podcast('podcast', 'podcasts'),
  audiobook('audiobook', 'audiobooks'),
  radio('radio', 'radio'),
  genre('genre', 'genres'),
  soundEffect('sound_effect', 'sound_effects');

  const MaMediaType(this.wire, this.results);

  final String wire;
  final String results;

  static MaMediaType? fromWire(Object? value) {
    for (final t in values) {
      if (t.wire == value) return t;
    }
    return null;
  }
}

/// An item of any Music Assistant provider, as a search returns it: a full media item, or an item mapping when the provider gave less.
class MaMediaItem {
  const MaMediaItem(this.json);

  final MaJson json;

  /// What `player_queues/play_media` takes to play the item, such as `spotify--x://album/1`.
  String get uri => json['uri'] as String;
  String get name => json['name'] as String? ?? '';
  MaMediaType? get type => MaMediaType.fromWire(json['media_type']);

  /// The ID of the item at [provider], or in the library when [provider] is `library`.
  String? get itemId => json['item_id'] as String?;
  String? get provider => json['provider'] as String?;

  /// Whether the item holds others a page lists: the tracks of an album or playlist, the albums and songs of an artist, the episodes of a podcast or the chapters of an audiobook.
  bool get browsable => switch (type) {
    MaMediaType.album ||
    MaMediaType.playlist ||
    MaMediaType.artist ||
    MaMediaType.podcast ||
    MaMediaType.audiobook => true,
    _ => false,
  };

  Duration? get duration => switch (json['duration']) {
    final num d when d > 0 => Duration(milliseconds: (d * 1000).round()),
    _ => null,
  };

  int? get trackNumber => json['track_number'] as int?;
  int? get discNumber => json['disc_number'] as int?;
  int? get year => json['year'] as int?;

  /// The number of an episode in its podcast, when the publisher numbers them.
  int? get episodeNumber => json['episode_number'] as int?;

  /// Whether the person played the episode or audiobook to its end.
  bool get fullyPlayed => json['fully_played'] as bool? ?? false;

  /// Where the person stopped in the episode or audiobook, when they started it and did not finish.
  Duration? get resumePosition => switch (json['resume_position_ms']) {
    final int ms when ms > 0 && !fullyPlayed => Duration(milliseconds: ms),
    _ => null,
  };

  MaJson? get _metadata => json['metadata'] as MaJson?;

  /// The description as plain text. Podcast feeds often write it in HTML, whose tags and common entities are taken out.
  String? get description {
    final raw = _metadata?['description'];
    if (raw is! String) return null;
    final text = raw
        .replaceAll(RegExp(r'<br\s*/?>|</p>', caseSensitive: false), '\n')
        .replaceAll(RegExp(r'<[^>]*>'), '')
        .replaceAll('&nbsp;', ' ')
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'")
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&amp;', '&')
        .replaceAll(RegExp(r'\n{3,}'), '\n\n')
        .trim();
    return text.isEmpty ? null : text;
  }

  /// The URI of the first artist of an album or track, which opens its page.
  String? get artistUri => switch (json['artists']) {
    [final MaJson a, ...] => a['uri'] as String?,
    _ => null,
  };

  /// The owner of a playlist.
  String? get owner => switch (json['owner']) {
    final String o when o.isNotEmpty => o,
    _ => null,
  };

  DateTime? get releaseDate => switch (_metadata?['release_date']) {
    final String d => DateTime.tryParse(d),
    _ => null,
  };

  /// The chapters of an audiobook, in order. A search leaves them out; [MusicAssistantClient.item] has them.
  List<MaChapter> get chapters => [
    for (final c in (_metadata?['chapters'] as List?) ?? const [])
      if (c is MaJson && c['position'] is int) MaChapter(c),
  ]..sort((a, b) => a.position.compareTo(b.position));

  // An item is the same item wherever it was loaded, so the pages it opens and the data they load are keyed by its URI.
  @override
  bool operator ==(Object other) => other is MaMediaItem && other.uri == uri;

  @override
  int get hashCode => uri.hashCode;

  /// The artists of a track or album, or the authors of an audiobook, which may be names or artists.
  String? get artist {
    final names = [
      for (final a in (json['artists'] ?? json['authors']) as List? ?? const [])
        if (a is String)
          a
        else if (a is MaJson && a['name'] is String)
          a['name'] as String,
    ];
    return names.isEmpty ? null : names.join(', ');
  }

  String? get album => switch (json['album']) {
    final MaJson a => a['name'] as String?,
    _ => null,
  };

  String? get publisher => json['publisher'] as String?;

  /// The thumbnail: the `image` of an item mapping, the first thumb of a full item, or for a track without one the image of its album.
  MaImage? get image => _imageOf(json) ?? _imageOf(json['album']);

  static MaImage? _imageOf(Object? item) {
    if (item is! MaJson) return null;
    if (item['image'] case final MaJson image) return MaImage(image);
    final images = (item['metadata'] as MaJson?)?['images'] as List?;
    for (final i in images ?? const []) {
      if (i is MaJson && i['type'] == 'thumb' && i['path'] is String) {
        return MaImage(i);
      }
    }
    return null;
  }

  /// The provider instances that have the item: those of its provider mappings, or its own provider for an item mapping.
  Set<String> get providers {
    final mappings = json['provider_mappings'] as List?;
    if (mappings == null || mappings.isEmpty) {
      return {?json['provider'] as String?};
    }
    return {
      for (final m in mappings)
        if (m is MaJson && m['provider_instance'] is String)
          m['provider_instance'] as String,
    };
  }
}

/// A chapter of an audiobook. Field names follow `MediaItemChapter` of music_assistant_models.
class MaChapter {
  const MaChapter(this.json);

  final MaJson json;

  /// The number of the chapter, which `play_media` takes as `start_item` to start the book there.
  int get position => json['position'] as int;
  String get name => json['name'] as String? ?? '';
  Duration get start =>
      Duration(milliseconds: ((json['start'] as num? ?? 0) * 1000).round());
  Duration? get end => switch (json['end']) {
    final num e => Duration(milliseconds: (e * 1000).round()),
    _ => null,
  };
  Duration? get duration => end == null ? null : end! - start;
}

/// What the page of a Music Assistant item lists: the item as Music Assistant has it in full, and what it holds.
class MaContents {
  const MaContents(this.item, {this.albums = const [], this.tracks = const []});

  final MaMediaItem item;

  /// The albums of an artist.
  final List<MaMediaItem> albums;

  /// The tracks of an album or playlist, the songs of an artist, or the episodes of a podcast.
  final List<MaMediaItem> tracks;

  List<MaChapter> get chapters => item.chapters;
}

/// What `music/search` found, by kind, in the order of [MaMediaType]. The fields follow `SearchResults` of music_assistant_models.
class MaSearchResults {
  const MaSearchResults([this.byType = const {}]);

  factory MaSearchResults.fromJson(MaJson json) => MaSearchResults({
    for (final t in MaMediaType.values)
      t: [
        for (final i in (json[t.results] as List?) ?? const [])
          if (i is MaJson && i['uri'] is String) MaMediaItem(i),
      ],
  });

  final Map<MaMediaType, List<MaMediaItem>> byType;

  List<MaMediaItem> operator [](MaMediaType type) => byType[type] ?? const [];

  bool get isEmpty => byType.values.every((items) => items.isEmpty);

  /// Without the items that only [providerInstance] has. The Subsonic server of the app is usually also a provider of Music Assistant, and its items are already among the results of the app.
  MaSearchResults without(String? providerInstance) {
    if (providerInstance == null) return this;
    return MaSearchResults({
      for (final MapEntry(:key, :value) in byType.entries)
        key: [
          for (final i in value)
            if (i.providers.any((p) => p != providerInstance)) i,
        ],
    });
  }
}
