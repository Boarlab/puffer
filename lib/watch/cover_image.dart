import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:http/http.dart' as http;

import '../data/subsonic/subsonic_client.dart';

/// An image at [uri], fetched through the HTTP client of the watch, which Image.network would bypass, and decoded at [size] pixels on its longer edge. The image cache keeps it by [cacheKey] and size, since a Subsonic URL changes with its salt.
@immutable
class WatchImage extends ImageProvider<WatchImage> {
  const WatchImage({
    required this.httpClient,
    required this.uri,
    required this.cacheKey,
    required this.size,
  });

  /// The cover [coverId] of the Subsonic server of [client].
  WatchImage.cover({
    required SubsonicClient client,
    required this.httpClient,
    required String coverId,
    required this.size,
  }) : uri = client.coverArtUri(coverId, size: size),
       cacheKey = 'subsonic:$coverId';

  final http.Client httpClient;
  final Uri uri;
  final String cacheKey;
  final int size;

  @override
  Future<WatchImage> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(WatchImage key, ImageDecoderCallback decode) =>
      MultiFrameImageStreamCompleter(codec: _load(decode), scale: 1);

  Future<ui.Codec> _load(ImageDecoderCallback decode) async {
    final response = await httpClient.get(uri);
    if (response.statusCode != 200 || response.bodyBytes.isEmpty) {
      throw StateError('Image $cacheKey: HTTP ${response.statusCode}');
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
      other is WatchImage && other.cacheKey == cacheKey && other.size == size;

  @override
  int get hashCode => Object.hash(cacheKey, size);
}
