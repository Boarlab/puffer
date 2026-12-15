import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/playback_providers.dart';
import '../../data/music_assistant/ma_client.dart';
import '../../data/music_assistant/ma_models.dart';
import '../../l10n/l10n.dart';
import '../../ui/theme.dart';
import '../../ui/widgets/backdrop.dart';
import '../../ui/widgets/shimmer.dart';
import '../../ui/widgets/tiles.dart';
import '../collection/artist_page.dart' show Biography;
import '../collection/collection_header.dart';
import 'ma_tiles.dart';

/// The Music Assistant item at a URI with what it holds, loaded when its page opens.
final maContentsProvider = FutureProvider.autoDispose
    .family<MaContents, String>((ref, uri) async {
      final client = ref.watch(maClientProvider);
      if (client == null) {
        throw MaException(0, l10n.notConnectedMusicAssistant);
      }
      return client.contents(uri);
    });

/// The page of an album, playlist, artist, podcast or audiobook of a Music Assistant provider, laid out as the pages of the library. Everything on it plays on the Music Assistant player.
class MaItemPage extends ConsumerWidget {
  const MaItemPage(this.uri, {super.key});

  final String uri;

  @override
  Widget build(BuildContext context, WidgetRef ref) => ref
      .watch(maContentsProvider(uri))
      .when(
        loading: () => const CollectionPlaceholder(body: ListPlaceholder()),
        error: (e, _) => CollectionPlaceholder(
          body: MessageView(
            '$e',
            onRetry: () => ref.invalidate(maContentsProvider(uri)),
          ),
        ),
        data: (contents) => _MaItemView(contents),
      );
}

class _MaItemView extends ConsumerWidget {
  const _MaItemView(this.contents);

  final MaContents contents;

  MaMediaItem get item => contents.item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final client = ref.watch(maClientProvider);
    final imageUrl = client == null
        ? null
        : item.image?.url(client.baseUrl, size: 512);
    final type = item.type;
    final tracks = contents.tracks;
    final total = tracks.fold(
      Duration.zero,
      (sum, t) => sum + (t.duration ?? Duration.zero),
    );
    final details = switch (type) {
      MaMediaType.album => [
        if (item.year case final year?) '$year',
        l10n.songCount(tracks.length),
        if (total > Duration.zero) formatDuration(total),
      ],
      MaMediaType.playlist => [
        l10n.songCount(tracks.length),
        if (total > Duration.zero) formatDuration(total),
      ],
      MaMediaType.podcast => [l10n.episodeCount(tracks.length)],
      MaMediaType.audiobook => [
        if (contents.chapters.isNotEmpty)
          l10n.chapterCount(contents.chapters.length),
        if (item.duration case final d?) formatDuration(d),
      ],
      _ => const <String>[],
    };
    final artistUri = item.artistUri;
    // A book or a podcast is not shuffled.
    final shuffles =
        type != MaMediaType.podcast && type != MaMediaType.audiobook;
    final resumes = item.resumePosition != null;
    final controls = Row(
      children: [
        const Spacer(),
        if (shuffles) ...[
          IconButton.filledTonal(
            iconSize: 26,
            tooltip: l10n.shuffle,
            onPressed: () => playOnMusicAssistant(ref, item.uri, shuffle: true),
            icon: const Icon(Icons.shuffle),
          ),
          const SizedBox(width: 12),
        ],
        IconButton.filled(
          iconSize: 34,
          tooltip: resumes ? l10n.resume : l10n.play,
          onPressed: () => playOnMusicAssistant(
            ref,
            item.uri,
            shuffle: shuffles ? false : null,
          ),
          icon: const Icon(Icons.play_arrow_rounded),
        ),
      ],
    );
    return Backdrop(
      imageUrl: imageUrl,
      top: 0.25,
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: CollectionView(
          coverArt: null,
          imageUrl: imageUrl,
          circular: type == MaMediaType.artist,
          title: item.name,
          subtitle: switch (type) {
            MaMediaType.podcast => item.publisher,
            MaMediaType.playlist => item.owner,
            _ => item.artist,
          },
          onSubtitleTap: type == MaMediaType.album && artistUri != null
              ? () => context.push(maItemPath(artistUri))
              : null,
          details: details.isEmpty ? null : details.join(' · '),
          controls: controls,
          slivers: [
            if (item.description case final text?)
              SliverToBoxAdapter(child: Biography(text)),
            ..._list(context, type),
          ],
        ),
      ),
    );
  }

  List<Widget> _list(BuildContext context, MaMediaType? type) {
    final tracks = contents.tracks;
    switch (type) {
      case MaMediaType.artist:
        return [
          if (tracks.isNotEmpty) ...[
            SliverToBoxAdapter(child: MaHeading(l10n.topSongs)),
            SliverList.list(
              children: [for (final t in tracks) _TrackRow(t, artwork: true)],
            ),
          ],
          if (contents.albums.isNotEmpty) ...[
            SliverToBoxAdapter(child: MaHeading(l10n.librarySectionAlbums)),
            SliverList.list(
              children: [for (final a in contents.albums) MaMediaTile(a)],
            ),
          ],
        ];
      case MaMediaType.podcast:
        return [
          if (tracks.isNotEmpty)
            SliverToBoxAdapter(child: MaHeading(l10n.episodes)),
          SliverList.builder(
            itemCount: tracks.length,
            itemBuilder: (_, i) => _EpisodeRow(tracks[i], podcast: item),
          ),
        ];
      case MaMediaType.audiobook:
        final chapters = contents.chapters;
        return [
          if (chapters.isNotEmpty)
            SliverToBoxAdapter(child: MaHeading(l10n.chapters)),
          SliverList.builder(
            itemCount: chapters.length,
            itemBuilder: (_, i) => _ChapterRow(chapters[i], book: item),
          ),
        ];
      default:
        // An album numbers its tracks; a playlist shows the cover of each.
        final album = type == MaMediaType.album;
        return [
          SliverList.builder(
            itemCount: tracks.length,
            itemBuilder: (_, i) => _TrackRow(
              tracks[i],
              container: item,
              artwork: !album,
              number: album ? tracks[i].trackNumber ?? i + 1 : null,
            ),
          ),
        ];
    }
  }
}

/// A track. A tap plays its album or playlist from it, or the track alone on the page of an artist.
class _TrackRow extends ConsumerWidget {
  const _TrackRow(
    this.track, {
    this.container,
    this.artwork = false,
    this.number,
  });

  final MaMediaItem track;
  final MaMediaItem? container;
  final bool artwork;
  final int? number;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final duration = track.duration;
    return CompactRow(
      minHeight: artwork ? 44 : 36,
      verticalPadding: artwork ? 4 : 6,
      leading: artwork
          ? MaThumbnail(track, size: 44)
          : number == null
          ? null
          : SizedBox(
              width: 28,
              child: Text(
                '$number',
                textAlign: TextAlign.center,
                style: TextStyle(color: context.muted),
              ),
            ),
      title: Text(track.name, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: track.artist == null
          ? null
          : Text(
              track.artist!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: context.muted),
            ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (duration != null)
            Text(
              formatDuration(duration),
              style: TextStyle(color: context.muted),
            ),
          MaQueueMenu(track.uri),
        ],
      ),
      onTap: () => container == null
          ? playOnMusicAssistant(ref, track.uri)
          : playOnMusicAssistant(ref, container!.uri, startItem: track.uri),
    );
  }
}

/// An episode, with its date, its length and how far the person got. A tap plays the podcast from it.
class _EpisodeRow extends ConsumerWidget {
  const _EpisodeRow(this.episode, {required this.podcast});

  final MaMediaItem episode;
  final MaMediaItem podcast;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final date = episode.releaseDate;
    final duration = episode.duration;
    final resume = episode.resumePosition;
    final state = episode.fullyPlayed
        ? l10n.playedToEnd
        : resume != null && duration != null && duration > resume
        ? l10n.timeLeft(_minutes(duration - resume))
        : duration == null
        ? null
        : _minutes(duration);
    final line = [
      if (date != null)
        DateFormat.yMMMd(Localizations.localeOf(context).toLanguageTag())
            .format(date.toLocal()),
      ?state,
    ].join(' · ');
    return ListTile(
      title: Text(
        episode.name,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: episode.fullyPlayed ? TextStyle(color: context.muted) : null,
      ),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (line.isNotEmpty) Text(line),
          if (resume != null && duration != null && duration > Duration.zero)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: LinearProgressIndicator(
                value: resume.inMilliseconds / duration.inMilliseconds,
                minHeight: 3,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
        ],
      ),
      trailing: MaQueueMenu(episode.uri),
      onTap: () =>
          playOnMusicAssistant(ref, podcast.uri, startItem: episode.uri),
    );
  }
}

/// A chapter of an audiobook. A tap plays the book from it.
class _ChapterRow extends ConsumerWidget {
  const _ChapterRow(this.chapter, {required this.book});

  final MaChapter chapter;
  final MaMediaItem book;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final duration = chapter.duration;
    return CompactRow(
      minHeight: 36,
      verticalPadding: 6,
      leading: SizedBox(
        width: 28,
        child: Text(
          '${chapter.position}',
          textAlign: TextAlign.center,
          style: TextStyle(color: context.muted),
        ),
      ),
      title: Text(chapter.name, maxLines: 1, overflow: TextOverflow.ellipsis),
      trailing: duration == null
          ? const SizedBox.shrink()
          : Padding(
              padding: const EdgeInsets.only(right: 16),
              child: Text(
                formatDuration(duration),
                style: TextStyle(color: context.muted),
              ),
            ),
      onTap: () =>
          playOnMusicAssistant(ref, book.uri, startItem: '${chapter.position}'),
    );
  }
}

/// A length in whole minutes, at least one, as podcast apps show it.
String _minutes(Duration d) => l10n.minutes(d.inMinutes < 1 ? 1 : d.inMinutes);
