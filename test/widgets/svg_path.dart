import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';

/// The path [data] (an SVG `d` attribute) draws, for comparing a shape the
/// app draws with the same shape in an SVG file. Reads only what those files
/// use: absolute M, L, H, V, C, A and Z.
Path parseSvgPath(String data) {
  final path = Path();
  final tokens = RegExp(r'[A-Za-z]|-?\d*\.?\d+')
      .allMatches(data)
      .map((match) => match.group(0)!)
      .toList();
  var at = Offset.zero;
  var i = 0;
  double number() => double.parse(tokens[i++]);
  Offset point() => Offset(number(), number());
  var command = '';
  while (i < tokens.length) {
    // A command letter may be left out when it repeats.
    if (RegExp('[A-Za-z]').hasMatch(tokens[i])) command = tokens[i++];
    switch (command) {
      case 'M':
        at = point();
        path.moveTo(at.dx, at.dy);
      case 'L' || 'H' || 'V':
        at = switch (command) {
          'H' => Offset(number(), at.dy),
          'V' => Offset(at.dx, number()),
          _ => point(),
        };
        path.lineTo(at.dx, at.dy);
      case 'C':
        final (one, two) = (point(), point());
        at = point();
        path.cubicTo(one.dx, one.dy, two.dx, two.dy, at.dx, at.dy);
      case 'A':
        final radius = Radius.elliptical(number(), number());
        final rotation = number();
        final (large, clockwise) = (number() == 1, number() == 1);
        at = point();
        path.arcToPoint(
          at,
          radius: radius,
          rotation: rotation,
          largeArc: large,
          clockwise: clockwise,
        );
      case 'Z':
        path.close();
      default:
        throw FormatException('SVG path command $command', data);
    }
  }
  return path;
}

/// Expects [actual] to draw the same line as [expected], moved by [offset]:
/// as many strokes, each as long and passing through the same points.
void expectSamePath(Path actual, Path expected, {Offset offset = Offset.zero}) {
  final drawn = actual.computeMetrics().toList();
  final wanted = expected.computeMetrics().toList();
  expect(drawn, hasLength(wanted.length));
  for (var i = 0; i < drawn.length; i++) {
    expect(drawn[i].length, closeTo(wanted[i].length, 0.05));
    expect(drawn[i].isClosed, wanted[i].isClosed);
    for (var step = 0; step <= 40; step++) {
      Offset along(PathMetric line) =>
          line.getTangentForOffset(line.length * step / 40)!.position;
      final apart = (along(drawn[i]) + offset - along(wanted[i])).distance;
      expect(apart, lessThan(0.05), reason: 'stroke $i, step $step');
    }
  }
}
