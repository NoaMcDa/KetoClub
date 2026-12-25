// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/l10n/generated/app_localizations_en.dart';
import 'package:ketoclub/l10n/generated/app_localizations_he.dart';
import 'package:ketoclub/models/analysis.dart';
import 'package:ketoclub/models/menu.dart';
import 'package:ketoclub/theme/app_theme.dart';
import 'package:ketoclub/theme/verdict_colors.dart';
import 'package:ketoclub/utils/constants.dart';
import 'package:ketoclub/utils/price_format.dart';
import 'package:ketoclub/widgets/app_sheet.dart';
import 'package:ketoclub/widgets/dish_card.dart';
import 'package:ketoclub/widgets/net_carbs_chip.dart';
import 'package:ketoclub/widgets/status_badge.dart';
import 'package:ketoclub/widgets/waiter_script_widget.dart';

import '../fakes/focus_ring_probe.dart';

/// Pumps [child] inside a localised [MaterialApp] and a [Scaffold], the
/// shape every widget test in `test/widgets/` uses. [theme] defaults to
/// null, the bare-[MaterialApp] shape most of this file's tests use.
Future<void> _pump(
  WidgetTester tester,
  Widget child, {
  Locale locale = const Locale('en'),
  ThemeData? theme,
}) {
  return tester.pumpWidget(
    MaterialApp(
      theme: theme,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: locale,
      home: Scaffold(body: child),
    ),
  );
}

/// [node] and every node below it, each as its label, value, hint,
/// flags and actions, in tree order: what a screen reader would announce.
List<String> _semanticsOf(SemanticsNode node) {
  final data = node.getSemanticsData();
  final out = <String>[
    [
      data.label,
      data.value,
      data.hint,
      data.tooltip,
      data.flagsCollection,
      data.actions,
    ].join('|'),
  ];
  node.visitChildren((child) {
    out.addAll(_semanticsOf(child));
    return true;
  });
  return out;
}

Dish _dish({
  String description = '',
  bool unsure = false,
  bool copied = false,
}) => Dish(
  copied: copied,
  id: 'dish_1',
  name: 'Grilled Salmon',
  description: description,
  price: 64,
  options: const [],
  unsure: unsure,
);

void main() {
  group('DishCard', () {
    testWidgets('build shows the dish price formatted with formatPrice', (
      tester,
    ) async {
      // Arrange
      final row = DishRow(dish: _dish(), category: 'Mains');

      // Act
      await _pump(
        tester,
        DishCard(row: row, localeTag: 'en', onShowScript: (_) {}),
      );

      // Assert
      expect(find.text(formatPrice(64, localeTag: 'en')), findsOneWidget);
    });

    testWidgets('build shows the neutral badge only for an unclassified '
        'null-analysis row (issue #244)', (tester) async {
      // Arrange
      final row = DishRow(dish: _dish(), category: 'Mains');

      // Act: a plain null-analysis row has no badge.
      await _pump(
        tester,
        DishCard(row: row, localeTag: 'en', onShowScript: (_) {}),
      );
      expect(find.byType(UnclassifiedBadge), findsNothing);

      // Act: flagged unclassified, it carries the neutral badge.
      await _pump(
        tester,
        DishCard(
          row: row,
          localeTag: 'en',
          onShowScript: (_) {},
          unclassified: true,
        ),
      );

      // Assert
      expect(find.byType(UnclassifiedBadge), findsOneWidget);
      expect(find.text('NOT CLASSIFIED'), findsOneWidget);
    });

    group('a verdict not final yet (issue #578)', () {
      final judged = DishRow(
        dish: _dish(),
        category: 'Mains',
        analysis: const AnalysedDish(
          dishId: 'dish_1',
          name: 'Grilled Salmon',
          verdict: DishVerdict.orderAsIs,
          why: 'Fish and vegetables.',
        ),
      );

      for (final (l10n, unsure, analysis) in [
        (AppLocalizationsEn(), true, judged.analysis),
        (AppLocalizationsHe(), true, null),
        (AppLocalizationsEn(), false, judged.analysis),
      ]) {
        testWidgets('says to check a dish on the menu only when it may be '
            'misread (D107): ${l10n.localeName}, $unsure', (tester) async {
          await _pump(
            tester,
            DishCard(
              row: DishRow(
                dish: _dish(unsure: unsure),
                category: 'Mains',
                analysis: analysis,
              ),
              localeTag: l10n.localeName,
              onShowScript: (_) {},
            ),
            locale: Locale(l10n.localeName),
          );

          expect(
            find.text(l10n.dishCardUnsure),
            unsure ? findsOneWidget : findsNothing,
          );
        });
      }

      for (final l10n in [AppLocalizationsEn(), AppLocalizationsHe()]) {
        testWidgets('says to check every dish a model copied, and keeps its '
            'verdict (D107): ${l10n.localeName}', (tester) async {
          await _pump(
            tester,
            DishCard(
              row: DishRow(
                dish: _dish(copied: true),
                category: 'Mains',
                analysis: judged.analysis,
              ),
              localeTag: l10n.localeName,
              onShowScript: (_) {},
            ),
            locale: Locale(l10n.localeName),
          );

          expect(find.text(l10n.dishCardCopied), findsOneWidget);
          expect(find.text(l10n.dishCardUnsure), findsNothing);
          expect(find.byType(StatusBadge), findsOneWidget);
        });
      }

      testWidgets('carries the Still checking pill beside its verdict', (
        tester,
      ) async {
        final semantics = tester.ensureSemantics();

        await _pump(
          tester,
          DishCard(
            row: judged,
            localeTag: 'en',
            onShowScript: (_) {},
            provisional: true,
          ),
        );

        expect(find.byType(StatusBadge), findsOneWidget);
        expect(find.byType(ProvisionalBadge), findsOneWidget);
        expect(find.text('STILL CHECKING'), findsOneWidget);
        expect(
          find.bySemanticsLabel(
            'Not final yet: Komeet is still checking this dish',
          ),
          findsOneWidget,
        );
        // Beside the verdict, after it in reading order.
        expect(
          tester.getTopLeft(find.byType(ProvisionalBadge)).dx,
          greaterThan(tester.getTopRight(find.byType(StatusBadge)).dx),
        );
        semantics.dispose();
      });

      testWidgets('a final verdict carries none', (tester) async {
        await _pump(
          tester,
          DishCard(row: judged, localeTag: 'en', onShowScript: (_) {}),
        );

        expect(find.byType(StatusBadge), findsOneWidget);
        expect(find.byType(ProvisionalBadge), findsNothing);
      });

      testWidgets('no verdict: no pill, whatever the flag says', (
        tester,
      ) async {
        await _pump(
          tester,
          DishCard(
            row: DishRow(dish: _dish(), category: 'Mains'),
            localeTag: 'en',
            onShowScript: (_) {},
            provisional: true,
          ),
        );

        expect(find.byType(ProvisionalBadge), findsNothing);
      });

      testWidgets('in Hebrew, the note icon still at the far end', (
        tester,
      ) async {
        await _pump(
          tester,
          DishCard(
            row: judged,
            localeTag: 'he',
            onShowScript: (_) {},
            onEditNote: (_) {},
            provisional: true,
          ),
          locale: const Locale('he'),
        );

        expect(find.text('עדיין בבדיקה'), findsOneWidget);
        final note = tester.getTopLeft(find.byTooltip('הוספת הערה')).dx;
        expect(
          note,
          lessThan(tester.getTopLeft(find.byType(ProvisionalBadge)).dx),
        );
        expect(tester.takeException(), isNull);
      });
    });

    group('a dish with no verdict (issue #610)', () {
      for (final (locale, tooltip) in [
        ('en', 'Add a note'),
        ('he', 'הוספת הערה'),
      ]) {
        testWidgets('has no empty band above its name: the note icon sits '
            'beside it, in $locale', (tester) async {
          // Arrange: an English menu's dish, which Keton gives no verdict.
          await _pump(
            tester,
            DishCard(
              row: DishRow(dish: _dish(), category: 'Mains'),
              localeTag: locale,
              onShowScript: (_) {},
              onEditNote: (_) {},
            ),
            locale: Locale(locale),
          );

          // Assert: the name starts the card, level with the note icon.
          final name = tester.getRect(find.text('Grilled Salmon'));
          final note = tester.getRect(find.byTooltip(tooltip));
          expect(find.byType(StatusBadge), findsNothing);
          expect(
            find.byKey(const ValueKey('dishCardUnjudgedRow')),
            findsOneWidget,
          );
          expect(name.top, lessThan(note.bottom));
          expect(note.top, lessThan(name.bottom));
          if (locale == 'he') {
            expect(note.right, lessThanOrEqualTo(name.left));
          } else {
            expect(note.left, greaterThanOrEqualTo(name.right));
          }
          expect(tester.takeException(), isNull);
        });
      }

      testWidgets('with no note action, the name alone starts the card', (
        tester,
      ) async {
        await _pump(
          tester,
          DishCard(
            row: DishRow(dish: _dish(), category: 'Mains'),
            localeTag: 'en',
            onShowScript: (_) {},
          ),
        );

        expect(find.byKey(const ValueKey('dishCardUnjudgedRow')), findsNothing);
        expect(find.byTooltip('Add a note'), findsNothing);
        expect(find.text('Grilled Salmon'), findsOneWidget);
      });
    });

    testWidgets('build hides the price when showPrice is false', (
      tester,
    ) async {
      // Arrange
      final row = DishRow(dish: _dish(), category: 'Pasted menu');

      // Act
      await _pump(
        tester,
        DishCard(
          row: row,
          localeTag: 'en',
          onShowScript: (_) {},
          showPrice: false,
        ),
      );

      // Assert: a pasted menu's price is not real, so none is drawn.
      expect(find.text(formatPrice(64, localeTag: 'en')), findsNothing);
      expect(find.textContaining('₪'), findsNothing);
      expect(find.text('Grilled Salmon'), findsOneWidget);
    });

    testWidgets(
      'build starts a modifiable row collapsed, with the full-sheet button '
      'visible either way',
      (tester) async {
        // Arrange
        const script = 'Replace the mashed potatoes with a green salad.';
        final row = DishRow(
          dish: _dish(),
          category: 'Mains',
          analysis: const AnalysedDish(
            dishId: 'dish_1',
            name: 'Grilled Salmon',
            verdict: DishVerdict.modifiable,
            why: 'Mostly protein, with a starchy side to swap.',
            modification: script,
          ),
        );

        // Act
        await _pump(
          tester,
          DishCard(row: row, localeTag: 'en', onShowScript: (_) {}),
        );

        // Assert: collapsed by default (architecture.md §6.6, issue #30's
        // expandable script), so the script itself is not yet built, but
        // the summary CTA and the badge are, and the full-screen action
        // is not (issue #239: one waiter action while collapsed).
        expect(find.byType(WaiterScriptWidget), findsNothing);
        expect(find.text(script), findsNothing);
        expect(find.text('Ask your waiter'), findsOneWidget);
        expect(find.byType(StatusBadge), findsOneWidget);
        expect(find.text('Full screen'), findsNothing);
      },
    );

    testWidgets('tapping the summary row expands the script, and tapping again '
        'collapses it', (tester) async {
      // Arrange
      const script = 'Replace the mashed potatoes with a green salad.';
      final row = DishRow(
        dish: _dish(),
        category: 'Mains',
        analysis: const AnalysedDish(
          dishId: 'dish_1',
          name: 'Grilled Salmon',
          verdict: DishVerdict.modifiable,
          why: 'Mostly protein, with a starchy side to swap.',
          modification: script,
        ),
      );
      await _pump(
        tester,
        DishCard(row: row, localeTag: 'en', onShowScript: (_) {}),
      );

      // Act: expand
      await tester.tap(find.text('Ask your waiter'));
      await tester.pump();

      // Assert: constraint 7 (architecture.md) — a modifiable dish always
      // carries script text, and it is now on screen.
      expect(find.byType(WaiterScriptWidget), findsOneWidget);
      expect(find.text(script), findsOneWidget);
      expect(find.text('Hide the waiter script'), findsOneWidget);
      expect(find.text('Full screen'), findsOneWidget);

      // Act: collapse again
      await tester.tap(find.text('Hide the waiter script'));
      await tester.pump();

      // Assert
      expect(find.byType(WaiterScriptWidget), findsNothing);
      expect(find.text('Ask your waiter'), findsOneWidget);
      expect(find.text('Full screen'), findsNothing);
    });

    testWidgets(
      'build always carries non-empty script text for a modifiable row, '
      'even one built with no modification',
      (tester) async {
        // Arrange: AnalysedDish's own invariant (verdict modifiable implies
        // a non-null modification) is enforced by AnalysedDish.tryFrom,
        // not by this plain const constructor — so this deliberately
        // malformed value stands in for a value that reached DishCard some
        // other way, to prove the card's own fallback (constraint 7).
        final row = DishRow(
          dish: _dish(),
          category: 'Mains',
          analysis: const AnalysedDish(
            dishId: 'dish_1',
            name: 'Grilled Salmon',
            verdict: DishVerdict.modifiable,
            why: 'Mostly protein, with a starchy side to swap.',
          ),
        );
        await _pump(
          tester,
          DishCard(row: row, localeTag: 'en', onShowScript: (_) {}),
        );

        // Act
        await tester.tap(find.text('Ask your waiter'));
        await tester.pump();

        // Assert
        final scriptWidget = tester.widget<WaiterScriptWidget>(
          find.byType(WaiterScriptWidget),
        );
        expect(scriptWidget.script, isNotEmpty);
      },
    );

    testWidgets(
      'tapping the waiter card button invokes onShowScript with the row',
      (tester) async {
        // Arrange
        final row = DishRow(
          dish: _dish(),
          category: 'Mains',
          analysis: const AnalysedDish(
            dishId: 'dish_1',
            name: 'Grilled Salmon',
            verdict: DishVerdict.modifiable,
            why: 'Mostly protein, with a starchy side to swap.',
            modification: 'Ask for a side salad instead of fries.',
          ),
        );
        DishRow? shown;

        // Act
        await _pump(
          tester,
          DishCard(
            row: row,
            localeTag: 'en',
            onShowScript: (shownRow) => shown = shownRow,
          ),
        );
        await tester.tap(find.text('Ask your waiter'));
        await tester.pump();
        await tester.tap(find.text('Full screen'));
        await tester.pumpAndSettle();

        // Assert
        expect(shown, row);
      },
    );

    testWidgets('the disclosure row and the full-screen action are announced '
        'as buttons, each with the dish name (issues #239, #625)', (
      tester,
    ) async {
      // Arrange
      final handle = tester.ensureSemantics();
      final row = DishRow(
        dish: _dish(),
        category: 'Mains',
        analysis: const AnalysedDish(
          dishId: 'dish_1',
          name: 'Grilled Salmon',
          verdict: DishVerdict.modifiable,
          why: 'Mostly protein, with a starchy side to swap.',
          modification: 'Ask for a side salad instead of fries.',
        ),
      );
      await _pump(
        tester,
        DishCard(row: row, localeTag: 'en', onShowScript: (_) {}),
      );

      // Assert: the collapsed row exposes a tap action to a screen reader.
      expect(
        tester.getSemantics(
          find.bySemanticsLabel('Ask your waiter about Grilled Salmon'),
        ),
        matchesSemantics(
          label: 'Ask your waiter about Grilled Salmon',
          isButton: true,
          hasTapAction: true,
          hasExpandedState: true,
          // The node takes the keyboard focus too (issue #642).
          isFocusable: true,
          hasFocusAction: true,
        ),
      );
      // What is drawn stays short.
      expect(find.text('Ask your waiter'), findsOneWidget);

      // Act
      await tester.tap(find.text('Ask your waiter'));
      await tester.pump();

      // Assert: open, the row still names the dish.
      expect(
        find.bySemanticsLabel('Hide the waiter script for Grilled Salmon'),
        findsOneWidget,
      );

      // Assert: the full-screen action names the dish.
      expect(
        find.bySemanticsLabel('Show the waiter card for ${_dish().name}'),
        findsOneWidget,
      );
      handle.dispose();
    });

    testWidgets('build shows no waiter script for a non-keto row', (
      tester,
    ) async {
      // Arrange
      final row = DishRow(
        dish: _dish(),
        category: 'Mains',
        analysis: const AnalysedDish(
          dishId: 'dish_1',
          name: 'Spaghetti Carbonara',
          verdict: DishVerdict.nonKeto,
          why: 'Pasta is a non-keto base.',
        ),
      );

      // Act
      await _pump(
        tester,
        DishCard(row: row, localeTag: 'en', onShowScript: (_) {}),
      );

      // Assert
      expect(find.byType(WaiterScriptWidget), findsNothing);
      expect(find.byType(StatusBadge), findsOneWidget);
      expect(find.text('Full screen'), findsNothing);
    });

    testWidgets(
      'build shows no verdict claim and no script for an unanalysed row',
      (tester) async {
        // Arrange
        final row = DishRow(dish: _dish(), category: 'Mains');

        // Act
        await _pump(
          tester,
          DishCard(row: row, localeTag: 'en', onShowScript: (_) {}),
        );

        // Assert
        expect(find.byType(StatusBadge), findsNothing);
        expect(find.byType(WaiterScriptWidget), findsNothing);
        expect(find.text('Grilled Salmon'), findsOneWidget);
      },
    );

    testWidgets('build draws no image: Komeet shows no platform '
        'photographs (D39)', (tester) async {
      // Arrange
      final row = DishRow(dish: _dish(), category: 'Mains');

      // Act
      await _pump(
        tester,
        DishCard(row: row, localeTag: 'en', onShowScript: (_) {}),
      );

      // Assert
      expect(find.byType(Image), findsNothing);
    });

    testWidgets('build paints a green row on VerdictColors.green.tint, per the '
        'artboard verdictStyles table', (tester) async {
      // Arrange
      final row = DishRow(
        dish: _dish(),
        category: 'Mains',
        analysis: const AnalysedDish(
          dishId: 'dish_1',
          name: 'Grilled Salmon',
          verdict: DishVerdict.orderAsIs,
          why: 'Plain grilled protein.',
        ),
      );

      // Act
      await _pump(
        tester,
        DishCard(row: row, localeTag: 'en', onShowScript: (_) {}),
      );
      final decoration =
          tester
                  .widget<DecoratedBox>(find.byType(DecoratedBox).first)
                  .decoration
              as BoxDecoration;
      final tone = VerdictColors.light().green;

      // Assert: the card body is tinted (a uniform border cannot mix a
      // second colour with a BorderRadius, so the card's own edge is
      // painted in the same tint — see dish_card.dart's own note), and the
      // coloured rail is a separate leading strip in [tone.rail].
      expect(decoration.color, tone.tint);
      final rail = tester.widget<ColoredBox>(
        find.byKey(const ValueKey('dishCardRail')),
      );
      expect(rail.color, tone.rail);
    });

    for (final entry in {
      'light': AppTheme.light(),
      'dark': AppTheme.dark(),
    }.entries) {
      testWidgets("build paints a non-keto row on the ${entry.key} theme's "
          'NeutralSurfaces surface2/line2, not a Material 3 substitute', (
        tester,
      ) async {
        // Arrange
        final row = DishRow(
          dish: _dish(),
          category: 'Mains',
          analysis: const AnalysedDish(
            dishId: 'dish_1',
            name: 'Spaghetti Carbonara',
            verdict: DishVerdict.nonKeto,
            why: 'Pasta is a non-keto base.',
          ),
        );

        // Act
        await _pump(
          tester,
          DishCard(row: row, localeTag: 'en', onShowScript: (_) {}),
          theme: entry.value,
        );
        final decoration =
            tester
                    .widget<DecoratedBox>(find.byType(DecoratedBox).first)
                    .decoration
                as BoxDecoration;
        final neutral = entry.value.extension<NeutralSurfaces>()!;

        // Assert: the artboard's `--surface2` / `--line2`
        // (`.design/theme-snippet.txt`), not
        // `colorScheme.surfaceContainerHighest` /
        // `colorScheme.outlineVariant`.
        expect(decoration.color, neutral.surface2);
        expect(decoration.border, Border.all(color: neutral.line2));
      });
    }

    testWidgets(
      'build does not overflow at a 2x text scale on a narrow phone width '
      '(architecture.md §8.3)',
      (tester) async {
        // Arrange: a modifiable row with a net-carb estimate — the busiest
        // shape this card renders — on a 340-wide surface, a small phone,
        // at 2x text scale together.
        tester.view.physicalSize = const Size(340, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final row = DishRow(
          dish: _dish(
            description: '300g, served with lemon butter and a long side',
          ),
          category: 'Mains',
          analysis: const AnalysedDish(
            dishId: 'dish_1',
            name: 'Grilled Salmon',
            verdict: DishVerdict.modifiable,
            why: 'Mostly protein, with a starchy side to swap.',
            modification:
                'Replace the mashed potatoes with a green salad.\n'
                'Ask for the sauce on the side.',
          ),
        );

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
                  child: SingleChildScrollView(
                    child: DishCard(
                      row: row,
                      localeTag: 'en',
                      onShowScript: (_) {},
                      onEditNote: (_) {},
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Ask your waiter'));
        await tester.pump();

        // Assert
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('build renders the Hebrew full-screen label in the he locale', (
      tester,
    ) async {
      // Arrange
      final row = DishRow(
        dish: _dish(),
        category: 'Mains',
        analysis: const AnalysedDish(
          dishId: 'dish_1',
          name: 'Grilled Salmon',
          verdict: DishVerdict.modifiable,
          why: 'Mostly protein, with a starchy side to swap.',
          modification: 'Ask for a side salad instead of fries.',
        ),
      );

      // Act
      await _pump(
        tester,
        DishCard(row: row, localeTag: 'he', onShowScript: (_) {}),
        locale: const Locale('he'),
      );

      await tester.tap(find.text('שאלו את המלצר'));
      await tester.pump();

      // Assert: the full-screen action is inside the expanded script.
      expect(find.text('מסך מלא'), findsOneWidget);
    });

    group('personal notes (issue #52)', () {
      testWidgets(
        'build renders no note affordance when onEditNote is not given',
        (tester) async {
          // Arrange
          final row = DishRow(dish: _dish(), category: 'Mains');

          // Act
          await _pump(
            tester,
            DishCard(row: row, localeTag: 'en', onShowScript: (_) {}),
          );

          // Assert: existing call sites that predate this field compile and
          // render unchanged.
          expect(find.byTooltip('Add a note'), findsNothing);
        },
      );

      testWidgets(
        'build shows only the add-note icon, no note row, when onEditNote is '
        'given but note is null',
        (tester) async {
          // Arrange
          final row = DishRow(dish: _dish(), category: 'Mains');

          // Act
          await _pump(
            tester,
            DishCard(
              row: row,
              localeTag: 'en',
              onShowScript: (_) {},
              onEditNote: (_) {},
            ),
          );

          // Assert: an icon button with the tooltip, and no text row.
          expect(find.byTooltip('Add a note'), findsOneWidget);
          expect(find.text('Add a note'), findsNothing);
          expect(find.byIcon(Icons.sticky_note_2_outlined), findsNothing);
        },
      );

      testWidgets('build shows the note text when one is given', (
        tester,
      ) async {
        // Arrange
        final row = DishRow(dish: _dish(), category: 'Mains');

        // Act
        await _pump(
          tester,
          DishCard(
            row: row,
            localeTag: 'en',
            onShowScript: (_) {},
            note: 'Waitstaff happily substituted cauliflower.',
            onEditNote: (_) {},
          ),
        );

        // Assert
        expect(
          find.text('Waitstaff happily substituted cauliflower.'),
          findsOneWidget,
        );
        expect(find.byTooltip('Add a note'), findsNothing);
        expect(find.byIcon(Icons.note_add_outlined), findsNothing);
      });

      testWidgets('the add and edit semantics labels name the dish, while '
          'the tooltip stays short (issue #625)', (tester) async {
        // Arrange
        final row = DishRow(dish: _dish(), category: 'Mains');

        // Act: no note yet.
        await _pump(
          tester,
          DishCard(
            row: row,
            localeTag: 'en',
            onShowScript: (_) {},
            onEditNote: (_) {},
          ),
        );

        // Assert
        expect(
          find.bySemanticsLabel('Add a note to Grilled Salmon'),
          findsOneWidget,
        );
        expect(find.bySemanticsLabel('Add a note'), findsNothing);
        expect(find.byTooltip('Add a note'), findsOneWidget);

        // Act: a note exists.
        await _pump(
          tester,
          DishCard(
            row: row,
            localeTag: 'en',
            onShowScript: (_) {},
            note: 'No cheese.',
            onEditNote: (_) {},
          ),
        );

        // Assert
        expect(
          find.bySemanticsLabel('Edit your note on Grilled Salmon: No cheese.'),
          findsOneWidget,
        );
      });

      testWidgets('"Ask your waiter" is a node of its own, with a note or '
          'without one (R5 T12)', (tester) async {
        // Arrange
        final handle = tester.ensureSemantics();
        final row = DishRow(
          dish: _dish(description: 'With fries.'),
          category: 'Mains',
          analysis: const AnalysedDish(
            dishId: 'dish_1',
            name: 'Grilled Salmon',
            verdict: DishVerdict.modifiable,
            why: 'A side to swap.',
            modification: 'No fries.',
          ),
        );
        List<SemanticsNode> askNodes() {
          final found = <SemanticsNode>[];
          bool visit(SemanticsNode node) {
            if (node.label.contains('Ask your waiter about')) found.add(node);
            node.visitChildren(visit);
            return true;
          }

          var root = tester.getSemantics(find.byType(DishCard));
          while (root.parent != null) {
            root = root.parent!;
          }
          visit(root);
          return found;
        }

        for (final note in [null, 'No cheese.']) {
          // Act
          await _pump(
            tester,
            // In a list, as the menu screen shows it.
            ListView(
              children: [
                DishCard(
                  row: row,
                  localeTag: 'en',
                  onShowScript: (_) {},
                  note: note,
                  onEditNote: (_) {},
                ),
              ],
            ),
          );

          // Assert: one node, named by the row alone and only as tall as
          // the row the focus ring is drawn on, not the whole card.
          final nodes = askNodes();
          expect(nodes, hasLength(1), reason: 'note: $note');
          expect(
            nodes.single.label,
            'Ask your waiter about Grilled Salmon',
            reason: 'note: $note',
          );
          final rowBox = tester.getRect(
            find.ancestor(
              of: find.text('Ask your waiter'),
              matching: find.byType(InkWell),
            ),
          );
          expect(nodes.single.rect.height, rowBox.height, reason: '$note');
        }
        handle.dispose();
      });

      testWidgets('"Full screen" is a node of its own in the menu, and the '
          'card is no button', (tester) async {
        // Arrange
        final handle = tester.ensureSemantics();
        final row = DishRow(
          dish: _dish(),
          category: 'Mains',
          analysis: const AnalysedDish(
            dishId: 'dish_1',
            name: 'Grilled Salmon',
            verdict: DishVerdict.modifiable,
            why: 'A side to swap.',
            modification: 'No fries.',
          ),
        );
        await _pump(
          tester,
          // In a list, as the menu screen shows it.
          ListView(
            children: [
              DishCard(
                row: row,
                localeTag: 'en',
                onShowScript: (_) {},
                onEditNote: (_) {},
              ),
            ],
          ),
        );

        // Act
        await tester.tap(find.text('Ask your waiter'));
        await tester.pump();

        // Assert
        final nodes = find.semantics
            .byPredicate((node) => node.label.contains('Show the waiter card'))
            .evaluate()
            .toList();
        expect(nodes, hasLength(1));
        expect(
          nodes.single,
          isSemantics(
            label: 'Show the waiter card for Grilled Salmon',
            isButton: true,
            hasTapAction: true,
          ),
        );
        handle.dispose();
      });

      testWidgets('two cards on one screen have buttons a screen reader '
          'can tell apart (issue #625)', (tester) async {
        // Arrange
        final handle = tester.ensureSemantics();
        DishRow yellow(String id, String name) => DishRow(
          dish: Dish(
            id: id,
            name: name,
            description: '',
            price: 40,
            options: const <DishOption>[],
          ),
          category: 'Mains',
          analysis: AnalysedDish(
            dishId: id,
            name: name,
            verdict: DishVerdict.modifiable,
            why: 'A side to swap.',
            modification: 'No fries.',
          ),
        );

        // Act
        await _pump(
          tester,
          Column(
            children: [
              for (final row in [
                yellow('a', 'Schnitzel'),
                yellow('b', 'Kebab'),
              ])
                DishCard(
                  row: row,
                  localeTag: 'en',
                  onShowScript: (_) {},
                  onEditNote: (_) {},
                ),
            ],
          ),
        );

        // Assert
        for (final name in ['Schnitzel', 'Kebab']) {
          expect(find.bySemanticsLabel('Add a note to $name'), findsOneWidget);
          expect(
            find.bySemanticsLabel('Ask your waiter about $name'),
            findsOneWidget,
          );
        }
        handle.dispose();
      });

      testWidgets('in Hebrew the labels name the dish too (issue #625)', (
        tester,
      ) async {
        // Arrange
        final handle = tester.ensureSemantics();
        const dish = Dish(
          id: 'd1',
          name: 'שניצל',
          description: '',
          price: 40,
          options: <DishOption>[],
        );
        const row = DishRow(
          dish: dish,
          category: 'עיקריות',
          analysis: AnalysedDish(
            dishId: 'd1',
            name: 'שניצל',
            verdict: DishVerdict.modifiable,
            why: 'תוספת להחלפה.',
            modification: 'בלי צ׳יפס.',
          ),
        );

        // Act: no note yet.
        await _pump(
          tester,
          DishCard(
            row: row,
            localeTag: 'he',
            onShowScript: (_) {},
            onEditNote: (_) {},
          ),
          locale: const Locale('he'),
        );

        // Assert
        expect(find.bySemanticsLabel('הוספת הערה למנה שניצל'), findsOneWidget);
        expect(
          find.bySemanticsLabel('שאלו את המלצר על המנה שניצל'),
          findsOneWidget,
        );

        // Act: a note exists, and the script is open.
        await _pump(
          tester,
          DishCard(
            row: row,
            localeTag: 'he',
            onShowScript: (_) {},
            note: 'בלי חמאה',
            onEditNote: (_) {},
          ),
          locale: const Locale('he'),
        );
        await tester.tap(find.text('שאלו את המלצר'));
        await tester.pump();

        // Assert
        expect(
          find.bySemanticsLabel('עריכת ההערה שלכם למנה שניצל: בלי חמאה'),
          findsOneWidget,
        );
        expect(
          find.bySemanticsLabel('הסתירו את הטקסט למלצר של המנה שניצל'),
          findsOneWidget,
        );
        handle.dispose();
      });

      testWidgets('tapping the add-note icon calls onEditNote with this row', (
        tester,
      ) async {
        // Arrange
        final row = DishRow(dish: _dish(), category: 'Mains');
        DishRow? tapped;

        // Act
        await _pump(
          tester,
          DishCard(
            row: row,
            localeTag: 'en',
            onShowScript: (_) {},
            onEditNote: (edited) => tapped = edited,
          ),
        );
        await tester.tap(find.byTooltip('Add a note'));
        await tester.pump();

        // Assert
        expect(tapped, equals(row));
      });

      testWidgets(
        'build shows the note affordance for a non-keto dish too, unlike '
        'the waiter-script button',
        (tester) async {
          // Arrange: a note is the user's own annotation, not tied to a
          // verdict, so it must not be hidden the way the modifiable-only
          // waiter-script disclosure is.
          final row = DishRow(
            dish: _dish(),
            category: 'Mains',
            analysis: const AnalysedDish(
              dishId: 'dish_1',
              name: 'Spaghetti Carbonara',
              verdict: DishVerdict.nonKeto,
              why: 'Pasta is a non-keto base.',
            ),
          );

          // Act
          await _pump(
            tester,
            DishCard(
              row: row,
              localeTag: 'en',
              onShowScript: (_) {},
              note: 'Skip it.',
              onEditNote: (_) {},
            ),
          );

          // Assert
          expect(find.text('Skip it.'), findsOneWidget);
        },
      );
    });

    // -------------------------------------------------------------------------
    // Hidden-carb row (issue #213)
    // -------------------------------------------------------------------------

    group('_HiddenCarbsRow', () {
      const flag = HiddenCarb(
        source: 'house dressing',
        certainty: HiddenCarbCertainty.suspected,
        waiterQuestion: 'Is the dressing sugar-free?',
      );

      DishRow yellowWithFlag(List<HiddenCarb> flags) => DishRow(
        dish: _dish(),
        category: 'Mains',
        analysis: AnalysedDish(
          dishId: 'dish_1',
          name: 'Grilled Salmon',
          verdict: DishVerdict.modifiable,
          why: 'Has a suspicious glaze',
          modification: 'Ask for the sauce on the side',
          hiddenCarbs: flags,
        ),
      );

      testWidgets('hidden-carb rows are shown when the dish has flags and the '
          'disclosure is expanded — English', (tester) async {
        // Arrange
        final row = yellowWithFlag([flag]);

        await _pump(
          tester,
          DishCard(row: row, localeTag: 'en', onShowScript: (_) {}),
        );

        // Expand the script disclosure
        await tester.tap(find.text('Ask your waiter'));
        await tester.pump();

        // Assert
        expect(find.text('Possible hidden carbs'), findsOneWidget);
        expect(find.text('house dressing'), findsOneWidget);
        expect(find.text('Is the dressing sugar-free?'), findsOneWidget);
      });

      testWidgets('hidden-carb rows are shown when the dish has flags and the '
          'disclosure is expanded — Hebrew', (tester) async {
        // Arrange
        final row = yellowWithFlag([flag]);

        await _pump(
          tester,
          DishCard(row: row, localeTag: 'he', onShowScript: (_) {}),
          locale: const Locale('he'),
        );

        // Expand the script disclosure (Hebrew label)
        await tester.tap(find.text('שאלו את המלצר'));
        await tester.pump();

        // Assert — the Hebrew section label
        expect(find.text('פחמימות נסתרות אפשריות'), findsOneWidget);
      });

      testWidgets(
        'hidden-carb section is not shown when the disclosure is collapsed',
        (tester) async {
          // Arrange — flag present but disclosure not expanded
          final row = yellowWithFlag([flag]);

          await _pump(
            tester,
            DishCard(row: row, localeTag: 'en', onShowScript: (_) {}),
          );

          // Disclosure not tapped — section hidden
          expect(find.text('Possible hidden carbs'), findsNothing);
        },
      );

      testWidgets('hidden-carb section is not shown for a green dish', (
        tester,
      ) async {
        // Arrange — green has no modification, no flag (parser rule)
        final row = DishRow(
          dish: _dish(),
          category: 'Mains',
          analysis: const AnalysedDish(
            dishId: 'dish_1',
            name: 'Grilled Salmon',
            verdict: DishVerdict.orderAsIs,
            why: 'Clean protein',
          ),
        );

        await _pump(
          tester,
          DishCard(row: row, localeTag: 'en', onShowScript: (_) {}),
        );

        // Assert
        expect(find.text('Possible hidden carbs'), findsNothing);
      });

      testWidgets("a script that already asks a flag's question shows it "
          'once: the flag leaves the hidden-carb section (issue #584)', (
        tester,
      ) async {
        // Arrange: Keton's composer makes the first question the whole
        // script of a yellow with no other line.
        const sugar = HiddenCarb(
          source: 'Sugar, starch or potato',
          certainty: HiddenCarbCertainty.suspected,
          waiterQuestion: 'Ask whether it has sugar, starch or potato',
        );
        for (final (flags, sectionShown) in [
          (const [sugar], false),
          (const [sugar, flag], true),
        ]) {
          final row = DishRow(
            dish: _dish(),
            category: 'Mains',
            analysis: AnalysedDish(
              dishId: 'dish_1',
              name: 'Grilled Salmon',
              verdict: DishVerdict.modifiable,
              why: 'One detail to check with the kitchen',
              modification: sugar.waiterQuestion,
              hiddenCarbs: flags,
            ),
          );
          // A fresh card each time, so no disclosure state carries over.
          await _pump(tester, const SizedBox.shrink());
          await _pump(
            tester,
            DishCard(row: row, localeTag: 'en', onShowScript: (_) {}),
          );

          // Act
          await tester.tap(find.text('Ask your waiter'));
          await tester.pump();

          // Assert
          expect(find.text(sugar.waiterQuestion), findsOneWidget);
          expect(find.text(sugar.source), findsNothing);
          expect(
            find.text('Possible hidden carbs'),
            sectionShown ? findsOneWidget : findsNothing,
          );
          expect(
            find.text(flag.waiterQuestion),
            sectionShown ? findsOneWidget : findsNothing,
          );
        }
      });

      testWidgets('hidden-carb section is not shown for a red dish', (
        tester,
      ) async {
        // Arrange
        final row = DishRow(
          dish: _dish(),
          category: 'Mains',
          analysis: const AnalysedDish(
            dishId: 'dish_1',
            name: 'Grilled Salmon',
            verdict: DishVerdict.nonKeto,
            why: 'Pasta base',
          ),
        );

        await _pump(
          tester,
          DishCard(row: row, localeTag: 'en', onShowScript: (_) {}),
        );

        // Assert
        expect(find.text('Possible hidden carbs'), findsNothing);
      });
    });

    // -------------------------------------------------------------------------
    // A Keton result (issue #529): no estimate, kitchen questions as
    // hidden-carb entries, and `unsure` drawn as a plain yellow.
    // -------------------------------------------------------------------------

    group('a Keton result (issue #529)', () {
      const script = 'בלי הלחם, בצלחת';
      const binder = HiddenCarb(
        source: 'חומר מקשר בבשר',
        certainty: HiddenCarbCertainty.suspected,
        waiterQuestion: 'לשאול אם יש פירורי לחם או עמילן בבשר',
      );
      const sugar = HiddenCarb(
        source: 'סוכר, עמילן או תפוח אדמה',
        certainty: HiddenCarbCertainty.suspected,
        waiterQuestion: 'לשאול אם יש סוכר, עמילן או תפוח אדמה',
      );

      /// A Hebrew yellow dish as Keton sends it: a script, [hiddenCarbs],
      /// no estimate, and [unsure].
      DishRow ketonYellow({
        List<HiddenCarb> hiddenCarbs = const [binder, sugar],
        bool? unsure,
        String why = 'מוגשת בתוך לחם',
        Map<String, String>? whyByLanguage,
      }) => DishRow(
        dish: const Dish(
          id: 'dish_1',
          name: 'המבורגר בלחמנייה',
          description: 'קציצת בקר, חסה ועגבנייה',
          price: 64,
          options: [],
        ),
        category: 'עיקריות',
        analysis: AnalysedDish(
          dishId: 'dish_1',
          name: 'המבורגר בלחמנייה',
          verdict: DishVerdict.modifiable,
          why: why,
          whyByLanguage: whyByLanguage,
          modification: script,
          hiddenCarbs: hiddenCarbs,
          ruleCode: 'Y2',
          unsure: unsure,
        ),
      );

      testWidgets('a yellow dish shows its script and both kitchen '
          'questions, right to left, in the Hebrew UI', (tester) async {
        // Arrange
        await _pump(
          tester,
          DishCard(row: ketonYellow(), localeTag: 'he', onShowScript: (_) {}),
          locale: const Locale('he'),
        );

        // Act
        await tester.tap(find.text('שאלו את המלצר'));
        await tester.pump();

        // Assert
        expect(find.text(script), findsOneWidget);
        expect(find.text('פחמימות נסתרות אפשריות'), findsOneWidget);
        for (final flag in [binder, sugar]) {
          expect(find.text(flag.source), findsOneWidget);
          expect(find.text(flag.waiterQuestion), findsOneWidget);
          final question = tester.element(find.text(flag.waiterQuestion));
          expect(Directionality.of(question), TextDirection.rtl);
          expect(
            tester.widget<Text>(find.text(flag.waiterQuestion)).textDirection,
            TextDirection.rtl,
          );
        }
      });

      testWidgets('a Hebrew menu read in the English UI still lays its '
          'script, sources and questions out right to left', (tester) async {
        // Arrange
        await _pump(
          tester,
          DishCard(row: ketonYellow(), localeTag: 'en', onShowScript: (_) {}),
        );

        // Act
        await tester.tap(find.text('Ask your waiter'));
        await tester.pump();

        // Assert: the menu's language decides, not the app's (§12).
        final scriptContext = tester.element(find.text(script));
        expect(Directionality.of(scriptContext), TextDirection.rtl);
        for (final flag in [binder, sugar]) {
          for (final text in [flag.source, flag.waiterQuestion]) {
            expect(
              tester.widget<Text>(find.text(text)).textDirection,
              TextDirection.rtl,
              reason: text,
            );
          }
        }
      });

      testWidgets('an unsure dish is drawn and announced exactly like the '
          'same dish without unsure, collapsed and expanded', (tester) async {
        final semantics = tester.ensureSemantics();
        const question = HiddenCarb(
          source: 'Hidden carbs',
          certainty: HiddenCarbCertainty.suspected,
          waiterQuestion: 'Ask the kitchen whether the dish has hidden carbs',
        );

        /// The card's widget types, its texts and its semantics, in order.
        /// Both dishes carry a plain yellow's reason (the server's default
        /// code, Y6), the one an unsure dish reads in place of its own
        /// (issue #600), now that every yellow shows one (#618).
        Future<List<String>> render({bool? unsure}) async {
          // A fresh card each time, so no disclosure state carries over.
          await _pump(tester, const SizedBox.shrink());
          await _pump(
            tester,
            DishCard(
              row: ketonYellow(
                hiddenCarbs: const [question],
                unsure: unsure,
                why: ketonWhyHe['Y6']!,
                whyByLanguage: reasonsByLanguage(
                  en: ketonWhyEn['Y6']!,
                  he: ketonWhyHe['Y6']!,
                ),
              ),
              localeTag: 'en',
              onShowScript: (_) {},
            ),
          );
          final shown = <String>[];
          void record() {
            shown
              ..addAll(
                find
                    .descendant(
                      of: find.byType(DishCard),
                      matching: find.byWidgetPredicate((_) => true),
                    )
                    .evaluate()
                    .map((element) {
                      final widget = element.widget;
                      return widget is Text
                          ? 'Text(${widget.data})'
                          : '${widget.runtimeType}';
                    }),
              )
              ..addAll(
                _semanticsOf(tester.getSemantics(find.byType(Scaffold))),
              );
          }

          record();
          await tester.tap(find.text('Ask your waiter'));
          await tester.pumpAndSettle();
          record();
          return shown;
        }

        // Act
        final plain = await render();
        final unsure = await render(unsure: true);
        semantics.dispose();

        // Assert
        expect(plain, contains('Text(${question.waiterQuestion})'));
        expect(plain, contains('Text(${ketonWhyEn['Y6']})'));
        expect(unsure, plain);
      });

      testWidgets('a dish shows no net-carb chip and leaves no gap, with or '
          'without a price', (tester) async {
        for (final showPrice in [true, false]) {
          await _pump(
            tester,
            DishCard(
              row: ketonYellow(),
              localeTag: 'he',
              onShowScript: (_) {},
              showPrice: showPrice,
            ),
          );

          // Assert: no chip, and no empty row left where it would sit.
          expect(find.byType(NetCarbsChip), findsNothing);
          expect(
            find.descendant(
              of: find.byType(DishCard),
              matching: find.byWidgetPredicate(
                (widget) => widget is Wrap && widget.children.isEmpty,
              ),
            ),
            findsNothing,
          );
          expect(
            find.text(formatPrice(64, localeTag: 'he')),
            showPrice ? findsOneWidget : findsNothing,
          );
        }
      });
    });

    // -------------------------------------------------------------------------
    // The reason line (issues #548, #618): a yellow or red dish shows its
    // reason in the app's language, Keton's naming the dish's word and the
    // rule engine's its template sentence.
    // -------------------------------------------------------------------------

    group('the reason line (issue #548)', () {
      const reasonKey = ValueKey('dishCardReason');

      /// A row of [verdict] whose `why` is [why], in [name]'s language, and
      /// whose reason per interface language is [whyByLanguage].
      DishRow reasonRow({
        required DishVerdict verdict,
        required String why,
        String name = 'Penne arrabbiata',
        Map<String, String>? whyByLanguage,
        bool? unsure,
      }) => DishRow(
        dish: Dish(
          id: 'dish_1',
          name: name,
          description: '',
          price: 58,
          options: const [],
        ),
        category: 'Mains',
        analysis: AnalysedDish(
          dishId: 'dish_1',
          name: name,
          verdict: verdict,
          why: why,
          whyByLanguage: whyByLanguage,
          modification: verdict == DishVerdict.modifiable
              ? 'Swap the side for a ketogenic option'
              : null,
          unsure: unsure,
        ),
      );

      testWidgets('a Keton red and yellow dish show their reason', (
        tester,
      ) async {
        for (final (verdict, why) in [
          (DishVerdict.nonKeto, 'Based on penne'),
          (DishVerdict.modifiable, 'Comes with mashed potato'),
        ]) {
          // Act
          await _pump(
            tester,
            DishCard(
              row: reasonRow(verdict: verdict, why: why),
              localeTag: 'en',
              onShowScript: (_) {},
            ),
          );

          // Assert
          expect(find.byKey(reasonKey), findsOneWidget);
          expect(find.text(why), findsOneWidget);
          expect(
            tester.widget<Text>(find.byKey(reasonKey)).textDirection,
            TextDirection.ltr,
          );
        }
      });

      testWidgets("the reason follows the app's language, not the menu's, "
          'both ways (issue #601)', (tester) async {
        // Arrange: a Hebrew dish and an English one, each with its reason
        // in both languages and its `why` in its own.
        final hebrewDish = reasonRow(
          verdict: DishVerdict.modifiable,
          why: 'מגיעה עם פירה',
          name: 'סטייק אנטריקוט',
          whyByLanguage: const {'en': 'Comes with פירה', 'he': 'מגיעה עם פירה'},
        );
        final englishDish = reasonRow(
          verdict: DishVerdict.nonKeto,
          why: 'Based on penne',
          whyByLanguage: const {
            'en': 'Based on penne',
            'he': 'מבוססת על penne',
          },
        );

        for (final (row, locale, shown, hidden, direction) in [
          (
            hebrewDish,
            const Locale('en'),
            'Comes with פירה',
            'מגיעה עם פירה',
            TextDirection.ltr,
          ),
          (
            hebrewDish,
            const Locale('he'),
            'מגיעה עם פירה',
            'Comes with פירה',
            TextDirection.rtl,
          ),
          (
            englishDish,
            const Locale('he'),
            'מבוססת על penne',
            'Based on penne',
            TextDirection.rtl,
          ),
          (
            englishDish,
            const Locale('en'),
            'Based on penne',
            'מבוססת על penne',
            TextDirection.ltr,
          ),
        ]) {
          // Act
          await _pump(
            tester,
            DishCard(
              row: row,
              localeTag: locale.languageCode,
              onShowScript: (_) {},
            ),
            locale: locale,
          );

          // Assert: the app's language decides; the waiter script does not
          // change with it.
          final label = '${row.dish.name} in $locale';
          expect(find.text(shown), findsOneWidget, reason: label);
          expect(find.text(hidden), findsNothing, reason: label);
          expect(
            tester.widget<Text>(find.byKey(reasonKey)).textDirection,
            direction,
            reason: label,
          );
        }
      });

      testWidgets('changing the app language while the card is shown '
          'changes its reason, with the same analysis (issue #601)', (
        tester,
      ) async {
        // Arrange: one Hebrew dish's verdict, never analysed again.
        final row = reasonRow(
          verdict: DishVerdict.modifiable,
          why: 'מגיעה עם פירה',
          name: 'סטייק אנטריקוט',
          whyByLanguage: const {'en': 'Comes with פירה', 'he': 'מגיעה עם פירה'},
        );
        Widget card(Locale locale) => DishCard(
          row: row,
          localeTag: locale.languageCode,
          onShowScript: (_) {},
        );
        await _pump(
          tester,
          card(const Locale('he')),
          locale: const Locale('he'),
        );
        expect(find.text('מגיעה עם פירה'), findsOneWidget);

        // Act: the user switches the app to English.
        await _pump(tester, card(const Locale('en')));

        // Assert
        expect(find.text('Comes with פירה'), findsOneWidget);
        expect(find.text('מגיעה עם פירה'), findsNothing);
      });

      testWidgets('a reason cached before issue #601, with none per '
          'language, is shown as written, in its own direction', (
        tester,
      ) async {
        // Arrange
        const why = 'מגיעה עם פירה';

        for (final locale in const [Locale('en'), Locale('he')]) {
          // Act
          await _pump(
            tester,
            DishCard(
              row: reasonRow(
                verdict: DishVerdict.modifiable,
                why: why,
                name: 'סטייק אנטריקוט',
              ),
              localeTag: locale.languageCode,
              onShowScript: (_) {},
            ),
            locale: locale,
          );

          // Assert: there is no other text to show.
          expect(find.text(why), findsOneWidget);
          expect(
            tester.widget<Text>(find.byKey(reasonKey)).textDirection,
            TextDirection.rtl,
          );
        }
      });

      testWidgets("an unsure Keton dish reads a plain yellow's reason in "
          "the app's language, never its unsure why (issues #600, #601)", (
        tester,
      ) async {
        for (final (name, unsureWhy) in [
          ('Sparkling water', ketonWhyEn[ketonUnsureKey]!),
          ('מים מוגזים', ketonWhyHe[ketonUnsureKey]!),
        ]) {
          for (final (locale, shown, direction) in [
            (
              const Locale('en'),
              'One detail to check with the kitchen',
              TextDirection.ltr,
            ),
            (const Locale('he'), 'יש פרט לברר עם המטבח', TextDirection.rtl),
          ]) {
            // Act
            await _pump(
              tester,
              DishCard(
                row: reasonRow(
                  verdict: DishVerdict.modifiable,
                  why: unsureWhy,
                  name: name,
                  whyByLanguage: reasonsByLanguage(
                    en: ketonWhyEn[ketonUnsureKey]!,
                    he: ketonWhyHe[ketonUnsureKey]!,
                  ),
                  unsure: true,
                ),
                localeTag: locale.languageCode,
                onShowScript: (_) {},
              ),
              locale: locale,
            );

            // Assert
            final label = '$name in $locale';
            expect(find.text(shown), findsOneWidget, reason: label);
            expect(find.text(unsureWhy), findsNothing, reason: label);
            expect(
              tester.widget<Text>(find.byKey(reasonKey)).textDirection,
              direction,
              reason: label,
            );
          }
        }
      });

      testWidgets('a green or a blank-reason Keton dish shows no reason '
          'line', (tester) async {
        for (final row in [
          reasonRow(verdict: DishVerdict.orderAsIs, why: 'Keto as served'),
          reasonRow(verdict: DishVerdict.nonKeto, why: '  '),
        ]) {
          // Act
          await _pump(
            tester,
            DishCard(row: row, localeTag: 'en', onShowScript: (_) {}),
          );

          // Assert
          expect(find.byKey(reasonKey), findsNothing);
          expect(find.text(row.analysis!.why), findsNothing);
        }
      });

      testWidgets("the rule engine's yellow and red reasons show too, in "
          "the app's language (issue #618)", (tester) async {
        // Arrange: a Hebrew dish of each, with the rule engine's own
        // sentences in both languages, `why` in the dish's.
        final redEn = redWhyEn.replaceAll('{base}', 'ספגטי');
        final redHe = redWhyHe.replaceAll('{base}', 'ספגטי');
        for (final (verdict, en, he) in [
          (DishVerdict.modifiable, yellowWhyEn, yellowWhyHe),
          (DishVerdict.nonKeto, redEn, redHe),
        ]) {
          final row = reasonRow(
            verdict: verdict,
            why: he,
            name: 'סלט קיסר',
            whyByLanguage: reasonsByLanguage(en: en, he: he),
          );
          for (final (locale, shown, hidden, direction) in [
            (const Locale('en'), en, he, TextDirection.ltr),
            (const Locale('he'), he, en, TextDirection.rtl),
          ]) {
            // Act
            await _pump(
              tester,
              DishCard(
                row: row,
                localeTag: locale.languageCode,
                onShowScript: (_) {},
              ),
              locale: locale,
            );

            // Assert
            final label = '$verdict in $locale';
            expect(find.byKey(reasonKey), findsOneWidget, reason: label);
            expect(find.text(shown), findsOneWidget, reason: label);
            expect(find.text(hidden), findsNothing, reason: label);
            expect(
              tester.widget<Text>(find.byKey(reasonKey)).textDirection,
              direction,
              reason: label,
            );
          }
        }
      });
    });

    testWidgets('the amber script disclosure takes a Tab stop with a ring '
        'and Enter expands it (issue #264)', (tester) async {
      // Arrange
      const script = 'Replace the mashed potatoes with a green salad.';
      final row = DishRow(
        dish: _dish(),
        category: 'Mains',
        analysis: const AnalysedDish(
          dishId: 'dish_1',
          name: 'Grilled Salmon',
          verdict: DishVerdict.modifiable,
          why: 'Mostly protein, with a starchy side to swap.',
          modification: script,
        ),
      );
      await _pump(
        tester,
        DishCard(row: row, localeTag: 'en', onShowScript: (_) {}),
      );
      expect(focusRingShown(tester, find.byType(DishCard)), isFalse);

      // Act
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();

      // Assert
      expect(focusRingShown(tester, find.byType(DishCard)), isTrue);
      expect(find.text(script), findsNothing);

      // Act
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();

      // Assert
      expect(find.text(script), findsOneWidget);

      // Act: Space collapses it again.
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pumpAndSettle();

      // Assert
      expect(find.text(script), findsNothing);
    });

    testWidgets('after Save in the note sheet the focus is on the note '
        'row that replaced the add icon (issue #643)', (tester) async {
      // Arrange: a card with no note whose add icon opens a sheet; Save
      // stores the note while the sheet closes, as the menu screen does.
      final handle = tester.ensureSemantics();
      final row = DishRow(dish: _dish(), category: 'Mains');
      String? note;
      await _pump(
        tester,
        StatefulBuilder(
          builder: (context, setState) => DishCard(
            row: row,
            localeTag: 'en',
            onShowScript: (_) {},
            note: note,
            onEditNote: (_) => showKetoClubSheet<void>(
              context: context,
              builder: (sheetContext) => FilledButton(
                // The store answers after the sheet has closed.
                onPressed: () {
                  Navigator.pop(sheetContext);
                  Future<void>.delayed(
                    const Duration(seconds: 1),
                    () => setState(() => note = 'An invented note'),
                  );
                },
                child: const Text('Save'),
              ),
            ),
          ),
        ),
      );
      var reached = false;
      for (var press = 0; press < 10 && !reached; press++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        reached =
            FocusManager.instance.primaryFocus?.context
                ?.findAncestorWidgetOfExactType<IconButton>() !=
            null;
      }
      expect(reached, isTrue);

      // Act: Enter opens the sheet; Tab to Save, Enter.
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.text('Save'), findsOneWidget);
      if (FocusManager.instance.primaryFocus?.context
              ?.findAncestorWidgetOfExactType<FilledButton>() ==
          null) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
      }
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();

      // Assert: the sheet is gone and the focus is in the note row.
      expect(find.text('Save'), findsNothing);
      expect(find.text('An invented note'), findsOneWidget);
      final focused = FocusManager.instance.primaryFocus!;
      expect(
        find.ancestor(
          of: find.text('An invented note'),
          matching: find.byWidgetPredicate(
            (w) => w is InkWell && w.focusNode == focused,
          ),
        ),
        findsOneWidget,
      );
      // And the note row's one node says so, as the browser's focus
      // follows it (issue #642).
      expect(
        find.semantics
            .byLabel('Edit your note on Grilled Salmon: An invented note')
            .evaluate()
            .single
            .getSemanticsData()
            .flagsCollection
            .isFocused
            .toBoolOrNull(),
        isTrue,
      );
      handle.dispose();
    });
  });
}
