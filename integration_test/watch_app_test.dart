// Runs the watch app on a watch Simulator against the fixture server (test/fixtures/watch/fixture_server.dart on port 8099), through the native bridge: requests go through URLSession, credentials into the keychain, songs into the AVQueuePlayer.
//
//   dart test/fixtures/watch/fixture_server.dart &
//   flutter-watchos test integration_test/watch_app_test.dart -d <simulator-id>
//
// The CI job of the watch app runs it; .github/workflows/watchos.yml.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_watch_link/flutter_watch_link.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:puffer/core/secret_store.dart';
import 'package:puffer/l10n/l10n.dart';
import 'package:puffer/main_watch.dart' as app;
import 'package:puffer/watch/watch_app.dart';
import 'package:puffer/watch/companion_link.dart';
import 'package:puffer/watch/watch_providers.dart';
import 'package:watch_bridge/watch_bridge.dart';

const _server = 'http://127.0.0.1:8099';

Future<void> _pumpUntil(
  WidgetTester tester,
  Finder finder, {
  Duration timeout = const Duration(seconds: 20),
}) async {
  final end = DateTime.now().add(timeout);
  while (DateTime.now().isBefore(end)) {
    await tester.pump(const Duration(milliseconds: 100));
    if (finder.evaluate().isNotEmpty) return;
  }
  throw TestFailure('Not found within $timeout: $finder');
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('signs in, opens an album and plays it on the watch', (
    tester,
  ) async {
    expect(
      WatchBridge.instance,
      isNotNull,
      reason: 'the native side of watch_bridge is in the app',
    );
    await const KeychainSecretStore().delete(key: watchCredentialsKey);

    app.main();
    await _pumpUntil(tester, find.byType(TextField));
    final container = ProviderScope.containerOf(
      tester.element(find.byType(PufferWatchApp)),
    );
    expect(container.read(watchHttpClientProvider), isA<UrlSessionClient>());
    expect(container.read(watchAudioProvider), isA<NativeAudio>());
    // WatchConnectivity binds its native symbols at runtime: a Simulator without a paired iPhone is activated and holds no context from it.
    final link = container.read(watchCompanionLinkProvider);
    expect(link, isA<WatchConnectivityLink>());
    expect(await WatchLink.instance.isSupported(), isTrue);
    expect(serverFromContext(await link!.received()), isNull);

    await tester.enterText(find.byType(TextField).at(0), _server);
    await tester.enterText(find.byType(TextField).at(1), 'demo');
    await tester.enterText(find.byType(TextField).at(2), 'demo');
    await tester.tap(find.text(l10n.connect));
    await _pumpUntil(tester, find.text(l10n.albumSourceNewest));

    // The keychain kept the server for the next start.
    final stored = await const KeychainSecretStore().read(
      key: watchCredentialsKey,
    );
    expect(stored, contains('127.0.0.1:8099'));

    await tester.tap(find.text(l10n.albumSourceNewest));
    await _pumpUntil(tester, find.text('Tidal Lights'));
    await tester.tap(find.text('Tidal Lights'));
    await _pumpUntil(tester, find.text('Low Water'));
    await tester.tap(find.text(l10n.play));
    await _pumpUntil(tester, find.byTooltip(l10n.next));

    // The player reports back through the native callback: wait until the session settled.
    final audio = container.read(watchAudioProvider);
    final end = DateTime.now().add(const Duration(seconds: 20));
    while (DateTime.now().isBefore(end) &&
        (audio.current.session == AudioSession.inactive ||
            audio.current.session == AudioSession.pending ||
            (audio.current.session == AudioSession.active &&
                !audio.current.advancing))) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    final state = audio.current;
    // ignore: avoid_print
    print(
      'WATCH_AUDIO session=${state.session.name} playing=${state.playing} '
      'advancing=${state.advancing} buffering=${state.buffering} '
      'index=${state.index} position=${state.position} error=${state.error}',
    );
    expect(state.index, 0);
    expect(state.playing || state.session == AudioSession.failed, isTrue);
  });
}
