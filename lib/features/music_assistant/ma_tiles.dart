import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/app_player_providers.dart';
import '../../app/playback_providers.dart';
import '../../data/music_assistant/ma_models.dart';
import '../../l10n/l10n.dart';
import '../../playback/ma_playback_controller.dart';
import '../../ui/messages.dart';
import '../../ui/theme.dart';
import '../now_playing/now_playing_below.dart';

/// The path of the page of the Music Assistant item at [uri].
String maItemPath(String uri) =>
    Uri(path: '/ma-item', queryParameters: {'uri': uri}).toString();

/// Plays [uri] on the Music Assistant player the app plays on, as [MusicAssistantPlaybackController.playUri] does. Playing on this device, the app plays it on the phone as a speaker of Music Assistant ([ownMaPlayerProvider]), or else on the player of the app ([AppPlayerStarter]); when neither comes up, it says so.
Future<void> playOnMusicAssistant(
  WidgetRef ref,
  String uri, {
  MaPlayOption option = MaPlayOption.replace,
  String? startItem,
  bool? shuffle,
}) async {
  try {
    var controller = ref.read(playbackControllerProvider);
    if (controller is! MusicAssistantPlaybackController) {
      // The phone as a speaker, when Music Assistant lists it, or else the player of the app, which connects for this.
      final own =
          ref.read(ownMaPlayerProvider) ??
          (ref.read(maClientProvider) == null
              ? null
              : await ref.read(appPlayerStarterProvider).start());
      if (own == null) {
        showMessage(l10n.pickMusicAssistantPlayer);
        return;
      }
      await _playHereThrough(ref, own, replace: option == MaPlayOption.replace);
      controller = ref.read(playbackControllerProvider);
      if (controller is! MusicAssistantPlaybackController) return;
    }
    await controller.playUri(
      uri,
      option: option,
      startItem: startItem,
      shuffle: shuffle,
    );
    if (option == MaPlayOption.add) showMessage(l10n.addedQueue);
  } on Exception catch (e) {
    showMessage('$e');
  }
}

/// Makes [own], the phone as a speaker, the output. In place of the queue of this device, which [replace] would drop, the queue stops; otherwise it moves to the speaker, so the item goes after it. A speaker that follows another leaves its group first, as a pick in the Play on sheet does.
Future<void> _playHereThrough(
  WidgetRef ref,
  MaPlayer own, {
  required bool replace,
}) async {
  if (own.syncedTo != null) {
    await ref.read(maClientProvider)?.command('players/cmd/ungroup', {
      'player_id': own.id,
    });
  }
  if (replace) {
    await ref.read(playbackControllerProvider).stop();
    ref.read(outputProvider.notifier).select(own.id);
  } else {
    await ref.read(outputSwitcherProvider).switchTo(own.id);
  }
}

/// The menu of an item that plays on its own: play it next or add it to the queue.
class MaQueueMenu extends ConsumerWidget {
  const MaQueueMenu(this.uri, {super.key});

  final String uri;

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      PopupMenuButton<MaPlayOption>(
        icon: Icon(Icons.more_vert, color: context.faint),
        onSelected: (option) => playOnMusicAssistant(ref, uri, option: option),
        itemBuilder: (_) => [
          PopupMenuItem(value: MaPlayOption.next, child: Text(l10n.playNext)),
          PopupMenuItem(value: MaPlayOption.add, child: Text(l10n.addQueue)),
        ],
      );
}

/// The thumbnail of [item], round for an artist.
class MaThumbnail extends ConsumerWidget {
  const MaThumbnail(this.item, {super.key, this.size = 56});

  final MaMediaItem item;
  final double size;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final client = ref.watch(maClientProvider);
    final round = item.type == MaMediaType.artist;
    final art = NowPlayingArtwork(
      null,
      client == null ? null : item.image?.url(client.baseUrl, size: 160),
      size: size,
      radius: round ? 0 : 4,
    );
    return round ? ClipOval(child: art) : art;
  }
}

/// An item of a Music Assistant provider. A tap opens the page of an album, playlist, artist, podcast or audiobook, and plays anything else on the player in place of the queue; the menu plays it next or adds it to the queue.
class MaMediaTile extends ConsumerWidget {
  const MaMediaTile(this.item, {super.key});

  final MaMediaItem item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final subtitle = switch (item.type) {
      MaMediaType.track => [?item.artist, ?item.album].join(' · '),
      MaMediaType.album || MaMediaType.audiobook => item.artist,
      MaMediaType.podcast => item.publisher,
      _ => null,
    };
    return ListTile(
      leading: MaThumbnail(item),
      title: Text(item.name, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: subtitle == null || subtitle.isEmpty
          ? null
          : Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis),
      trailing: MaQueueMenu(item.uri),
      onTap: item.browsable
          ? () => context.push(maItemPath(item.uri))
          : () => playOnMusicAssistant(ref, item.uri),
    );
  }
}

class MaHeading extends StatelessWidget {
  const MaHeading(this.text, {super.key, this.large = false});

  final String text;
  final bool large;

  @override
  Widget build(BuildContext context) {
    final styles = Theme.of(context).textTheme;
    return Padding(
      padding: EdgeInsets.fromLTRB(16, large ? 32 : 20, 16, 8),
      child: Text(
        text,
        style: large ? styles.headlineSmall : styles.titleLarge,
      ),
    );
  }
}
