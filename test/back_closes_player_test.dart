import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:puffer/ui/covered_pages.dart';
import 'package:puffer/ui/theme.dart';

/// The tabs of the app in a shell, an album opened from them, and the player pushed over everything on the root navigator, as `openNowPlaying` does.
Future<GoRouter> _open(WidgetTester tester, {required bool player}) async {
  final router = GoRouter(
    initialLocation: '/home',
    routes: [
      ShellRoute(
        builder: (_, _, child) => Scaffold(body: CoveredScope(child: child)),
        routes: [
          GoRoute(path: '/home', builder: (_, _) => const Text('home')),
          GoRoute(path: '/album', builder: (_, _) => const Text('album')),
        ],
      ),
    ],
  );
  await tester.pumpWidget(
    MaterialApp.router(
      theme: buildTheme(Brightness.dark),
      routerConfig: router,
    ),
  );
  router.push('/album');
  await tester.pumpAndSettle();
  if (player) {
    Navigator.of(tester.element(find.text('album')), rootNavigator: true).push(
      PageRouteBuilder<void>(
        opaque: false,
        pageBuilder: (_, _, _) => const Text('player'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('player'), findsOneWidget);
  }
  return router;
}

Future<void> _backGesture(WidgetTester tester) async {
  Future<void> send(String method, [Object? arguments]) =>
      tester.binding.defaultBinaryMessenger.handlePlatformMessage(
        'flutter/backgesture',
        const StandardMethodCodec().encodeMethodCall(
          MethodCall(method, arguments),
        ),
        (_) {},
      );
  await send('startBackGesture', {
    'touchOffset': <double>[5, 300],
    'progress': 0.0,
    'swipeEdge': 0,
  });
  await tester.pump();
  await send('updateBackGestureProgress', {
    'touchOffset': <double>[100, 300],
    'progress': 0.5,
    'swipeEdge': 0,
  });
  await tester.pump();
  await send('commitBackGesture');
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('the back gesture closes the player, not the page under it', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    await _open(tester, player: true);
    await _backGesture(tester);
    expect(find.text('player'), findsNothing);
    expect(find.text('album'), findsOneWidget);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('the back button closes the player, not the page under it', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    await _open(tester, player: true);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('player'), findsNothing);
    expect(find.text('album'), findsOneWidget);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('without the player, the back gesture still closes the page', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    await _open(tester, player: false);
    await _backGesture(tester);
    expect(find.text('album'), findsNothing);
    expect(find.text('home'), findsOneWidget);
    debugDefaultTargetPlatformOverride = null;
  });
}
