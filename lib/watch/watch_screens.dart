import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:watch_bridge/watch_bridge.dart' show AudioRepeat, AudioSnapshot;

import '../data/subsonic/models.dart';
import '../l10n/l10n.dart';
import 'watch_providers.dart';
import 'watch_speaker_screens.dart';
import 'watch_speakers.dart';
import 'watch_widgets.dart';

void _push(BuildContext context, Widget screen) =>
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => screen));

// ------------------------------------------------------------ sign-in

class WatchSignInScreen extends ConsumerStatefulWidget {
  const WatchSignInScreen({super.key});

  @override
  ConsumerState<WatchSignInScreen> createState() => _WatchSignInScreenState();
}

class _WatchSignInScreenState extends ConsumerState<WatchSignInScreen> {
  final _server = TextEditingController();
  final _username = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _server.dispose();
    _username.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _connect() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final error = await ref
        .read(watchSessionProvider.notifier)
        .signIn(
          server: _server.text,
          username: _username.text,
          password: _password.text,
        );
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = error;
    });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    Widget field(
      TextEditingController controller,
      String label, {
      bool obscure = false,
      TextInputType? keyboard,
    }) => Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: TextField(
        controller: controller,
        obscureText: obscure,
        keyboardType: keyboard,
        autocorrect: false,
        enableSuggestions: false,
        decoration: InputDecoration(
          labelText: label,
          isDense: true,
          border: const OutlineInputBorder(),
        ),
      ),
    );
    return WatchList(
      title: l10n.connectYourServer,
      children: [
        field(_server, l10n.serverAddress, keyboard: TextInputType.url),
        field(_username, l10n.username),
        field(_password, l10n.password, obscure: true),
        if (_error case final error?)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Text(error, style: TextStyle(color: scheme.error)),
          ),
        FilledButton(
          onPressed: _busy ? null : _connect,
          child: Text(_busy ? l10n.connecting : l10n.connect),
        ),
        // The iPhone app hands its server over (watchPhoneSyncProvider), which this screen then gives way to.
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(
            l10n.watchSignInOnPhone,
            textAlign: TextAlign.center,
            style: TextStyle(color: scheme.onSurfaceVariant),
          ),
        ),
      ],
    );
  }
}

// ------------------------------------------------------------ home

class WatchHomeScreen extends ConsumerWidget {
  const WatchHomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final track = ref.watch(watchNowPlayingProvider).value?.track;
    final scheme = Theme.of(context).colorScheme;
    Widget icon(IconData data) =>
        Icon(data, size: 20, color: scheme.onSurfaceVariant);
    Widget list(WatchAlbumList list, String title, IconData data) => WatchRow(
      title: title,
      leading: icon(data),
      onTap: () => _push(context, WatchAlbumsScreen(list: list, title: title)),
    );
    return WatchList(
      title: 'Puffer',
      children: [
        if (track != null)
          WatchRow(
            title: track.title,
            subtitle: track.artist,
            leading: WatchCover(coverId: track.coverArt),
            onTap: () => _push(context, const WatchNowPlayingScreen()),
          ),
        list(WatchAlbumList.recent, l10n.albumSourceRecent, Icons.history),
        list(
          WatchAlbumList.newest,
          l10n.albumSourceNewest,
          Icons.library_add_outlined,
        ),
        list(
          WatchAlbumList.starred,
          l10n.homeShelfStarred,
          Icons.favorite_border,
        ),
        WatchRow(
          title: l10n.playlists,
          // As in the library of the phone.
          leading: icon(Icons.queue_music),
          onTap: () => _push(context, const WatchPlaylistsScreen()),
        ),
        if (ref.watch(watchMaSessionProvider).value != null)
          WatchRow(
            title: l10n.watchSpeakers,
            leading: icon(Icons.speaker),
            onTap: () => _push(context, const WatchSpeakersScreen()),
          ),
      ],
    );
  }
}

// ------------------------------------------------------------ lists

class WatchAlbumsScreen extends ConsumerWidget {
  const WatchAlbumsScreen({super.key, required this.list, required this.title});

  final WatchAlbumList list;
  final String title;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return WatchList(
      title: title,
      children: watchAsyncRows(
        ref.watch(watchAlbumsProvider(list)),
        onRetry: () => ref.invalidate(watchAlbumsProvider(list)),
        builder: (albums) => [
          for (final album in albums)
            WatchRow(
              title: album.name,
              subtitle: album.artist,
              leading: WatchCover(coverId: album.coverArt),
              onTap: () => _push(
                context,
                WatchTracksScreen(title: album.name, album: album.id),
              ),
            ),
        ],
      ),
    );
  }
}

class WatchPlaylistsScreen extends ConsumerWidget {
  const WatchPlaylistsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return WatchList(
      title: l10n.playlists,
      children: watchAsyncRows(
        ref.watch(watchPlaylistsProvider),
        onRetry: () => ref.invalidate(watchPlaylistsProvider),
        builder: (playlists) => [
          for (final playlist in playlists)
            WatchRow(
              title: playlist.name,
              subtitle: '${playlist.songCount}',
              leading: WatchCover(coverId: playlist.coverArt),
              onTap: () => _push(
                context,
                WatchTracksScreen(title: playlist.name, playlist: playlist.id),
              ),
            ),
        ],
      ),
    );
  }
}

/// The songs of an album or a playlist, with Play and Shuffle above them.
class WatchTracksScreen extends ConsumerWidget {
  const WatchTracksScreen({
    super.key,
    required this.title,
    this.album,
    this.playlist,
  }) : assert((album == null) != (playlist == null));

  final String title;
  final String? album;
  final String? playlist;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = album != null
        ? watchAlbumTracksProvider(album!)
        : watchPlaylistTracksProvider(playlist!);
    final player = ref.read(watchPlayerProvider);
    void play(List<Track> tracks, {int start = 0, bool shuffle = false}) {
      player.playTracks(tracks, start: start, shuffle: shuffle);
      _push(context, const WatchNowPlayingScreen());
    }

    final speakers = ref.watch(watchMaSessionProvider).value != null;
    return WatchList(
      title: title,
      children: watchAsyncRows(
        ref.watch(provider),
        onRetry: () => ref.invalidate(provider),
        builder: (tracks) => [
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Row(
              children: [
                Expanded(
                  // Beside the speaker button, the word would not fit.
                  child: speakers
                      ? FilledButton(
                          onPressed: () => play(tracks),
                          child: Icon(
                            Icons.play_arrow,
                            semanticLabel: l10n.play,
                          ),
                        )
                      : FilledButton.icon(
                          onPressed: () => play(tracks),
                          icon: const Icon(Icons.play_arrow),
                          label: Text(l10n.play),
                        ),
                ),
                const SizedBox(width: 4),
                IconButton.filledTonal(
                  tooltip: l10n.shuffle,
                  onPressed: () => play(tracks, shuffle: true),
                  icon: const Icon(Icons.shuffle),
                ),
                if (speakers) ...[
                  const SizedBox(width: 4),
                  IconButton.filledTonal(
                    tooltip: l10n.watchPlayOnSpeaker,
                    onPressed: () => _push(
                      context,
                      WatchSpeakersScreen(play: WatchPlayRequest(tracks)),
                    ),
                    icon: const Icon(Icons.speaker),
                  ),
                ],
              ],
            ),
          ),
          if (album != null)
            if (ref.watch(watchAlbumProvider(album!)).value case Album(
              :final artist?,
              :final artistId?,
            ))
              WatchRow(
                title: artist,
                leading: Icon(
                  Icons.mic_none,
                  size: 20,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
                onTap: () => _push(
                  context,
                  WatchArtistScreen(id: artistId, name: artist),
                ),
              ),
          for (final (i, track) in tracks.indexed)
            WatchRow(
              title: track.title,
              subtitle: playlist != null ? track.artist : null,
              onTap: () => play(tracks, start: i),
            ),
        ],
      ),
    );
  }
}

/// The albums of an artist, newest first.
class WatchArtistScreen extends ConsumerWidget {
  const WatchArtistScreen({super.key, required this.id, required this.name});

  final String id;
  final String name;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return WatchList(
      title: name,
      children: watchAsyncRows(
        ref
            .watch(watchArtistProvider(id))
            .whenData(
              (artist) =>
                  [...artist.albums]
                    ..sort((a, b) => (b.year ?? 0).compareTo(a.year ?? 0)),
            ),
        onRetry: () => ref.invalidate(watchArtistProvider(id)),
        builder: (albums) => [
          for (final album in albums)
            WatchRow(
              title: album.name,
              subtitle: album.year?.toString(),
              leading: WatchCover(coverId: album.coverArt),
              onTap: () => _push(
                context,
                WatchTracksScreen(title: album.name, album: album.id),
              ),
            ),
        ],
      ),
    );
  }
}

// ------------------------------------------------------------ now playing

class WatchNowPlayingScreen extends ConsumerWidget {
  const WatchNowPlayingScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final nowPlaying = ref.watch(watchNowPlayingProvider).value;
    final track = nowPlaying?.track;
    final audio = nowPlaying?.audio;
    final player = ref.read(watchPlayerProvider);
    final padding = MediaQuery.paddingOf(context);
    final faint = scheme.onSurfaceVariant.withValues(alpha: 0.7);
    final repeat = nowPlaying?.repeat ?? AudioRepeat.off;
    final radioBlocked = repeat != AudioRepeat.off;
    final radioOn = nowPlaying?.radio ?? false;
    final shuffle = nowPlaying?.shuffle ?? false;
    final starred = track != null && nowPlaying!.isStarred(track);

    // The toolbar of the big player of the phone, in its order: queue, endless radio, shuffle, repeat, instant mix, and the heart of the song.
    Widget tool({
      required String tooltip,
      required IconData icon,
      required bool on,
      VoidCallback? onPressed,
    }) => IconButton(
      tooltip: tooltip,
      iconSize: 18,
      style: IconButton.styleFrom(
        fixedSize: const Size.square(30),
        minimumSize: const Size.square(30),
        padding: EdgeInsets.zero,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      color: on ? scheme.primary : faint,
      onPressed: onPressed,
      icon: Icon(icon),
    );

    return Scaffold(
      body: Padding(
        padding: EdgeInsets.fromLTRB(6, padding.top, 6, padding.bottom),
        child: Column(
          children: [
            // The cover and the title open the album, the artist the artist.
            GestureDetector(
              onTap: track?.albumId == null
                  ? null
                  : () => _push(
                      context,
                      WatchTracksScreen(
                        title: track!.album ?? track.title,
                        album: track.albumId,
                      ),
                    ),
              child: Column(
                children: [
                  WatchCover(coverId: track?.coverArt, extent: 56),
                  const SizedBox(height: 4),
                  Text(
                    track?.title ?? '',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall,
                  ),
                ],
              ),
            ),
            GestureDetector(
              onTap: track?.artistId == null
                  ? null
                  : () => _push(
                      context,
                      WatchArtistScreen(
                        id: track!.artistId!,
                        name: track.artist ?? '',
                      ),
                    ),
              child: Text(
                track?.artist ?? '',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
            if (audio?.error case final error?)
              Text(
                error,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(color: scheme.error),
              ),
            const Spacer(),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                IconButton(
                  tooltip: l10n.previous,
                  onPressed: track == null ? null : player.previous,
                  icon: const Icon(Icons.skip_previous_rounded),
                ),
                _PlayButton(audio: audio, onPressed: player.togglePlay),
                IconButton(
                  tooltip: l10n.next,
                  onPressed: nowPlaying?.hasNext ?? false ? player.next : null,
                  icon: const Icon(Icons.skip_next_rounded),
                ),
              ],
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                tool(
                  tooltip: l10n.queue,
                  icon: Icons.queue_music_rounded,
                  on: false,
                  onPressed: track == null
                      ? null
                      : () => _push(context, const WatchQueueScreen()),
                ),
                // Greyed out while repeat is on: a queue that repeats never runs out, so there is nothing to extend.
                tool(
                  tooltip: radioBlocked
                      ? l10n.endlessRadioOffWhileRepeat
                      : radioOn
                      ? l10n.endlessRadio2
                      : l10n.endlessRadioOff,
                  icon: Icons.all_inclusive,
                  on: radioOn && !radioBlocked,
                  onPressed: track == null || radioBlocked
                      ? null
                      : () => player.setRadio(!radioOn),
                ),
                tool(
                  tooltip: l10n.shuffle,
                  icon: Icons.shuffle,
                  on: shuffle,
                  onPressed: track == null
                      ? null
                      : () => player.setShuffle(!shuffle),
                ),
                tool(
                  tooltip: l10n.repeat,
                  icon: repeat == AudioRepeat.one
                      ? Icons.repeat_one
                      : Icons.repeat,
                  on: repeat != AudioRepeat.off,
                  onPressed: track == null
                      ? null
                      : () => player.setRepeat(switch (repeat) {
                          AudioRepeat.off => AudioRepeat.all,
                          AudioRepeat.all => AudioRepeat.one,
                          AudioRepeat.one => AudioRepeat.off,
                        }),
                ),
                tool(
                  tooltip: l10n.instantMix,
                  icon: Icons.radio,
                  on: false,
                  // The song plays on, and the mix follows it.
                  onPressed: track == null
                      ? null
                      : () async {
                          final messenger = ScaffoldMessenger.of(context);
                          if (!await player.instantMix()) {
                            messenger.showSnackBar(
                              SnackBar(
                                content: Text(l10n.serverFoundNoSimilarSongs),
                              ),
                            );
                          }
                        },
                ),
                tool(
                  tooltip: starred ? l10n.removeLibrary : l10n.addLibrary,
                  icon: starred ? Icons.favorite : Icons.favorite_border,
                  on: starred,
                  onPressed: track == null
                      ? null
                      : () => player.toggleStar(track),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// The queue: the song that plays is marked, and a tap plays another.
class WatchQueueScreen extends ConsumerWidget {
  const WatchQueueScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final nowPlaying = ref.watch(watchNowPlayingProvider).value;
    final queue = nowPlaying?.queue ?? const <Track>[];
    final index = nowPlaying?.audio.index ?? -1;
    final player = ref.read(watchPlayerProvider);
    return WatchList(
      title: l10n.queue,
      children: [
        for (final (i, track) in queue.indexed)
          WatchRow(
            title: track.title,
            subtitle: track.artist,
            leading: i == index
                ? SizedBox.square(
                    dimension: 32,
                    child: Icon(
                      Icons.graphic_eq,
                      size: 20,
                      color: scheme.primary,
                    ),
                  )
                : WatchCover(coverId: track.coverArt),
            onTap: () => player.skipTo(i),
          ),
      ],
    );
  }
}

class _PlayButton extends StatelessWidget {
  const _PlayButton({required this.audio, required this.onPressed});

  final AudioSnapshot? audio;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final playing = audio?.playing ?? false;
    final waiting = audio?.buffering ?? false;
    return SizedBox(
      width: 52,
      height: 52,
      child: Stack(
        alignment: Alignment.center,
        children: [
          if (waiting)
            const SizedBox.expand(child: CircularProgressIndicator()),
          IconButton.filled(
            tooltip: playing ? l10n.pause : l10n.play,
            onPressed: onPressed,
            icon: Icon(
              playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
            ),
          ),
        ],
      ),
    );
  }
}
