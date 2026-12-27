import 'dart:async';
import 'dart:convert';

import 'package:flutter_watch_link/flutter_watch_link.dart';

import '../data/subsonic/subsonic_client.dart';
import 'watch_ma.dart';

/// The key of the Subsonic server in the application context the iPhone shares with the watch.
const companionServerKey = 'server';

/// The key of the Music Assistant server in the same context.
const companionMusicAssistantKey = 'musicAssistant';

/// The application context that hands [server] and [musicAssistant] to the watch: their addresses, the user name, and tokens, never a password. A null clears what the watch was given.
Map<String, Object?> companionContext(
  ServerCredentials? server, {
  WatchMaCredentials? musicAssistant,
}) => {
  companionServerKey: server?.toJson(),
  companionMusicAssistantKey: musicAssistant?.toJson(),
};

/// The Music Assistant server in [context], or null.
WatchMaCredentials? musicAssistantFromContext(Map<String, Object?>? context) =>
    WatchMaCredentials.fromJson(context?[companionMusicAssistantKey]);

/// The server in [context], or null when it holds none or one this version cannot read.
ServerCredentials? serverFromContext(Map<String, Object?>? context) {
  final raw = context?[companionServerKey];
  if (raw is! Map) return null;
  try {
    return ServerCredentials.fromJson(raw.cast<String, dynamic>());
  } on Object {
    return null;
  }
}

/// Whether [a] and [b] sign in to the same server in the same way.
bool sameServer(ServerCredentials? a, ServerCredentials? b) =>
    jsonEncode(a?.toJson()) == jsonEncode(b?.toJson());

/// The part of WatchConnectivity that Puffer uses: the application context, a latest-wins snapshot that the system delivers even when the other app is not running and keeps across launches.
abstract interface class CompanionLink {
  /// The context the other device shared last, or null.
  Future<Map<String, Object?>?> received();

  /// The contexts the other device shares while this app runs.
  Stream<Map<String, Object?>> get contexts;

  /// True each time the app on the other device becomes installed.
  Stream<bool> get counterpartInstalled;

  /// Shares [context], unless the other device already holds it. Does nothing where there is no paired device, as on an iPad.
  Future<void> share(Map<String, Object?> context);
}

/// [CompanionLink] over `flutter_watch_link`. The session activates on first use, so an iPhone without a watch pays for one check of `WCSession.isSupported`.
class WatchConnectivityLink implements CompanionLink {
  WatchConnectivityLink([WatchLink? link]) : _link = link ?? WatchLink.instance;

  final WatchLink _link;
  Future<bool>? _ready;

  /// Activates the session once. Sends fail until the session reports itself activated, so this waits for that state, for at most ten seconds; a session that does not get there counts as no paired device.
  Future<bool> _activate() => _ready ??= () async {
    if (!await _link.isSupported()) return false;
    // Subscribed before activating: activation is itself a change of state.
    final activated = _link.states.firstWhere((s) => s.activated);
    await _link.activate();
    if ((await _link.readState()).activated) {
      activated.ignore();
      return true;
    }
    try {
      await activated.timeout(const Duration(seconds: 10));
      return true;
    } on TimeoutException {
      return false;
    }
  }();

  @override
  Future<Map<String, Object?>?> received() async =>
      await _activate() ? _link.receivedApplicationContext() : null;

  @override
  Stream<Map<String, Object?>> get contexts => _link.messages
      .where((m) => m.tier == WatchLinkTier.applicationContext)
      .map((m) => m.payload);

  @override
  Stream<bool> get counterpartInstalled => _link.states
      .map((s) => s.counterpartReady)
      .distinct()
      .where((installed) => installed);

  @override
  Future<void> share(Map<String, Object?> context) async {
    if (!await _activate()) return;
    if (!(await _link.readState()).counterpartReady) return;
    final sent = await _link.sentApplicationContext();
    if (jsonEncode(sent) == jsonEncode(context)) return;
    await _link.updateApplicationContext(context);
  }
}
