import 'dart:io';

import 'package:flutter/services.dart';

import 'system_volume.dart';

/// The media volume of Android ([AudioManager.STREAM_MUSIC]), or null on platforms where the app does not set the volume of the device: the speaker scales its samples there.
SystemVolume? platformSystemVolume() =>
    Platform.isAndroid ? const _ChannelSystemVolume() : null;

class _ChannelSystemVolume implements SystemVolume {
  const _ChannelSystemVolume();

  static const _methods = MethodChannel('puffer/volume');
  static const _events = EventChannel('puffer/volume/changes');

  static VolumeState _state(Object? value) {
    final map = (value as Map?) ?? const {};
    return (
      volume: ((map['volume'] as num?) ?? 100).round().clamp(0, 100),
      muted: map['muted'] as bool? ?? false,
    );
  }

  @override
  Future<VolumeState> read() async =>
      _state(await _methods.invokeMethod<Object?>('get'));

  @override
  Future<void> setVolume(int volume) =>
      _methods.invokeMethod<void>('setVolume', volume.clamp(0, 100));

  @override
  Future<void> setMuted(bool muted) =>
      _methods.invokeMethod<void>('setMuted', muted);

  @override
  Stream<VolumeState> get changes =>
      _events.receiveBroadcastStream().map(_state);
}
