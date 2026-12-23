import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:ketoclub/theme/loader_colors.dart';
import 'package:ketoclub/widgets/komeet_mark.dart';

/// How long one landing takes, from the comet's arrival to its leaving
/// (issue #846).
const Duration cometLandingPeriod = Duration(milliseconds: 3800);

/// Whether the platform asks for reduced motion
/// ([MediaQueryData.disableAnimations]): the loaders then hold still.
bool loaderMotionReduced(BuildContext context) =>
    MediaQuery.maybeDisableAnimationsOf(context) ?? false;

/// Komeet's loading animation (issue #846, architecture.md D79): the logo's
/// comet flies in on an arc, straightens up and lands as a map pin; its two
/// streaks open into a fork and a knife, and its eye becomes a plate. Then
/// the table is cleared and the comet flies off, over and over.
///
/// [size] is the side of the square it fills. The square is a round window:
/// the comet comes out of its faded edge and leaves into it.
///
/// With reduced motion ([loaderMotionReduced]) it holds still as the
/// finished picture, the comet landed and the table laid, and schedules no
/// frames. Decorative: the widget that shows it names the wait for a screen
/// reader.
///
/// `web/index.html` and `web/splash.css` draw the same picture with the same
/// timing for the web splash, larger and with the map's roads under it:
/// change both.
class CometLanding extends StatefulWidget {
  /// A landing [size] logical pixels square.
  const new({required this.size, super.key});

  /// The side of the square the landing fills.
  final double size;

  @override
  State<CometLanding> createState() => _CometLandingState();
}

class _CometLandingState extends State<CometLanding>
    with SingleTickerProviderStateMixin {
  late final AnimationController _landing = AnimationController(
    vsync: this,
    duration: cometLandingPeriod,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (loaderMotionReduced(context)) {
      _landing
        ..stop()
        ..value = CometLandingPainter.finished;
    } else if (!_landing.isAnimating) {
      _landing
        ..value = 0
        ..repeat();
    }
  }

  @override
  void dispose() {
    _landing.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: RepaintBoundary(
        child: CustomPaint(
          size: Size.square(widget.size),
          painter: CometLandingPainter(
            progress: _landing,
            colors: LoaderColors.of(context),
          ),
        ),
      ),
    );
  }
}

/// Paints one moment of the landing, [progress] of the way through it,
/// from the design's drawing.
class CometLandingPainter extends CustomPainter {
  /// Paints the moment [progress] is at, in [colors], and again whenever
  /// it moves.
  new({required this.progress, required this.colors})
    : super(repaint: progress);

  /// How far through one landing it is, from 0 to 1.
  final Animation<double> progress;

  /// The colours to paint it in.
  final LoaderColors colors;

  /// The moment everything is in place: the comet landed, the table laid.
  static const double finished = 0.74;

  /// The round window onto the drawing: its centre and its radius.
  static const Offset _windowCentre = Offset(99, 98);
  static const double _windowRadius = 82;

  /// The point the comet swings round, far left of where it lands.
  static const Offset _pivot = Offset(-20, 110);

  /// The head's centre once landed, and the point it lands on.
  static const Offset _head = Offset(100, 76);
  static const Offset _ground = Offset(100, 153);

  /// The comet's outline round its head's centre, a little bigger than the
  /// mark's.
  static final Path body = cometBody(
    radius: 29,
    shoulder: const Offset(26.49, 11.8),
    hip: const Offset(19.18, 28.22),
    waist: const Offset(3.77, 50.45),
    tip: 77,
  );

  static final Path _streaks = Path()
    ..moveTo(75.06, 105.58)
    ..lineTo(75.06, 126.75)
    ..moveTo(124.94, 105.58)
    ..lineTo(124.94, 117.18);

  static const Radius _tine = Radius.circular(1.45);
  static const Radius _gap = Radius.circular(0.93);

  /// The fork, three tines up, round its own middle.
  static final Path fork = Path()
    ..moveTo(-6.2, -7)
    ..lineTo(-6.2, -17.55)
    ..arcToPoint(const Offset(-3.3, -17.55), radius: _tine)
    ..lineTo(-3.3, -8.93)
    ..arcToPoint(const Offset(-1.45, -8.93), radius: _gap, clockwise: false)
    ..lineTo(-1.45, -17.55)
    ..arcToPoint(const Offset(1.45, -17.55), radius: _tine)
    ..lineTo(1.45, -8.93)
    ..arcToPoint(const Offset(3.3, -8.93), radius: _gap, clockwise: false)
    ..lineTo(3.3, -17.55)
    ..arcToPoint(const Offset(6.2, -17.55), radius: _tine)
    ..lineTo(6.2, -7)
    ..cubicTo(6.2, -1.11, 2.5, -2.04, 2.5, 3.54)
    ..lineTo(1.12, 17)
    ..arcToPoint(const Offset(-1.12, 17), radius: const Radius.circular(1.12))
    ..lineTo(-2.5, 3.54)
    ..cubicTo(-2.5, -2.04, -6.2, -1.11, -6.2, -7)
    ..close();

  /// The knife, its edge outwards, round its own middle.
  static final Path knife = Path()
    ..moveTo(-2.4, -18)
    ..cubicTo(4.6, -14, 5, -5, 4.2, 1.5)
    ..lineTo(2.3, 1.5)
    ..lineTo(1.6, 13.5)
    ..arcToPoint(const Offset(-2, 13.5), radius: const Radius.circular(1.8))
    ..close();

  // The timing, as the design gives it: each key is a moment of the period,
  // the value it reaches there and the curve it leaves by. `web/splash.css`
  // holds the same numbers.
  static const _rotation = _Track([
    _Key(0, 125, Cubic(0.2, 0.5, 0.3, 1)),
    _Key(0.44, 0),
    _Key(0.78, 0, Cubic(0.6, 0, 0.9, 0.6)),
    _Key(1, -125),
  ]);
  static const _lift = _Track([
    _Key(0.4, -16, Cubic(0.6, 0, 0.9, 0.5)),
    _Key(0.51, 0, Curves.easeOut),
    _Key(0.56, -4, Curves.easeIn),
    _Key(0.61, 0),
  ]);
  static const _streakOpacity = _Track([
    _Key(0.24, 1),
    _Key(0.44, 0),
    _Key(0.8, 0),
    _Key(0.9, 1),
  ]);
  static const _nearScale = _Track([_Key(0.5, 0.2), _Key(0.64, 1)]);
  static const _nearOpacity = _Track([
    _Key(0.5, 0),
    _Key(0.52, 0.8),
    _Key(0.78, 0.8),
    _Key(0.88, 0),
  ]);
  static const _farScale = _Track([_Key(0.52, 0.2), _Key(0.72, 1)]);
  static const _farOpacity = _Track([
    _Key(0.52, 0),
    _Key(0.56, 0.5),
    _Key(0.72, 0.35),
    _Key(0.78, 0.35),
    _Key(0.88, 0),
  ]);
  static const _open = Cubic(0.2, 0.8, 0.3, 1.3);
  static const _forkOpening = _Track([
    _Key(0.51, 0, _open),
    _Key(0.62, 1),
    _Key(0.76, 1, Curves.easeIn),
    _Key(0.83, 0),
  ]);
  static const _forkOpacity = _Track([
    _Key(0.51, 0, _open),
    _Key(0.53, 1),
    _Key(0.76, 1, Curves.easeIn),
    _Key(0.83, 0),
  ]);
  static const _knifeOpening = _Track([
    _Key(0.54, 0, _open),
    _Key(0.65, 1),
    _Key(0.76, 1, Curves.easeIn),
    _Key(0.83, 0),
  ]);
  static const _knifeOpacity = _Track([
    _Key(0.54, 0, _open),
    _Key(0.56, 1),
    _Key(0.76, 1, Curves.easeIn),
    _Key(0.83, 0),
  ]);
  static const _plateScale = _Track([
    _Key(0.55, 0, Cubic(0.2, 0.8, 0.3, 1.2)),
    _Key(0.66, 1),
    _Key(0.76, 1),
    _Key(0.84, 0),
  ]);

  @override
  void paint(Canvas canvas, Size size) {
    final t = progress.value;
    final square = Offset.zero & size;
    canvas
      // A layer of its own, so the window's edge can fade all of it.
      ..saveLayer(square, Paint())
      ..save()
      ..translate(size.width / 2, size.height / 2)
      ..scale(size.shortestSide / 2 / _windowRadius)
      ..translate(-_windowCentre.dx, -_windowCentre.dy);

    _ripple(canvas, 20, 7, _nearScale.at(t), _nearOpacity.at(t));
    _ripple(canvas, 38, 13, _farScale.at(t), _farOpacity.at(t));

    canvas
      ..save()
      ..translate(_pivot.dx, _pivot.dy)
      ..rotate(_rotation.at(t) * math.pi / 180)
      ..translate(-_pivot.dx, -_pivot.dy + _lift.at(t))
      ..drawPath(
        _streaks,
        cometStroke(_faded(colors.glow, _streakOpacity.at(t)), 5),
      );
    _cutlery(
      canvas,
      fork,
      at: const Offset(58, 128),
      from: const Offset(75, 116),
      opening: _forkOpening.at(t),
      opacity: _forkOpacity.at(t),
    );
    _cutlery(
      canvas,
      knife,
      at: const Offset(142, 128),
      from: const Offset(125, 112),
      opening: _knifeOpening.at(t),
      opacity: _knifeOpacity.at(t),
    );
    canvas.translate(_head.dx, _head.dy);
    drawCometBody(canvas, body, colors.comet);
    final glow = Paint()..color = colors.glow;
    canvas
      ..drawCircle(Offset.zero, 15.5, glow)
      ..scale(_plateScale.at(t))
      ..drawCircle(Offset.zero, 20.5, Paint()..color = colors.plate)
      ..drawCircle(Offset.zero, 15, cometStroke(colors.comet, 1.8))
      ..drawCircle(Offset.zero, 10, glow)
      ..restore()
      ..restore()
      // The whole layer, not the square: a square's soft edge would let a
      // hairline of the comet through.
      ..drawPaint(
        Paint()
          ..blendMode = BlendMode.dstIn
          ..shader = ui.Gradient.radial(
            square.center,
            size.shortestSide / 2,
            // Only their alpha is used.
            [colors.comet, colors.comet.withValues(alpha: 0)],
            const [0.88, 1],
          ),
      )
      ..restore();
  }

  /// One ring on the ground, [rx] by [ry], at [scale] and [opacity].
  void _ripple(
    Canvas canvas,
    double rx,
    double ry,
    double scale,
    double opacity,
  ) {
    canvas
      ..save()
      ..translate(_ground.dx, _ground.dy)
      ..scale(scale)
      ..drawOval(
        Rect.fromCenter(center: Offset.zero, width: rx * 2, height: ry * 2),
        cometStroke(_faded(colors.glow, opacity), 3),
      )
      ..restore();
  }

  /// [shape] laid beside the pin, centred [at], [opening] of the way out of
  /// the streak whose middle is [from].
  void _cutlery(
    Canvas canvas,
    Path shape, {
    required Offset at,
    required Offset from,
    required double opening,
    required double opacity,
  }) {
    // Folded, it lies 16 nearer the pin, a tenth as wide and half as tall.
    final folded = at.dx < from.dx ? 16.0 : -16.0;
    canvas
      ..save()
      ..translate(from.dx + folded * (1 - opening), from.dy)
      ..scale(0.1 + 0.9 * opening, 0.5 + 0.5 * opening)
      ..translate(at.dx - from.dx, at.dy - from.dy)
      ..scale(1.75)
      ..drawPath(shape, Paint()..color = _faded(colors.glow, opacity))
      ..restore();
  }

  static Color _faded(Color color, double opacity) =>
      color.withValues(alpha: color.a * opacity.clamp(0, 1));

  @override
  bool shouldRepaint(CometLandingPainter oldDelegate) =>
      oldDelegate.progress != progress || oldDelegate.colors != colors;
}

/// One value's keyframes over the landing, as CSS reads them.
class _Track {
  const new(this.keys);

  final List<_Key> keys;

  /// The value at moment [t]: the first key's before it, the last key's
  /// after it, and between two keys along the earlier one's curve.
  double at(double t) {
    if (t <= keys.first.moment) return keys.first.value;
    for (var i = 1; i < keys.length; i++) {
      final from = keys[i - 1];
      final to = keys[i];
      if (t >= to.moment) continue;
      final along = (t - from.moment) / (to.moment - from.moment);
      return from.value + (to.value - from.value) * from.curve.transform(along);
    }
    return keys.last.value;
  }
}

/// [value] at [moment] of the landing, left along [curve]. A key with no
/// curve of its own is left along [Curves.ease], CSS's default.
class _Key {
  const new(this.moment, this.value, [this.curve = Curves.ease]);

  final double moment;
  final double value;
  final Curve curve;
}
