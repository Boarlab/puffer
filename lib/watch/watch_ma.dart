import 'dart:convert';

import 'package:http/http.dart' as http;

import '../data/music_assistant/ma_models.dart';
import '../data/subsonic/models.dart';
import '../data/subsonic/subsonic_client.dart';

/// The Music Assistant server the iPhone handed over: its address, a long-lived token, and the instance of its OpenSubsonic provider for the Subsonic server of the watch, when it has one.
class WatchMaCredentials {
  const WatchMaCredentials({
    required this.baseUrl,
    required this.token,
    this.subsonicInstance,
  });

  final Uri baseUrl;
  final String token;

  /// Songs go to Music Assistant as `<instance>://track/<id>` with it, as Subsonic stream URLs without it.
  final String? subsonicInstance;

  Map<String, Object?> toJson() => {
    'baseUrl': '$baseUrl',
    'token': token,
    'subsonicInstance': ?subsonicInstance,
  };

  static WatchMaCredentials? fromJson(Object? json) {
    if (json is! Map) return null;
    final base = json['baseUrl'];
    final token = json['token'];
    final instance = json['subsonicInstance'];
    if (base is! String || token is! String) return null;
    final uri = Uri.tryParse(base);
    if (uri == null) return null;
    return WatchMaCredentials(
      baseUrl: uri,
      token: token,
      subsonicInstance: instance is String ? instance : null,
    );
  }
}

class WatchMaException implements Exception {
  const WatchMaException(this.message, {this.status});

  final String message;
  final int? status;

  @override
  String toString() => message;
}

/// Music Assistant over its HTTP API (`POST /api`), which takes the commands of the WebSocket API. A watch may open a WebSocket only while it plays audio itself, so the watch asks for the state it shows instead of receiving events.
class WatchMaClient {
  WatchMaClient(this.credentials, this._http);

  final WatchMaCredentials credentials;
  final http.Client _http;
  int _nextId = 0;

  Uri get baseUrl => credentials.baseUrl;

  /// Sends [command] and returns its result. Loading media makes Music Assistant resolve every item first, so it answers late.
  Future<Object?> command(String command, [MaJson args = const {}]) async {
    final base = credentials.baseUrl;
    final response = await _http
        .post(
          base.replace(path: '${base.path}/api'),
          headers: {
            'Authorization': 'Bearer ${credentials.token}',
            'Content-Type': 'application/json',
          },
          body: jsonEncode({
            'message_id': 'watch-${++_nextId}',
            'command': command,
            'args': args,
          }),
        )
        .timeout(
          command == 'player_queues/play_media'
              ? const Duration(minutes: 2)
              : const Duration(seconds: 30),
        );
    final body = response.body;
    if (response.statusCode != 200) {
      // An error answer is {"message_id", "error_code", "details"}; a plain-text one comes from the web server.
      String? details;
      try {
        details = (jsonDecode(body) as Map)['details'] as String?;
      } on Object {
        details = null;
      }
      throw WatchMaException(
        details ?? 'Music Assistant: HTTP ${response.statusCode}',
        status: response.statusCode,
      );
    }
    return body.isEmpty ? null : jsonDecode(body);
  }

  /// The players a person can choose, by name.
  Future<List<MaPlayer>> players() async {
    final list = await command('players/all') as List? ?? const [];
    return [for (final json in list.cast<MaJson>()) MaPlayer(json)]
        .where((p) => p.selectable)
        .toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  }

  Future<MaPlayer?> player(String id) async =>
      switch (await command('players/get', {'player_id': id})) {
        final MaJson json => MaPlayer(json),
        _ => null,
      };

  /// The queue of player [id]; a player that plays from another source has none.
  Future<MaQueue?> queue(String id) async {
    try {
      return switch (await command('player_queues/get', {'queue_id': id})) {
        final MaJson json => MaQueue(json),
        _ => null,
      };
    } on WatchMaException {
      return null;
    }
  }

  /// Pauses or resumes [player]: through its queue when it has one, which also resumes a queue that went idle.
  Future<void> playPause(MaPlayer player, MaQueue? queue) => queue == null
      ? command('players/cmd/play_pause', {'player_id': player.id})
      : command('player_queues/play_pause', {'queue_id': queue.id});

  Future<void> next(String queueId) =>
      command('player_queues/next', {'queue_id': queueId});

  Future<void> previous(String queueId) =>
      command('player_queues/previous', {'queue_id': queueId});

  /// Sets the volume of [player] from 0 to 100, of every member when it leads a group. A volume above 0 unmutes the player.
  Future<void> setVolume(MaPlayer player, int volume) async {
    await command(
      player.isGroup ? 'players/cmd/group_volume' : 'players/cmd/volume_set',
      {'player_id': player.id, 'volume_level': volume},
    );
    if (volume > 0 && player.muted) {
      await command('players/cmd/volume_mute', {
        'player_id': player.id,
        'muted': false,
      });
    }
  }

  /// Plays [tracks] on the queue [queueId] from [index], as the phone does: Music Assistant applies a start item only to what it expands itself, so a start past the first song fills the queue with `add`, which never starts it, and plays that song.
  Future<void> playTracks(
    String queueId,
    List<Track> tracks, {
    required SubsonicClient subsonic,
    int index = 0,
    bool shuffle = false,
  }) async {
    if (tracks.isEmpty) return;
    final instance = credentials.subsonicInstance;
    final media = [
      for (final t in tracks)
        instance != null
            ? '$instance://track/${t.id}'
            : '${subsonic.streamUri(t.id)}',
    ];
    final start = index.clamp(0, tracks.length - 1);
    Future<void> queueCommand(String name, MaJson args) =>
        command('player_queues/$name', {'queue_id': queueId, ...args});
    if (start == 0 || shuffle) {
      await queueCommand('play_media', {
        'media': media,
        'option': 'replace',
        'shuffle': shuffle,
      });
      return;
    }
    await queueCommand('clear', const {});
    await queueCommand('play_media', {
      'media': media,
      'option': 'add',
      'shuffle': false,
    });
    await queueCommand('play_index', {'index': start});
  }
}

/// What a player shows on the watch: its queue's song when it has a queue, else what Music Assistant reports it plays from another source.
extension WatchMaPlayerMedia on MaPlayer {
  MaJson? get _media => this.json['current_media'] as MaJson?;

  String? get mediaTitle => _media?['title'] as String?;
  String? get mediaArtist => _media?['artist'] as String?;

  Uri? mediaImage(Uri base) {
    final url = _media?['image_url'];
    if (url is! String || url.isEmpty) return null;
    final uri = Uri.tryParse(url);
    if (uri == null) return null;
    return uri.hasScheme ? uri : base.resolveUri(uri);
  }
}
