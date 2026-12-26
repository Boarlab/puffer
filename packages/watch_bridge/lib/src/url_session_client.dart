import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import 'bindings.dart';

/// An [http.Client] that sends each request through URLSession, since watchOS lets an app open sockets, as dart:io does, only while it plays long-form audio.
///
/// It reads each body whole, which suits the JSON and artwork of a Subsonic server; audio streams in the native player.
class UrlSessionClient extends http.BaseClient {
  UrlSessionClient(this._bridge, {this.timeout = const Duration(seconds: 30)});

  final WatchBridge _bridge;

  /// How long URLSession waits for data before it gives up.
  final Duration timeout;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final body = await request.finalize().toBytes();
    final (id, done) = _bridge.startRequest(
      method: request.method,
      url: request.url.toString(),
      headersJson: jsonEncode(request.headers),
      body: body,
      timeout: timeout,
    );
    try {
      await done;
    } catch (_) {
      _bridge.cancelRequest(id);
      rethrow;
    }
    final head = parseHead(_bridge.takeHead(id));
    final bytes = _bridge.takeBody(id);
    if (head.error case final error?) {
      throw http.ClientException(error, request.url);
    }
    return http.StreamedResponse(
      Stream.value(Uint8List.fromList(bytes)),
      head.status,
      contentLength: bytes.length,
      request: request,
      headers: head.headers,
    );
  }
}

/// The status and headers of a response, or why it failed, as native reports them.
typedef ResponseHead = ({
  int status,
  Map<String, String> headers,
  String? error,
});

/// Reads the JSON that native writes for a finished request: `{"status", "headers"}` or `{"error"}`.
ResponseHead parseHead(String? json) {
  if (json == null) {
    return (status: 0, headers: const {}, error: 'No response');
  }
  final map = jsonDecode(json) as Map<String, dynamic>;
  if (map['error'] case final String error) {
    return (status: 0, headers: const {}, error: error);
  }
  final headers = (map['headers'] as Map<String, dynamic>? ?? const {}).map(
    (name, value) => MapEntry(name.toLowerCase(), '$value'),
  );
  return (status: map['status'] as int? ?? 0, headers: headers, error: null);
}
