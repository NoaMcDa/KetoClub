// Flow test (FLOW_TEST_CONVENTIONS.md, architecture.md §18.4; issues #927 and
// #928): a person pastes a menu whose lines are laid out as a web page or a
// chat lays them out. A price on a line of its own does not part a dish from
// what it is made of, so nobody who avoids gluten is told that breaded fish
// suits them, and no dish is lost to a blank line or a comma.

import 'dart:convert';

// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:integration_test/integration_test.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/l10n/generated/app_localizations_en.dart';
import 'package:ketoclub/models/analysis.dart';
import 'package:ketoclub/models/diet_profile.dart';
import 'package:ketoclub/models/dish_facts.dart';
import 'package:ketoclub/screens/diet_preferences_screen.dart';
import 'package:ketoclub/services/classifier/heuristic_menu_classifier.dart';
import 'package:ketoclub/services/facts/backend_menu_facts_service.dart';
import 'package:ketoclub/widgets/dish_card.dart';
import 'package:ketoclub/widgets/status_badge.dart';

import 'flow_support.dart';

/// The English strings this test reads expected copy from.
final AppLocalizations _en = AppLocalizationsEn();

/// Two dishes, each a name, what is in it and a price, line by line (#927).
const String _ownLinePrices =
    'סלמון בגריל\nבציפוי פירורי לחם\n98 ₪\n'
    'סטייק פרגית\nמוגש בלחמנייה\n78 ₪';

/// Dishes with a blank line between them, one with a description (#928).
const String _spaced =
    'סלט יווני\n\nקבב\nעם פיתה\n\nסטייק\n\nפילה סלמון\n\nשניצל';

/// Prices with a comma after them (#928).
const String _commas =
    "סלט יווני 42\nקבב 62, עם פיתה\nשניצל 58, כולל צ'יפס\n"
    'סטייק 120, 300 גרם\nפילה סלמון 98\nמרק היום 32';

/// Gives the surface room for every card: the menu's list is built lazily.
void _useTallSurface(WidgetTester tester) {
  tester.view.physicalSize = const Size(800, 3000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

/// Pastes [text] on the Scan tab and has it judged.
Future<void> _paste(WidgetTester tester, String text) async {
  await tapAndSettle(tester, navDestination(_en.navScan));
  await tapAndSettle(tester, find.text(_en.scanScreenModePaste));
  await enterText(tester, text);
  await tapAndSettle(
    tester,
    find.widgetWithText(FilledButton, _en.scanAnalyse),
  );
}

Future<void> _reachAndTap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tapAndSettle(tester, finder);
}

/// What a server reads in the menu of [request]: gluten where the dish's
/// words say bread or a bun, and none elsewhere.
http.Response _facts(http.Request request) {
  final body = jsonDecode(request.body) as Map<String, Object?>;
  final menu = body['menu']! as Map<String, Object?>;
  final facts = MenuFacts(
    model: 'flow-reader',
    dishes: <String, DishFacts>{
      for (final category in menu['categories']! as List<Object?>)
        for (final dish
            in (category! as Map<String, Object?>)['dishes']! as List<Object?>)
          (dish! as Map<String, Object?>)['id']! as String: _dishFacts(
            jsonEncode(dish),
          ),
    },
  );
  return http.Response.bytes(
    utf8.encode(jsonEncode({'facts': facts.toJson()})),
    200,
    headers: {'content-type': 'application/json; charset=utf-8'},
  );
}

DishFacts _dishFacts(String words) => DishFacts(
  itemType: DishItemType.dish,
  groups: <FactGroup, FactRole>{
    for (final group in FactGroup.values)
      group:
          group == FactGroup.gluten &&
              (words.contains('לחם') || words.contains('לחמנייה'))
          ? FactRole.core
          : FactRole.none,
  },
  proteinLevel: ProteinLevel.high,
  carbLoad: CarbLoad.trace,
  carbFacts: const <CarbFact>{},
  carbFlags: const <CarbFlag>{},
);

/// The dish cards' badges that read [label].
Finder _badge(String label) => find.descendant(
  of: find.byType(DishCard),
  matching: find.text(label.toUpperCase()),
);

/// The dish cards' badges that say [verdict].
Finder _verdicts(DishVerdict verdict) => find.descendant(
  of: find.byType(DishCard),
  matching: find.byWidgetPredicate(
    (widget) => widget is StatusBadge && widget.verdict == verdict,
  ),
);

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  group('Paste layouts flow (#927, #928)', () {
    testWidgets('A person who avoids gluten pastes a menu with each price on '
        'its own line, and no breaded dish suits them', (tester) async {
      // Setup
      _useTallSurface(tester);
      final fakes = FakeAppDependencies()
        ..dietPreferencesEnabled = true
        ..menuFacts = BackendMenuFactsService(
          client: MockClient((request) async => _facts(request)),
          baseUrl: Uri.parse(flowBackendUrl),
          provider: 'Example AI',
        );
      await pumpApp(tester, fakes);
      await _reachAndTap(
        tester,
        find.byKey(dietProfileRowKey(DietProfile.glutenFree)),
      );
      await _reachAndTap(tester, find.byKey(dietPreferencesDoneKey));

      // Act
      await _paste(tester, _ownLinePrices);

      // Assert
      expect(find.byType(DishCard), findsNWidgets(2));
      expect(find.text('בציפוי פירורי לחם'), findsOneWidget);
      expect(_badge(_en.dietVerdictNotSuitable), findsNWidgets(2));
      expect(_badge(_en.dietVerdictSuitable), findsNothing);
    });

    for (final (layout, text, dishes) in <(String, String, List<String>)>[
      (
        'blank lines between its dishes',
        _spaced,
        ['סלט יווני', 'קבב', 'סטייק', 'פילה סלמון', 'שניצל'],
      ),
      (
        'commas after its prices',
        _commas,
        ['סלט יווני', 'קבב', 'שניצל', 'סטייק', 'פילה סלמון', 'מרק היום'],
      ),
    ]) {
      testWidgets('With no backend, a pasted menu with $layout shows every '
          'dish', (tester) async {
        // Setup
        _useTallSurface(tester);
        final fakes = FakeAppDependencies();
        fakes.classifierOverride = HeuristicMenuClassifier(clock: fakes.clock);
        await pumpApp(tester, fakes);

        // Act
        await _paste(tester, text);

        // Assert: each dish is on the screen, and only the schnitzel is one
        // to skip: the salad is not judged by the words of another dish.
        for (final dish in dishes) {
          expect(find.text(dish), findsWidgets, reason: dish);
        }
        expect(_verdicts(DishVerdict.nonKeto), findsOneWidget);
        expect(_verdicts(DishVerdict.modifiable), findsOneWidget);
      });
    }
  });
}
