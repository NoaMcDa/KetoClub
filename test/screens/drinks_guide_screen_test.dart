// Tests for the offline bilingual drinks guide screen (issue #216, Part B).

// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/l10n/generated/app_localizations_en.dart';
import 'package:ketoclub/l10n/generated/app_localizations_he.dart';
import 'package:ketoclub/models/diet_profile.dart';
import 'package:ketoclub/screens/drinks_guide_screen.dart';
import 'package:ketoclub/state/diet_preferences_controller.dart';
import 'package:ketoclub/theme/verdict_colors.dart';
import 'package:ketoclub/utils/drinks_guide_data.dart';
import 'package:ketoclub/widgets/content_width.dart';
import 'package:ketoclub/widgets/net_carbs_chip.dart';
import 'package:ketoclub/widgets/waiter_script_widget.dart';
import 'package:provider/provider.dart';

import '../fakes/chosen_preferences.dart';

/// English strings for the tests.
final AppLocalizations _en = AppLocalizationsEn();

/// Hebrew strings for the RTL test.
final AppLocalizations _he = AppLocalizationsHe();

/// Pumps [DrinksGuideScreen] inside a localised [MaterialApp] under
/// [locale], for a person who chose [profiles] in a build that offers the
/// choice; with none, in one that does not.
Future<void> _pump(
  WidgetTester tester, {
  Locale locale = const Locale('en'),
  Set<DietProfile>? profiles,
}) async {
  final app = MaterialApp(
    locale: locale,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: const DrinksGuideScreen(),
  );
  await tester.pumpWidget(
    profiles == null
        ? app
        : ChangeNotifierProvider<DietPreferencesController?>.value(
            value: await chosenPreferences(profiles),
            child: app,
          ),
  );
}

void main() {
  group('DrinksGuideScreen', () {
    // -------------------------------------------------------------------------
    // Three sections are present
    // -------------------------------------------------------------------------

    testWidgets('all three section headers are visible in English', (
      tester,
    ) async {
      // Arrange + Act
      await _pump(tester);
      await tester.pumpAndSettle();

      // Assert
      expect(find.text(_en.drinksGuideSectionOrderAsIs), findsOneWidget);
      expect(find.text(_en.drinksGuideSectionSwap), findsOneWidget);
      expect(find.text(_en.drinksGuideSectionSkip), findsOneWidget);
    });

    testWidgets('app bar shows the drinks guide title', (tester) async {
      // Act
      await _pump(tester);
      await tester.pumpAndSettle();

      // Assert
      expect(find.text(_en.drinksGuideTitle), findsOneWidget);
    });

    testWidgets('the disclaimer is shown', (tester) async {
      // Act
      await _pump(tester);
      await tester.pumpAndSettle();

      // Assert
      expect(find.text(_en.drinksGuideDisclaimer), findsOneWidget);
    });

    // -------------------------------------------------------------------------
    // Swap section has WaiterScriptWidget (copy affordance)
    // -------------------------------------------------------------------------

    testWidgets(
      'the "ask for a swap" section renders at least one WaiterScriptWidget',
      (tester) async {
        // Act
        await _pump(tester);
        await tester.pumpAndSettle();

        // Assert — at least one swap-script widget in the tree
        expect(find.byType(WaiterScriptWidget), findsWidgets);
      },
    );

    testWidgets('at 1440px the guide reads in a centred column no wider '
        'than the cap (issue #221)', (tester) async {
      // Arrange
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      // Act
      await _pump(tester);
      await tester.pumpAndSettle();

      // Assert
      final column = tester.getRect(
        find
            .descendant(
              of: find.byType(ContentWidth),
              matching: find.byType(SingleChildScrollView),
            )
            .first,
      );
      expect(column.width, contentMaxWidth);
      expect(column.center.dx, 720);
    });

    // -------------------------------------------------------------------------
    // Verdict colour-coding and the carb chip (issue #259)
    // -------------------------------------------------------------------------

    testWidgets('each section header carries its verdict icon and tone', (
      tester,
    ) async {
      // Arrange
      await _pump(tester);
      await tester.pumpAndSettle();
      final colors = VerdictColors.light();

      // Act
      Row headerRow(String label) => tester.widget<Row>(
        find.ancestor(of: find.text(label), matching: find.byType(Row)).first,
      );
      Icon iconIn(String label) => tester.widget<Icon>(
        find.descendant(
          of: find.ancestor(of: find.text(label), matching: find.byType(Row)),
          matching: find.byType(Icon),
        ),
      );

      // Assert
      expect(headerRow(_en.drinksGuideSectionOrderAsIs), isNotNull);
      expect(iconIn(_en.drinksGuideSectionOrderAsIs).icon, Icons.check_circle);
      expect(iconIn(_en.drinksGuideSectionOrderAsIs).color, colors.green.rail);
      expect(iconIn(_en.drinksGuideSectionSwap).icon, Icons.edit_note);
      expect(iconIn(_en.drinksGuideSectionSwap).color, colors.amber.rail);
      expect(iconIn(_en.drinksGuideSectionSkip).icon, Icons.cancel);
      expect(iconIn(_en.drinksGuideSectionSkip).color, colors.red.rail);
      final swapText = tester.widget<Text>(
        find.text(_en.drinksGuideSectionSwap),
      );
      expect(swapText.style?.color, colors.amber.ink);
    });

    testWidgets('the carb range is a NetCarbsChip, not a tappable Chip', (
      tester,
    ) async {
      // Act
      await _pump(tester);
      await tester.pumpAndSettle();

      // Assert
      expect(find.byType(Chip), findsNothing);
      expect(
        find.text(drinkGuideOrderAsIsEn.first.netCarbsRangeLabel),
        findsWidgets,
      );
      expect(find.byType(NetCarbsChip), findsWidgets);
    });

    for (final (locale, l10n, swaps) in [
      (const Locale('en'), _en, drinkGuideAskForSwapEn),
      (const Locale('he'), _he, drinkGuideAskForSwapHe),
    ]) {
      testWidgets('each Copy button names its drink '
          '(${locale.languageCode}, issue #642)', (tester) async {
        // Arrange
        final handle = tester.ensureSemantics();
        await _pump(tester, locale: locale);
        await tester.pumpAndSettle();
        final withScript = swaps.where((d) => d.swapScript != null).toList();
        expect(withScript.length, greaterThan(1));

        // Assert: one button per drink, each with its own name, and none
        // left as the bare "Copy text".
        for (final drink in withScript) {
          await tester.scrollUntilVisible(
            find.text(drink.name),
            200,
            scrollable: find.byType(Scrollable).first,
          );
          expect(
            find.semantics.byLabel(
              l10n.drinksGuideCopySemanticLabel(drink.name),
            ),
            findsOne,
            reason: drink.name,
          );
        }
        expect(find.semantics.byLabel(l10n.waiterCardCopyButton), findsNothing);
        handle.dispose();
      });
    }

    testWidgets('the chip is announced as an estimate in English', (
      tester,
    ) async {
      // Arrange
      final handle = tester.ensureSemantics();
      await _pump(tester);
      await tester.pumpAndSettle();
      final range = drinkGuideOrderAsIsEn.first.netCarbsRangeLabel;

      // Assert — the card merges its rows, so match within the merged label
      expect(
        find.bySemanticsLabel(
          RegExp(RegExp.escape(_en.drinksGuideCarbsSemanticLabel(range))),
        ),
        findsWidgets,
      );
      handle.dispose();
    });

    testWidgets('the chip is announced as an estimate in Hebrew', (
      tester,
    ) async {
      // Arrange
      final handle = tester.ensureSemantics();
      await _pump(tester, locale: const Locale('he'));
      await tester.pumpAndSettle();
      final range = drinkGuideOrderAsIsHe.first.netCarbsRangeLabel;

      // Assert — the card merges its rows, so match within the merged label
      expect(
        find.bySemanticsLabel(
          RegExp(RegExp.escape(_he.drinksGuideCarbsSemanticLabel(range))),
        ),
        findsWidgets,
      );
      handle.dispose();
    });

    testWidgets('a green chip sits on the card, amber and red on their tint', (
      tester,
    ) async {
      // Arrange
      await _pump(tester);
      await tester.pumpAndSettle();
      final colors = VerdictColors.light();
      final chips = tester
          .widgetList<NetCarbsChip>(find.byType(NetCarbsChip))
          .toList();

      // Assert — the order is the screen's: green, amber, red
      expect(chips.first.tone.ink, colors.green.ink);
      expect(chips.first.background, ThemeData().cardColor);
      expect(chips.any((c) => c.background == colors.amber.tint), isTrue);
      expect(chips.last.background, colors.red.tint);
    });

    // -------------------------------------------------------------------------
    // Hebrew / RTL
    // -------------------------------------------------------------------------

    testWidgets('under Locale(he) section headers are Hebrew', (tester) async {
      // Act
      await _pump(tester, locale: const Locale('he'));
      await tester.pumpAndSettle();

      // Assert
      expect(find.text(_he.drinksGuideSectionOrderAsIs), findsOneWidget);
      expect(find.text(_he.drinksGuideSectionSwap), findsOneWidget);
      expect(find.text(_he.drinksGuideSectionSkip), findsOneWidget);
    });

    testWidgets(
      'under Locale(he) the screen renders under RTL directionality',
      (tester) async {
        // Act
        await _pump(tester, locale: const Locale('he'));
        await tester.pumpAndSettle();

        // Assert — directionality is RTL for the whole screen
        final context = tester.element(find.byType(DrinksGuideScreen));
        expect(Directionality.of(context), TextDirection.rtl);
        expect(tester.takeException(), isNull);
      },
    );

    // -------------------------------------------------------------------------
    // Preferences (#791)
    // -------------------------------------------------------------------------

    for (final l10n in [_en, _he]) {
      testWidgets('to someone who eats by more than carbs it says it is '
          'about carbs only, in ${l10n.localeName}', (tester) async {
        for (final (profiles, only) in <(Set<DietProfile>, bool)>[
          ({DietProfile.keto}, false),
          ({DietProfile.lowCarb}, false),
          ({DietProfile.keto, DietProfile.lowCarb}, false),
          ({DietProfile.keto, DietProfile.vegan}, true),
          ({DietProfile.vegan}, true),
        ]) {
          // Act
          await _pump(
            tester,
            locale: Locale(l10n.localeName),
            profiles: profiles,
          );
          await tester.pumpAndSettle();

          // Assert
          final reason = '$profiles';
          expect(
            find.text(l10n.drinksGuideTitleCarbs),
            only ? findsOneWidget : findsNothing,
            reason: reason,
          );
          expect(
            find.text(l10n.drinksGuideCarbsOnly),
            only ? findsOneWidget : findsNothing,
            reason: reason,
          );
          expect(
            find.text(l10n.drinksGuideTitle),
            only ? findsNothing : findsOneWidget,
            reason: reason,
          );
        }
      });
    }
  });
}
