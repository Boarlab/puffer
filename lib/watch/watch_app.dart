import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n/l10n.dart';
import '../ui/theme.dart';
import 'watch_providers.dart';
import 'watch_screens.dart';

/// The navigator of the watch app, which the desktop preview pops on Escape.
final watchNavigatorKey = GlobalKey<NavigatorState>();

/// The Apple Watch app: sign-in, then the library and the player. watchOS has no light mode, so it is always dark.
class PufferWatchApp extends ConsumerWidget {
  const PufferWatchApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(watchPhoneSyncProvider);
    final session = ref.watch(watchSessionProvider);
    return MaterialApp(
      navigatorKey: watchNavigatorKey,
      title: 'Puffer',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(Brightness.dark),
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      builder: (context, child) => LocalizedApp(child: child!),
      home: switch (session) {
        AsyncData(value: null) => const WatchSignInScreen(),
        AsyncData() => const WatchHomeScreen(),
        AsyncError() => const WatchSignInScreen(),
        _ => const Scaffold(body: Center(child: CircularProgressIndicator())),
      },
    );
  }
}
