import 'dart:async';
import 'dart:collection';
import 'dart:math';
import 'dart:typed_data';

import 'session.dart';

/// The operations the scheduler needs from an audio device, so tests can simulate one.
abstract class PcmDevice {
  bool open({
    required int sampleRate,
    required int channels,
    required int capacityFrames,
  });
  void close();
  int write(Int16List samples);
  int get writePosition;
  int get readPosition;
  int get latencyFrames;
  int get nowNs;
  void clear();
  set volume(double amplitude);
  (int, int)? lastCallback();
}

class _Chunk {
  _Chunk(this.startNs, this.samples);

  /// When the first frame must leave the speaker, on the device clock.
  int startNs;
  Int16List samples;
}

/// When the device plays each ring position, on the device clock, averaged over its recent callbacks.
///
/// One callback says when the device asked for the frames at one position, but the audio thread runs late by a varying amount, by 0.2 ms from one callback to the next and up to 10 ms at times on a desktop, so a single callback is no measure of a timing error of a millisecond. The phase of each callback (its time less the duration of the frames before it) is the same for a device that plays at its rate; the mean of the last [_window] phases is steady to a few microseconds and still follows the slow drift between the sound card and the system clock.
class DeviceClock {
  DeviceClock(this.rate);

  final int rate;

  /// About 2.5 s of callbacks of 10 ms, 0.5 s of callbacks of 2 ms.
  static const _window = 256;

  /// Fewer callbacks than this give no estimate yet.
  static const _minimum = 16;

  final _phases = ListQueue<int>();
  int _sum = 0;
  int? _lastPosition;

  /// The duration of [frames] in nanoseconds, without overflow for days of audio.
  int durationNs(int frames) =>
      frames ~/ rate * 1000000000 + frames % rate * 1000000000 ~/ rate;

  /// Adds the callback that read from [position] at [atNs]. A callback that read nothing new, during an underrun or a repeat of the last one, says nothing of the rate.
  void add(int position, int atNs) {
    if (position == _lastPosition) return;
    _lastPosition = position;
    final phase = atNs - durationNs(position);
    _phases.add(phase);
    _sum += phase;
    if (_phases.length > _window) _sum -= _phases.removeFirst();
  }

  /// When the device asks for ring position 0, extrapolated; null until enough callbacks came.
  int? get phaseNs => _phases.length < _minimum ? null : _sum ~/ _phases.length;

  void reset() {
    _phases.clear();
    _sum = 0;
    _lastPosition = null;
  }
}

/// Plays Sendspin audio on a [PcmDevice] at the times the server asks for (spec: player v1, "Playback Synchronization").
///
/// [DeviceClock] gives the time at which the next written frame will play. Each chunk is written so its first frame lands at its timestamp. An error under [_startCorrectingNs] is left alone; above it one frame is dropped or repeated every [_slowIntervalMs] (every [_fastIntervalMs] above [_fastNs]) until the error falls under [_stopCorrectingNs], a change of rate of 0.02 % to 0.2 % that nobody hears. Only a start, an underrun or an error above [_snapNs] jumps, with silence or skipped frames, and when the chunk is not due for [_waitForClockNs] the jump waits, with silence, for the clock's average. A jump that could not wait lands by one callback, which may run a few milliseconds late, so it is corrected every [_fastIntervalMs] until the error falls under [_stopCorrectingNs].
class ScheduledPcmOutput implements SendspinAudioOutput {
  ScheduledPcmOutput(
    this.device, {
    this.onPlaybackStarted,
    this.onPlaybackStopped,
  });

  final PcmDevice device;
  final void Function()? onPlaybackStarted;
  final void Function()? onPlaybackStopped;

  /// How far ahead of the speaker audio is written.
  static const _aheadNs = 400 * 1000000;

  static const _startCorrectingNs = 1000 * 1000;
  static const _stopCorrectingNs = 250 * 1000;
  static const _fastNs = 5 * 1000 * 1000;
  static const _snapNs = 30 * 1000 * 1000;

  /// A jump to a chunk due later than this waits for the clock's average.
  static const _waitForClockNs = 100 * 1000 * 1000;
  static const _slowIntervalMs = 50;
  static const _fastIntervalMs = 10;

  AudioFormat? _format;
  final _queue = ListQueue<_Chunk>();
  Timer? _pump;
  DeviceClock? _clock;
  bool _resync = true;
  bool _correcting = false;

  /// Whether the last jump landed by one callback, before the clock had its average, and the error it left is not yet mended.
  bool _placedByCallback = false;

  /// Frames written since the last dropped or repeated frame.
  int _sinceCorrection = 0;
  int _calibrationNs = 0;
  double _volume = 1;
  bool _muted = false;

  @override
  int get latencyMs =>
      _format == null ? 50 : device.latencyFrames * 1000 ~/ _format!.sampleRate;

  @override
  void start(AudioFormat format) {
    if (format.codec != 'pcm' || format.bitDepth != 16) return;
    final current = _format;
    if (current == null ||
        current.sampleRate != format.sampleRate ||
        current.channels != format.channels) {
      device.close();
      if (!device.open(
        sampleRate: format.sampleRate,
        channels: format.channels,
        capacityFrames: format.sampleRate,
      )) {
        return;
      }
      _applyVolume();
      _clock = DeviceClock(format.sampleRate);
      onPlaybackStarted?.call();
    }
    _format = format;
    // The device clock and the monotonic clock of the session differ by a constant.
    _calibrationNs = device.nowNs - monotonicMicros() * 1000;
    _resync = true;
    _pump ??= Timer.periodic(const Duration(milliseconds: 10), (_) => fill());
  }

  @override
  void chunk(int localTimestamp, Uint8List pcm) {
    if (_format == null) return;
    final samples = Int16List(pcm.length ~/ 2);
    samples.buffer.asUint8List().setAll(0, pcm.sublist(0, samples.length * 2));
    _queue.add(_Chunk(localTimestamp * 1000 + _calibrationNs, samples));
  }

  @override
  void clear() {
    _queue.clear();
    device.clear();
    _resync = true;
  }

  @override
  void stop() {
    if (_format == null) return;
    _pump?.cancel();
    _pump = null;
    _queue.clear();
    device.close();
    _format = null;
    _clock = null;
    onPlaybackStopped?.call();
  }

  @override
  void setVolume(int volume, {required bool muted}) {
    // Perceived loudness to amplitude, as the specification recommends.
    _volume = pow(volume.clamp(0, 100) / 100, 1.5).toDouble();
    _muted = muted;
    _applyVolume();
  }

  void _applyVolume() => device.volume = _muted ? 0 : _volume;

  /// When the frame at ring position [position] will leave the speaker, on the device clock: from the averaged callbacks, or from the last one until enough came.
  int _playTimeNs(int position, int rate) {
    final clock = _clock!;
    final latencyNs = clock.durationNs(device.latencyFrames);
    if (clock.phaseNs case final phase?) {
      return phase + clock.durationNs(position) + latencyNs;
    }
    final callback = device.lastCallback();
    if (callback == null) {
      return device.nowNs +
          (position - device.readPosition) * 1000000000 ~/ rate +
          latencyNs;
    }
    final (readAt, at) = callback;
    return at + (position - readAt) * 1000000000 ~/ rate + latencyNs;
  }

  /// Writes queued audio until the device holds [_aheadNs] of it.
  void fill() {
    final format = _format;
    final clock = _clock;
    if (format == null || clock == null) return;
    final rate = format.sampleRate, channels = format.channels;
    if (device.writePosition - device.readPosition <= 0) {
      // An empty ring means an underrun: the device stalled, so its phase moved, and the next chunk jumps into place.
      _resync = true;
      clock.reset();
    } else if (device.lastCallback() case (final readAt, final at)) {
      clock.add(readAt, at);
    }
    while (_queue.isNotEmpty) {
      final buffered = device.writePosition - device.readPosition;
      if (buffered * 1000000000 ~/ rate >= _aheadNs) return;
      final chunk = _queue.first;
      final errorNs = chunk.startNs - _playTimeNs(device.writePosition, rate);
      final errorFrames = errorNs * rate ~/ 1000000000;
      if (_resync || errorNs.abs() > _snapNs) {
        if (clock.phaseNs == null && errorNs > _waitForClockNs) {
          // The chunk has time to spare: play silence until the clock has its average, so the jump lands by it rather than by one callback that may run 10 ms late.
          final missing = rate * 60 ~/ 1000 - buffered;
          if (missing > 0) device.write(Int16List(missing * channels));
          return;
        }
        _resync = false;
        _correcting = false;
        _placedByCallback = clock.phaseNs == null;
        if (errorFrames > 0) {
          // Early: wait with silence.
          device.write(Int16List(min(errorFrames, rate) * channels));
          continue;
        }
        // Late: skip the frames whose time has passed.
        final skip = -errorFrames;
        if (skip * channels >= chunk.samples.length) {
          _queue.removeFirst();
          continue;
        }
        chunk.samples = Int16List.sublistView(chunk.samples, skip * channels);
        chunk.startNs += skip * 1000000000 ~/ rate;
      } else {
        if (errorNs.abs() > _startCorrectingNs) {
          _correcting = true;
        } else if (errorNs.abs() < _stopCorrectingNs) {
          _correcting = false;
          if (clock.phaseNs != null) _placedByCallback = false;
        }
        final intervalMs = errorNs.abs() > _fastNs || _placedByCallback
            ? _fastIntervalMs
            : _slowIntervalMs;
        // Until the clock has its average, a single callback is too rough to correct by.
        if (_correcting &&
            clock.phaseNs != null &&
            _sinceCorrection >= rate * intervalMs ~/ 1000 &&
            chunk.samples.length > channels * 2) {
          _sinceCorrection = 0;
          if (errorNs < 0) {
            // Late: drop one frame.
            chunk.samples = Int16List.sublistView(chunk.samples, channels);
          } else {
            // Early: repeat the first frame.
            device.write(Int16List.sublistView(chunk.samples, 0, channels));
          }
        }
      }
      final written = device.write(chunk.samples);
      _sinceCorrection += written;
      if (written * channels < chunk.samples.length) {
        chunk.samples = Int16List.sublistView(
          chunk.samples,
          written * channels,
        );
        chunk.startNs += written * 1000000000 ~/ rate;
        return;
      }
      _queue.removeFirst();
    }
  }
}
