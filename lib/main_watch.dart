import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:watch_bridge/watch_bridge.dart';

import 'watch/companion_link.dart';
import 'watch/watch_app.dart';
import 'watch/watch_providers.dart';

/// The Apple Watch app, built with flutter-watchos (`-t lib/main_watch.dart`). It uses no plugin of the phone app, since a watch build loads only plugins that declare watchOS.
///
/// With stock Flutter (`flutter run -d linux -t lib/main_watch.dart`) it runs with a plain HTTP client and a silent player, to work on the screens without a Mac.
void main() {
  WidgetsFlutterBinding.ensureInitialized();
  // watchOS ends an app above about 300 MB; covers on a watch are small, so 24 MB of decoded images is plenty.
  PaintingBinding.instance.imageCache.maximumSizeBytes = 24 << 20;
  final bridge = WatchBridge.instance;
  runApp(
    ProviderScope(
      overrides: [
        watchHttpClientProvider.overrideWithValue(
          bridge != null ? UrlSessionClient(bridge) : http.Client(),
        ),
        watchAudioProvider.overrideWithValue(
          bridge != null ? NativeAudio(bridge) : SilentAudio(),
        ),
        // WatchConnectivity exists only on the watch, where the bridge does.
        if (bridge != null)
          watchCompanionLinkProvider.overrideWithValue(WatchConnectivityLink()),
      ],
      // On a desktop, the app shows at the size of a 46 mm watch, to see it as the watch shows it.
      child: bridge != null
          ? const PufferWatchApp()
          : const _WatchPreview(child: PufferWatchApp()),
    ),
  );
}

/// The screen of a 46 mm Apple Watch (208×248 points, rounded), in the middle of a desktop window, with the padding watchOS gives the content for its rounded corners and clock. Escape goes back, as a swipe from the left edge does on the watch.
class _WatchPreview extends StatefulWidget {
  const _WatchPreview({required this.child});

  final Widget child;

  @override
  State<_WatchPreview> createState() => _WatchPreviewState();
}

class _WatchPreviewState extends State<_WatchPreview> {
  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_onKey);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onKey);
    super.dispose();
  }

  bool _onKey(KeyEvent event) {
    if (event is! KeyDownEvent ||
        event.logicalKey != LogicalKeyboardKey.escape) {
      return false;
    }
    watchNavigatorKey.currentState?.maybePop();
    return true;
  }

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: const Color(0xFF282828),
    child: Center(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(40),
        child: SizedBox(
          width: 208,
          height: 248,
          child: MediaQuery(
            data: MediaQuery.of(context).copyWith(
              size: const Size(208, 248),
              padding: const EdgeInsets.only(top: 32, bottom: 8),
            ),
            child: widget.child,
          ),
        ),
      ),
    ),
  );
}
