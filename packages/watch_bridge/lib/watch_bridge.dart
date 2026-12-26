/// Audio playback and HTTP through URLSession for the Apple Watch app of Puffer. [WatchBridge.instance] is null outside a watch build, where [SilentAudio] and a plain HTTP client stand in.
library;

export 'src/audio.dart';
export 'src/bindings.dart' show WatchBridge;
export 'src/url_session_client.dart' show UrlSessionClient, parseHead;
