import 'dart:io';

// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/theme/app_theme.dart';
import 'package:ketoclub/theme/loader_colors.dart';
import 'package:ketoclub/widgets/komeet_mark.dart';

import 'svg_path.dart';

/// Pumps [child] in a [MaterialApp] themed with [theme].
Future<void> _pump(WidgetTester tester, Widget child, {ThemeData? theme}) =>
    tester.pumpWidget(
      MaterialApp(
        theme: theme ?? AppTheme.light(),
        home: Center(child: child),
      ),
    );

/// The painter of the one mark on screen.
KomeetMarkPainter _painter(WidgetTester tester) {
  final paint = tester.widget<CustomPaint>(
    find.descendant(
      of: find.byType(KomeetMark),
      matching: find.byType(CustomPaint),
    ),
  );
  return paint.painter! as KomeetMarkPainter;
}

void main() {
  group('KomeetMark (issue #869)', () {
    testWidgets('takes the size it is given, and draws the small drawing up '
        'to 64px and the large one above it', (tester) async {
      for (final (size, small) in [(32.0, true), (64.0, true), (96.0, false)]) {
        // Act
        await _pump(tester, KomeetMark(size: size));

        // Assert
        expect(tester.getSize(find.byType(KomeetMark)), Size.square(size));
        expect(_painter(tester).small, small, reason: '$size');
        expect(tester.takeException(), isNull);
      }
    });

    for (final (name, theme, colors) in [
      ('light', AppTheme.light(), const LoaderColors.light()),
      ('dark', AppTheme.dark(), const LoaderColors.dark()),
    ]) {
      testWidgets("is drawn in the $name theme's colours", (tester) async {
        // Act
        await _pump(tester, const KomeetMark(size: 32), theme: theme);

        // Assert
        expect(_painter(tester).colors, colors);
      });
    }

    testWidgets('is one image with its label for a screen reader, and '
        'nothing without one', (tester) async {
      // Arrange
      final handle = tester.ensureSemantics();

      // Act
      await _pump(tester, const KomeetMark(size: 32, semanticLabel: 'Komeet'));

      // Assert
      expect(
        tester.getSemantics(find.byType(KomeetMark)),
        isSemantics(label: 'Komeet', isImage: true),
      );

      // Act
      await _pump(tester, const KomeetMark(size: 32));

      // Assert
      expect(find.bySemanticsLabel('Komeet'), findsNothing);
      handle.dispose();
    });

    test('is the drawing the icon files are made from, in both its sizes', () {
      // Arrange
      final svg = File('assets/icon/komeet_mark.svg').readAsStringSync();

      for (final small in [true, false]) {
        final id = small ? 'small' : 'large';
        final drawing = svg.substring(
          svg.indexOf('<symbol id="$id"'),
          svg.indexOf('</symbol>', svg.indexOf('<symbol id="$id"')),
        );
        Path shape(String name) => parseSvgPath(
          RegExp('class="$name"[^>]* d="([^"]+)"')
              .firstMatch(drawing)!
              .group(1)!,
        );

        // Assert
        expectSamePath(KomeetMarkPainter.bodyOf(small: small), shape('body'));
        expectSamePath(
          KomeetMarkPainter.streaksOf(small: small),
          shape('streak'),
        );
      }
    });

    test('repaints only when what it paints changes', () {
      // Arrange
      const painter = KomeetMarkPainter(
        colors: LoaderColors.light(),
        small: true,
      );

      // Assert
      expect(
        painter.shouldRepaint(
          const KomeetMarkPainter(colors: LoaderColors.light(), small: true),
        ),
        isFalse,
      );
      expect(
        painter.shouldRepaint(
          const KomeetMarkPainter(colors: LoaderColors.dark(), small: true),
        ),
        isTrue,
      );
      expect(
        painter.shouldRepaint(
          const KomeetMarkPainter(colors: LoaderColors.light(), small: false),
        ),
        isTrue,
      );
    });
  });
}
