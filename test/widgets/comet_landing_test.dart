import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/theme/app_theme.dart';
import 'package:ketoclub/theme/loader_colors.dart';
import 'package:ketoclub/widgets/comet_landing.dart';

import 'svg_path.dart';

/// Pumps one landing in a themed [MaterialApp], with reduced motion when
/// [reduceMotion].
Future<void> _pump(WidgetTester tester, {bool reduceMotion = false}) =>
    tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        builder: (context, page) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(disableAnimations: reduceMotion),
          child: page!,
        ),
        home: const Center(child: CometLanding(size: 44)),
      ),
    );

/// How far through its landing the one on screen is.
double _progress(WidgetTester tester) {
  final paint = tester.widget<CustomPaint>(
    find.descendant(
      of: find.byType(CometLanding),
      matching: find.byType(CustomPaint),
    ),
  );
  return (paint.painter! as CometLandingPainter).progress.value;
}

/// One painted moment, read back pixel by pixel.
class _Frame {
  const new(this._pixels);

  final ByteData _pixels;

  /// Pixels per unit of the design's drawing: the round window is 82 of
  /// them in radius.
  static const int _scale = 2;

  /// The moment [t] of the landing in [colors].
  static Future<_Frame> at(double t, LoaderColors colors) async {
    const side = 164 * _scale;
    final recorder = ui.PictureRecorder();
    CometLandingPainter(
      progress: AlwaysStoppedAnimation(t),
      colors: colors,
    ).paint(Canvas(recorder), Size.square(side.toDouble()));
    final image = await recorder.endRecording().toImage(side, side);
    final pixels = await image.toByteData(
      format: ui.ImageByteFormat.rawStraightRgba,
    );
    return _Frame(pixels!);
  }

  /// The colour at [x], [y] of the design's drawing.
  Color colorAt(double x, double y) {
    // The window's top left corner is (17, 16).
    final column = ((x - 17) * _scale).round();
    final row = ((y - 16) * _scale).round();
    final rgba = _pixels.getUint32((row * 164 * _scale + column) * 4);
    return Color.fromARGB(
      rgba & 0xFF,
      rgba >> 24 & 0xFF,
      rgba >> 16 & 0xFF,
      rgba >> 8 & 0xFF,
    );
  }

  /// Whether nothing at all is painted.
  bool get isBlank {
    for (var i = 3; i < _pixels.lengthInBytes; i += 4) {
      if (_pixels.getUint8(i) != 0) return false;
    }
    return true;
  }
}

void main() {
  group('CometLanding (issue #846)', () {
    testWidgets('flies as time passes, and starts over after one period', (
      tester,
    ) async {
      // Arrange
      await _pump(tester);
      expect(_progress(tester), 0);

      // Act
      await tester.pump(cometLandingPeriod ~/ 4);

      // Assert
      expect(_progress(tester), closeTo(0.25, 0.001));

      // Act
      await tester.pump(cometLandingPeriod);

      // Assert
      expect(_progress(tester), closeTo(0.25, 0.001));
    });

    testWidgets('holds still as the finished picture and schedules no '
        'frames under reduced motion', (tester) async {
      // Act
      await _pump(tester, reduceMotion: true);
      await tester.pump(cometLandingPeriod ~/ 3);

      // Assert
      expect(_progress(tester), CometLandingPainter.finished);
      expect(tester.binding.hasScheduledFrame, isFalse);
    });

    testWidgets('stops when reduced motion is turned on, and starts again '
        'when it is turned off', (tester) async {
      // Arrange
      await _pump(tester);
      expect(tester.binding.hasScheduledFrame, isTrue);

      // Act
      await _pump(tester, reduceMotion: true);
      // The rebuild the switch causes, and the app's 200 ms theme
      // cross-fade (the helper builds a new theme each time), then none.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      // Assert
      expect(tester.binding.hasScheduledFrame, isFalse);

      // Act
      await _pump(tester);

      // Assert
      expect(tester.binding.hasScheduledFrame, isTrue);
      expect(_progress(tester), 0);
    });

    testWidgets('adds nothing to the semantics tree', (tester) async {
      // Arrange
      final handle = tester.ensureSemantics();

      // Act
      await _pump(tester);

      // Assert
      expect(tester.getSemantics(find.byType(CometLanding)).label, isEmpty);
      handle.dispose();
    });
  });

  group('CometLandingPainter (issue #846)', () {
    const palettes = {
      'light': LoaderColors.light(),
      'dark': LoaderColors.dark(),
    };

    for (final MapEntry(key: name, value: colors) in palettes.entries) {
      test(
        'finished, the $name comet has landed and the table is laid',
        () async {
          // Act
          final frame = await _Frame.at(CometLandingPainter.finished, colors);

          // Assert: the food, the plate and its rim; the comet's body above
          // the plate and down its tail; the fork and the knife beside it;
          // and the ripple round its point.
          expect(frame.colorAt(100, 76), colors.glow);
          expect(frame.colorAt(100, 58), colors.plate);
          expect(frame.colorAt(100, 51), colors.comet);
          expect(frame.colorAt(100, 130), colors.comet);
          expect(frame.colorAt(58, 135), colors.glow);
          expect(frame.colorAt(143, 115), colors.glow);
          expect(frame.colorAt(81, 153).a, greaterThan(0.5));
        },
      );
    }

    test(
      'landing, the comet is above the ground and nothing is laid',
      () async {
        // Arrange
        const colors = LoaderColors.light();

        // Act: upright, just before it drops.
        final frame = await _Frame.at(0.44, colors);

        // Assert: its head is higher than where it lands, its eye still an
        // eye; no fork, no knife.
        expect(frame.colorAt(100, 60), colors.glow);
        expect(frame.colorAt(100, 36), colors.comet);
        expect(frame.colorAt(100, 150).a, 0);
        expect(frame.colorAt(58, 135).a, 0);
        expect(frame.colorAt(143, 115).a, 0);
      },
    );

    test('in flight, the streaks show beside the leaning tail', () async {
      // Arrange
      const colors = LoaderColors.light();

      // Act
      final frame = await _Frame.at(0.24, colors);

      // Assert: the comet leans, so where its point lands is empty, and
      // something amber is beside it.
      expect(frame.colorAt(100, 152).a, 0);
      var amber = 0;
      for (var x = 20.0; x < 75; x++) {
        for (var y = 80.0; y < 150; y++) {
          if (frame.colorAt(x, y) == colors.glow) amber++;
        }
      }
      expect(amber, greaterThan(40));
    });

    test(
      'begins and ends with an empty window, so the repeat has no jump',
      () async {
        for (final t in [0.0, 1.0]) {
          expect(
            (await _Frame.at(t, const LoaderColors.light())).isBlank,
            isTrue,
            reason: '$t',
          );
        }
      },
    );

    test('leaves no line at the edge of its square when it sits between two '
        'pixels', () async {
      // Arrange: the comet on its way out over the top edge.
      const side = 44;
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder)..translate(1.4, 1.4);

      // Act
      CometLandingPainter(
        progress: const AlwaysStoppedAnimation(0.89),
        colors: const LoaderColors.light(),
      ).paint(canvas, const Size.square(44));
      final image = await recorder.endRecording().toImage(side + 3, side + 3);
      final pixels = (await image.toByteData())!;

      // Assert: the row the square's top edge runs through is empty, left
      // of where the round window comes near it.
      for (var x = 0; x < 12; x++) {
        expect(pixels.getUint8(((side + 3) + x) * 4 + 3), 0, reason: '$x');
      }
    });

    test('draws the same shapes as the web splash, on the same clock', () {
      // Arrange
      final index = File('web/index.html').readAsStringSync();
      final css = File('web/splash.css').readAsStringSync();
      Path shape(String pattern) =>
          parseSvgPath(RegExp(pattern).firstMatch(index)!.group(1)!);

      // Assert: the splash draws the comet where it lands, its head's
      // centre at (100, 76).
      expectSamePath(
        CometLandingPainter.body,
        shape('class="body" d="([^"]+)"'),
        offset: const Offset(100, 76),
      );
      expectSamePath(
        CometLandingPainter.fork,
        shape('class="kc-fork"><path[^>]* d="([^"]+)"'),
      );
      expectSamePath(
        CometLandingPainter.knife,
        shape('class="kc-knife"><path[^>]* d="([^"]+)"'),
      );
      final seconds = cometLandingPeriod.inMilliseconds / 1000;
      final clocks = RegExp(r'animation: kc-[a-z]+ ([\d.]+)s infinite')
          .allMatches(css)
          .map((match) => double.parse(match.group(1)!));
      expect(clocks, hasLength(8));
      expect(clocks, everyElement(seconds));
    });

    test('repaints only when what it paints changes', () {
      // Arrange
      const still = AlwaysStoppedAnimation(CometLandingPainter.finished);
      final painter = CometLandingPainter(
        progress: still,
        colors: const LoaderColors.light(),
      );

      // Assert
      expect(
        painter.shouldRepaint(
          CometLandingPainter(
            progress: still,
            colors: const LoaderColors.light(),
          ),
        ),
        isFalse,
      );
      expect(
        painter.shouldRepaint(
          CometLandingPainter(
            progress: still,
            colors: const LoaderColors.dark(),
          ),
        ),
        isTrue,
      );
    });
  });
}
