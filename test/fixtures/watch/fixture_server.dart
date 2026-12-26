// A Subsonic server made of the recorded responses beside this file, for the integration test of the watch app on a watch Simulator (integration_test/watch_app_test.dart). It answers every user and password, serves the watch icon as each cover and five seconds of silence as each song, and prints each request without its query.
//
//   dart test/fixtures/watch/fixture_server.dart [port]
import 'dart:io';
import 'dart:typed_data';

Future<void> main(List<String> args) async {
  final port = args.isEmpty ? 8099 : int.parse(args.first);
  final here = File.fromUri(Platform.script).parent;
  final cover = File(
    '${here.path}/../../../watchos/Runner/Assets.xcassets/AppIcon.appiconset/icon_108x108_2x_44mm.png',
  ).readAsBytesSync();
  final silence = _silentWav(const Duration(seconds: 5));
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, port);
  stdout.writeln('Fixture server on http://127.0.0.1:$port');
  await for (final request in server) {
    final endpoint = request.uri.pathSegments.last.replaceAll('.view', '');
    stdout.writeln('${request.method} /rest/$endpoint');
    final response = request.response;
    switch (endpoint) {
      case 'getCoverArt':
        response.headers.contentType = ContentType('image', 'png');
        response.add(cover);
      case 'stream' || 'download':
        response.headers.contentType = ContentType('audio', 'wav');
        response.headers.contentLength = silence.length;
        response.add(silence);
      default:
        final file = File('${here.path}/$endpoint.json');
        if (file.existsSync()) {
          response.headers.contentType = ContentType.json;
          response.add(file.readAsBytesSync());
        } else {
          response.statusCode = HttpStatus.notFound;
        }
    }
    await response.close();
  }
}

/// [length] of silence as 16-bit mono PCM at 22050 Hz in a WAV file.
Uint8List _silentWav(Duration length) {
  const rate = 22050;
  final samples = rate * length.inMilliseconds ~/ 1000;
  final data = samples * 2;
  final bytes = ByteData(44 + data);
  void ascii(int offset, String text) {
    for (var i = 0; i < text.length; i++) {
      bytes.setUint8(offset + i, text.codeUnitAt(i));
    }
  }

  ascii(0, 'RIFF');
  bytes.setUint32(4, 36 + data, Endian.little);
  ascii(8, 'WAVE');
  ascii(12, 'fmt ');
  bytes.setUint32(16, 16, Endian.little);
  bytes.setUint16(20, 1, Endian.little);
  bytes.setUint16(22, 1, Endian.little);
  bytes.setUint32(24, rate, Endian.little);
  bytes.setUint32(28, rate * 2, Endian.little);
  bytes.setUint16(32, 2, Endian.little);
  bytes.setUint16(34, 16, Endian.little);
  ascii(36, 'data');
  bytes.setUint32(40, data, Endian.little);
  return bytes.buffer.asUint8List();
}
