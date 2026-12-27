import 'dart:convert';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:watch_bridge/watch_bridge.dart';

import '../core/secret_store.dart';
import '../data/subsonic/models.dart';
import '../data/subsonic/subsonic_client.dart';
import '../l10n/l10n.dart';
import 'companion_link.dart';
import 'watch_player.dart';
import 'watch_speakers.dart';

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

/// WatchConnectivity on the watch, null elsewhere.
final watchCompanionLinkProvider = Provider<CompanionLink?>((ref) => null);

// ------------------------------------------------------------ session

const watchCredentialsKey = 'credentials';

/// Marks stored credentials the iPhone handed over, which the iPhone may replace.
const _fromPhoneKey = 'fromPhone';

/// The server the watch is signed in to, null before sign-in.
final watchSessionProvider =
    AsyncNotifierProvider<WatchSessionNotifier, ServerCredentials?>(
      WatchSessionNotifier.new,
    );

class WatchSessionNotifier extends AsyncNotifier<ServerCredentials?> {
  /// Whether the server came from the iPhone rather than from the sign-in screen of the watch.
  bool _fromPhone = false;

  @override
  Future<ServerCredentials?> build() async {
    final raw = await ref
        .read(watchSecretStoreProvider)
        .read(key: watchCredentialsKey);
    if (raw == null) return null;
    try {
      final json = jsonDecode(raw) as Map<String, dynamic>;
      _fromPhone = json[_fromPhoneKey] == true;
      return ServerCredentials.fromJson(json);
    } on Object {
      return null;
    }
  }

  Future<void> _store(
    ServerCredentials credentials, {
    required bool fromPhone,
  }) async {
    await ref
        .read(watchSecretStoreProvider)
        .write(
          key: watchCredentialsKey,
          value: jsonEncode({
            ...credentials.toJson(),
            if (fromPhone) _fromPhoneKey: true,
          }),
        );
    _fromPhone = fromPhone;
    state = AsyncData(credentials);
  }

  /// Takes the server the iPhone handed over, when the watch is signed out or its server came from the iPhone too. A server someone signed in to on the watch stays until they sign out. The iPhone signed in already, so the watch does not ask the server first.
  Future<void> adoptFromPhone(ServerCredentials? phone) async {
    if (phone == null) return;
    final current = await future;
    if (current != null && !_fromPhone) return;
    if (sameServer(current, phone)) return;
    if (current != null) ref.read(watchPlayerProvider).stop();
    await _store(phone, fromPhone: true);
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
    await _store(credentials, fromPhone: false);
    return null;
  }

  Future<void> signOut() async {
    ref.read(watchPlayerProvider).stop();
    await ref.read(watchSecretStoreProvider).delete(key: watchCredentialsKey);
    _fromPhone = false;
    state = const AsyncData(null);
  }
}

/// Signs the watch in with the server of the iPhone: the one the iPhone shared last, at start-up, then each one it shares while the app runs. The watch app keeps it alive.
final watchPhoneSyncProvider = Provider<void>((ref) {
  final link = ref.watch(watchCompanionLinkProvider);
  if (link == null) return;
  final session = ref.read(watchSessionProvider.notifier);
  final musicAssistant = ref.read(watchMaSessionProvider.notifier);
  Future<void> adopt(Map<String, Object?>? context) async {
    try {
      await session.adoptFromPhone(serverFromContext(context));
      await musicAssistant.adoptFromPhone(musicAssistantFromContext(context));
    } on Object catch (e) {
      // Only the type of the error, whose text could hold the token.
      debugPrint('Could not take the server of the iPhone: ${e.runtimeType}');
    }
  }

  final contexts = link.contexts.listen(adopt);
  ref.onDispose(contexts.cancel);
  link.received().then(adopt, onError: (Object _) {});
});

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
