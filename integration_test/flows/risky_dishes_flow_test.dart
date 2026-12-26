// Flow test (FLOW_TEST_CONVENTIONS.md, architecture.md §18.4; issue #926): a
// person with no server pastes a menu of dishes whose name alone says rice, a
// sweet sauce or bread. None of them is called "order as it is" (D109).

// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/l10n/generated/app_localizations_en.dart';
import 'package:ketoclub/models/analysis.dart';
import 'package:ketoclub/services/classifier/heuristic_menu_classifier.dart';
import 'package:ketoclub/widgets/dish_card.dart';
import 'package:ketoclub/widgets/status_badge.dart';

import 'flow_support.dart';

/// The English strings this test reads expected copy from.
final AppLocalizations _en = AppLocalizationsEn();

/// Three dishes to change, and one that is right as it is.
const String _menu =
    'פוקה סלמון 72\nעוף ברוטב תפוזים 64\nסביח 38\nסטייק אנטריקוט 120';

/// The dish card of [name] with a badge that says [verdict].
Finder _card(String name, DishVerdict verdict) => find.ancestor(
  of: find.byWidgetPredicate(
    (widget) => widget is StatusBadge && widget.verdict == verdict,
  ),
  matching: find.ancestor(of: find.text(name), matching: find.byType(DishCard)),
);

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  group('Risky dishes flow (#926)', () {
    testWidgets('A person with no server pastes a menu, and poke, orange '
        'chicken and sabich need a change', (tester) async {
      // Setup
      tester.view.physicalSize = const Size(800, 3000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final fakes = FakeAppDependencies();
      fakes.classifierOverride = HeuristicMenuClassifier(clock: fakes.clock);
      await pumpApp(tester, fakes);
      await tapAndSettle(tester, navDestination(_en.navScan));
      await tapAndSettle(tester, find.text(_en.scanScreenModePaste));

      // Act
      await enterText(tester, _menu);
      await tapAndSettle(
        tester,
        find.widgetWithText(FilledButton, _en.scanAnalyse),
      );

      // Assert
      for (final name in ['פוקה סלמון', 'עוף ברוטב תפוזים', 'סביח']) {
        expect(_card(name, DishVerdict.modifiable), findsOneWidget);
        expect(_card(name, DishVerdict.orderAsIs), findsNothing);
      }
      expect(_card('סטייק אנטריקוט', DishVerdict.orderAsIs), findsOneWidget);
    });
  });
}
