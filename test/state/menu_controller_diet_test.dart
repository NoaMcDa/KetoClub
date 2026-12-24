import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/models/analysis.dart';
import 'package:ketoclub/models/diet_profile.dart';
import 'package:ketoclub/models/dish_facts.dart';
import 'package:ketoclub/models/failures.dart';
import 'package:ketoclub/models/menu.dart';
import 'package:ketoclub/models/menu_facts_failure.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/services/community/menu_store_client.dart';
import 'package:ketoclub/services/facts/menu_facts_service.dart';
import 'package:ketoclub/services/menu/platform_menu_adapter.dart';
import 'package:ketoclub/services/storage/menu_cache.dart';
import 'package:ketoclub/services/storage/settings_store.dart';
import 'package:ketoclub/state/diet_preferences_controller.dart';
import 'package:ketoclub/state/menu_controller.dart';

import '../fakes/fake_clock.dart';
import '../fakes/fake_menu_classifier.dart';
import '../fakes/fake_menu_facts_service.dart';
import '../fakes/fake_menu_repository.dart';
import '../fakes/fake_notes_store.dart';
import '../fakes/fake_settings_store.dart';
import '../fakes/fake_visit_history_store.dart';

const VenueRef _ref = VenueRef(
  source: MenuSource.website,
  platformId: 'https://inventa.example.invalid',
);

Menu _menuAt(VenueRef ref, [List<String> names = const ['סטייק', 'פיצה']]) =>
    Menu(
      venueRef: ref,
      currency: 'ILS',
      fetchedAt: DateTime.utc(2026, 12, 22),
      categories: <MenuCategory>[
        MenuCategory(
          id: 'c',
          name: 'עיקריות',
          dishes: <Dish>[
            for (final (i, name) in names.indexed)
              Dish(
                id: 'd$i',
                name: name,
                description: '',
                price: 0,
                options: const <DishOption>[],
              ),
          ],
        ),
      ],
    );

/// Keton's analysis, every dish green.
MenuAnalysed _ketonOf(Menu menu) => MenuAnalysed(
  dishes: <AnalysedDish>[
    for (final dish in menu.allDishes)
      AnalysedDish(
        dishId: dish.id,
        name: dish.name,
        verdict: DishVerdict.orderAsIs,
        why: 'keto',
        confidence: 0.9,
      ),
  ],
  unclassified: const <String>[],
  engine: const ModelEngine(model: 'keton', version: '0.5.1'),
  analysedAt: DateTime.utc(2026, 12, 22),
  options: const AnalysisOptionsSnapshot(netCarbLimitGrams: 6),
  schemaVersion: MenuAnalysed.currentSchemaVersion,
);

/// The first dish holds meat, the second is made of dough and cheese.
final MenuFacts _facts = menuFacts({
  'd0': dishFacts(groups: {FactGroup.meat: FactRole.core}),
  'd1': dishFacts(
    groups: {
      FactGroup.dairy: FactRole.core,
      FactGroup.gluten: FactRole.core,
      FactGroup.grains: FactRole.core,
    },
  ),
});

/// The first dish is a steak, the second a sandwich, whose bread is the
/// dish (D80).
final MenuFacts _ketoFacts = menuFacts({
  'd0': dishFacts(groups: {FactGroup.meat: FactRole.core}),
  'd1': dishFacts(
    groups: {
      FactGroup.meat: FactRole.core,
      FactGroup.gluten: FactRole.core,
      FactGroup.grains: FactRole.core,
    },
    carbFacts: {CarbFact.inBread},
    carbLoad: CarbLoad.high,
    bread: DishBread.isTheDish,
  ),
});

void main() {
  late FakeMenuRepository repository;
  late FakeMenuClassifier classifier;
  late FakeSettingsStore settings;
  late FakeVisitHistoryStore history;
  late FakeMenuFactsService facts;
  late DietPreferencesController preferences;
  late MenuController controller;

  setUp(() {
    repository = FakeMenuRepository()
      ..stub(_ref, MenuFetched(menu: _menuAt(_ref)));
    classifier = FakeMenuClassifier();
    settings = FakeSettingsStore(initial: const AppSettings());
    history = FakeVisitHistoryStore(FakeClock(DateTime.utc(2026, 12, 22)));
    facts = FakeMenuFactsService(MenuFactsRead(_facts));
    preferences = DietPreferencesController(settings, history, enabled: true);
    controller = MenuController(
      repository,
      classifier,
      settings,
      FakeNotesStore(),
      history,
      const NoMenuStoreClient(),
      facts,
      preferences,
    );
  });

  Map<String, DishVerdict> verdicts() => <String, DishVerdict>{
    for (final row in controller.visibleRows)
      if (row.analysis case final AnalysedDish dish) dish.dishId: dish.verdict,
  };

  group('MenuController with keto alone', () {
    test('classifies as it always did and asks for no facts', () async {
      await controller.open(_ref);

      expect(controller.judgedByPreferences, isFalse);
      expect(classifier.calls, hasLength(1));
      expect(facts.calls, isEmpty);
      expect(controller.dietReportFor('d0'), isNull);
      expect(history.recordCalls.single.score, isNotNull);
    });
  });

  group('MenuController with keto alone, from the facts (D82)', () {
    setUp(() => facts.answersKeto = true);

    test("judges keto from the facts, in keto's own terms, whatever the "
        'classifier has said', () async {
      final menu = _menuAt(_ref);
      repository
        ..stub(_ref, MenuFetched(menu: menu, analysis: _ketonOf(menu)))
        ..seedCache(CachedMenu(menu: menu, analysis: _ketonOf(menu)));
      facts.result = MenuFactsRead(_ketoFacts);

      await controller.open(_ref);

      expect(verdicts(), {
        'd0': DishVerdict.orderAsIs,
        'd1': DishVerdict.nonKeto,
      });
      expect(controller.engine, isA<FactsEngine>());
      expect(controller.answeredFromFacts, isTrue);
      expect(controller.judgedByPreferences, isFalse);
      expect(controller.ketoScoreOutOfTen, 5);
      expect(controller.dietReportFor('d1')?.breadIsTheDish, isTrue);
      expect(classifier.calls, isEmpty);
      expect(facts.calls, hasLength(1));
    });

    test("the history keeps the facts' keto score, and the device no "
        'analysis', () async {
      facts.result = MenuFactsRead(_ketoFacts);

      await controller.open(_ref);

      expect(history.recordCalls.single.score, 5);
      expect(history.recordCalls.single.greenCount, 1);
      expect(history.recordCalls.single.redCount, 1);
      expect(repository.savedAnalyses, isEmpty);
    });

    test('with no facts the classifier answers, as it does today', () async {
      facts.result = const MenuFactsFailed(MenuFactsFailureReason.offline);

      await controller.open(_ref);

      expect(classifier.calls, hasLength(1));
      expect(controller.answeredFromFacts, isFalse);
      expect(controller.factsFailure, isNull);
      expect(controller.dietReportFor('d0'), isNull);
      expect(controller.isLoading, isFalse);
      expect(history.recordCalls.single.score, isNotNull);
    });

    test('with no facts the analysis already kept is shown', () async {
      final menu = _menuAt(_ref);
      repository.seedCache(CachedMenu(menu: menu, analysis: _ketonOf(menu)));
      facts.result = const MenuFactsFailed(MenuFactsFailureReason.budgetSpent);

      await controller.open(_ref);

      expect(controller.engine, isA<ModelEngine>());
      expect(classifier.calls, isEmpty);
    });

    test('a limit on the person is said while the classifier answers '
        '(D103)', () async {
      facts.result = MenuFactsFailed(
        MenuFactsFailureReason.passSpent,
        againOn: DateTime(2027, 1, 23),
      );

      await controller.open(_ref);

      expect(classifier.calls, hasLength(1));
      expect(controller.analysis, isNotNull);
      expect(controller.factsFailure, MenuFactsFailureReason.passSpent);
      expect(controller.newMenusAgainOn, DateTime(2027, 1, 23));

      facts.result = MenuFactsRead(_ketoFacts);
      await controller.reanalyse();

      expect(controller.factsFailure, isNull);
      expect(controller.newMenusAgainOn, isNull);
    });

    test('Retry asks for the facts before the classifier', () async {
      facts.result = const MenuFactsFailed(MenuFactsFailureReason.timeout);
      await controller.open(_ref);
      facts.result = MenuFactsRead(_ketoFacts);

      await controller.reanalyse();

      expect(controller.answeredFromFacts, isTrue);
      expect(classifier.calls, hasLength(1));
    });

    test(
      'to another choice and back is judged at once, with no request',
      () async {
        facts.result = MenuFactsRead(_ketoFacts);
        await controller.open(_ref);

        await preferences.save({DietProfile.vegetarian});
        expect(verdicts()['d0'], DishVerdict.nonKeto);

        await preferences.save({DietProfile.keto});
        expect(verdicts()['d0'], DishVerdict.orderAsIs);
        expect(facts.calls, hasLength(1));
        expect(classifier.calls, isEmpty);
      },
    );

    test('a choice changed while the facts are on their way is the one '
        'answered, with one request', () async {
      facts.gate = Completer<void>();
      final opening = controller.open(_ref);
      await pumpEventQueue();

      await preferences.save({DietProfile.vegetarian});
      facts.gate!.complete();
      await opening;

      expect(verdicts()['d0'], DishVerdict.nonKeto);
      expect(history.recordCalls.single.score, isNull);
      expect(facts.calls, hasLength(1));
    });

    test("a second pass of the classifier's verdicts changes nothing on "
        'screen', () async {
      final menu = _menuAt(_ref);
      facts.result = MenuFactsRead(_ketoFacts);
      await controller.open(_ref);
      final shown = controller.analysis;

      expect(await controller.adoptImprovement(menu, _ketonOf(menu)), isTrue);

      expect(controller.analysis, same(shown));
      expect(repository.savedAnalyses, hasLength(1));
    });

    test("a second pass of the classifier's verdicts does not take the place "
        'of facts on their way', () async {
      final menu = _menuAt(_ref);
      facts
        ..result = MenuFactsRead(_ketoFacts)
        ..gate = Completer<void>();
      final opening = controller.open(_ref);
      await pumpEventQueue();

      expect(await controller.adoptImprovement(menu, _ketonOf(menu)), isTrue);
      facts.gate!.complete();
      await opening;

      expect(controller.answeredFromFacts, isTrue);
      expect(verdicts()['d1'], DishVerdict.nonKeto);
      expect(repository.savedAnalyses, hasLength(1));
    });

    test('refresh asks for the facts again after they failed, with the menu '
        'unchanged', () async {
      facts.result = const MenuFactsFailed(MenuFactsFailureReason.timeout);
      await controller.open(_ref);
      expect(controller.answeredFromFacts, isFalse);
      facts.result = MenuFactsRead(_ketoFacts);

      await controller.refresh();

      expect(controller.answeredFromFacts, isTrue);
      expect(facts.calls, hasLength(2));
      expect(classifier.calls, hasLength(1));
    });
  });

  group('MenuController with other preferences (D64)', () {
    test('judges the menu from its facts, and never asks keto', () async {
      await preferences.save({DietProfile.vegetarian});

      await controller.open(_ref);

      expect(verdicts(), {
        'd0': DishVerdict.nonKeto,
        'd1': DishVerdict.orderAsIs,
      });
      expect(controller.engine, isA<FactsEngine>());
      expect(controller.fitPercent, 50);
      expect(controller.dietReportFor('d0')?.reasons, isNotEmpty);
      expect(controller.isLoading, isFalse);
      expect(classifier.calls, isEmpty);
      expect(facts.calls.single.consentGiven, isTrue);
    });

    test('keeps nothing of the verdicts: no analysis, no score in the '
        'history', () async {
      await preferences.save({DietProfile.vegetarian});

      await controller.open(_ref);

      expect(repository.savedAnalyses, isEmpty);
      expect(history.recordCalls.single.score, isNull);
      expect(history.recordCalls.single.greenCount, isNull);
    });

    test('an analysis for keto that came with the menu, or is cached, is '
        'not shown', () async {
      final menu = _menuAt(_ref);
      repository
        ..stub(_ref, MenuFetched(menu: menu, analysis: _ketonOf(menu)))
        ..seedCache(CachedMenu(menu: menu, analysis: _ketonOf(menu)));
      facts.result = const MenuFactsFailed(MenuFactsFailureReason.budgetSpent);
      await preferences.save({DietProfile.vegan});

      await controller.open(_ref);

      expect(controller.analysis, isNull);
      expect(controller.factsFailure, MenuFactsFailureReason.budgetSpent);
      expect(controller.fitPercent, isNull);
      expect(controller.visibleRows, hasLength(2));
    });

    test('Retry asks again', () async {
      facts.result = const MenuFactsFailed(MenuFactsFailureReason.timeout);
      await preferences.save({DietProfile.vegan});
      await controller.open(_ref);
      facts.result = MenuFactsRead(_facts);

      await controller.reanalyse();

      expect(controller.factsFailure, isNull);
      expect(controller.analysis, isA<MenuAnalysed>());
    });

    test('another choice is judged at once, with no request', () async {
      await preferences.save({DietProfile.vegetarian});
      await controller.open(_ref);

      await preferences.save({DietProfile.glutenFree});

      expect(verdicts(), {
        'd0': DishVerdict.orderAsIs,
        'd1': DishVerdict.nonKeto,
      });
      expect(facts.calls, hasLength(1));
      expect(controller.isLoading, isFalse);
    });

    test('back to keto alone shows the analysis kept for it, and forward '
        'again the facts already read', () async {
      final menu = _menuAt(_ref);
      repository.seedCache(CachedMenu(menu: menu, analysis: _ketonOf(menu)));
      await preferences.save({DietProfile.vegetarian});
      await controller.open(_ref);

      await preferences.save({DietProfile.keto});
      await pumpEventQueue();

      expect(controller.engine, isA<ModelEngine>());
      expect(controller.dietReportFor('d0'), isNull);
      expect(classifier.calls, isEmpty);

      await preferences.save({DietProfile.vegetarian});
      await pumpEventQueue();

      expect(controller.engine, isA<FactsEngine>());
      expect(facts.calls, hasLength(1));
    });

    test(
      'from keto to a first other choice, the facts are asked for',
      () async {
        await controller.open(_ref);

        await preferences.save({DietProfile.keto, DietProfile.dairyFree});
        await pumpEventQueue();

        expect(facts.calls, hasLength(1));
        expect(verdicts()['d1'], DishVerdict.nonKeto);
        expect(controller.isLoading, isFalse);
      },
    );

    test('a choice changed while the facts are on their way is the one '
        'answered', () async {
      facts.gate = Completer<void>();
      await preferences.save({DietProfile.vegetarian});
      final opening = controller.open(_ref);
      await pumpEventQueue();
      expect(controller.phase, LoadPhase.classifying);

      await preferences.save({DietProfile.keto});
      facts.gate!.complete();
      await opening;

      expect(controller.engine, isNot(isA<FactsEngine>()));
      expect(classifier.calls, hasLength(1));
      expect(controller.isLoading, isFalse);
      expect(history.recordCalls, hasLength(1));
    });

    test('a refresh that finds the same dishes judges them again', () async {
      await controller.open(_ref);
      await preferences.save({DietProfile.vegetarian});
      await pumpEventQueue();

      await controller.refresh();

      expect(controller.engine, isA<FactsEngine>());
      expect(classifier.calls, hasLength(1));
    });

    test('a refresh that fails after the choice changed answers the new '
        'choice', () async {
      await controller.open(_ref);
      final gate = Completer<void>();
      repository
        ..loadGate = gate.future
        ..stub(
          _ref,
          const MenuFetchFailed(reason: MenuFetchFailureReason.offline),
        );
      final refreshing = controller.refresh();
      await pumpEventQueue();
      await preferences.save({DietProfile.vegetarian});
      gate.complete();
      await refreshing;

      expect(controller.engine, isA<FactsEngine>());
      expect(controller.staleReason, MenuFetchFailureReason.offline);
      expect(controller.isLoading, isFalse);
    });

    test("a second pass of keto's verdicts is kept for keto and changes "
        'nothing on screen', () async {
      final menu = _menuAt(_ref);
      repository.seedCache(CachedMenu(menu: menu, analysis: _ketonOf(menu)));
      await preferences.save({DietProfile.vegetarian});
      await controller.open(_ref);
      final shown = controller.analysis;

      final adopted = await controller.adoptImprovement(menu, _ketonOf(menu));

      expect(adopted, isTrue);
      expect(controller.analysis, same(shown));
      expect(
        (repository.savedAnalyses.single.analysis as MenuAnalysed).engine,
        isA<ModelEngine>(),
      );
    });

    test('a closed screen hears no change of choice', () async {
      await preferences.save({DietProfile.vegetarian});
      await controller.open(_ref);
      controller.dispose();

      await preferences.save({DietProfile.keto});
      await pumpEventQueue();

      expect(classifier.calls, isEmpty);
    });
  });
}
