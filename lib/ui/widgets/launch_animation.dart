// Puffer launch animation — a Flutter port of the approved launch film.
//
// A round coral body with a dark eye at the top right draws on, fills and puffs up, spines rise all round like a waveform, the eye glides to the centre and grows into the record, the grooves draw in while the record turns into place, the vermilion label and the spindle pop in, a sheen catches the record, and the "Puffer" wordmark settles beneath. The last frame is the app icon.
//
// No dependencies beyond Flutter. The wordmark uses the bundled "LibreFranklin" font family (assets/fonts/LibreFranklin-SemiBold.ttf, weight 600); declare it in pubspec.yaml or pass another [fontFamily].
//
// Usage:
//   PufferLaunchAnimation(onFinished: () => Navigator.of(context).pushReplacement(...))

import 'dart:math' as math;
import 'dart:ui' show PathMetric;

import 'package:material_ui/material_ui.dart';

import 'puffer_shape.dart';

class PufferLaunchAnimation extends StatefulWidget {
  const PufferLaunchAnimation({
    super.key,
    this.markSize = 200,
    this.color = const Color(0xFFF5F5F7),
    this.background = const Color(0xFF0D0E11),
    this.fontFamily = 'LibreFranklin',
    this.showWordmark = true,
    this.onFinished,
  });

  /// Size of the mark's 100×100 drawing box, in logical pixels.
  final double markSize;

  /// The colour of the wordmark; the mark keeps its own colours.
  final Color color;
  final Color background;
  final String fontFamily;
  final bool showWordmark;

  /// Called once, when the animation has finished (after 3.6 s).
  final VoidCallback? onFinished;

  /// Total length of the animation.
  static const Duration duration = Duration(milliseconds: 3600);

  @override
  State<PufferLaunchAnimation> createState() => _PufferLaunchAnimationState();
}

class _PufferLaunchAnimationState extends State<PufferLaunchAnimation>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  bool _reported = false;

  @override
  void initState() {
    super.initState();
    _controller =
        AnimationController(
          vsync: this,
          duration: PufferLaunchAnimation.duration,
        )..addStatusListener((status) {
          if (status == AnimationStatus.completed && !_reported) {
            _reported = true;
            widget.onFinished?.call();
          }
        });
    // Respect the system "reduce motion" setting: jump to the final frame.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) {
        _controller.value = 1;
      } else {
        _controller.forward();
      }
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.markSize;
    return ColoredBox(
      color: widget.background,
      child: Center(
        child: AnimatedBuilder(
          animation: _controller,
          builder: (context, _) {
            final t =
                _controller.value * 3.6; // seconds, same timeline as the film
            final puff = _lerp(0.88, 1, _eob(_seg(t, 0.85, 1.5), 1.6));
            final rise = _lerp(110 / 520, 0, _eio(_seg(t, 2.55, 3.1))) * s;
            final breathe = t > 3.1
                ? 1 + 0.008 * math.sin(2 * math.pi * (t - 3.1) / 3)
                : 1.0;
            final w = _eo(_seg(t, 2.75, 3.25));
            final fontSize = s * 150 / 520;
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Transform.translate(
                  offset: Offset(0, rise),
                  child: Transform.scale(
                    scale: puff * breathe,
                    child: SizedBox.square(
                      dimension: s,
                      child: CustomPaint(painter: _PufferPainter(t)),
                    ),
                  ),
                ),
                if (widget.showWordmark) ...[
                  SizedBox(height: s * 50 / 520),
                  Opacity(
                    opacity: w.clamp(0.0, 1.0),
                    child: Transform.translate(
                      offset: Offset(0, _lerp(30 / 520, 0, w) * s),
                      child: Text(
                        'Puffer',
                        textHeightBehavior: const TextHeightBehavior(
                          applyHeightToFirstAscent: false,
                          applyHeightToLastDescent: false,
                        ),
                        style: TextStyle(
                          fontFamily: widget.fontFamily,
                          fontWeight: FontWeight.w600,
                          fontSize: fontSize,
                          height: 1,
                          color: widget.color,
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}

class _PufferPainter extends CustomPainter {
  _PufferPainter(this.t);

  final double t;

  // The colours of the app icon.
  static const _vermilion = Color(0xFFC25B56);
  static const _blossom = Color(0xFFD69178);
  static const _record = Color(0xFF5E4541);
  static const _recordDeep = Color(0xFF1E1817);
  static const _paper = Color(0xFFE1D7C8);
  static const _sheen = Color(0xFFFFF4EA);
  static const _shadow = Color(0xFF2A1D17);

  /// The radii of the vermilion label and the spindle, as in the app icon.
  static const double _labelRadius = 7.2;
  static const double _spindleRadius = 1.8;

  static final Rect _disc = Rect.fromCircle(
    center: PufferShape.centre,
    radius: PufferShape.radius,
  );

  /// The spikes run from blossom at the top left to vermilion at the bottom right.
  static final Shader _spikeShader = const LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [_blossom, _vermilion],
  ).createShader(const Rect.fromLTWH(0, 0, 100, 100));

  /// The record runs from a warm brown at the top left to almost black at the bottom right.
  static final Shader _discShader = const LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [_record, _recordDeep],
  ).createShader(_disc);

  /// The first [f] (0..1) of [path]'s total length, for draw-on strokes.
  static Path _partial(Path path, double f) {
    if (f >= 1) return path;
    final out = Path();
    if (f <= 0) return out;
    final metrics = path.computeMetrics().toList();
    final total = metrics.fold<double>(
      0,
      (sum, PathMetric m) => sum + m.length,
    );
    var left = total * f;
    for (final m in metrics) {
      if (left <= 0) break;
      final take = math.min(left, m.length);
      out.addPath(m.extractPath(0, take), Offset.zero);
      left -= take;
    }
    return out;
  }

  /// The wedge of the record from [from] to [to] degrees, for the sheen.
  static Path _wedge(double from, double to) => Path()
    ..moveTo(50, 50)
    ..arcTo(_disc, from * math.pi / 180, (to - from) * math.pi / 180, false)
    ..close();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 100, size.height / 100);

    // Body: the outline draws on and the coral fills it, then the spines spring out and ripple like a waveform.
    final amp = _eob(_seg(t, 1.45, 2.3), 1.6);
    final wob = math.sin(math.pi * _seg(t, 2.0, 3.2)) * 0.35;
    final ph = t * 2 * math.pi * 1.6;
    final body = PufferShape.body(amp: amp, wobble: wob, phase: ph);
    final fill = _eo(_seg(t, 0.45, 1.0));
    if (fill > 0) {
      // The alpha of the colour fades the gradient in; its RGB is unused.
      canvas.drawPath(
        body,
        Paint()
          ..shader = _spikeShader
          ..color = Color.fromRGBO(0, 0, 0, fill),
      );
    }
    canvas.drawPath(
      _partial(body, _eio(_seg(t, -0.5, 0.55))),
      Paint()
        ..shader = _spikeShader
        ..style = PaintingStyle.stroke
        ..strokeWidth = PufferShape.bodyStroke
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round,
    );

    // Eye: pops in at the top right, glides to the centre and grows into the record, which casts a soft shadow.
    final pop = math.max(0.0, _eob(_seg(t, 0.55, 0.85), 1.8));
    if (pop > 0) {
      final p = _eio(_seg(t, 1.45, 2.25));
      final grow = _eio(_seg(t, 2.0, 2.5));
      final eye = Offset(
        _lerp(62, 50, p),
        _lerp(40, 50, p) - math.sin(math.pi * p) * 4,
      );
      final r = _lerp(3.6, PufferShape.radius, grow) * pop;
      if (grow > 0) {
        canvas.drawCircle(
          eye + Offset(0.8 * grow, 2.2 * grow),
          r + grow,
          Paint()
            ..color = _shadow.withValues(alpha: 0.45 * grow)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.6),
        );
      }
      canvas.drawCircle(eye, r, Paint()..shader = _discShader);
    }

    // Record: the grooves draw in while the disc turns into place, then the label and the spindle pop in.
    canvas.save();
    canvas.translate(50, 50);
    canvas.rotate(_lerp(-90, 0, _eo(_seg(t, 2.1, 3.1))) * math.pi / 180);
    canvas.translate(-50, -50);
    canvas.drawPath(
      _partial(PufferShape.grooves(), _eio(_seg(t, 2.3, 2.9))),
      Paint()
        ..color = _paper
        ..style = PaintingStyle.stroke
        ..strokeWidth = PufferShape.grooveStroke
        ..strokeCap = StrokeCap.round,
    );
    canvas.restore();
    final label = math.max(0.0, _eob(_seg(t, 2.35, 2.65), 1.8));
    if (label > 0) {
      canvas.drawCircle(
        PufferShape.centre,
        _labelRadius * label,
        Paint()..color = _vermilion,
      );
    }
    final spindle = math.max(0.0, _eob(_seg(t, 2.5, 2.75), 1.8));
    if (spindle > 0) {
      canvas.drawCircle(
        PufferShape.centre,
        _spindleRadius * spindle,
        Paint()..color = _paper,
      );
    }

    // Sheen: the light the record catches. It stays put while the record turns under it.
    final sheen = _eo(_seg(t, 2.9, 3.4));
    if (sheen > 0) {
      canvas.save();
      canvas.clipPath(Path()..addOval(_disc));
      final light = Paint()
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.2);
      canvas.drawPath(
        _wedge(-75, -35),
        light..color = _sheen.withValues(alpha: 0.2 * sheen),
      );
      canvas.drawPath(
        _wedge(105, 145),
        light..color = _sheen.withValues(alpha: 0.13 * sheen),
      );
      canvas.restore();
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_PufferPainter old) => old.t != t;
}

// Timing helpers, identical to the film's.
double _seg(double t, double a, double b) =>
    ((t - a) / (b - a)).clamp(0.0, 1.0);
double _lerp(double a, double b, double k) => a + (b - a) * k;
double _eo(double x) => 1 - math.pow(1 - x, 3).toDouble();
double _eio(double x) =>
    x < 0.5 ? 4 * x * x * x : 1 - math.pow(-2 * x + 2, 3).toDouble() / 2;
double _eob(double x, [double s = 1.4]) {
  final y = x - 1;
  return 1 + (s + 1) * y * y * y + s * y * y;
}
