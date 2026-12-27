import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n/l10n.dart';
import 'cover_image.dart';
import 'watch_providers.dart';

/// A screen of the watch: a title beside the clock, then rows the crown scrolls.
class WatchList extends StatelessWidget {
  const WatchList({super.key, required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final padding = MediaQuery.paddingOf(context);
    return Scaffold(
      body: ListView(
        padding: EdgeInsets.fromLTRB(
          8,
          padding.top + 4,
          8,
          padding.bottom + 16,
        ),
        children: [
          Padding(
            // The clock sits at the top right; the title stays clear of it.
            padding: const EdgeInsets.fromLTRB(4, 0, 56, 6),
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.titleSmall?.copyWith(
                color: theme.colorScheme.primary,
              ),
            ),
          ),
          ...children,
        ],
      ),
    );
  }
}

/// A whole-width row, as a watch wants its tap targets.
class WatchRow extends StatelessWidget {
  const WatchRow({
    super.key,
    required this.title,
    this.subtitle,
    this.leading,
    this.onTap,
    this.enabled = true,
  });

  final String title;
  final String? subtitle;
  final Widget? leading;
  final VoidCallback? onTap;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Material(
        color: scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(14),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: enabled ? onTap : null,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              child: Row(
                children: [
                  if (leading != null) ...[leading!, const SizedBox(width: 8)],
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: enabled
                                ? scheme.onSurface
                                : scheme.onSurface.withValues(alpha: 0.38),
                          ),
                        ),
                        if (subtitle != null)
                          Text(
                            subtitle!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The cover [coverId] at [extent] logical pixels, or a note icon without one.
class WatchCover extends ConsumerWidget {
  const WatchCover({
    super.key,
    required this.coverId,
    this.imageUrl,
    this.extent = 32,
  });

  /// A cover of the Subsonic server.
  final String? coverId;

  /// An image from elsewhere, such as the image proxy of Music Assistant, when there is no [coverId].
  final Uri? imageUrl;
  final double extent;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final client = ref.watch(watchClientProvider);
    final httpClient = ref.watch(watchHttpClientProvider);
    final size = (extent * MediaQuery.devicePixelRatioOf(context)).round();
    final placeholder = Container(
      width: extent,
      height: extent,
      color: scheme.surfaceContainerHighest,
      child: Icon(
        Icons.music_note,
        size: extent / 2,
        color: scheme.onSurfaceVariant,
      ),
    );
    final id = coverId;
    final url = imageUrl;
    final WatchImage? image = id != null && client != null
        ? WatchImage.cover(
            client: client,
            httpClient: httpClient,
            coverId: id,
            size: size,
          )
        : url != null
        ? WatchImage(
            httpClient: httpClient,
            uri: url,
            cacheKey: '$url',
            size: size,
          )
        : null;
    return ClipRRect(
      borderRadius: BorderRadius.circular(extent / 8),
      child: image == null
          ? placeholder
          : Image(
              image: image,
              width: extent,
              height: extent,
              fit: BoxFit.cover,
              gaplessPlayback: true,
              errorBuilder: (_, _, _) => placeholder,
              frameBuilder: (_, child, frame, _) =>
                  frame == null ? placeholder : child,
            ),
    );
  }
}

/// The rows of a list that loads: a spinner, the error with a retry row, "Nothing here" for an empty list, or the rows [builder] makes. They go straight into the [ListView] of [WatchList], which builds only the rows on screen, so only their covers load.
List<Widget> watchAsyncRows<T>(
  AsyncValue<List<T>> value, {
  required VoidCallback onRetry,
  required List<Widget> Function(List<T> data) builder,
}) => switch (value) {
  AsyncData(:final value) when value.isEmpty => [
    WatchRow(title: l10n.nothingHere, enabled: false),
  ],
  AsyncData(:final value) => builder(value),
  AsyncError(:final error) => [
    Builder(
      builder: (context) => Padding(
        padding: const EdgeInsets.all(8),
        child: Text(
          '$error',
          maxLines: 4,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(color: Theme.of(context).colorScheme.error),
        ),
      ),
    ),
    WatchRow(title: l10n.retry, onTap: onRetry),
  ],
  _ => [
    const Padding(
      padding: EdgeInsets.all(24),
      child: Center(child: CircularProgressIndicator()),
    ),
  ],
};
