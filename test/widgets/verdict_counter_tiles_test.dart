import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/models/analysis.dart';
import 'package:ketoclub/widgets/focus_ring.dart';
import 'package:ketoclub/widgets/verdict_counter_tiles.dart';
import 'package:ketoclub/widgets/word_wrap_label.dart';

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

void main() {
  group('VerdictCounterTiles', () {
    for (final locale in ['en', 'he']) {
      testWidgets('the three tiles are one height at 360 px in $locale, '
          'whichever label wraps (issue #593)', (tester) async {
        // Arrange
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        // Act
        await _pump(
          tester,
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Align(
              alignment: Alignment.topCenter,
              child: VerdictCounterTiles(
                greenCount: 1,
                yellowCount: 3,
                redCount: 2,
                filter: MenuFilter.all,
                onFilterChanged: (_) {},
              ),
            ),
          ),
          locale: Locale(locale),
        );

        // Assert
        final tiles = find.descendant(
          of: find.byType(VerdictCounterTiles),
          matching: find.byType(InkWell),
        );
        expect(tiles, findsNWidgets(3));
        final heights = <double>{
          for (var i = 0; i < 3; i++) tester.getSize(tiles.at(i)).height,
        };
        expect(heights, hasLength(1), reason: '$heights');
        expect(tester.takeException(), isNull);
      });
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
      expect(find.text(hyphensJoined('ORDER AS-IS')), findsOneWidget);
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
            hasEnabledState: true,
            isEnabled: true,
            hasSelectedState: true,
            isSelected: true,
            hasTapAction: true,
            // The node takes the keyboard focus too (issue #642).
            isFocusable: true,
            hasFocusAction: true,
          ),
        );
        expect(
          tester
              .getSemantics(find.text(hyphensJoined('ORDER AS-IS')))
              .getSemanticsData(),
          matchesSemantics(
            label: 'Order as-is: 1',
            hint: 'Double tap to filter',
            isButton: true,
            hasEnabledState: true,
            isEnabled: true,
            // `selected: false` is still a selected *state*, which is
            // what lets a screen reader say "not selected" for this tile.
            hasSelectedState: true,
            hasTapAction: true,
            // The node takes the keyboard focus too (issue #642).
            isFocusable: true,
            hasFocusAction: true,
          ),
        );
        handle.dispose();
      },
    );

    testWidgets('a tile counting 0 is disabled: a tap reports nothing and a '
        'screen reader hears it as disabled, with no hint (issue #585)', (
      tester,
    ) async {
      // Arrange
      final handle = tester.ensureSemantics();
      final reported = <MenuFilter>[];
      await _pump(
        tester,
        VerdictCounterTiles(
          greenCount: 0,
          yellowCount: 2,
          redCount: 3,
          filter: MenuFilter.all,
          onFilterChanged: reported.add,
        ),
      );

      // Act
      await tester.tap(find.text(hyphensJoined('ORDER AS-IS')));
      await tester.pump();

      // Assert
      expect(reported, isEmpty);
      expect(
        tester
            .getSemantics(find.text(hyphensJoined('ORDER AS-IS')))
            .getSemanticsData(),
        matchesSemantics(
          label: 'Order as-is: 0',
          isButton: true,
          hasEnabledState: true,
          hasSelectedState: true,
        ),
      );
      handle.dispose();
    });

    testWidgets('Tab skips a tile counting 0 (issue #585)', (tester) async {
      // Arrange
      final reported = <MenuFilter>[];
      await _pump(
        tester,
        VerdictCounterTiles(
          greenCount: 0,
          yellowCount: 2,
          redCount: 3,
          filter: MenuFilter.all,
          onFilterChanged: reported.add,
        ),
      );

      // Act: the first Tab stop is the yellow tile, not the empty green.
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();

      // Assert
      expect(reported, <MenuFilter>[MenuFilter.yellowOnly]);
    });

    testWidgets('the active tile stays tappable at 0, so its filter can be '
        'cleared (issue #585)', (tester) async {
      // Arrange
      final reported = <MenuFilter>[];
      await _pump(
        tester,
        VerdictCounterTiles(
          greenCount: 0,
          yellowCount: 2,
          redCount: 3,
          filter: MenuFilter.greenOnly,
          onFilterChanged: reported.add,
        ),
      );

      // Act
      await tester.tap(find.text(hyphensJoined('ORDER AS-IS')));
      await tester.pump();

      // Assert
      expect(reported, <MenuFilter>[MenuFilter.all]);
    });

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
