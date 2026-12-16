import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:puffer/sendspin/pcm_output.dart';
import 'package:puffer/sendspin/session.dart';

/// A device whose clock the test advances; it plays [rate] frames per second, faster by [ppm] millionths, and reads in callbacks of 10 ms that [late] can delay.
class FakeDevice implements PcmDevice {
  FakeDevice(this.rate, {this.ppm = 0, this.late});

  final int rate;
  final int ppm;

  /// How late, in nanoseconds, each callback runs after its due time.
  final int Function()? late;
  double _due = 0;
  int now = 1000000000;
  final written = <int>[];
  int _read = 0;
  (int, int)? _callback;
  double amplitude = 1;
  @override
  int latencyFrames = 480;

  @override
  bool open({
    required int sampleRate,
    required int channels,
    required int capacityFrames,
  }) => true;
  @override
  void close() {}
  @override
  int write(Int16List samples) {
    for (var i = 0; i < samples.length; i += 2) {
      written.add(samples[i]);
    }
    return samples.length ~/ 2;
  }

  @override
  int get writePosition => written.length;
  @override
  int get readPosition => _read;
  @override
  int get nowNs => now;
  @override
  void clear() => written.length = _read;
  @override
  set volume(double value) => amplitude = value;
  @override
  (int, int)? lastCallback() => _callback;

  /// Advances the clock by 10 ms and lets the device read that much.
  void tick() {
    _callback = (_read, now + (late?.call() ?? 0));
    _due += rate * (1 + ppm / 1e6) / 100;
    _read = _due.floor().clamp(0, written.length);
    now += 10000000;
  }
}

/// A stereo chunk whose left samples count up from [first].
Uint8List chunk(int first, int frames) {
  final samples = Int16List(frames * 2);
  for (var i = 0; i < frames; i++) {
    samples[i * 2] = first + i;
  }
  return samples.buffer.asUint8List();
}

void main() {
  const format = AudioFormat(
    codec: 'pcm',
    sampleRate: 48000,
    channels: 2,
    bitDepth: 16,
  );

  test('the first chunk is preceded by silence until its timestamp', () {
    final device = FakeDevice(48000);
    final output = ScheduledPcmOutput(device)..start(format);
    device.tick();
    // Due 200 ms after the device clock's "now"; the session clock maps 1:1 onto the device clock here.
    final dueMicros = monotonicMicros() + 200000;
    output.chunk(dueMicros, chunk(1, 960));
    // Silence plays until the clock has its average, then the chunk is placed by it.
    for (var i = 0; i < 20; i++) {
      output.fill();
      device.tick();
    }
    final silence = device.written.indexWhere((s) => s == 1);
    // 200 ms minus the 10 ms latency of 480 frames, give or take a little of the time the test itself takes.
    expect(silence, closeTo(48000 * 0.19, 48000 * 0.01));
    output.stop();
  });

  test('a late chunk skips the frames whose time has passed', () {
    final device = FakeDevice(48000);
    final output = ScheduledPcmOutput(device)..start(format);
    device.tick();
    output.chunk(monotonicMicros() - 5000, chunk(1, 960));
    output.fill();
    expect(device.written.first, greaterThan(1));
    output.stop();
  });

  test('consecutive chunks play back to back without silence', () {
    final device = FakeDevice(48000);
    final output = ScheduledPcmOutput(device)..start(format);
    device.tick();
    final start = monotonicMicros() + 100000;
    for (var i = 0; i < 5; i++) {
      output.chunk(start + i * 20000, chunk(1 + i * 960, 960));
    }
    output.fill();
    final first = device.written.indexOf(1);
    final played = device.written.sublist(first, first + 5 * 960);
    // Corrections touch at most a frame per chunk.
    var gaps = 0;
    for (var i = 1; i < played.length; i++) {
      if (played[i] != played[i - 1] + 1) gaps++;
    }
    expect(gaps, lessThanOrEqualTo(5));
    output.stop();
  });

  /// Streams [seconds] of chunks of 20 ms to [device], queued a second ahead and filled every 10 ms as the app does, and returns the left samples from the first chunk on. The first chunk is due 200 ms after the output starts, plus at least [gapMicros] of real time.
  List<int> stream(FakeDevice device, int seconds, {int gapMicros = 0}) {
    final output = ScheduledPcmOutput(device)..start(format);
    final gap = Stopwatch()..start();
    while (gap.elapsedMicroseconds < gapMicros) {}
    final base = monotonicMicros() + 200000;
    var sent = 0;
    for (var t = 0; t < seconds * 100; t++) {
      while (sent * 20 < t * 10 + 1000) {
        output.chunk(
          base + sent * 20000,
          chunk((1 + sent * 960) & 0x7FFF, 960),
        );
        sent++;
      }
      device.tick();
      output.fill();
    }
    output.stop();
    return device.written.sublist(device.written.indexOf(1));
  }

  /// The places where consecutive samples do not step by +1, as (index, step): a step of 0 is a repeated frame, 2 a dropped one.
  List<(int, int)> breaks(List<int> played) => [
    for (var i = 1; i < played.length; i++)
      if ((played[i] - played[i - 1]) & 0x7FFF case final step when step != 1)
        (i, step),
  ];

  test('a stream on a device whose callbacks run late by a varying amount '
      'plays untouched', () {
    // As measured on a desktop: callbacks late by up to 3 ms, and by 10 ms one time in thirty.
    final random = Random(1);
    final device = FakeDevice(
      48000,
      late: () => random.nextInt(30) == 0 ? 10000000 : random.nextInt(3000000),
    );
    final played = stream(device, 10);
    expect(played.length, greaterThan(48000 * 9));
    final found = breaks(played);
    // The first chunk is placed by one callback, before the average exists; pulling that placement in takes single frames, in the first two seconds only.
    expect(found.every((b) => b.$2 == 0 || b.$2 == 2), isTrue);
    expect(found.where((b) => b.$1 > 48000 * 2), isEmpty);
  });

  test('a first chunk placed by one callback is brought in within two '
      'seconds', () {
    // These gaps leave the first chunk too little time to wait for the average, so one callback, late by up to 3 ms, places it.
    for (final gap in [22000, 26000, 30000, 114000, 118000]) {
      final random = Random(1);
      final device = FakeDevice(
        48000,
        late: () =>
            random.nextInt(30) == 0 ? 10000000 : random.nextInt(3000000),
      );
      final found = breaks(stream(device, 10, gapMicros: gap));
      expect(found.where((b) => b.$1 > 48000 * 2), isEmpty, reason: 'gap $gap');
    }
  });

  test('a device that plays slightly fast is held in time by single repeated '
      'frames', () {
    final random = Random(2);
    final device = FakeDevice(
      48000,
      ppm: 200,
      late: () => random.nextInt(3000000),
    );
    final found = breaks(stream(device, 30));
    // Single frames only, and after the start only repeats.
    expect(found.every((b) => b.$2 == 0 || b.$2 == 2), isTrue);
    expect(found.where((b) => b.$1 > 48000 * 2 && b.$2 != 0), isEmpty);
    // 200 ppm for 30 s is 288 frames, less the millisecond left alone.
    final repeats = found.where((b) => b.$2 == 0).length;
    expect(repeats, inInclusiveRange(200, 300));
  });

  test('volume follows the perceived loudness curve and mute', () {
    final device = FakeDevice(48000);
    final output = ScheduledPcmOutput(device)..start(format);
    output.setVolume(50, muted: false);
    expect(device.amplitude, closeTo(0.3536, 0.001));
    output.setVolume(50, muted: true);
    expect(device.amplitude, 0);
    output.stop();
  });
}
