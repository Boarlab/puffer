import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:http/http.dart' as http;

import '../data/subsonic/subsonic_client.dart';

/// The cover [coverId] at [size] pixels, fetched through the HTTP client of the watch, which Image.network would bypass, and decoded at that size. The image cache keeps it by cover and size.
@immutable
class CoverImage extends ImageProvider<CoverImage> {
  const CoverImage({
    required this.client,
    required this.httpClient,
    required this.coverId,
    required this.size,
  });

  final SubsonicClient client;
  final http.Client httpClient;
  final String coverId;
  final int size;

  @override
  Future<CoverImage> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(CoverImage key, ImageDecoderCallback decode) =>
      MultiFrameImageStreamCompleter(codec: _load(decode), scale: 1);

  Future<ui.Codec> _load(ImageDecoderCallback decode) async {
    final response = await httpClient.get(
      client.coverArtUri(coverId, size: size),
    );
    if (response.statusCode != 200 || response.bodyBytes.isEmpty) {
      throw StateError('Cover $coverId: HTTP ${response.statusCode}');
    }
    final buffer = await ui.ImmutableBuffer.fromUint8List(response.bodyBytes);
    return decode(
      buffer,
      getTargetSize: (width, height) => width >= height
          ? ui.TargetImageSize(width: size)
          : ui.TargetImageSize(height: size),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is CoverImage && other.coverId == coverId && other.size == size;

  @override
  int get hashCode => Object.hash(coverId, size);
}
