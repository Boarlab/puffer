import 'dart:async';

import 'session.dart';
import 'system_volume.dart';

/// The volume of the phone as a Sendspin speaker, as Music Assistant shows and sets it. With [system], the volume of the device, the speaker sets that volume and plays its samples unscaled, and a press of the volume buttons or keys reaches Music Assistant; without it, the speaker scales its samples ([SendspinAudioOutput.setVolume]).
///
/// A device whose volume cannot be read or set, such as a computer with no sound server or an output with no volume control, falls back to scaling the samples from the first failure on, for as long as this speaker volume lives.
class SpeakerVolume {
  SpeakerVolume(this.output, this._system);

  final SendspinAudioOutput output;
  SystemVolume? _system;

  /// The volume of the device in use, or null once the speaker scales its samples.
  SystemVolume? get system => _system;

  int volume = 100;
  bool muted = false;

  StreamSubscription<VolumeState>? _changes;

  /// While Music Assistant sets the volume, the change it causes is not reported back: the state that answers the command reports it.
  int _setting = 0;

  Future<void> setVolume(int value) async {
    volume = value.clamp(0, 100);
    final system = _system;
    if (system != null) {
      _setting++;
      try {
        await system.setVolume(volume);
        // The device has fewer steps than a hundred: the state reports the step it took.
        volume = (await system.read()).volume;
        return;
      } on Exception {
        await _scaleSamples();
      } finally {
        _setting--;
      }
    }
    output.setVolume(volume, muted: muted);
  }

  Future<void> setMuted(bool value) async {
    muted = value;
    final system = _system;
    if (system != null) {
      _setting++;
      try {
        await system.setMuted(muted);
        return;
      } on Exception {
        await _scaleSamples();
      } finally {
        _setting--;
      }
    }
    output.setVolume(volume, muted: muted);
  }

  /// Takes the volume of the device and calls [onChange] after each change of it, until [unfollow]. Nothing listens without a device volume.
  Future<void> follow(void Function() onChange) async {
    final system = _system;
    if (system == null) return;
    try {
      _take(await system.read());
    } on Exception {
      // No device volume here: the samples carry the volume Music Assistant sets.
      await _scaleSamples();
      return;
    }
    output.setVolume(100, muted: false);
    _changes ??= system.changes.listen(
      (now) {
        if (_setting > 0 || (now.volume == volume && now.muted == muted)) {
          return;
        }
        _take(now);
        onChange();
      },
      // A platform that cannot report changes leaves the volume to Music Assistant.
      onError: (Object _) {},
    );
  }

  Future<void> unfollow() async {
    await _changes?.cancel();
    _changes = null;
  }

  Future<void> _scaleSamples() async {
    _system = null;
    await unfollow();
    output.setVolume(volume, muted: muted);
  }

  void _take(VolumeState now) {
    volume = now.volume;
    muted = now.muted;
  }
}
