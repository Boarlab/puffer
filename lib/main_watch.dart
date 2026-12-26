import 'package:material_ui/material_ui.dart';

import 'ui/theme.dart';

/// The Apple Watch app, built with flutter-watchos (`-t lib/main_watch.dart`). It imports no plugin of the phone app, since a watch build loads only plugins that declare watchOS.
void main() => runApp(const PufferWatchApp());

class PufferWatchApp extends StatelessWidget {
  const PufferWatchApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Puffer',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(Brightness.dark),
      home: const _Placeholder(),
    );
  }
}

class _Placeholder extends StatelessWidget {
  const _Placeholder();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      body: Center(
        child: Text(
          'Puffer',
          style: theme.textTheme.headlineSmall?.copyWith(
            color: theme.colorScheme.primary,
          ),
        ),
      ),
    );
  }
}
