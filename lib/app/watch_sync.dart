import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../watch/companion_link.dart';
import 'providers.dart';

/// WatchConnectivity on an iPhone, null on every other device. Overridden in main.dart.
final companionLinkProvider = Provider<CompanionLink?>((ref) => null);

/// Hands the Subsonic server the phone is signed in to over to the Apple Watch app, so nobody types an address and a password on the watch: at start-up, on every sign-in and sign-out, and when the watch app is installed. Costs one subscription to the session state, which WatchConnectivity pushes; nothing polls.
final watchSyncProvider = Provider<void>((ref) {
  final link = ref.watch(companionLinkProvider);
  if (link == null) return;
  Future<void> share() async {
    try {
      await link.share(companionContext(ref.read(credentialsProvider)));
    } on Object catch (e) {
      // Only the type of the error, whose text could hold the payload with the token.
      debugPrint('Could not hand the server to the watch: ${e.runtimeType}');
    }
  }

  ref.listen(credentialsProvider, (_, _) => share(), fireImmediately: true);
  final installed = link.counterpartInstalled.listen((_) => share());
  ref.onDispose(installed.cancel);
});
