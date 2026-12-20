import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../app/playback_providers.dart';
import '../../app/providers.dart';
import '../../data/music_assistant/ma_models.dart';
import '../../l10n/l10n.dart';
import '../../ui/widgets/tiles.dart';
import 'ma_tiles.dart';

/// Whether the search can also ask Music Assistant: the app is online and plays on one of its players, or on this device while Music Assistant lists the phone as a speaker.
final maSearchAvailableProvider = Provider.autoDispose<bool>(
  (ref) =>
      (ref.watch(outputProvider) != null ||
          ref.watch(ownMaPlayerProvider) != null) &&
      ref.watch(maClientProvider) != null &&
      !ref.watch(isOfflineProvider),
);

/// The query a person asked Music Assistant about. Its results show while the field holds that query, so each new query waits for the button again, and nothing goes to Music Assistant unasked.
class MaSearchAskedNotifier extends Notifier<String?> {
  @override
  String? build() => null;

  void ask(String query) => state = query;
}

final maSearchAskedProvider = NotifierProvider<MaSearchAskedNotifier, String?>(
  MaSearchAskedNotifier.new,
);

/// What Music Assistant finds for a query, without the items only the Subsonic server of the app has, which the results of the app already show.
final maSearchResultsProvider = FutureProvider.autoDispose
    .family<MaSearchResults, String>((ref, query) async {
      final client = ref.watch(maClientProvider);
      if (client == null) return const MaSearchResults();
      final subsonic = ref.watch(maSubsonicInstanceProvider);
      return (await client.search(query)).without(subsonic);
    });

/// The button beside "More from other sources" that adds the results of Music Assistant to the search.
class MaSearchButton extends StatelessWidget {
  const MaSearchButton({super.key, required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: l10n.searchMusicAssistant,
    // The Music Assistant mark with a magnifying glass, in the colour of the other icons of the bar.
    icon: Builder(
      builder: (context) {
        final theme = IconTheme.of(context);
        return SvgPicture.asset(
          'assets/icons/music-assistant-search.svg',
          width: theme.size ?? 24,
          height: theme.size ?? 24,
          colorFilter: ColorFilter.mode(
            theme.color ?? Colors.white,
            BlendMode.srcIn,
          ),
        );
      },
    ),
    onPressed: onPressed,
  );
}

/// The results of Music Assistant for [query], as rows of the list below those of the app.
List<Widget> maSearchSection(
  BuildContext context,
  WidgetRef ref,
  String query,
) {
  final heading = MaHeading(l10n.onMusicAssistant, large: true);
  return ref
      .watch(maSearchResultsProvider(query))
      .when(
        loading: () => [
          heading,
          const Padding(
            padding: EdgeInsets.all(24),
            child: Center(child: CircularProgressIndicator()),
          ),
        ],
        error: (e, _) => [heading, MessageView('$e')],
        data: (r) => r.isEmpty
            ? [heading, MessageView(l10n.noResultsMusicAssistant)]
            : [
                heading,
                for (final type in MaMediaType.values)
                  if (r[type].isNotEmpty) ...[
                    MaHeading(_heading(type)),
                    for (final item in r[type]) MaMediaTile(item),
                  ],
              ],
      );
}

String _heading(MaMediaType type) => switch (type) {
  MaMediaType.artist => l10n.librarySectionArtists,
  MaMediaType.album => l10n.librarySectionAlbums,
  MaMediaType.track => l10n.librarySectionSongs,
  MaMediaType.playlist => l10n.librarySectionPlaylists,
  MaMediaType.podcast => l10n.podcasts,
  MaMediaType.audiobook => l10n.audiobooks,
  MaMediaType.radio => l10n.radioStations,
  MaMediaType.genre => l10n.librarySectionGenres,
  MaMediaType.soundEffect => l10n.soundEffects,
};
