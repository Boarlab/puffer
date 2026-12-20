/// A volume, 0 to 100, and whether it is muted.
typedef VolumeState = ({int volume, bool muted});

/// The media volume of the device, the one its volume buttons change. The speaker plays at the volume of the device rather than scaling its samples, so Music Assistant and the buttons move the same control, and the phone plays at full resolution.
abstract interface class SystemVolume {
  Future<VolumeState> read();
  Future<void> setVolume(int volume);
  Future<void> setMuted(bool muted);

  /// Each change of the media volume or its mute, by the buttons, by another app or by [setVolume]. The platform listens only while this stream has a listener.
  Stream<VolumeState> get changes;
}
