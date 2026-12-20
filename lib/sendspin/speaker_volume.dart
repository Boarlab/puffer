import 'dart:async';

import 'session.dart';
import 'system_volume.dart';

/// The volume of the phone as a Sendspin speaker, as Music Assistant shows and sets it. With [system], the volume of the device, the speaker sets that volume and plays its samples unscaled, and a press of the volume buttons reaches Music Assistant; without it, the speaker scales its samples ([SendspinAudioOutput.setVolume]).
class SpeakerVolume {
  SpeakerVolume(this.output, this.system);

  final SendspinAudioOutput output;
  final SystemVolume? system;

  int volume = 100;
  bool muted = false;

  StreamSubscription<VolumeState>? _changes;

  /// While Music Assistant sets the volume, the change it causes is not reported back: the state that answers the command reports it.
  int _setting = 0;

  Future<void> setVolume(int value) async {
    volume = value.clamp(0, 100);
    final system = this.system;
    if (system == null) {
      output.setVolume(volume, muted: muted);
      return;
    }
    _setting++;
    try {
      await system.setVolume(volume);
      // The device has fewer steps than a hundred: the state reports the step it took.
      volume = (await system.read()).volume;
    } finally {
      _setting--;
    }
  }

  Future<void> setMuted(bool value) async {
    muted = value;
    final system = this.system;
    if (system == null) {
      output.setVolume(volume, muted: muted);
      return;
    }
    _setting++;
    try {
      await system.setMuted(muted);
    } finally {
      _setting--;
    }
  }

  /// Takes the volume of the device and calls [onChange] after each change of it, until [unfollow]. Nothing listens without [system].
  Future<void> follow(void Function() onChange) async {
    final system = this.system;
    if (system == null) return;
    output.setVolume(100, muted: false);
    try {
      _take(await system.read());
    } on Exception {
      // The state keeps the last volume; the next change corrects it.
    }
    _changes ??= system.changes.listen((now) {
      if (_setting > 0 || (now.volume == volume && now.muted == muted)) {
        return;
      }
      _take(now);
      onChange();
    });
  }

  Future<void> unfollow() async {
    await _changes?.cancel();
    _changes = null;
  }

  void _take(VolumeState now) {
    volume = now.volume;
    muted = now.muted;
  }
}
