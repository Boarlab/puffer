import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../app/providers.dart';
import '../../app/signal_path_providers.dart';
import '../../core/audio_output.dart';
import '../../data/subsonic/models.dart';
import '../../l10n/l10n.dart';
import '../../playback/signal_path.dart';
import '../../ui/sheets.dart';
import '../../ui/theme.dart';
import 'quality_sheet.dart';
import '../../ui/widgets/artwork.dart';
import '../../ui/widgets/format_badge.dart';
import 'song_info.dart';

/// Opens the signal path of what plays, from the format badges of the player, with the streaming quality and the song info of a Subsonic [track] a tap further.
Future<void> showSignalPath(BuildContext context, Track? track) =>
    showSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _SignalPathSheet(track),
    );

/// The colour of the marker of [mark], from the theme, so it follows the accent the person picked and reads in light and dark mode: the accent for samples passed unchanged, its companion colour for a lossless change, the error colour for a lossy step, and the faint text colour where the app cannot tell.
Color markColor(BuildContext context, StageMark mark) => switch (mark) {
  StageMark.intact => context.colors.primary,
  StageMark.adjusted => context.colors.tertiary,
  StageMark.lossy => context.colors.error,
  StageMark.unknown => context.faint,
};

/// The icon of [stage], in [color]: the Music Assistant mark for its stages, else what the stage is, and for the output of this device the kind of device.
Widget stageIcon(SignalStage stage, Color color, {double size = 22}) =>
    switch (stage.kind) {
      StageKind.providerSource || StageKind.musicAssistant => SvgPicture.asset(
        'assets/icons/music-assistant.svg',
        width: size,
        height: size,
        colorFilter: ColorFilter.mode(color, BlendMode.srcIn),
      ),
      _ => Icon(_stageIconData(stage), size: size, color: color),
    };

IconData _stageIconData(SignalStage stage) => switch (stage.kind) {
  // The server icon of the Subsonic server everywhere in the app.
  StageKind.source => Icons.dns_outlined,
  StageKind.providerSource || StageKind.musicAssistant => Icons.hub_outlined,
  StageKind.downloaded => Icons.download_done,
  StageKind.streamed => Icons.cloud_outlined,
  StageKind.loudness => Icons.graphic_eq,
  StageKind.crossfade => Icons.compare_arrows,
  StageKind.decoder => Icons.memory,
  StageKind.sendspin => Icons.wifi_tethering,
  StageKind.dsp => Icons.tune,
  StageKind.output => switch (stage.device) {
    OutputKind.speaker => Icons.volume_up_outlined,
    OutputKind.wired => Icons.headphones,
    OutputKind.usb => Icons.usb,
    OutputKind.bluetooth => Icons.bluetooth_audio,
    OutputKind.airplay => Icons.airplay,
    OutputKind.hdmi => Icons.tv,
    OutputKind.car => Icons.directions_car_outlined,
    OutputKind.systemDefault ||
    OutputKind.other ||
    null => Icons.speaker_outlined,
  },
};

StageMark _verdictMark(PathVerdict verdict) => switch (verdict) {
  PathVerdict.bitPerfect => StageMark.intact,
  PathVerdict.lossless => StageMark.unknown,
  PathVerdict.adjusted => StageMark.adjusted,
  PathVerdict.lossy => StageMark.lossy,
};

class _SignalPathSheet extends ConsumerWidget {
  const _SignalPathSheet(this.track);

  final Track? track;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final track = this.track;
    final path = ref.watch(signalPathProvider);
    final verdict = path?.verdict;
    // The badges take the colour of the artwork of the song, as in the player the sheet opens from.
    final badgeColour = artworkScheme(
      ref,
      track?.coverArt,
      Theme.of(context).brightness,
    )?.primary;
    return FormatBadgeColour(
      color: badgeColour,
      child: SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.85,
          ),
          child: ListView(
            shrinkWrap: true,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        l10n.signalPath,
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                    ),
                    // The colour says it; screen readers read the verdict.
                    if (verdict != null)
                      Semantics(
                        container: true,
                        label: verdict.label,
                        child: _Dot(
                          markColor(context, _verdictMark(verdict)),
                          size: 14,
                        ),
                      ),
                  ],
                ),
              ),
              if (path != null)
                for (final (i, stage) in path.stages.indexed)
                  _StageRow(
                    stage,
                    first: i == 0,
                    last: i == path.stages.length - 1,
                    badges: [for (final s in path.stages) ?s.badge],
                  ),
              if (track != null) const Divider(height: 24),
              // Offline, nothing streams; an item of Music Assistant alone does not come from the Subsonic server.
              if (track != null && !ref.watch(isOfflineProvider))
                ListTile(
                  leading: const Icon(Icons.tune),
                  title: Text(l10n.streamingQuality),
                  subtitle: Text(ref.watch(streamingQualityProvider).label),
                  trailing: Icon(Icons.chevron_right, color: context.faint),
                  onTap: () {
                    Navigator.pop(context);
                    showQualitySheet(context);
                  },
                ),
              if (track != null)
                ListTile(
                  leading: const Icon(Icons.info_outline),
                  title: Text(l10n.songInfo),
                  trailing: Icon(Icons.chevron_right, color: context.faint),
                  onTap: () {
                    Navigator.pop(context);
                    showSongInfo(context, track);
                  },
                ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
  }
}

class _Dot extends StatelessWidget {
  const _Dot(this.color, {this.size = 12});

  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(color: color, shape: BoxShape.circle),
  );
}

/// A stage: its icon, in the colour of its mark, on the line that joins the stages, its title, what it does, and a note below.
class _StageRow extends StatelessWidget {
  const _StageRow(
    this.stage, {
    required this.first,
    required this.last,
    this.badges = const [],
  });

  final SignalStage stage;
  final bool first;
  final bool last;

  /// The badges of every stage of the path, whose widest sets the width of the column of badges.
  final List<String> badges;

  @override
  Widget build(BuildContext context) {
    final line = context.subtle;
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 48,
            child: Column(
              children: [
                Container(
                  width: 2,
                  height: 8,
                  color: first ? Colors.transparent : line,
                ),
                // The screen reader reads the title and detail of the stage; the icon only shows them.
                ExcludeSemantics(
                  child: stageIcon(stage, markColor(context, stage.mark)),
                ),
                Expanded(
                  child: Container(
                    width: 2,
                    color: last ? Colors.transparent : line,
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(0, 8, 16, 10),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          stage.title,
                          style: TextStyle(fontSize: 12, color: context.muted),
                        ),
                        if (stage.detail.isNotEmpty) ...[
                          const SizedBox(height: 2),
                          Text(stage.detail),
                        ],
                        if (stage.note case final note?)
                          Padding(
                            padding: const EdgeInsets.only(top: 2),
                            child: Text(
                              note,
                              style: TextStyle(
                                fontSize: 12,
                                color: context.muted,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  // The format of the sound at this stage, in the badge of the player, in a column at the right as wide as the widest badge of the path, so the badges of the stages start at the same left edge.
                  if (stage.badge case final badge?) ...[
                    const SizedBox(width: 12),
                    Stack(
                      children: [
                        for (final other in badges)
                          Visibility(
                            visible: false,
                            maintainSize: true,
                            maintainAnimation: true,
                            maintainState: true,
                            child: FormatBadge(
                              other,
                              color: Colors.transparent,
                            ),
                          ),
                        FormatBadge(badge),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
