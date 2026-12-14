import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/l10n/generated/app_localizations_en.dart';
import 'package:ketoclub/l10n/generated/app_localizations_he.dart';
import 'package:ketoclub/models/analysis.dart';
import 'package:ketoclub/widgets/focus_ring.dart';
import 'package:ketoclub/widgets/verdict_counter_tiles.dart';

import '../fakes/focus_ring_probe.dart';

/// Pumps [child] inside a localised [MaterialApp] and a [Scaffold], the
/// shape every widget test in `test/widgets/` uses.
Future<void> _pump(
  WidgetTester tester,
  Widget child, {
  Locale locale = const Locale('en'),
}) {
  return tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: locale,
      home: Scaffold(body: child),
    ),
  );
}

/// The offsets in [paragraph]'s text where a word is split across two
/// lines: two neighbouring non-space characters laid out on different
/// lines. Empty when every line break falls at a space.
List<int> _midWordBreaks(RenderParagraph paragraph) {
  final text = paragraph.text.toPlainText();
  double? lineTop(int i) {
    final boxes = paragraph.getBoxesForSelection(
      TextSelection(baseOffset: i, extentOffset: i + 1),
    );
    return boxes.isEmpty ? null : boxes.first.top;
  }

  final breaks = <int>[];
  for (var i = 0; i + 1 < text.length; i++) {
    if (text[i] == ' ' || text[i + 1] == ' ') continue;
    final a = lineTop(i);
    final b = lineTop(i + 1);
    if (a != null && b != null && (a - b).abs() > 1) breaks.add(i + 1);
  }
  return breaks;
}

void main() {
  group('VerdictCounterTiles', () {
    // Issue #701: at 320px and at a 200% text size a tile label broke
    // inside a word ("ORDER AS-" / "IS", "WITH CHANGE" / "S").
    for (final (locale, strings) in <(Locale, AppLocalizations)>[
      (const Locale('en'), AppLocalizationsEn()),
      (const Locale('he'), AppLocalizationsHe()),
    ]) {
      for (final scale in <double>[1, 2]) {
        testWidgets('at 320px and text x$scale in ${locale.languageCode} no '
            'label breaks inside a word and nothing overflows', (tester) async {
          // Arrange: a 320px phone, the menu screen's 20px sides.
          tester.view
            ..physicalSize = const Size(320, 700)
            ..devicePixelRatio = 1;
          addTearDown(tester.view.reset);

          // Act
          await tester.pumpWidget(
            MaterialApp(
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              locale: locale,
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: TextScaler.linear(scale)),
                child: child!,
              ),
              home: Scaffold(
                body: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: VerdictCounterTiles(
                    greenCount: 12,
                    yellowCount: 104,
                    redCount: 7,
                    filter: MenuFilter.all,
                    onFilterChanged: (_) {},
                  ),
                ),
              ),
            ),
          );

          // Assert
          expect(tester.takeException(), isNull);
          for (final label in <String>[
            strings.tileGreenLabel,
            strings.tileYellowLabel,
            strings.tileRedLabel,
          ]) {
            final finder = find.text(label.toUpperCase());
            expect(finder, findsOneWidget);
            final paragraph = tester.renderObject<RenderParagraph>(finder);
            expect(_midWordBreaks(paragraph), isEmpty, reason: label);
          }
        });
      }
    }

    testWidgets('build shows each count and its label', (tester) async {
      // Arrange & Act
      await _pump(
        tester,
        VerdictCounterTiles(
          greenCount: 9,
          yellowCount: 5,
          redCount: 24,
          filter: MenuFilter.all,
          onFilterChanged: (_) {},
        ),
      );

      // Assert
      expect(find.text('9'), findsOneWidget);
      expect(find.text('5'), findsOneWidget);
      expect(find.text('24'), findsOneWidget);
      expect(find.text('ORDER AS-IS'), findsOneWidget);
      expect(find.text('WITH CHANGES'), findsOneWidget);
      expect(find.text('SKIP'), findsOneWidget);
    });

    testWidgets(
      "tapping an inactive tile reports that tile's single-verdict filter",
      (tester) async {
        // Arrange
        MenuFilter? reported;
        await _pump(
          tester,
          VerdictCounterTiles(
            greenCount: 1,
            yellowCount: 2,
            redCount: 3,
            filter: MenuFilter.all,
            onFilterChanged: (filter) => reported = filter,
          ),
        );

        // Act
        await tester.tap(find.text('WITH CHANGES'));
        await tester.pump();

        // Assert
        expect(reported, MenuFilter.yellowOnly);
      },
    );

    testWidgets('tapping the already-active tile reports MenuFilter.all', (
      tester,
    ) async {
      // Arrange
      MenuFilter? reported;
      await _pump(
        tester,
        VerdictCounterTiles(
          greenCount: 1,
          yellowCount: 2,
          redCount: 3,
          filter: MenuFilter.redOnly,
          onFilterChanged: (filter) => reported = filter,
        ),
      );

      // Act: the Skip tile is the active one under redOnly.
      await tester.tap(find.text('SKIP'));
      await tester.pump();

      // Assert
      expect(reported, MenuFilter.all);
    });

    testWidgets('Tab reaches each tile and Enter activates the focused one '
        '(issue #264)', (tester) async {
      // Arrange
      final reported = <MenuFilter>[];
      await _pump(
        tester,
        VerdictCounterTiles(
          greenCount: 1,
          yellowCount: 2,
          redCount: 3,
          filter: MenuFilter.all,
          onFilterChanged: reported.add,
        ),
      );

      // Act: Tab twice reaches the yellow tile, Enter activates it.
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();

      // Assert
      expect(reported, <MenuFilter>[MenuFilter.yellowOnly]);
    });

    testWidgets('Space activates the focused tile (issue #264)', (
      tester,
    ) async {
      // Arrange
      final reported = <MenuFilter>[];
      await _pump(
        tester,
        VerdictCounterTiles(
          greenCount: 1,
          yellowCount: 2,
          redCount: 3,
          filter: MenuFilter.all,
          onFilterChanged: reported.add,
        ),
      );

      // Act
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pump();

      // Assert
      expect(reported, <MenuFilter>[MenuFilter.greenOnly]);
    });

    testWidgets('a tile focused by keyboard shows a focus ring, and only '
        'that tile (issue #264)', (tester) async {
      // Arrange
      await _pump(
        tester,
        VerdictCounterTiles(
          greenCount: 1,
          yellowCount: 2,
          redCount: 3,
          filter: MenuFilter.all,
          onFilterChanged: (_) {},
        ),
      );
      final tiles = find.byType(FocusRing);
      expect(focusRingShown(tester, tiles), isFalse);

      // Act
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();

      // Assert
      expect(focusRingShown(tester, tiles.at(0)), isTrue);
      expect(focusRingShown(tester, tiles.at(1)), isFalse);
      expect(focusRingShown(tester, tiles.at(2)), isFalse);
    });

    testWidgets(
      'every tile shows an icon beside its colour, never colour alone '
      '(architecture.md §6.6)',
      (tester) async {
        // Arrange & Act
        await _pump(
          tester,
          VerdictCounterTiles(
            greenCount: 1,
            yellowCount: 2,
            redCount: 3,
            filter: MenuFilter.all,
            onFilterChanged: (_) {},
          ),
        );

        // Assert: one icon per tile, plus its own text label — a
        // colour-blind user can read every tile from shape and text alone.
        expect(find.byType(Icon), findsNWidgets(3));
      },
    );

    testWidgets(
      'an inactive tile carries a "double tap to filter" semantics hint, '
      'an active one "double tap to clear the filter"',
      (tester) async {
        // Arrange
        final handle = tester.ensureSemantics();

        // Act
        await _pump(
          tester,
          VerdictCounterTiles(
            greenCount: 1,
            yellowCount: 2,
            redCount: 3,
            filter: MenuFilter.redOnly,
            onFilterChanged: (_) {},
          ),
        );

        // Assert: the Skip tile is active under redOnly, so it alone
        // carries the "clear" hint, and reports selected — the other two
        // tiles carry the "filter" hint and report not selected.
        expect(
          tester.getSemantics(find.text('SKIP')).getSemanticsData(),
          matchesSemantics(
            label: 'Skip: 3',
            hint: 'Double tap to clear the filter',
            isButton: true,
            hasSelectedState: true,
            isSelected: true,
            hasTapAction: true,
          ),
        );
        expect(
          tester.getSemantics(find.text('ORDER AS-IS')).getSemanticsData(),
          matchesSemantics(
            label: 'Order as-is: 1',
            hint: 'Double tap to filter',
            isButton: true,
            // `selected: false` is still a selected *state*, which is
            // what lets a screen reader say "not selected" for this tile.
            hasSelectedState: true,
            hasTapAction: true,
          ),
        );
        handle.dispose();
      },
    );

    testWidgets(
      'build does not overflow at a 2x text scale with three-digit counts '
      'on a narrow phone width (architecture.md §8.3)',
      (tester) async {
        // Arrange: a 340-wide surface (a small phone) and a 2x text scale
        // together squeeze each tile — one third of the row minus its
        // gaps — the least room a real device gives this widget.
        tester.view.physicalSize = const Size(340, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        // Act
        await tester.pumpWidget(
          MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: Builder(
                builder: (context) => MediaQuery(
                  data: MediaQuery.of(context)
                      .copyWith(textScaler: const TextScaler.linear(2)),
                  child: VerdictCounterTiles(
                    greenCount: 128,
                    yellowCount: 46,
                    redCount: 999,
                    filter: MenuFilter.all,
                    onFilterChanged: (_) {},
                  ),
                ),
              ),
            ),
          ),
        );

        // Assert
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('build shows the Hebrew labels in the he locale', (
      tester,
    ) async {
      // Arrange
      await _pump(
        tester,
        VerdictCounterTiles(
          greenCount: 1,
          yellowCount: 1,
          redCount: 1,
          filter: MenuFilter.all,
          onFilterChanged: (_) {},
        ),
        locale: const Locale('he'),
      );

      // Assert: Hebrew has no case, so toUpperCase() in the widget is a
      // no-op and the label reads exactly as stored.
      expect(find.text('לדלג'), findsOneWidget);
    });
  });
}
