// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/theme/app_theme.dart';
import 'package:ketoclub/theme/app_tokens.dart';
import 'package:ketoclub/theme/loader_colors.dart';

void main() {
  group('LoaderColors (issues #846, #869)', () {
    test('the light theme registers the light loader colours', () {
      // Act
      final colors = AppTheme.light().extension<LoaderColors>();

      // Assert
      expect(colors, const LoaderColors.light());
      expect(colors!.comet, AppTokens.lightComet);
      expect(colors.glow, AppTokens.lightCometGlow);
    });

    test('the dark theme registers the dark loader colours', () {
      // Act
      final colors = AppTheme.dark().extension<LoaderColors>();

      // Assert
      expect(colors, const LoaderColors.dark());
      expect(colors!.comet, AppTokens.darkComet);
      expect(colors.glow, AppTokens.darkCometGlow);
    });

    test('light and dark differ in every colour', () {
      // Arrange
      const light = LoaderColors.light();
      const dark = LoaderColors.dark();

      // Assert
      expect(light.comet, isNot(dark.comet));
      expect(light.glow, isNot(dark.glow));
      expect(light.plate, isNot(dark.plate));
      expect(light.sweep, isNot(dark.sweep));
      expect(light, isNot(dark));
      expect(light.hashCode, isNot(dark.hashCode));
    });

    test('copyWith replaces only the given fields', () {
      // Act
      final copy = const LoaderColors.light().copyWith(
        comet: AppTokens.darkComet,
        plate: AppTokens.darkPlate,
      );

      // Assert
      expect(copy.comet, AppTokens.darkComet);
      expect(copy.plate, AppTokens.darkPlate);
      expect(copy.glow, AppTokens.lightCometGlow);
      expect(copy.sweep, AppTokens.lightSweep);
    });

    test('copyWith with nothing given is equal to the original', () {
      // Assert
      expect(const LoaderColors.dark().copyWith(), const LoaderColors.dark());
    });

    test('lerp at the endpoints returns the matching palette', () {
      // Arrange
      const light = LoaderColors.light();
      const dark = LoaderColors.dark();

      // Assert
      expect(light.lerp(dark, 0), light);
      expect(light.lerp(dark, 1), dark);
    });

    test('lerp against a foreign extension returns this unchanged', () {
      // Arrange
      const light = LoaderColors.light();

      // Assert
      expect(light.lerp(null, 0.5), same(light));
    });

    testWidgets('of reads the theme, and falls back to light with none', (
      tester,
    ) async {
      // Arrange
      late LoaderColors themed;
      late LoaderColors bare;

      // Act
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(),
          home: Builder(
            builder: (context) {
              themed = LoaderColors.of(context);
              return const SizedBox();
            },
          ),
        ),
      );
      // A fresh tree, keyed apart, so the dark theme does not cross-fade
      // into this one.
      await tester.pumpWidget(
        MaterialApp(
          key: UniqueKey(),
          home: Builder(
            builder: (context) {
              bare = LoaderColors.of(context);
              return const SizedBox();
            },
          ),
        ),
      );

      // Assert
      expect(themed, const LoaderColors.dark());
      expect(bare, const LoaderColors.light());
    });
  });
}
