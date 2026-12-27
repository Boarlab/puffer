import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../data/music_assistant/ma_models.dart';
import '../data/subsonic/models.dart';
import '../l10n/l10n.dart';
import 'watch_ma.dart';
import 'watch_speakers.dart';
import 'watch_widgets.dart';

/// Songs to play on the speaker a person picks.
class WatchPlayRequest {
  const WatchPlayRequest(this.tracks, {this.index = 0, this.shuffle = false});

  final List<Track> tracks;
  final int index;
  final bool shuffle;
}

/// The speakers of Music Assistant. With [play], picking one plays those songs on it.
class WatchSpeakersScreen extends ConsumerWidget {
  const WatchSpeakersScreen({super.key, this.play});

  final WatchPlayRequest? play;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final base = ref.watch(watchMaClientProvider)?.baseUrl;
    return WatchList(
      title: play != null ? l10n.watchPlayOnSpeaker : l10n.watchSpeakers,
      children: watchAsyncRows(
        ref.watch(watchSpeakersProvider),
        onRetry: () => ref.invalidate(watchSpeakersProvider),
        builder: (players) => [
          for (final player in players)
            WatchRow(
              title: player.name,
              subtitle: player.state == MaPlaybackState.playing
                  ? player.mediaTitle
                  : null,
              leading: base == null
                  ? null
                  : WatchCover(
                      coverId: null,
                      imageUrl: player.mediaImage(base),
                    ),
              onTap: () {
                final route = MaterialPageRoute<void>(
                  builder: (_) => WatchSpeakerScreen(
                    playerId: player.id,
                    name: player.name,
                    play: play,
                  ),
                );
                // Picked to play on, the speaker takes the place of the list.
                play != null
                    ? Navigator.of(context).pushReplacement(route)
                    : Navigator.of(context).push(route);
              },
            ),
        ],
      ),
    );
  }
}

/// What plays on one speaker, its transport buttons, and its volume on a wheel the Digital Crown turns.
class WatchSpeakerScreen extends ConsumerStatefulWidget {
  const WatchSpeakerScreen({
    super.key,
    required this.playerId,
    required this.name,
    this.play,
  });

  final String playerId;
  final String name;
  final WatchPlayRequest? play;

  @override
  ConsumerState<WatchSpeakerScreen> createState() => _WatchSpeakerScreenState();
}

class _WatchSpeakerScreenState extends ConsumerState<WatchSpeakerScreen> {
  FixedExtentScrollController? _volume;

  /// When a person last turned the wheel. An answer of Music Assistant moves the wheel only once they have let go for a while, so it does not pull it back from under the crown.
  DateTime _turnedAt = DateTime.fromMillisecondsSinceEpoch(0);

  /// Set while the wheel follows Music Assistant, so that move sends nothing back.
  bool _following = false;

  WatchSpeakerNotifier get _speaker =>
      ref.read(watchSpeakerProvider(widget.playerId).notifier);

  @override
  void initState() {
    super.initState();
    if (widget.play case final play?) {
      // Once the first answer is in, the notifier has a player to send to.
      ref
          .read(watchSpeakerProvider(widget.playerId).future)
          .then(
            (_) => _speaker.playTracks(
              play.tracks,
              index: play.index,
              shuffle: play.shuffle,
            ),
            onError: (Object _) {},
          );
    }
  }

  @override
  void dispose() {
    _volume?.dispose();
    super.dispose();
  }

  void _follow(int volume) {
    final controller = _volume;
    if (controller == null || !controller.hasClients) return;
    if (controller.selectedItem == volume) return;
    if (DateTime.now().difference(_turnedAt) < const Duration(seconds: 3)) {
      return;
    }
    _following = true;
    controller.jumpToItem(volume);
    _following = false;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final padding = MediaQuery.paddingOf(context);
    final async = ref.watch(watchSpeakerProvider(widget.playerId));
    final speaker = async.value;
    final base = ref.watch(watchMaClientProvider)?.baseUrl;
    final volume = speaker?.player.shownVolume();
    if (volume != null) {
      _volume ??= FixedExtentScrollController(initialItem: volume);
      WidgetsBinding.instance.addPostFrameCallback((_) => _follow(volume));
    }
    final error = async.hasError && speaker == null ? '${async.error}' : null;
    return Scaffold(
      body: Padding(
        padding: EdgeInsets.fromLTRB(8, padding.top + 4, 4, padding.bottom + 4),
        child: Row(
          children: [
            Expanded(
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.only(right: 44),
                    child: Text(
                      widget.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleSmall?.copyWith(
                        color: scheme.primary,
                      ),
                    ),
                  ),
                  const SizedBox(height: 4),
                  WatchCover(
                    coverId: null,
                    imageUrl: base == null ? null : speaker?.image(base),
                    extent: 56,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    speaker == null
                        ? error ?? ''
                        : speaker.title ?? l10n.watchNothingPlaying,
                    maxLines: 2,
                    textAlign: TextAlign.center,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: error != null ? scheme.error : scheme.onSurface,
                    ),
                  ),
                  if (speaker?.artist case final artist?)
                    Text(
                      artist,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  const Spacer(),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      IconButton(
                        tooltip: l10n.previous,
                        onPressed: speaker?.queue == null
                            ? null
                            : _speaker.previous,
                        icon: const Icon(Icons.skip_previous_rounded),
                      ),
                      IconButton.filled(
                        tooltip: speaker?.playing ?? false
                            ? l10n.pause
                            : l10n.play,
                        onPressed: speaker == null ? null : _speaker.playPause,
                        icon: Icon(
                          speaker?.playing ?? false
                              ? Icons.pause_rounded
                              : Icons.play_arrow_rounded,
                        ),
                      ),
                      IconButton(
                        tooltip: l10n.next,
                        onPressed: speaker?.queue == null
                            ? null
                            : _speaker.next,
                        icon: const Icon(Icons.skip_next_rounded),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            if (_volume case final controller?)
              _VolumeWheel(
                controller: controller,
                onChanged: (level) {
                  if (_following) return;
                  _turnedAt = DateTime.now();
                  _speaker.setVolume(level);
                },
              ),
          ],
        ),
      ),
    );
  }
}

/// The volume from 0 to 100 on a wheel. It is the only scrollable of its screen, so the Digital Crown turns it natively, with the detents and haptics of watchOS and no reading of the crown on each frame.
class _VolumeWheel extends StatelessWidget {
  const _VolumeWheel({required this.controller, required this.onChanged});

  final FixedExtentScrollController controller;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Semantics(
      label: l10n.watchVolume,
      child: SizedBox(
        width: 40,
        child: Column(
          children: [
            // The clock of watchOS sits above, at the top right.
            const SizedBox(height: 20),
            Expanded(
              child: ListWheelScrollView.useDelegate(
                controller: controller,
                itemExtent: 24,
                diameterRatio: 1.4,
                physics: const FixedExtentScrollPhysics(),
                onSelectedItemChanged: onChanged,
                childDelegate: ListWheelChildBuilderDelegate(
                  childCount: 101,
                  builder: (context, level) => Center(
                    child: Text(
                      '$level',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: scheme.onSurface,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Icon(Icons.volume_up, size: 16, color: scheme.onSurfaceVariant),
          ],
        ),
      ),
    );
  }
}
