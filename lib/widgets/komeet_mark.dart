import 'package:flutter/widgets.dart';
import 'package:ketoclub/theme/loader_colors.dart';

/// Komeet's logo mark (issue #869, architecture.md D79): a comet that is
/// also a map pin, its head up and to the right, its tail ending in the
/// pin's point, with a streak on either side of the tail.
///
/// Drawn flat at [size] logical pixels square in the theme's
/// [LoaderColors], with no background of its own. A screen reader hears
/// [semanticLabel], or nothing when it is null.
///
/// `assets/icon/komeet_mark.svg`, the source of every icon file, holds the
/// same two drawings; `test/widgets/komeet_mark_test.dart` compares them.
class KomeetMark extends StatelessWidget {
  /// The mark at [size].
  const new({required this.size, this.semanticLabel, super.key});

  /// The side of the square the mark is drawn in.
  final double size;

  /// What a screen reader calls the mark.
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final mark = CustomPaint(
      size: Size.square(size),
      painter: KomeetMarkPainter(
        colors: LoaderColors.of(context),
        small: size <= 64,
      ),
    );
    final label = semanticLabel;
    if (label == null) return ExcludeSemantics(child: mark);
    return Semantics(image: true, label: label, child: mark);
  }
}

/// Paints the mark into whatever square it is given, from the design's
/// 100 × 100 drawing.
class KomeetMarkPainter extends CustomPainter {
  /// Paints the mark in [colors], in its [small] drawing or its large one.
  const new({required this.colors, required this.small});

  /// The colours to paint it in.
  final LoaderColors colors;

  /// Whether to paint the drawing made for 64px and less: a bigger head
  /// and thicker streaks, so both still read there.
  final bool small;

  /// The side of the square the shapes below are drawn in.
  static const double _unit = 100;

  /// The comet's outline round its head's centre, upright.
  static Path bodyOf({required bool small}) => small
      ? cometBody(
          radius: 28,
          shoulder: const Offset(25.58, 11.39),
          hip: const Offset(18.52, 27.25),
          waist: const Offset(3.64, 50.4),
          tip: 76,
        )
      : cometBody(
          radius: 27,
          shoulder: const Offset(24.67, 10.98),
          hip: const Offset(17.86, 26.27),
          waist: const Offset(3.51, 50.35),
          tip: 75,
        );

  /// The two streaks beside the tail, the left one longer.
  static Path streaksOf({required bool small}) => small
      ? (Path()
          ..moveTo(-24.08, 28.56)
          ..lineTo(-24.08, 49)
          ..moveTo(24.08, 28.56)
          ..lineTo(24.08, 39.76))
      : (Path()
          ..moveTo(-23.22, 27.54)
          ..lineTo(-23.22, 47.25)
          ..moveTo(23.22, 27.54)
          ..lineTo(23.22, 38.34));

  @override
  void paint(Canvas canvas, Size size) {
    // Where the head's centre sits, so that the leaning comet is centred.
    final head = small
        ? const Offset(63.22, 36.78)
        : const Offset(63.37, 36.63);
    canvas
      ..save()
      ..scale(size.width / _unit, size.height / _unit)
      ..translate(head.dx, head.dy)
      ..rotate(0.7853981633974483) // An eighth of a turn.
      ..drawPath(
        streaksOf(small: small),
        cometStroke(colors.glow, small ? 6.5 : 5),
      );
    drawCometBody(canvas, bodyOf(small: small), colors.comet);
    canvas
      ..drawCircle(Offset.zero, 14.5, Paint()..color = colors.glow)
      ..restore();
  }

  @override
  bool shouldRepaint(KomeetMarkPainter oldDelegate) =>
      oldDelegate.colors != colors || oldDelegate.small != small;
}

/// The comet's outline, upright round its head's centre: a circle of
/// [radius] from one [shoulder] over the top to the other, and from each
/// shoulder a curve through [hip] and [waist] to the point, [tip] below the
/// centre. The offsets are the right-hand side's; the left mirrors them.
Path cometBody({
  required double radius,
  required Offset shoulder,
  required Offset hip,
  required Offset waist,
  required double tip,
}) => Path()
  ..moveTo(shoulder.dx, shoulder.dy)
  ..cubicTo(hip.dx, hip.dy, waist.dx, waist.dy, 0, tip)
  ..cubicTo(-waist.dx, waist.dy, -hip.dx, hip.dy, -shoulder.dx, shoulder.dy)
  ..arcToPoint(shoulder, radius: Radius.circular(radius), largeArc: true)
  ..close();

/// Draws [body] on [canvas] filled in [color], with the thin outline that
/// rounds its point.
void drawCometBody(Canvas canvas, Path body, Color color) {
  canvas
    ..drawPath(body, Paint()..color = color)
    ..drawPath(body, cometStroke(color, 2)..strokeJoin = StrokeJoin.round);
}

/// A round-ended line [width] wide in [color].
Paint cometStroke(Color color, double width) => Paint()
  ..color = color
  ..style = PaintingStyle.stroke
  ..strokeWidth = width
  ..strokeCap = StrokeCap.round;
