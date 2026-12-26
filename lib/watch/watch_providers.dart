import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:watch_bridge/watch_bridge.dart';

import '../core/secret_store.dart';
import '../data/subsonic/models.dart';
import '../data/subsonic/subsonic_client.dart';
import '../l10n/l10n.dart';
import 'watch_player.dart';

// ------------------------------------------------------------ overridden in main_watch.dart

/// URLSession on the watch, a plain client elsewhere.
final watchHttpClientProvider = Provider<http.Client>(
  (ref) => throw UnimplementedError(),
);

/// The AVQueuePlayer on the watch, a silent player elsewhere.
final watchAudioProvider = Provider<AudioBackend>(
  (ref) => throw UnimplementedError(),
);

final watchSecretStoreProvider = Provider<SecretStore>(
  (ref) => const KeychainSecretStore(),
);

// ------------------------------------------------------------ session

const watchCredentialsKey = 'credentials';

/// The server the watch is signed in to, null before sign-in.
final watchSessionProvider =
    AsyncNotifierProvider<WatchSessionNotifier, ServerCredentials?>(
      WatchSessionNotifier.new,
    );

class WatchSessionNotifier extends AsyncNotifier<ServerCredentials?> {
  @override
  Future<ServerCredentials?> build() async {
    final raw = await ref
        .read(watchSecretStoreProvider)
        .read(key: watchCredentialsKey);
    if (raw == null) return null;
    try {
      return ServerCredentials.fromJson(
        jsonDecode(raw) as Map<String, dynamic>,
      );
    } on Object {
      return null;
    }
  }

  /// Signs in after the server answered with these credentials. Returns why it failed, or null.
  Future<String?> signIn({
    required String server,
    required String username,
    required String password,
  }) async {
    final credentials = ServerCredentials.fromPassword(
      baseUrl: server,
      username: username.trim(),
      password: password,
    );
    final client = SubsonicClient(
      credentials,
      httpClient: ref.read(watchHttpClientProvider),
    );
    try {
      await client.ping();
    } on SubsonicException catch (e) {
      return e.code == 40 ? l10n.wrongUsernamePassword2 : e.message;
    } on Object catch (e) {
      return l10n.cannotReachServer('$e');
    }
    await ref
        .read(watchSecretStoreProvider)
        .write(
          key: watchCredentialsKey,
          value: jsonEncode(credentials.toJson()),
        );
    state = AsyncData(credentials);
    return null;
  }

  Future<void> signOut() async {
    ref.read(watchPlayerProvider).stop();
    await ref.read(watchSecretStoreProvider).delete(key: watchCredentialsKey);
    state = const AsyncData(null);
  }
}

/// The client of the signed-in server.
final watchClientProvider = Provider<SubsonicClient?>((ref) {
  final credentials = ref.watch(watchSessionProvider).value;
  if (credentials == null) return null;
  return SubsonicClient(
    credentials,
    httpClient: ref.watch(watchHttpClientProvider),
  );
});

SubsonicClient _requireClient(Ref ref) =>
    ref.watch(watchClientProvider) ?? (throw StateError('Not signed in'));

// ------------------------------------------------------------ playback

final watchPlayerProvider = Provider<WatchPlayer>((ref) {
  final player = WatchPlayer(
    audio: ref.watch(watchAudioProvider),
    client: () =>
        ref.read(watchClientProvider) ?? (throw StateError('Not signed in')),
  );
  ref.onDispose(player.dispose);
  return player;
});

final watchNowPlayingProvider = StreamProvider<WatchNowPlaying>((ref) async* {
  final player = ref.watch(watchPlayerProvider);
  yield player.current;
  yield* player.changes;
});

// ------------------------------------------------------------ library

/// The lists of albums the watch offers, by their `getAlbumList2` type.
enum WatchAlbumList { recent, newest, starred }

/// How many albums a list shows; a watch is no place to page through a library.
const watchAlbumListSize = 40;

final watchAlbumsProvider = FutureProvider.autoDispose
    .family<List<Album>, WatchAlbumList>(
      (ref, list) =>
          _requireClient(ref).getAlbumList(list.name, size: watchAlbumListSize),
    );

final watchPlaylistsProvider = FutureProvider.autoDispose<List<Playlist>>(
  (ref) => _requireClient(ref).getPlaylists(),
);

final watchAlbumTracksProvider = FutureProvider.autoDispose
    .family<List<Track>, String>(
      (ref, id) async => (await _requireClient(ref).getAlbum(id)).songs,
    );

final watchPlaylistTracksProvider = FutureProvider.autoDispose
    .family<List<Track>, String>(
      (ref, id) async => (await _requireClient(ref).getPlaylist(id)).entries,
    );
