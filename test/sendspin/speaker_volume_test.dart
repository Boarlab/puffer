import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:puffer/sendspin/session.dart';
import 'package:puffer/sendspin/speaker_volume.dart';
import 'package:puffer/sendspin/system_volume.dart';

class GainOutput implements SendspinAudioOutput {
  (int, bool)? gain;

  @override
  void setVolume(int volume, {required bool muted}) => gain = (volume, muted);
  @override
  void start(AudioFormat format) {}
  @override
  void chunk(int localTimestamp, Uint8List pcm) {}
  @override
  void clear() {}
  @override
  void stop() {}
  @override
  int get latencyMs => 0;
}

/// A device volume of 15 steps, as the media volume of many Android phones.
class FakeSystemVolume implements SystemVolume {
  int step = 10;
  bool muted = false;
  final _changes = StreamController<VolumeState>.broadcast();
  bool get listened => _changes.hasListener;

  VolumeState get _now => (volume: (step * 100 / 15).round(), muted: muted);

  void press(int steps) {
    step = (step + steps).clamp(0, 15);
    _changes.add(_now);
  }

  @override
  Future<VolumeState> read() async => _now;
  @override
  Future<void> setVolume(int volume) async {
    step = (volume * 15 / 100).round();
    _changes.add(_now);
  }

  @override
  Future<void> setMuted(bool muted) async {
    this.muted = muted;
    _changes.add(_now);
  }

  @override
  Stream<VolumeState> get changes => _changes.stream;
}

void main() {
  test(
    'the speaker takes the volume of the device and plays its samples unscaled',
    () async {
      final output = GainOutput();
      final system = FakeSystemVolume();
      final v = SpeakerVolume(output, system);
      await v.follow(() {});
      expect(v.volume, 67);
      expect(output.gain, (100, false));
    },
  );

  test('Music Assistant sets the device volume, and the state reports the step the device took', () async {
    final output = GainOutput();
    final system = FakeSystemVolume();
    final v = SpeakerVolume(output, system);
    var changes = 0;
    await v.follow(() => changes++);
    await v.setVolume(50);
    await pumpEventQueue();
    expect(system.step, 8);
    expect(v.volume, 53);
    // The echo of its own change is no change to report.
    expect(changes, 0);
    expect(output.gain, (100, false));
    await v.setMuted(true);
    expect(system.muted, isTrue);
  });

  test('a press of the volume buttons reaches Music Assistant', () async {
    final system = FakeSystemVolume();
    final v = SpeakerVolume(GainOutput(), system);
    var changes = 0;
    await v.follow(() => changes++);
    system.press(-2);
    await pumpEventQueue();
    expect(changes, 1);
    expect(v.volume, 53);
  });

  test('nothing listens to the device once the player role ends', () async {
    final system = FakeSystemVolume();
    final v = SpeakerVolume(GainOutput(), system);
    await v.follow(() {});
    expect(system.listened, isTrue);
    await v.unfollow();
    expect(system.listened, isFalse);
  });

  test('without a device volume the speaker scales its samples', () async {
    final output = GainOutput();
    final v = SpeakerVolume(output, null);
    await v.follow(() {});
    await v.setVolume(40);
    expect(output.gain, (40, false));
    await v.setMuted(true);
    expect(output.gain, (40, true));
  });

  test(
    'a device whose volume cannot be read leaves the volume to the samples',
    () async {
      final output = GainOutput();
      final v = SpeakerVolume(output, BrokenSystemVolume(failRead: true));
      await v.follow(() {});
      expect(v.system, isNull);
      await v.setVolume(30);
      expect(output.gain, (30, false));
    },
  );

  test(
    'a device that refuses a volume scales the samples from then on',
    () async {
      final output = GainOutput();
      final system = BrokenSystemVolume(failSet: true);
      final v = SpeakerVolume(output, system);
      await v.follow(() {});
      expect(output.gain, (100, false));
      await v.setVolume(30);
      expect(v.system, isNull);
      expect(output.gain, (30, false));
      expect(system.listened, isFalse);
    },
  );
}

/// A device volume that fails, as on a computer with no sound server or an output with no volume control.
class BrokenSystemVolume extends FakeSystemVolume {
  BrokenSystemVolume({this.failRead = false, this.failSet = false});

  final bool failRead;
  final bool failSet;

  @override
  Future<VolumeState> read() =>
      failRead ? Future.error(Exception('no sound server')) : super.read();

  @override
  Future<void> setVolume(int volume) => failSet
      ? Future.error(Exception('no volume control'))
      : super.setVolume(volume);
}
