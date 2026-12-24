import 'dart:io';
import 'dart:typed_data';

// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show FontLoader, LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/theme/app_theme.dart';
import 'package:ketoclub/theme/app_tokens.dart';
import 'package:ketoclub/theme/app_typography.dart';
import 'package:ketoclub/theme/verdict_colors.dart';
import 'package:ketoclub/widgets/focus_ring.dart';

void main() {
  test('the light and dark palettes are not the same tones', () {
    // Arrange
    final light = AppTheme.light().extension<VerdictColors>()!;
    final dark = AppTheme.dark().extension<VerdictColors>()!;

    // Assert
    expect(light.green, isNot(dark.green));
    expect(light.amber, isNot(dark.amber));
    expect(light.red, isNot(dark.red));
  });

  group('navigationRailTheme (issue #223)', () {
    for (final (:name, :theme, :bg, :accent, :ink3) in [
      (
        name: 'light',
        theme: AppTheme.light(),
        bg: AppTokens.lightBg,
        accent: AppTokens.lightAccent,
        ink3: AppTokens.lightInk3,
      ),
      (
        name: 'dark',
        theme: AppTheme.dark(),
        bg: AppTokens.darkBg,
        accent: AppTokens.darkAccent,
        ink3: AppTokens.darkInk3,
      ),
    ]) {
      test('the $name rail is the page --bg, --accent when active and '
          '--ink3 otherwise, with no indicator', () {
        // Act
        final rail = theme.navigationRailTheme;

        // Assert
        expect(rail.backgroundColor, bg);
        expect(rail.selectedIconTheme?.color, accent);
        expect(rail.unselectedIconTheme?.color, ink3);
        expect(rail.selectedLabelTextStyle?.color, accent);
        expect(rail.unselectedLabelTextStyle?.color, ink3);
        expect(rail.useIndicator, isFalse);
        expect(rail.labelType, NavigationRailLabelType.all);
      });

      test('the $name rail labels match the bottom bar labels', () {
        // Arrange
        final barLabel = theme.navigationBarTheme.labelTextStyle!;

        // Act
        final rail = theme.navigationRailTheme;

        // Assert
        expect(
          rail.selectedLabelTextStyle,
          barLabel.resolve({WidgetState.selected}),
        );
        expect(rail.unselectedLabelTextStyle, barLabel.resolve({}));
      });
    }
  });

  group('NeutralSurfaces', () {
    test('the light theme resolves the artboard --surface2 and --line2 '
        'exactly', () {
      // Act
      final neutral = AppTheme.light().extension<NeutralSurfaces>()!;

      // Assert: `.design/theme-snippet.txt`'s `.app` block —
      // `--surface2: #f4efe4` and `--line2: rgba(31,28,23,0.07)`.
      expect(neutral.surface2, AppTokens.lightSurface2);
      expect(
        neutral.line2,
        AppTokens.lightInk.withValues(alpha: AppTokens.line2Alpha),
      );
    });

    test(
      'the dark theme resolves the artboard --surface2 and --line2 exactly',
      () {
        // Act
        final neutral = AppTheme.dark().extension<NeutralSurfaces>()!;

        // Assert: `.design/theme-snippet.txt`'s `.app.dark` block —
        // `--surface2: #272218` and `--line2: rgba(245,240,228,0.07)`.
        expect(neutral.surface2, AppTokens.darkSurface2);
        expect(
          neutral.line2,
          AppTokens.darkInk.withValues(alpha: AppTokens.line2Alpha),
        );
      },
    );

    test('light and dark resolve to different values', () {
      // Arrange
      final light = AppTheme.light().extension<NeutralSurfaces>()!;
      final dark = AppTheme.dark().extension<NeutralSurfaces>()!;

      // Assert
      expect(light.surface2, isNot(dark.surface2));
      expect(light.line2, isNot(dark.line2));
    });

    test('copyWith replaces only the given fields', () {
      // Arrange
      final base = AppTheme.light().extension<NeutralSurfaces>()!;

      // Act
      final copy = base.copyWith(surface2: AppTokens.darkSurface2);

      // Assert
      expect(copy.surface2, AppTokens.darkSurface2);
      expect(copy.line2, base.line2);
    });

    test('lerp at the endpoints returns the matching palette', () {
      // Arrange
      final light = AppTheme.light().extension<NeutralSurfaces>()!;
      final dark = AppTheme.dark().extension<NeutralSurfaces>()!;

      // Act & Assert
      expect(light.lerp(dark, 0).surface2, light.surface2);
      expect(light.lerp(dark, 1).surface2, dark.surface2);
    });

    test('lerp against a foreign extension type returns this unchanged', () {
      // Arrange
      final light = AppTheme.light().extension<NeutralSurfaces>()!;

      // Act & Assert
      expect(light.lerp(null, 0.5), same(light));
    });

    testWidgets('of falls back to the light values when unregistered', (
      tester,
    ) async {
      // Arrange: a bare MaterialApp with no theme.
      late final BuildContext capturedContext;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) {
              capturedContext = context;
              return const SizedBox.shrink();
            },
          ),
        ),
      );

      // Act
      final resolved = NeutralSurfaces.of(capturedContext);

      // Assert
      expect(resolved, AppTheme.light().extension<NeutralSurfaces>());
    });

    testWidgets('of resolves the registered extension when one exists', (
      tester,
    ) async {
      // Arrange
      late final BuildContext capturedContext;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(),
          home: Builder(
            builder: (context) {
              capturedContext = context;
              return const SizedBox.shrink();
            },
          ),
        ),
      );

      // Act
      final resolved = NeutralSurfaces.of(capturedContext);

      // Assert
      expect(resolved, AppTheme.dark().extension<NeutralSurfaces>());
    });
  });

  group('bilingual fonts', () {
    // flutter_test renders every family in its Ahem stand-in unless the font
    // is loaded, so load the bundled file the way the engine would. Load it
    // here rather than in a test: since Flutter 3.50 a loaded font notifies
    // every laid-out paragraph, and a notice that lands in a test's widget
    // tree leaves a frame callback pending when that test ends.
    setUpAll(() async {
      final loader = FontLoader(AppTypography.hebrewFamily)
        ..addFont(
          Future.syncValue(
            ByteData.sublistView(
              File('assets/fonts/NotoSansHebrew-400.ttf').readAsBytesSync(),
            ),
          ),
        );
      await loader.load();
    });

    test('the bundled Hebrew face leads both fallback chains', () {
      // Assert
      expect(AppTypography.hebrewFamily, 'Noto Sans Hebrew');
      expect(AppTypography.uiFallback.first, AppTypography.hebrewFamily);
      expect(AppTypography.displayFallback.first, AppTypography.hebrewFamily);
    });

    testWidgets('Hebrew text measures with the bundled face, not boxes', (
      tester,
    ) async {
      // Arrange: the same Hebrew string in the bundled family and in an
      // unbundled one. A family that is not bundled falls back to the test
      // font, whose every glyph is a full-em square.
      // The bundled family is loaded by this group's setUpAll.
      const hebrew = 'שלום עולם';
      Future<Size> measure(String family) async {
        final key = GlobalKey();
        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.rtl,
            child: Center(
              child: Text(
                hebrew,
                key: key,
                style: TextStyle(fontFamily: family, fontSize: 20),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        return tester.getSize(find.byKey(key));
      }

      // Act
      final bundled = await measure(AppTypography.hebrewFamily);
      final unbundled = await measure('No Such Family');

      // Assert: real glyphs, with proportional (non-square) advances.
      expect(bundled.width, greaterThan(0));
      expect(bundled.height, greaterThan(0));
      expect(bundled.width, isNot(unbundled.width));
    });

    test('both weights and the licence are bundled and declared', () {
      // Arrange
      final pubspec = File('pubspec.yaml').readAsStringSync();

      // Assert
      for (final name in const [
        'NotoSansHebrew-400.ttf',
        'NotoSansHebrew-700.ttf',
        'OFL-NotoSansHebrew.txt',
      ]) {
        expect(File('assets/fonts/$name').existsSync(), isTrue, reason: name);
        expect(pubspec, contains('assets/fonts/$name'));
      }
    });

    test('the bundled fonts stay small, since a web page waits for all', () {
      // Act
      final bytes = Directory('assets/fonts')
          .listSync()
          .whereType<File>()
          .where((file) => file.path.endsWith('.ttf'))
          .fold<int>(0, (sum, file) => sum + file.lengthSync());

      // Assert: tool/subset_fonts.py makes a new font fit.
      expect(bytes, lessThan(450 * 1000));
    });

    test('the display face also declares a Hebrew fallback', () {
      // Act
      final style = AppTypography.displayStyle(
        size: 32,
        color: const Color(0xFF000000),
      );

      // Assert
      expect(style.fontFamilyFallback, AppTypography.displayFallback);
    });
  });

  group('icon button focus (issue #594)', () {
    /// The outline drawn round the [IconButton] under test right now.
    BorderSide sideOf(WidgetTester tester) {
      final material = tester.widget<Material>(
        find
            .descendant(
              of: find.byType(IconButton),
              matching: find.byType(Material),
            )
            .first,
      );
      return (material.shape! as OutlinedBorder).side;
    }

    Future<void> pumpButton(WidgetTester tester, ThemeData theme) =>
        tester.pumpWidget(
          MaterialApp(
            theme: theme,
            home: Scaffold(
              body: Center(
                child: IconButton(
                  icon: const Icon(Icons.share),
                  onPressed: () {},
                ),
              ),
            ),
          ),
        );

    for (final (name, theme) in [
      ('light', AppTheme.light()),
      ('dark', AppTheme.dark()),
    ]) {
      testWidgets('in $name a keyboard focus draws a 2px accent ring', (
        tester,
      ) async {
        // Arrange
        await pumpButton(tester, theme);
        expect(sideOf(tester), BorderSide.none);

        // Act
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pumpAndSettle();

        // Assert
        expect(
          sideOf(tester),
          BorderSide(color: theme.colorScheme.primary, width: 2),
        );
      });
    }

    testWidgets('a focus a tap left behind draws no ring', (tester) async {
      // Arrange
      await pumpButton(tester, AppTheme.light());
      final node = Focus.of(tester.element(find.byIcon(Icons.share)));

      // Act: touch highlight mode, as after a tap.
      await tester.tap(find.byType(IconButton));
      node.requestFocus();
      await tester.pumpAndSettle();

      // Assert
      expect(node.hasFocus, isTrue);
      expect(FocusManager.instance.highlightMode, FocusHighlightMode.touch);
      expect(sideOf(tester), BorderSide.none);
    });
  });

  group('chip and segment focus (issue #790)', () {
    /// The outline of the chip labelled [label] right now.
    BorderSide chipSide(WidgetTester tester, String label) {
      final material = tester.widget<Material>(
        find
            .descendant(
              of: find.widgetWithText(RawChip, label),
              matching: find.byType(Material),
            )
            .first,
      );
      return (material.shape! as OutlinedBorder).side;
    }

    /// The ring round the segment labelled [label], or null.
    SegmentRingPainter? segmentRing(WidgetTester tester, String label) =>
        tester
                .widget<CustomPaint>(
                  find
                      .ancestor(
                        of: find.text(label),
                        matching: find.byType(CustomPaint),
                      )
                      .first,
                )
                .foregroundPainter
            as SegmentRingPainter?;

    Future<void> pumpControls(WidgetTester tester, ThemeData theme) =>
        tester.pumpWidget(
          MaterialApp(
            theme: theme,
            home: Scaffold(
              body: Column(
                children: [
                  ActionChip(label: const Text('plain'), onPressed: () {}),
                  FilterChip(
                    label: const Text('chosen'),
                    selected: true,
                    onSelected: (_) {},
                  ),
                  SegmentedButton<int>(
                    segments: const [
                      ButtonSegment(
                        value: 0,
                        label: FocusedSegmentLabel(child: Text('one')),
                      ),
                      ButtonSegment(
                        value: 1,
                        label: FocusedSegmentLabel(child: Text('two')),
                      ),
                    ],
                    selected: const {0},
                    onSelectionChanged: (_) {},
                  ),
                ],
              ),
            ),
          ),
        );

    for (final (name, theme) in [
      ('light', AppTheme.light()),
      ('dark', AppTheme.dark()),
    ]) {
      testWidgets('in $name the keyboard focus rings the chip or segment it '
          'is on, and only that one', (tester) async {
        // Arrange
        final scheme = theme.colorScheme;
        await pumpControls(tester, theme);
        expect(chipSide(tester, 'plain').width, 1);

        // Act and assert: a plain chip, in the accent.
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pumpAndSettle();
        expect(
          chipSide(tester, 'plain'),
          BorderSide(color: scheme.primary, width: 2),
        );
        expect(chipSide(tester, 'chosen').width, 1);

        // A chosen chip, inside its accent fill.
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pumpAndSettle();
        expect(chipSide(tester, 'plain').width, 1);
        final chosen = chipSide(tester, 'chosen');
        expect(chosen.width, 2);
        expect(chosen.color, scheme.onPrimary);
        expect(chosen.strokeOutset, lessThan(0));

        // The chosen segment, then the other one.
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pumpAndSettle();
        expect(segmentRing(tester, 'one')?.color, scheme.onSecondaryContainer);
        expect(segmentRing(tester, 'two'), isNull);
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pumpAndSettle();
        expect(segmentRing(tester, 'one'), isNull);
        expect(segmentRing(tester, 'two')?.color, scheme.onSurface);
        expect(
          theme.segmentedButtonTheme.style?.side?.resolve({
            WidgetState.focused,
          }),
          BorderSide(color: scheme.primary, width: 2),
        );
      });
    }

    testWidgets('a tap leaves no ring on a chip', (tester) async {
      // Arrange
      await pumpControls(tester, AppTheme.light());

      // Act
      await tester.tap(find.text('plain'));
      Focus.of(tester.element(find.text('plain'))).requestFocus();
      await tester.pumpAndSettle();

      // Assert
      expect(chipSide(tester, 'plain').width, 1);
    });
  });
}
