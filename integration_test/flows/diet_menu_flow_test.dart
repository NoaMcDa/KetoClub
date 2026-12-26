// Flow test (FLOW_TEST_CONVENTIONS.md, architecture.md §18.4; D64): a menu
// judged by a person's own preferences. Someone who chose dairy-free opens a
// restaurant's website menu: the server is asked once for what each dish
// holds, and the cards say what suits, what to change and what to ask. They
// tap Edit, choose gluten-free instead, and the same menu is judged again
// with no second request. A server that has no facts to give shows the
// dishes with no verdict and says why, never keto's. Someone who eats keto
// alone is answered from the same facts, and by the word rules when the
// server cannot be reached (D82).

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
import 'package:ketoclub/l10n/generated/app_localizations_he.dart';
import 'package:ketoclub/models/analysis.dart';
import 'package:ketoclub/models/diet_profile.dart';
import 'package:ketoclub/models/dish_facts.dart';
import 'package:ketoclub/models/menu.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/screens/diet_preferences_screen.dart';
import 'package:ketoclub/services/classifier/heuristic_menu_classifier.dart';
import 'package:ketoclub/services/facts/backend_menu_facts_service.dart';
import 'package:ketoclub/services/menu/platform_menu_adapter.dart';
import 'package:ketoclub/utils/constants.dart';
import 'package:ketoclub/widgets/diet_menu_widgets.dart';
import 'package:ketoclub/widgets/diet_profile_copy.dart';
import 'package:ketoclub/widgets/keto_score_badge.dart';
import 'package:ketoclub/widgets/rules_reason_banner.dart';
import 'package:ketoclub/widgets/status_badge.dart';

import 'flow_support.dart';

/// The restaurant website the user pastes.
const String _siteUrl = 'https://inventa.example';

/// The [VenueRef] [_siteUrl] resolves to.
const VenueRef _ref = VenueRef(
  source: MenuSource.website,
  platformId: _siteUrl,
);

/// The English strings this test reads expected copy from.
final AppLocalizations _en = AppLocalizationsEn();

/// Two invented dishes: a salad with a cheese to leave out, and a pasta.
final Menu _menu = Menu(
  venueRef: _ref,
  venueName: 'Inventa',
  currency: 'ILS',
  fetchedAt: DateTime.utc(2026, 12, 22),
  categories: const <MenuCategory>[
    MenuCategory(
      id: 'c1',
      name: 'עיקריות',
      dishes: <Dish>[
        Dish(
          id: 'salad',
          name: 'סלט עוף',
          description: 'חסה, עוף ופרמזן',
          price: 0,
          options: <DishOption>[],
        ),
        Dish(
          id: 'pasta',
          name: 'פסטה עגבניות',
          description: 'עגבניות ובזיליקום',
          price: 0,
          options: <DishOption>[],
        ),
      ],
    ),
  ],
);

DishFacts _holding(
  Map<FactGroup, FactRole> groups, {
  Map<FactGroup, String> evidence = const <FactGroup, String>{},
  Set<CarbFact> carbFacts = const <CarbFact>{},
  DishBread bread = DishBread.none,
}) => DishFacts(
  itemType: DishItemType.dish,
  groups: <FactGroup, FactRole>{
    for (final group in FactGroup.values) group: groups[group] ?? FactRole.none,
  },
  evidence: evidence,
  dairyKind: groups.containsKey(FactGroup.dairy)
      ? DairyKind.other
      : DairyKind.none,
  proteinLevel: ProteinLevel.high,
  carbLoad: bread == DishBread.isTheDish ? CarbLoad.high : CarbLoad.trace,
  carbFacts: carbFacts,
  bread: bread,
  carbFlags: const <CarbFlag>{},
);

/// What the server reads in [_menu].
final MenuFacts _facts = MenuFacts(
  model: 'flow-reader',
  dishes: <String, DishFacts>{
    'salad': _holding(
      {FactGroup.meat: FactRole.core, FactGroup.dairy: FactRole.removable},
      evidence: {FactGroup.dairy: 'פרמזן'},
    ),
    'pasta': _holding({
      FactGroup.gluten: FactRole.core,
      FactGroup.grains: FactRole.core,
    }),
  },
);

/// An app whose person chose dairy-free, over a server answering every
/// facts request with [answer].
({FakeAppDependencies fakes, List<http.Request> requests}) _rig(
  http.Response Function() answer,
) {
  final requests = <http.Request>[];
  final fakes = FakeAppDependencies()
    ..dietPreferencesEnabled = true
    ..menuFacts = BackendMenuFactsService(
      client: MockClient((request) async {
        requests.add(request);
        return answer();
      }),
      baseUrl: Uri.parse(flowBackendUrl),
      provider: 'Example AI',
    )
    ..repository.stub(_ref, MenuFetched(menu: _menu));
  return (fakes: fakes, requests: requests);
}

http.Response _json(Object? body, int status) => http.Response.bytes(
  utf8.encode(jsonEncode(body)),
  status,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

Future<void> _reachAndTap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tapAndSettle(tester, finder);
}

/// Answers the first question with dairy-free, then opens [_siteUrl].
Future<void> _openDairyFree(
  WidgetTester tester,
  FakeAppDependencies fakes,
) async {
  // Tall enough to hold both cards: the menu's list is built lazily.
  tester.view.physicalSize = const Size(800, 2000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await pumpApp(tester, fakes);
  await _reachAndTap(
    tester,
    find.byKey(dietProfileRowKey(DietProfile.dairyFree)),
  );
  await _reachAndTap(tester, find.byKey(dietPreferencesDoneKey));
  await openExplore(tester);
  await openLinkOnExplore(tester, _siteUrl);
}

/// A steak, and a baguette nobody sells without its bread (D80).
final Menu _ketoMenu = Menu(
  venueRef: _ref,
  venueName: 'Inventa',
  currency: 'ILS',
  fetchedAt: DateTime.utc(2026, 12, 23),
  categories: const <MenuCategory>[
    MenuCategory(
      id: 'c1',
      name: 'עיקריות',
      dishes: <Dish>[
        Dish(
          id: 'steak',
          name: 'סטייק אנטריקוט',
          description: '',
          price: 0,
          options: <DishOption>[],
        ),
        Dish(
          id: 'baguette',
          name: 'באגט אנטריקוט',
          description: '',
          price: 0,
          options: <DishOption>[],
        ),
      ],
    ),
  ],
);

/// What the server reads in [_ketoMenu].
final MenuFacts _ketoFacts = MenuFacts(
  model: 'flow-reader',
  dishes: <String, DishFacts>{
    'steak': _holding({FactGroup.meat: FactRole.core}),
    'baguette': _holding(
      {
        FactGroup.meat: FactRole.core,
        FactGroup.gluten: FactRole.core,
        FactGroup.grains: FactRole.core,
      },
      carbFacts: {CarbFact.inBread},
      bread: DishBread.isTheDish,
    ),
  },
);

/// Opens [_ketoMenu] for someone who eats keto alone, with the classifier a
/// build with no other server has: the word rules.
Future<void> _openKeto(WidgetTester tester, FakeAppDependencies fakes) async {
  tester.view.physicalSize = const Size(800, 2000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  fakes
    ..repository.stub(_ref, MenuFetched(menu: _ketoMenu))
    ..classifierOverride = HeuristicMenuClassifier(clock: fakes.clock);
  await fakes.settingsStore.update(
    (latest) => latest.copyWith(estimationConsentGiven: true),
  );
  await pumpApp(tester, fakes);
  await openExplore(tester);
  await openLinkOnExplore(tester, _siteUrl);
}

Finder _badge(String label) => find.descendant(
  of: find.byType(StatusBadge),
  matching: find.text(label.toUpperCase()),
);

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  group('Menu judged by preferences flow (D64)', () {
    testWidgets('A dairy-free person sees what to change, and another choice '
        'judges the same menu with no second request', (tester) async {
      // Setup
      final rig = _rig(() => _json({'facts': _facts.toJson()}, 200));

      // Step 1: The menu opens judged: the salad without its cheese, the
      // pasta as it is.
      await _openDairyFree(tester, rig.fakes);
      expect(find.byType(DietFitBadge), findsOneWidget);
      expect(find.byType(KetoScoreBadge), findsNothing);
      expect(_badge(_en.dietVerdictWithChange), findsOneWidget);
      expect(_badge(_en.dietVerdictSuitable), findsOneWidget);
      expect(
        find.text(_en.dietReasonEvidence(_en.dietGroupDairy, 'פרמזן')),
        findsOneWidget,
      );
      expect(rig.requests.single.url.path, '/v1/facts');

      // Step 2: Edit, and gluten-free in place of dairy-free.
      await _reachAndTap(tester, find.text(_en.dietEditAction));
      for (final profile in [DietProfile.dairyFree, DietProfile.glutenFree]) {
        await _reachAndTap(tester, find.byKey(dietProfileRowKey(profile)));
      }
      await _reachAndTap(tester, find.byKey(dietPreferencesDoneKey));

      // Step 3: Back on the menu, judged again from what is known.
      expect(find.text(_en.dietProfileGlutenFree), findsOneWidget);
      expect(_badge(_en.dietVerdictNotSuitable), findsOneWidget);
      expect(_badge(_en.dietVerdictSuitable), findsOneWidget);
      expect(rig.requests, hasLength(1));
    });

    testWidgets('A gluten-free menu shared as text names the preference and '
        'carries the warning on the screen (issue #930)', (tester) async {
      // Setup: dairy-free first, then gluten-free in its place.
      final rig = _rig(() => _json({'facts': _facts.toJson()}, 200));
      await _openDairyFree(tester, rig.fakes);
      await _reachAndTap(tester, find.text(_en.dietEditAction));
      for (final profile in [DietProfile.dairyFree, DietProfile.glutenFree]) {
        await _reachAndTap(tester, find.byKey(dietProfileRowKey(profile)));
      }
      await _reachAndTap(tester, find.byKey(dietPreferencesDoneKey));
      const chosen = {DietProfile.glutenFree};
      expect(find.text(dietSafetyText(_en, chosen)!), findsOneWidget);

      // Act
      await tapAndSettle(tester, find.byTooltip(_en.actionMoreMenuOptions));
      await tapAndSettle(tester, find.text(_en.actionShareMenu));

      // Assert: in the menu's Hebrew, and without the pasta.
      final he = AppLocalizationsHe();
      expect(
        rig.fakes.menuSharer.shareCalls.single.text,
        'Inventa\n'
        'העדפות תזונה: ${he.dietProfileGlutenFree}\n\n'
        '${dietSafetyText(he, chosen)}\n\n'
        '$shareGreenHeadingHe\n- סלט עוף\n\n'
        '$shareLeftOutNoteHe',
      );
    });

    testWidgets('A server with no facts shows the dishes and why, and no '
        'keto verdict', (tester) async {
      // Setup
      final rig = _rig(() => _json({'reason': 'notConfigured'}, 503));

      // Act
      await _openDairyFree(tester, rig.fakes);

      // Assert
      expect(find.text('סלט עוף'), findsOneWidget);
      expect(find.text(_en.dietFactsNotConfigured), findsOneWidget);
      expect(_badge(_en.dietVerdictSuitable), findsNothing);
      expect(
        find.byWidgetPredicate(
          (widget) =>
              widget is StatusBadge && widget.verdict == DishVerdict.orderAsIs,
        ),
        findsNothing,
      );
      expect(find.byType(KetoScoreBadge), findsNothing);
    });

    testWidgets('A person who eats keto alone is answered from the facts, '
        'and never told to order a baguette without its bread (D82)', (
      tester,
    ) async {
      // Setup
      final rig = _rig(() => _json({'facts': _ketoFacts.toJson()}, 200));

      // Act
      await _openKeto(tester, rig.fakes);

      // Assert
      expect(rig.requests.single.url.path, '/v1/facts');
      expect(find.byType(KetoScoreBadge), findsOneWidget);
      expect(_badge(_en.dietVerdictSuitable), findsOneWidget);
      expect(_badge(_en.dietVerdictNotSuitable), findsOneWidget);
      expect(find.text(_en.dietBreadIsTheDish), findsOneWidget);
      expect(find.textContaining('בלי הלחם'), findsNothing);
    });

    testWidgets('The same menu with no internet is judged for keto by the '
        'word rules (D82)', (tester) async {
      // Setup
      final rig = _rig(() => throw http.ClientException('no internet'));

      // Act
      await _openKeto(tester, rig.fakes);

      // Assert
      expect(find.byType(RulesReasonBanner), findsOneWidget);
      expect(find.byType(KetoScoreBadge), findsOneWidget);
      expect(_badge(_en.verdictOrderAsIs), findsOneWidget);
      expect(find.byKey(const ValueKey('menuFactsFailure')), findsNothing);
    });
  });
}
