import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/models/analysis.dart';
import 'package:ketoclub/models/failures.dart';
import 'package:ketoclub/models/menu.dart';
import 'package:ketoclub/models/place.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/services/classifier/classifier_router.dart';
import 'package:ketoclub/services/classifier/heuristic_menu_classifier.dart';
import 'package:ketoclub/services/classifier/menu_classifier.dart';
import 'package:ketoclub/services/classifier/scanned_menu_classifier.dart';
import 'package:ketoclub/services/community/menu_store_client.dart';
import 'package:ketoclub/services/menu/menu_repository.dart';
import 'package:ketoclub/services/menu/platform_menu_adapter.dart';
import 'package:ketoclub/services/storage/menu_cache.dart';
import 'package:ketoclub/services/storage/settings_store.dart';
import 'package:ketoclub/services/storage/visit_history_store.dart';
import 'package:ketoclub/state/menu_controller.dart';
import 'package:ketoclub/state/name_place_controller.dart';
import 'package:ketoclub/utils/constants.dart';
import 'package:ketoclub/utils/venue_route.dart';
import 'package:ketoclub/utils/verdict_counts.dart';

import '../fakes/fake_clock.dart';
import '../fakes/fake_connectivity.dart';
import '../fakes/fake_menu_cache.dart';
import '../fakes/fake_menu_classifier.dart';
import '../fakes/fake_menu_repository.dart';
import '../fakes/fake_menu_store_client.dart';
import '../fakes/fake_notes_store.dart';
import '../fakes/fake_platform_menu_adapter.dart';
import '../fakes/fake_settings_store.dart';
import '../fakes/fake_transport_exceptions.dart';
import '../fakes/fake_visit_history_store.dart';

/// The venue every test opens, unless a test builds its own.
const VenueRef _ref = VenueRef(source: MenuSource.wolt, platformId: 'v1');

/// A venue whose menu may go to the shared menu store: a restaurant's own
/// website. A Wolt or 10bis menu never does (architecture.md D39).
const VenueRef _storableRef = VenueRef(
  source: MenuSource.website,
  platformId: 'https://bistro.example/menu',
);

/// The description every dish in this file carries: Hebrew, so each menu
/// is in a language an engine answers (architecture.md D40) whatever its
/// dish names, and the tests below are about what they say they are.
const String _hebrewDescription = 'מנה מהתפריט';

/// The restaurant the user picked for [_storableRef]'s menu (issue #651):
/// only a menu with a shared place goes to the shared menu store.
const RestaurantPlace _place = RestaurantPlace(
  id: 'osm:node/42',
  name: 'Vitrina',
  address: 'Herzl 10, Tel Aviv',
  city: 'Tel Aviv',
  latitude: 32.0625,
  longitude: 34.7698,
);

/// A minimal, valid [Dish] named [name].
Dish _dish(String name, {String id = 'd1'}) => Dish(
  id: id,
  name: name,
  description: _hebrewDescription,
  price: 10,
  options: const <DishOption>[],
);

/// A minimal, valid [Menu] for [_ref], fetched at [fetchedAt], containing
/// [dishes] under one category.
Menu _menuOf(List<Dish> dishes, {DateTime? fetchedAt, VenueRef ref = _ref}) =>
    Menu(
      venueRef: ref,
      currency: 'ILS',
      fetchedAt: fetchedAt ?? DateTime.utc(2026),
      categories: <MenuCategory>[
        MenuCategory(id: 'c1', name: 'Mains', dishes: dishes),
      ],
    );

/// A verdict for [dish] with [verdict], defaulting its explanation, and
/// requiring [modification] only when [verdict] is
/// [DishVerdict.modifiable].
AnalysedDish _verdictFor(
  Dish dish,
  DishVerdict verdict, {
  String? modification,
}) => AnalysedDish(
  dishId: dish.id,
  name: dish.name,
  verdict: verdict,
  why: 'why',
  modification: modification,
);

void main() {
  group('MenuController', () {
    late FakeMenuRepository repository;
    late FakeMenuClassifier classifier;
    late FakeSettingsStore settings;
    late FakeNotesStore notes;
    late FakeClock clock;
    late MenuController controller;

    setUp(() {
      repository = FakeMenuRepository();
      classifier = FakeMenuClassifier();
      settings = FakeSettingsStore();
      notes = FakeNotesStore();
      clock = FakeClock(DateTime.utc(2026));
      controller = MenuController(repository, classifier, settings, notes);
    });

    test(
      'open on success sets menu analysis and engine and toggles isLoading',
      () async {
        // Arrange
        final green = _dish('Steak');
        final menu = _menuOf([green]);
        repository.stub(_ref, MenuFetched(menu: menu));
        final analysis = MenuAnalysed(
          dishes: [_verdictFor(green, DishVerdict.orderAsIs)],
          unclassified: const <String>[],
          engine: const ModelEngine(model: 'test-model', version: '0.4'),
          analysedAt: clock.now(),
        );
        classifier.respondWith(analysis);
        final loadingDuringOpen = <bool>[];
        controller.addListener(
          () => loadingDuringOpen.add(controller.isLoading),
        );

        // Act
        final future = controller.open(_ref);
        // The first notify (isLoading -> true) fires synchronously before
        // the first await suspends this test's own execution.
        expect(controller.isLoading, isTrue);
        await future;

        // Assert: fetching, then classifying, then the answer while it is
        // stored (issue #626), then done (issue #65).
        expect(loadingDuringOpen, [true, true, true, false]);
        expect(controller.isLoading, isFalse);
        expect(controller.menu, equals(menu));
        expect(controller.analysis, equals(analysis));
        expect(
          controller.engine,
          equals(const ModelEngine(model: 'test-model', version: '0.4')),
        );
        expect(
          repository.savedAnalyses,
          equals([(ref: _ref, analysis: analysis)]),
        );
      },
    );

    test('open on a failed fetch leaves menu null and sets fetchFailure '
        'and fetchStatusCode', () async {
      // Arrange
      repository.stub(
        _ref,
        const MenuFetchFailed(
          reason: MenuFetchFailureReason.notFound,
          statusCode: 404,
        ),
      );

      // Act
      await controller.open(_ref);

      // Assert
      expect(controller.menu, isNull);
      expect(controller.analysis, isNull);
      expect(controller.fetchFailure, MenuFetchFailureReason.notFound);
      expect(controller.fetchStatusCode, 404);
      expect(classifier.calls, isEmpty);
      expect(repository.savedAnalyses, isEmpty);
    });

    test(
      'open on an unread website PDF keeps why it was unread (#284)',
      () async {
        // Arrange
        repository.stub(
          _ref,
          const MenuFetchFailed(
            reason: MenuFetchFailureReason.websitePdfUnread,
            pdfFailure: MenuAnalysisFailureReason.notConfigured,
          ),
        );

        // Act
        await controller.open(_ref);

        // Assert
        expect(
          controller.fetchFailure,
          MenuFetchFailureReason.websitePdfUnread,
        );
        expect(
          controller.fetchPdfFailure,
          MenuAnalysisFailureReason.notConfigured,
        );
      },
    );

    test('open when fetch succeeds but analysis fails still shows the '
        'raw menu', () async {
      // Arrange
      final menu = _menuOf([_dish('Steak')]);
      repository.stub(_ref, MenuFetched(menu: menu));
      const failure = MenuAnalysisFailed(
        reason: MenuAnalysisFailureReason.noDishesFound,
      );
      classifier.respondWith(failure);

      // Act
      await controller.open(_ref);

      // Assert
      expect(controller.menu, equals(menu));
      expect(controller.analysis, equals(failure));
      expect(controller.engine, isNull);
      expect(controller.fetchFailure, isNull);
      expect(repository.savedAnalyses, isEmpty);
    });

    test('open on a cached result exposes isFromCache staleReason and '
        'cachedAt from Menu.fetchedAt', () async {
      // Arrange
      final fetchedAt = DateTime.utc(2025, 12);
      final menu = _menuOf([_dish('Steak')], fetchedAt: fetchedAt);
      repository.stub(
        _ref,
        MenuFetched(
          menu: menu,
          fromCache: true,
          staleReason: MenuFetchFailureReason.offline,
        ),
      );

      // Act
      await controller.open(_ref);

      // Assert
      expect(controller.isFromCache, isTrue);
      expect(controller.staleReason, MenuFetchFailureReason.offline);
      expect(controller.cachedAt, equals(fetchedAt));
      expect(controller.fetchedAt, equals(fetchedAt));
    });

    test('cachedAt for a freshly fetched menu is null, but fetchedAt is '
        'still set from Menu.fetchedAt', () async {
      // Arrange
      final fetchedAt = DateTime.utc(2026, 3, 1, 12);
      final menu = _menuOf([_dish('Steak')], fetchedAt: fetchedAt);
      repository.stub(_ref, MenuFetched(menu: menu));

      // Act
      await controller.open(_ref);

      // Assert: cachedAt is only for a stale-served menu, but the source
      // line ("Wolt · 4 min ago") needs a timestamp on a fresh fetch too.
      expect(controller.isFromCache, isFalse);
      expect(controller.cachedAt, isNull);
      expect(controller.fetchedAt, equals(fetchedAt));
    });

    test('fetchedAt and venueName are null before anything is opened', () {
      // Assert
      expect(controller.fetchedAt, isNull);
      expect(controller.venueName, isNull);
    });

    test('venueName reflects Menu.venueName, including when the platform '
        'did not supply one', () async {
      // Arrange: the fixture menu built by _menuOf never sets venueName.
      final menu = _menuOf([_dish('Steak')]);
      repository.stub(_ref, MenuFetched(menu: menu));

      // Act
      await controller.open(_ref);

      // Assert
      expect(controller.venueName, isNull);
    });

    test('venueName is exposed when the menu carries one', () async {
      // Arrange
      final menu = Menu(
        venueRef: _ref,
        currency: 'ILS',
        fetchedAt: DateTime.utc(2026),
        categories: const <MenuCategory>[],
        venueName: 'Sunny Diner',
      );
      repository.stub(_ref, MenuFetched(menu: menu));

      // Act
      await controller.open(_ref);

      // Assert
      expect(controller.venueName, equals('Sunny Diner'));
    });

    test('verdict counts and ketoScoreOutOfTen are all zero-ish before '
        'any open', () {
      // Assert
      expect(controller.greenCount, 0);
      expect(controller.yellowCount, 0);
      expect(controller.redCount, 0);
      expect(controller.unclassifiedCount, 0);
      expect(controller.totalDishCount, 0);
      expect(controller.ketoScoreOutOfTen, isNull);
    });

    test('verdict counts and ketoScoreOutOfTen reflect a MenuAnalysed '
        'result, not the active filter', () async {
      // Arrange: two green, one yellow, one red, one unclassified — the
      // filter is narrowed to greenOnly afterwards to prove the counts
      // are unaffected by it.
      final green1 = _dish('Steak', id: 'green1');
      final green2 = _dish('Chicken', id: 'green2');
      final yellow = _dish('Fries', id: 'yellow');
      final red = _dish('Pasta', id: 'red');
      final unclassified = _dish('Mystery', id: 'unclassified');
      final menu = _menuOf([green1, green2, yellow, red, unclassified]);
      repository.stub(_ref, MenuFetched(menu: menu));
      classifier.respondWith(
        MenuAnalysed(
          dishes: [
            _verdictFor(green1, DishVerdict.orderAsIs),
            _verdictFor(green2, DishVerdict.orderAsIs),
            _verdictFor(yellow, DishVerdict.modifiable, modification: 'x'),
            _verdictFor(red, DishVerdict.nonKeto),
          ],
          unclassified: const <String>['Mystery'],
          engine: const RulesEngine(
            reason: MenuAnalysisFailureReason.notConfigured,
          ),
          analysedAt: clock.now(),
        ),
      );
      await controller.open(_ref);

      // Act
      await controller.setFilter(MenuFilter.greenOnly);

      // Assert
      expect(controller.greenCount, 2);
      expect(controller.yellowCount, 1);
      expect(controller.redCount, 1);
      expect(controller.unclassifiedCount, 1);
      expect(controller.totalDishCount, 5);
      // score = 10 * (2 + 0.5 * 1) / (2 + 1 + 1) = 6.25 -> 6.3
      expect(controller.ketoScoreOutOfTen, equals(6.3));
    });

    test('verdict counts are all zero when analysis failed, even though '
        'the raw menu is still there', () async {
      // Arrange
      final menu = _menuOf([_dish('Steak'), _dish('Pizza', id: 'd2')]);
      repository.stub(_ref, MenuFetched(menu: menu));
      classifier.respondWith(
        const MenuAnalysisFailed(reason: MenuAnalysisFailureReason.badResponse),
      );

      // Act
      await controller.open(_ref);

      // Assert
      expect(controller.totalDishCount, 2);
      expect(controller.greenCount, 0);
      expect(controller.yellowCount, 0);
      expect(controller.redCount, 0);
      expect(controller.unclassifiedCount, 0);
      expect(controller.ketoScoreOutOfTen, isNull);
    });

    test('visibleRows under greenOnly keeps only orderAsIs dishes', () async {
      // Arrange
      final green = _dish('Steak', id: 'green');
      final yellow = _dish('Fries', id: 'yellow');
      final red = _dish('Pasta', id: 'red');
      final unclassified = _dish('Mystery', id: 'unclassified');
      final menu = _menuOf([green, yellow, red, unclassified]);
      repository.stub(_ref, MenuFetched(menu: menu));
      classifier.respondWith(
        MenuAnalysed(
          dishes: [
            _verdictFor(green, DishVerdict.orderAsIs),
            _verdictFor(yellow, DishVerdict.modifiable, modification: 'x'),
            _verdictFor(red, DishVerdict.nonKeto),
          ],
          unclassified: const <String>['Mystery'],
          engine: const RulesEngine(
            reason: MenuAnalysisFailureReason.notConfigured,
          ),
          analysedAt: clock.now(),
        ),
      );
      await controller.open(_ref);

      // Act
      await controller.setFilter(MenuFilter.greenOnly);

      // Assert
      expect(controller.visibleRows.map((row) => row.dish.id), ['green']);
    });

    test('visibleRows under yellowOnly keeps only modifiable dishes', () async {
      // Arrange: issue #29's "With changes" tile.
      final green = _dish('Steak', id: 'green');
      final yellow = _dish('Fries', id: 'yellow');
      final red = _dish('Pasta', id: 'red');
      final menu = _menuOf([green, yellow, red]);
      repository.stub(_ref, MenuFetched(menu: menu));
      classifier.respondWith(
        MenuAnalysed(
          dishes: [
            _verdictFor(green, DishVerdict.orderAsIs),
            _verdictFor(yellow, DishVerdict.modifiable, modification: 'x'),
            _verdictFor(red, DishVerdict.nonKeto),
          ],
          unclassified: const <String>[],
          engine: const RulesEngine(
            reason: MenuAnalysisFailureReason.notConfigured,
          ),
          analysedAt: clock.now(),
        ),
      );
      await controller.open(_ref);

      // Act
      await controller.setFilter(MenuFilter.yellowOnly);

      // Assert
      expect(controller.visibleRows.map((row) => row.dish.id), ['yellow']);
    });

    test('visibleRows under redOnly keeps only nonKeto dishes — issue #29 '
        "replaces the old always-shown collapsed group with this tile's own "
        'filter state', () async {
      // Arrange
      final green = _dish('Steak', id: 'green');
      final red = _dish('Pasta', id: 'red');
      final menu = _menuOf([green, red]);
      repository.stub(_ref, MenuFetched(menu: menu));
      classifier.respondWith(
        MenuAnalysed(
          dishes: [
            _verdictFor(green, DishVerdict.orderAsIs),
            _verdictFor(red, DishVerdict.nonKeto),
          ],
          unclassified: const <String>[],
          engine: const RulesEngine(
            reason: MenuAnalysisFailureReason.notConfigured,
          ),
          analysedAt: clock.now(),
        ),
      );
      await controller.open(_ref);

      // Act
      await controller.setFilter(MenuFilter.redOnly);

      // Assert
      expect(controller.visibleRows.map((row) => row.dish.id), ['red']);
    });

    test('visibleRows under greenAndYellow keeps orderAsIs and modifiable — '
        'unreachable from either filter control now, but still a valid, '
        'correctly-handled value for a filter already persisted before '
        'issue #29', () async {
      // Arrange
      final green = _dish('Steak', id: 'green');
      final yellow = _dish('Fries', id: 'yellow');
      final red = _dish('Pasta', id: 'red');
      final menu = _menuOf([green, yellow, red]);
      repository.stub(_ref, MenuFetched(menu: menu));
      classifier.respondWith(
        MenuAnalysed(
          dishes: [
            _verdictFor(green, DishVerdict.orderAsIs),
            _verdictFor(yellow, DishVerdict.modifiable, modification: 'x'),
            _verdictFor(red, DishVerdict.nonKeto),
          ],
          unclassified: const <String>[],
          engine: const RulesEngine(
            reason: MenuAnalysisFailureReason.notConfigured,
          ),
          analysedAt: clock.now(),
        ),
      );
      await controller.open(_ref);

      // Act
      await controller.setFilter(MenuFilter.greenAndYellow);

      // Assert
      expect(controller.visibleRows.map((row) => row.dish.id).toSet(), {
        'green',
        'yellow',
      });
    });

    test('visibleRows under all lists red dishes, and leaves unclassified '
        'ones to unclassifiedRows (issues #29, #286)', () async {
      // Arrange
      final green = _dish('Steak', id: 'green');
      final red = _dish('Pasta', id: 'red');
      final unclassified = _dish('Mystery', id: 'unclassified');
      final menu = _menuOf([green, red, unclassified]);
      repository.stub(_ref, MenuFetched(menu: menu));
      classifier.respondWith(
        MenuAnalysed(
          dishes: [
            _verdictFor(green, DishVerdict.orderAsIs),
            _verdictFor(red, DishVerdict.nonKeto),
          ],
          unclassified: const <String>['Mystery'],
          engine: const RulesEngine(
            reason: MenuAnalysisFailureReason.notConfigured,
          ),
          analysedAt: clock.now(),
        ),
      );
      await controller.open(_ref);

      // Act
      await controller.setFilter(MenuFilter.all);

      // Assert
      expect(controller.visibleRows.map((row) => row.dish.id).toSet(), {
        'green',
        'red',
      });
      expect(controller.unclassifiedRows.map((row) => row.dish.id), [
        'unclassified',
      ]);
    });

    test('unclassifiedNames lists a dish analysis skipped with a null '
        'DishRow analysis', () async {
      // Arrange
      final seen = _dish('Mystery', id: 'seen');
      final menu = _menuOf([seen]);
      repository.stub(_ref, MenuFetched(menu: menu));
      classifier.respondWith(
        MenuAnalysed(
          dishes: const <AnalysedDish>[],
          unclassified: const <String>['Mystery'],
          engine: const RulesEngine(
            reason: MenuAnalysisFailureReason.notConfigured,
          ),
          analysedAt: clock.now(),
        ),
      );
      await controller.open(_ref);
      await controller.setFilter(MenuFilter.all);

      // Act
      final rows = controller.unclassifiedRows;

      // Assert: listed once, in the unclassified section (issue #286).
      expect(controller.unclassifiedNames, ['Mystery']);
      expect(rows.single.analysis, isNull);
      expect(controller.visibleRows, isEmpty);
    });

    test('unclassifiedRows resolves names to menu dishes, one each, and '
        'keeps a name the menu lacks (issue #244)', () async {
      // Arrange: two dishes share a name; the model also named a third.
      final first = _dish('Mystery', id: 'first');
      final second = _dish('Mystery', id: 'second');
      repository.stub(_ref, MenuFetched(menu: _menuOf([first, second])));
      classifier.respondWith(
        MenuAnalysed(
          dishes: const <AnalysedDish>[],
          unclassified: const <String>['Mystery', 'Mystery', 'Invented'],
          engine: const RulesEngine(
            reason: MenuAnalysisFailureReason.notConfigured,
          ),
          analysedAt: clock.now(),
        ),
      );
      await controller.open(_ref);

      // Act
      final rows = controller.unclassifiedRows;

      // Assert
      expect(rows.map((row) => row.dish.name), [
        'Mystery',
        'Mystery',
        'Invented',
      ]);
      expect(rows[0].dish.id, 'first');
      expect(rows[1].dish.id, 'second');
      expect(rows[2].category, isEmpty);
      expect(rows.every((row) => row.analysis == null), isTrue);
    });

    test('of two dishes with one name, the row not read is the one with no '
        'verdict (D107)', () async {
      final judged = _dish('Salad', id: 'page1');
      final unread = _dish('Salad', id: 'page2');
      repository.stub(_ref, MenuFetched(menu: _menuOf([judged, unread])));
      classifier.respondWith(
        MenuAnalysed(
          dishes: const <AnalysedDish>[
            AnalysedDish(
              dishId: 'page1',
              name: 'Salad',
              verdict: DishVerdict.orderAsIs,
              why: 'No carbs.',
            ),
          ],
          unclassified: const <String>['Salad'],
          engine: const RulesEngine(
            reason: MenuAnalysisFailureReason.notConfigured,
          ),
          analysedAt: clock.now(),
        ),
      );
      await controller.open(_ref);

      expect(controller.unclassifiedRows.map((row) => row.dish.id), ['page2']);
    });

    test('unclassifiedRows is empty before any analysis (issue #244)', () {
      // Act & Assert
      expect(controller.unclassifiedRows, isEmpty);
    });

    test('setFilter notifies listeners and does not call the repository '
        'again', () async {
      // Arrange
      repository.stub(_ref, MenuFetched(menu: _menuOf([_dish('Steak')])));
      await controller.open(_ref);
      final loadCallsBefore = repository.loadCalls.length;
      var notifyCount = 0;
      controller.addListener(() => notifyCount++);
      expect(notifyCount, 0);

      // Act
      await controller.setFilter(MenuFilter.all);

      // Assert
      expect(controller.filter, MenuFilter.all);
      expect(notifyCount, 1);
      expect(repository.loadCalls.length, loadCallsBefore);
    });

    test('open reads the default filter from SettingsStore', () async {
      // Arrange
      settings = FakeSettingsStore(
        initial: const AppSettings(filter: MenuFilter.greenOnly),
      );
      controller = MenuController(repository, classifier, settings, notes);
      repository.stub(_ref, MenuFetched(menu: _menuOf([_dish('Steak')])));

      // Act
      await controller.open(_ref);

      // Assert
      expect(controller.filter, MenuFilter.greenOnly);
    });

    test('open restores lastFilter over the default filter when the menu '
        'is the one last opened (issue #55)', () async {
      // Arrange
      settings = FakeSettingsStore(
        initial: const AppSettings(
          filter: MenuFilter.greenOnly,
          lastFilter: MenuFilter.redOnly,
          lastVenue: _ref,
        ),
      );
      controller = MenuController(repository, classifier, settings, notes);
      repository.stub(_ref, MenuFetched(menu: _menuOf([_dish('Steak')])));

      // Act
      await controller.open(_ref);

      // Assert
      expect(controller.filter, MenuFilter.redOnly);
      expect((await settings.read()).lastFilter, MenuFilter.redOnly);
    });

    group('another menu opens unfiltered (issue #625)', () {
      /// A second venue, opened after [_ref].
      const other = VenueRef(source: MenuSource.wolt, platformId: 'v2');

      test('a filter chosen on one menu is not applied to the next, which '
          'opens under the default and clears the stored one', () async {
        // Arrange: "With changes" chosen on the first menu.
        repository
          ..stub(_ref, MenuFetched(menu: _menuOf([_dish('Steak')])))
          ..stub(
            other,
            MenuFetched(menu: _menuOf([_dish('Salmon')], ref: other)),
          );
        await controller.open(_ref);
        await controller.setFilter(MenuFilter.yellowOnly);
        final next = MenuController(repository, classifier, settings, notes);
        addTearDown(next.dispose);

        // Act
        await next.open(other);

        // Assert
        expect(next.filter, MenuFilter.all);
        expect(next.visibleRows, hasLength(1));
        final stored = await settings.read();
        expect(stored.lastVenue, equals(other));
        expect(stored.lastFilter, isNull);
      });

      test('going back to the first menu after another was opened finds '
          'it unfiltered too', () async {
        // Arrange
        repository
          ..stub(_ref, MenuFetched(menu: _menuOf([_dish('Steak')])))
          ..stub(
            other,
            MenuFetched(menu: _menuOf([_dish('Salmon')], ref: other)),
          );
        await controller.open(_ref);
        await controller.setFilter(MenuFilter.redOnly);
        final next = MenuController(repository, classifier, settings, notes);
        addTearDown(next.dispose);
        await next.open(other);
        final again = MenuController(repository, classifier, settings, notes);
        addTearDown(again.dispose);

        // Act
        await again.open(_ref);

        // Assert
        expect(again.filter, MenuFilter.all);
      });

      test('another menu opens under the default filter from Settings, '
          'not the last one chosen', () async {
        // Arrange
        settings = FakeSettingsStore(
          initial: const AppSettings(
            filter: MenuFilter.greenOnly,
            lastFilter: MenuFilter.redOnly,
            lastVenue: other,
          ),
        );
        controller = MenuController(repository, classifier, settings, notes);
        repository.stub(_ref, MenuFetched(menu: _menuOf([_dish('Steak')])));

        // Act
        await controller.open(_ref);

        // Assert
        expect(controller.filter, MenuFilter.greenOnly);
      });

      test('a menu that could not be fetched leaves the last menu and its '
          'filter as they were', () async {
        // Arrange
        settings = FakeSettingsStore(
          initial: const AppSettings(
            lastFilter: MenuFilter.yellowOnly,
            lastVenue: other,
          ),
        );
        controller = MenuController(repository, classifier, settings, notes);
        repository.stub(
          _ref,
          const MenuFetchFailed(reason: MenuFetchFailureReason.offline),
        );

        // Act
        await controller.open(_ref);

        // Assert
        final stored = await settings.read();
        expect(stored.lastVenue, equals(other));
        expect(stored.lastFilter, MenuFilter.yellowOnly);
      });

      test('the same menu opened again keeps its search text, and '
          'another menu starts with none', () async {
        // Arrange
        repository
          ..stub(_ref, MenuFetched(menu: _menuOf([_dish('Steak')])))
          ..stub(
            other,
            MenuFetched(menu: _menuOf([_dish('Salmon')], ref: other)),
          );
        await controller.open(_ref);
        controller.setQuery('steak');

        // Act: a retry of the same menu, then another menu.
        await controller.open(_ref);
        final kept = controller.query;
        await controller.open(other);

        // Assert
        expect(kept, 'steak');
        expect(controller.query, isEmpty);
        expect(controller.visibleRows, hasLength(1));
      });
    });

    test(
      'open falls back to the default filter when lastFilter is unset',
      () async {
        // Arrange
        settings = FakeSettingsStore(
          initial: const AppSettings(filter: MenuFilter.yellowOnly),
        );
        controller = MenuController(repository, classifier, settings, notes);
        repository.stub(_ref, MenuFetched(menu: _menuOf([_dish('Steak')])));

        // Act
        await controller.open(_ref);

        // Assert
        expect(controller.filter, MenuFilter.yellowOnly);
      },
    );

    test('open writes lastVenue on a successful open (issue #55)', () async {
      // Arrange
      repository.stub(_ref, MenuFetched(menu: _menuOf([_dish('Steak')])));

      // Act
      await controller.open(_ref);

      // Assert
      expect((await settings.read()).lastVenue, equals(_ref));
    });

    test('open writes lastVenue onto the latest settings, so consent turned '
        'off during a slow load stays off (issue #287)', () async {
      // Arrange: the fetch is held open while the user turns AI off.
      final gate = Completer<void>();
      repository
        ..loadGate = gate.future
        ..stub(_ref, MenuFetched(menu: _menuOf([_dish('Steak')])));
      final opening = controller.open(_ref);
      await pumpEventQueue();
      expect(repository.loadCalls, hasLength(1));
      await settings.write(
        (await settings.read()).copyWith(
          estimationConsentGiven: false,
          themeMode: AppThemeMode.dark,
        ),
      );

      // Act
      gate.complete();
      await opening;

      // Assert
      final stored = await settings.read();
      expect(stored.lastVenue, equals(_ref));
      expect(stored.estimationConsentGiven, isFalse);
      expect(stored.themeMode, AppThemeMode.dark);
    });

    test(
      'open does not write lastVenue when the fetch fails outright',
      () async {
        // Arrange
        repository.stub(
          _ref,
          const MenuFetchFailed(reason: MenuFetchFailureReason.offline),
        );

        // Act
        await controller.open(_ref);

        // Assert
        expect((await settings.read()).lastVenue, isNull);
      },
    );

    test('setFilter persists the choice as lastFilter through SettingsStore '
        '(issue #55)', () async {
      // Arrange
      repository.stub(_ref, MenuFetched(menu: _menuOf([_dish('Steak')])));
      await controller.open(_ref);

      // Act
      await controller.setFilter(MenuFilter.yellowOnly);

      // Assert
      expect((await settings.read()).lastFilter, MenuFilter.yellowOnly);
    });

    test('open passes estimationConsentGiven from SettingsStore into '
        'ClassificationOptions', () async {
      // Arrange
      settings = FakeSettingsStore();
      controller = MenuController(repository, classifier, settings, notes);
      repository.stub(_ref, MenuFetched(menu: _menuOf([_dish('Steak')])));

      // Act
      await controller.open(_ref);

      // Assert
      expect(classifier.calls, hasLength(1));
      expect(
        classifier.calls.single.$2,
        equals(const ClassificationOptions(estimationConsentGiven: true)),
      );
    });

    test(
      'visibleRows returns every dish unjudged when the analysis failed',
      () async {
        // Arrange: a menu that fetched fine but could not be classified.
        final menu = _menuOf([_dish('Entrecote'), _dish('Pizza', id: 'd2')]);
        repository.stub(_ref, MenuFetched(menu: menu));
        classifier.respondWith(
          const MenuAnalysisFailed(
            reason: MenuAnalysisFailureReason.badResponse,
          ),
        );

        // Act
        await controller.open(_ref);

        // Assert: a filter selects verdicts, and there are none to select, so
        // applying it would hand the user an empty menu. §6.6 forbids letting
        // a failed analysis cost the menu itself.
        expect(controller.filter, MenuFilter.all);
        expect(controller.visibleRows, hasLength(2));
        expect(controller.visibleRows.every((r) => r.analysis == null), isTrue);
        expect(controller.menu, isNotNull);
      },
    );

    test('visibleRows before any open is empty, not a crash', () {
      // Arrange: nothing opened yet.

      // Act
      final visible = controller.visibleRows;
      final unclassified = controller.unclassifiedNames;

      // Assert
      expect(visible, isEmpty);
      expect(unclassified, isEmpty);
      expect(controller.engine, isNull);
    });

    test('verdict counts and the score cover food only; the filtered list '
        'shows what the tile counts and the drink apart (D21, #585)', () async {
      // Arrange: a steak and a pasta under Mains, a cola under a drinks
      // heading — all three placed, the cola green.
      final steak = _dish('Steak', id: 'steak');
      final pasta = _dish('Pasta', id: 'pasta');
      final cola = _dish('Diet Coke', id: 'cola');
      final menu = Menu(
        venueRef: _ref,
        currency: 'ILS',
        fetchedAt: clock.now(),
        categories: [
          MenuCategory(id: 'c1', name: 'Mains', dishes: [steak, pasta]),
          MenuCategory(id: 'c2', name: 'שתייה', dishes: [cola]),
        ],
      );
      repository.stub(_ref, MenuFetched(menu: menu));
      classifier.respondWith(
        MenuAnalysed(
          dishes: [
            _verdictFor(steak, DishVerdict.orderAsIs),
            _verdictFor(pasta, DishVerdict.nonKeto),
            _verdictFor(cola, DishVerdict.orderAsIs),
          ],
          unclassified: const <String>[],
          engine: const ModelEngine(model: 'test-model', version: '0.4'),
          analysedAt: clock.now(),
        ),
      );
      await controller.open(_ref);

      // Act
      await controller.setFilter(MenuFilter.greenOnly);

      // Assert: one green of two food dishes, so one card under the green
      // filter; the cola is uncounted and listed apart (#585); the raw
      // total still counts every dish on the menu.
      expect(controller.greenCount, 1);
      expect(controller.redCount, 1);
      expect(controller.ketoScoreOutOfTen, 5.0);
      expect(controller.totalDishCount, 3);
      expect(controller.visibleRows.map((row) => row.dish.id), ['steak']);
      expect(controller.uncountedRows.map((row) => row.dish.id), ['cola']);

      // Act: back to every dish.
      await controller.setFilter(MenuFilter.all);

      // Assert: the whole menu, the cola among it, nothing set apart.
      expect(controller.visibleRows.map((row) => row.dish.id), [
        'steak',
        'pasta',
        'cola',
      ]);
      expect(controller.uncountedRows, isEmpty);
    });

    test("under each verdict filter the list holds exactly the tile's "
        'count, and the drinks and extras of that verdict sit apart, '
        'searched too (#585)', () async {
      // Arrange: food, drinks and an extra of every verdict.
      final steak = _dish('Steak', id: 'steak');
      final salmon = _dish('Salmon with fries', id: 'salmon');
      final pasta = _dish('Pasta', id: 'pasta');
      final pizza = _dish('Pizza', id: 'pizza');
      final water = _dish('Sparkling water', id: 'water');
      final latte = _dish('Latte', id: 'latte');
      final cola = _dish('Coca-Cola', id: 'cola');
      final beer = _dish('Beer', id: 'beer');
      final menu = Menu(
        venueRef: _ref,
        currency: 'ILS',
        fetchedAt: clock.now(),
        categories: [
          MenuCategory(
            id: 'c1',
            name: 'Mains',
            dishes: [steak, salmon, pasta, pizza],
          ),
          MenuCategory(
            id: 'c2',
            name: 'Drinks',
            dishes: [water, latte, cola, beer],
          ),
        ],
      );
      repository.stub(_ref, MenuFetched(menu: menu));
      classifier.respondWith(
        MenuAnalysed(
          dishes: [
            _verdictFor(steak, DishVerdict.orderAsIs),
            _verdictFor(salmon, DishVerdict.modifiable),
            _verdictFor(pasta, DishVerdict.nonKeto),
            _verdictFor(pizza, DishVerdict.nonKeto),
            _verdictFor(water, DishVerdict.orderAsIs),
            _verdictFor(latte, DishVerdict.modifiable),
            _verdictFor(cola, DishVerdict.nonKeto),
            _verdictFor(beer, DishVerdict.nonKeto),
          ],
          unclassified: const <String>[],
          engine: const ModelEngine(model: 'test-model', version: '0.4'),
          analysedAt: clock.now(),
        ),
      );
      await controller.open(_ref);
      final counts = VerdictCounts.of(
        menu,
        controller.analysis! as MenuAnalysed,
      );

      for (final (filter, count, uncounted) in [
        (MenuFilter.greenOnly, counts.green, ['water']),
        (MenuFilter.yellowOnly, counts.yellow, ['latte']),
        (MenuFilter.redOnly, counts.red, ['cola', 'beer']),
      ]) {
        // Act
        await controller.setFilter(filter);

        // Assert: the tile's number is the cards it shows.
        expect(controller.visibleRows, hasLength(count), reason: '$filter');
        expect(
          controller.uncountedRows.map((row) => row.dish.id),
          uncounted,
          reason: '$filter',
        );
      }

      // Act: a search narrows the drinks set apart as well.
      await controller.setFilter(MenuFilter.redOnly);
      controller.setQuery('beer');

      // Assert
      expect(controller.visibleRows, isEmpty);
      expect(controller.uncountedRows.map((row) => row.dish.id), ['beer']);
    });

    group('refresh (issue #49)', () {
      test('refresh before any open is a no-op: no repository call and no '
          'notification', () async {
        // Arrange
        var notifyCount = 0;
        controller.addListener(() => notifyCount++);

        // Act
        await controller.refresh();

        // Assert
        expect(repository.loadCalls, isEmpty);
        expect(notifyCount, 0);
        expect(controller.menu, isNull);
      });

      test('refresh with an unchanged dish-text fingerprint keeps the '
          'existing analysis and calls the classifier zero times', () async {
        // Arrange: open with one menu and a scripted analysis.
        final dish = _dish('Steak');
        final firstFetchedAt = DateTime.utc(2026);
        repository.stub(
          _ref,
          MenuFetched(menu: _menuOf([dish], fetchedAt: firstFetchedAt)),
        );
        final firstAnalysis = MenuAnalysed(
          dishes: [_verdictFor(dish, DishVerdict.orderAsIs)],
          unclassified: const <String>[],
          engine: const ModelEngine(model: 'test-model', version: '0.4'),
          analysedAt: clock.now(),
        );
        classifier.respondWith(firstAnalysis);
        await controller.open(_ref);
        expect(classifier.calls, hasLength(1));

        // Arrange: a refetch whose dish text is identical (only fetchedAt
        // moves forward) — the normalised fingerprint does not change.
        final secondFetchedAt = DateTime.utc(2026, 1, 2);
        repository.stub(
          _ref,
          MenuFetched(menu: _menuOf([dish], fetchedAt: secondFetchedAt)),
        );

        // Act
        await controller.refresh();

        // Assert: no second classifier call, the old analysis is kept
        // verbatim, and only fetchedAt moved forward.
        expect(classifier.calls, hasLength(1));
        expect(controller.analysis, same(firstAnalysis));
        expect(controller.fetchedAt, equals(secondFetchedAt));
        expect(
          repository.loadCalls.last,
          equals((ref: _ref, forceRefresh: true)),
        );
      });

      test('refresh with a changed dish-text fingerprint reclassifies and '
          'persists the new analysis', () async {
        // Arrange
        final oldDish = _dish('Steak');
        repository.stub(_ref, MenuFetched(menu: _menuOf([oldDish])));
        final oldAnalysis = MenuAnalysed(
          dishes: [_verdictFor(oldDish, DishVerdict.orderAsIs)],
          unclassified: const <String>[],
          engine: const ModelEngine(model: 'test-model', version: '0.4'),
          analysedAt: clock.now(),
        );
        classifier.respondWith(oldAnalysis);
        await controller.open(_ref);

        // Arrange: a refetch with a different dish name — a changed
        // fingerprint — and a new scripted analysis to match it.
        final newDish = _dish('Chicken');
        repository.stub(_ref, MenuFetched(menu: _menuOf([newDish])));
        final newAnalysis = MenuAnalysed(
          dishes: [_verdictFor(newDish, DishVerdict.orderAsIs)],
          unclassified: const <String>[],
          engine: const ModelEngine(model: 'test-model', version: '0.4'),
          analysedAt: clock.now(),
        );
        classifier.respondWith(newAnalysis);

        // Act
        await controller.refresh();

        // Assert: a second classifier call over the new menu, and the new
        // analysis both shown and persisted.
        expect(classifier.calls, hasLength(2));
        expect(classifier.calls.last.$1, equals(_menuOf([newDish])));
        expect(controller.analysis, equals(newAnalysis));
        expect(
          repository.savedAnalyses.last,
          equals((ref: _ref, analysis: newAnalysis)),
        );
      });

      test('refresh on a failed fetch keeps the previously shown menu and '
          'analysis, and surfaces the reason as staleReason', () async {
        // Arrange
        final dish = _dish('Steak');
        final menu = _menuOf([dish]);
        repository.stub(_ref, MenuFetched(menu: menu));
        final analysis = MenuAnalysed(
          dishes: [_verdictFor(dish, DishVerdict.orderAsIs)],
          unclassified: const <String>[],
          engine: const ModelEngine(model: 'test-model', version: '0.4'),
          analysedAt: clock.now(),
        );
        classifier.respondWith(analysis);
        await controller.open(_ref);

        // Arrange: the refresh's fetch fails outright (no adapter success,
        // nothing cached to fall back to).
        repository.stub(
          _ref,
          const MenuFetchFailed(reason: MenuFetchFailureReason.offline),
        );

        // Act
        await controller.refresh();

        // Assert: the menu and analysis already on screen are untouched.
        expect(controller.menu, equals(menu));
        expect(controller.analysis, equals(analysis));
        expect(controller.staleReason, MenuFetchFailureReason.offline);
        expect(controller.isFromCache, isTrue);
        expect(classifier.calls, hasLength(1));
      });

      test('refresh toggles isLoading and notifies listeners exactly '
          'twice', () async {
        // Arrange
        repository.stub(_ref, MenuFetched(menu: _menuOf([_dish('Steak')])));
        await controller.open(_ref);
        repository.stub(_ref, MenuFetched(menu: _menuOf([_dish('Steak')])));
        var notifyCount = 0;
        controller.addListener(() => notifyCount++);
        final loadingDuringRefresh = <bool>[];
        controller.addListener(
          () => loadingDuringRefresh.add(controller.isLoading),
        );

        // Act
        final future = controller.refresh();
        expect(controller.isLoading, isTrue);
        await future;

        // Assert
        expect(notifyCount, 2);
        expect(loadingDuringRefresh, [true, false]);
        expect(controller.isLoading, isFalse);
      });

      test('refresh on a fetch that falls back to a stale cached menu — '
          'the ordinary path load itself takes on an adapter failure — '
          'still reclassifies when the served menu changed and updates '
          'isFromCache/staleReason from the result', () async {
        // Arrange
        final oldDish = _dish('Steak');
        repository.stub(_ref, MenuFetched(menu: _menuOf([oldDish])));
        classifier.respondWith(
          MenuAnalysed(
            dishes: [_verdictFor(oldDish, DishVerdict.orderAsIs)],
            unclassified: const <String>[],
            engine: const ModelEngine(model: 'test-model', version: '0.4'),
            analysedAt: clock.now(),
          ),
        );
        await controller.open(_ref);

        // Arrange: load() itself served a stale cached menu with a
        // different dish (e.g. cached before the network failed) — the
        // fromCache/staleReason branch of MenuFetched, not
        // MenuFetchFailed.
        final newDish = _dish('Chicken');
        repository.stub(
          _ref,
          MenuFetched(
            menu: _menuOf([newDish]),
            fromCache: true,
            staleReason: MenuFetchFailureReason.offline,
          ),
        );
        final newAnalysis = MenuAnalysed(
          dishes: [_verdictFor(newDish, DishVerdict.orderAsIs)],
          unclassified: const <String>[],
          engine: const ModelEngine(model: 'test-model', version: '0.4'),
          analysedAt: clock.now(),
        );
        classifier.respondWith(newAnalysis);

        // Act
        await controller.refresh();

        // Assert
        expect(controller.isFromCache, isTrue);
        expect(controller.staleReason, MenuFetchFailureReason.offline);
        expect(controller.analysis, equals(newAnalysis));
      });
    });

    group('load phase (issue #65)', () {
      /// Every [LoadPhase] [controller] notifies with, in order.
      List<LoadPhase> recordPhases() {
        final phases = <LoadPhase>[];
        controller.addListener(() => phases.add(controller.phase));
        return phases;
      }

      test('phase is idle before anything is opened', () {
        // Assert
        expect(controller.phase, LoadPhase.idle);
        expect(controller.isLoading, isFalse);
      });

      test('open with a classifier that announces no engine moves through '
          'fetching and classifying back to idle', () async {
        // Arrange
        repository.stub(_ref, MenuFetched(menu: _menuOf([_dish('Steak')])));
        final phases = recordPhases();

        // Act
        await controller.open(_ref);

        // Assert
        expect(phases, [
          LoadPhase.fetching,
          LoadPhase.classifying,
          LoadPhase.settling,
          LoadPhase.idle,
        ]);
      });

      test('open moves to classifyingRules when only the rules engine '
          'announces itself', () async {
        // Arrange
        repository.stub(_ref, MenuFetched(menu: _menuOf([_dish('Steak')])));
        classifier.announces = const [ClassifyingEngine.rules];
        final phases = recordPhases();

        // Act
        await controller.open(_ref);

        // Assert
        expect(phases, [
          LoadPhase.fetching,
          LoadPhase.classifying,
          LoadPhase.classifyingRules,
          LoadPhase.settling,
          LoadPhase.idle,
        ]);
      });

      test('the same engine announced twice notifies only once', () async {
        // Arrange
        repository.stub(_ref, MenuFetched(menu: _menuOf([_dish('Steak')])));
        classifier.announces = const [
          ClassifyingEngine.rules,
          ClassifyingEngine.rules,
        ];
        final phases = recordPhases();

        // Act
        await controller.open(_ref);

        // Assert
        expect(
          phases.where((phase) => phase == LoadPhase.classifyingRules),
          hasLength(1),
        );
      });

      test('while the engine runs the menu is shown unjudged and isLoading '
          'is true', () async {
        // Arrange: the previous venue's analysis must not linger on the
        // new menu while it is being classified.
        final menu = _menuOf([_dish('Steak')]);
        repository.stub(_ref, MenuFetched(menu: menu));
        await controller.open(_ref);
        expect(controller.analysis, isA<MenuAnalysed>());
        final gate = Completer<void>();
        classifier
          ..announces = const [ClassifyingEngine.rules]
          ..gate = gate.future;

        // Act
        final future = controller.open(_ref);
        await pumpEventQueue();

        // Assert
        expect(controller.phase, LoadPhase.classifyingRules);
        expect(controller.isLoading, isTrue);
        expect(controller.menu, equals(menu));
        expect(controller.analysis, isNull);
        expect(controller.visibleRows, hasLength(1));

        gate.complete();
        await future;
        expect(controller.phase, LoadPhase.idle);
        expect(controller.analysis, isA<MenuAnalysed>());
      });

      test('once the engine has answered no classifying phase is left '
          'while the analysis is stored and the visit recorded: the answer '
          'is told at once, under settling (issue #626)', () async {
        // Arrange: storing the analysis is held open, as a slow disk
        // would hold it.
        final store = Completer<void>();
        repository
          ..saveAnalysisGate = store.future
          ..stub(_ref, MenuFetched(menu: _menuOf([_dish('Steak')])));
        classifier.announces = const [ClassifyingEngine.rules];
        final seen = <(LoadPhase, bool)>[];
        controller.addListener(
          () => seen.add((controller.phase, controller.analysis != null)),
        );

        // Act
        final opening = controller.open(_ref);
        await pumpEventQueue();

        // Assert: the analysis is on hand, the wait is over, and the load
        // is still running.
        expect(controller.analysis, isA<MenuAnalysed>());
        expect(controller.phase, LoadPhase.settling);
        expect(controller.phase.isClassifying, isFalse);
        expect(controller.isLoading, isTrue);
        // No listener ever saw an analysis under a classifying phase.
        expect(
          seen.where((entry) => entry.$1.isClassifying && entry.$2),
          isEmpty,
        );
        expect(seen.last, (LoadPhase.settling, true));

        store.complete();
        await opening;
        expect(controller.phase, LoadPhase.idle);
      });

      test('open on a failed fetch never enters a classifying phase', () async {
        // Arrange
        repository.stub(
          _ref,
          const MenuFetchFailed(reason: MenuFetchFailureReason.offline),
        );
        final phases = recordPhases();

        // Act
        await controller.open(_ref);

        // Assert
        expect(phases, [LoadPhase.fetching, LoadPhase.idle]);
      });

      test('an announcement arriving after the load finished is ignored '
          'and does not notify', () async {
        // Arrange
        repository.stub(_ref, MenuFetched(menu: _menuOf([_dish('Steak')])));
        await controller.open(_ref);
        final lateListener = classifier.calls.single.$2.onEngineStarted!;
        final phases = recordPhases();

        // Act
        lateListener(ClassifyingEngine.rules);

        // Assert
        expect(controller.phase, LoadPhase.idle);
        expect(phases, isEmpty);
      });

      test('refresh with a changed fingerprint moves through the '
          'classifying phases', () async {
        // Arrange
        repository.stub(_ref, MenuFetched(menu: _menuOf([_dish('Steak')])));
        await controller.open(_ref);
        repository.stub(_ref, MenuFetched(menu: _menuOf([_dish('Salmon')])));
        classifier.announces = const [ClassifyingEngine.rules];
        final phases = recordPhases();

        // Act
        await controller.refresh();

        // Assert
        expect(phases, [
          LoadPhase.fetching,
          LoadPhase.classifying,
          LoadPhase.classifyingRules,
          LoadPhase.settling,
          LoadPhase.idle,
        ]);
      });

      test('refresh with an unchanged fingerprint never enters a '
          'classifying phase', () async {
        // Arrange
        repository.stub(_ref, MenuFetched(menu: _menuOf([_dish('Steak')])));
        await controller.open(_ref);
        repository.stub(_ref, MenuFetched(menu: _menuOf([_dish('Steak')])));
        final phases = recordPhases();

        // Act
        await controller.refresh();

        // Assert
        expect(phases, [LoadPhase.fetching, LoadPhase.idle]);
      });
    });

    group('reanalyse (issue #68)', () {
      test('a classifier that throws still ends the classifying phase, so '
          'the menu is never stuck on the progress row (issue #278)', () async {
        // Arrange
        repository.stub(_ref, MenuFetched(menu: _menuOf([_dish('Steak')])));
        await controller.open(_ref);
        final gate = Completer<void>();
        classifier.gate = gate.future;
        final pending = controller.reanalyse();
        await pumpEventQueue();
        expect(controller.phase.isClassifying, isTrue);

        // Act
        gate.completeError(const FakeHandshakeException());

        // Assert
        await expectLater(pending, throwsA(isA<FakeHandshakeException>()));
        expect(controller.phase, LoadPhase.idle);
        expect(controller.isLoading, isFalse);
      });

      test('reanalyse before any open is a no-op: no repository call, no '
          'classifier call, and no notification', () async {
        // Arrange
        var notifyCount = 0;
        controller.addListener(() => notifyCount++);

        // Act
        await controller.reanalyse();

        // Assert
        expect(repository.loadCalls, isEmpty);
        expect(classifier.calls, isEmpty);
        expect(notifyCount, 0);
      });

      test('reanalyse re-runs the classifier on the loaded menu without a '
          'second repository.load call', () async {
        // Arrange
        final dish = _dish('Steak');
        repository.stub(_ref, MenuFetched(menu: _menuOf([dish])));
        classifier.respondWith(
          const MenuAnalysisFailed(reason: MenuAnalysisFailureReason.timeout),
        );
        await controller.open(_ref);
        expect(classifier.calls, hasLength(1));
        final loadCallsBefore = repository.loadCalls.length;

        // Arrange: the retry succeeds this time.
        final newAnalysis = MenuAnalysed(
          dishes: [_verdictFor(dish, DishVerdict.orderAsIs)],
          unclassified: const <String>[],
          engine: const ModelEngine(model: 'test-model', version: '0.4'),
          analysedAt: clock.now(),
        );
        classifier.respondWith(newAnalysis);

        // Act
        await controller.reanalyse();

        // Assert: reclassified, no new fetch, and the fresh analysis is
        // both shown and persisted.
        expect(repository.loadCalls.length, equals(loadCallsBefore));
        expect(classifier.calls, hasLength(2));
        expect(classifier.calls.last.$1, equals(_menuOf([dish])));
        expect(controller.analysis, equals(newAnalysis));
        expect(
          repository.savedAnalyses.last,
          equals((ref: _ref, analysis: newAnalysis)),
        );
      });

      test('reanalyse does not persist a still-failed analysis', () async {
        // Arrange
        repository.stub(_ref, MenuFetched(menu: _menuOf([_dish('Steak')])));
        classifier.respondWith(
          const MenuAnalysisFailed(
            reason: MenuAnalysisFailureReason.badResponse,
          ),
        );
        await controller.open(_ref);

        // Act
        await controller.reanalyse();

        // Assert
        expect(controller.analysis, isA<MenuAnalysisFailed>());
        expect(repository.savedAnalyses, isEmpty);
      });

      test('reanalyse toggles isLoading and notifies listeners three '
          'times: classifying, the answer, done (issue #626)', () async {
        // Arrange
        repository.stub(_ref, MenuFetched(menu: _menuOf([_dish('Steak')])));
        await controller.open(_ref);
        var notifyCount = 0;
        controller.addListener(() => notifyCount++);
        final loadingDuringReanalyse = <bool>[];
        controller.addListener(
          () => loadingDuringReanalyse.add(controller.isLoading),
        );

        // Act
        final future = controller.reanalyse();
        expect(controller.isLoading, isTrue);
        await future;

        // Assert
        expect(notifyCount, 3);
        expect(loadingDuringReanalyse, [true, true, false]);
        expect(controller.isLoading, isFalse);
      });
    });

    group('personal notes (issue #52)', () {
      test('noteFor returns null before anything is opened', () {
        // Assert
        expect(controller.noteFor('d1'), isNull);
      });

      test('open loads any notes already stored for that venue', () async {
        // Arrange
        await notes.write(_ref, 'd1', 'Ask for no cheese.');
        repository.stub(_ref, MenuFetched(menu: _menuOf([_dish('Steak')])));

        // Act
        await controller.open(_ref);

        // Assert
        expect(controller.noteFor('d1'), equals('Ask for no cheese.'));
      });

      test('setNote writes through the store and updates noteFor '
          'immediately', () async {
        // Arrange
        repository.stub(_ref, MenuFetched(menu: _menuOf([_dish('Steak')])));
        await controller.open(_ref);

        // Act
        await controller.setNote(
          'd1',
          'Waitstaff happily substituted '
              'cauliflower.',
        );

        // Assert
        expect(
          controller.noteFor('d1'),
          equals('Waitstaff happily substituted cauliflower.'),
        );
        expect(
          await notes.read(_ref, 'd1'),
          equals('Waitstaff happily substituted cauliflower.'),
        );
      });

      test('setNote trims the note before storing it', () async {
        // Arrange
        repository.stub(_ref, MenuFetched(menu: _menuOf([_dish('Steak')])));
        await controller.open(_ref);

        // Act
        await controller.setNote('d1', '  spaced out note  ');

        // Assert
        expect(controller.noteFor('d1'), equals('spaced out note'));
      });

      test('setNote notifies listeners', () async {
        // Arrange
        repository.stub(_ref, MenuFetched(menu: _menuOf([_dish('Steak')])));
        await controller.open(_ref);
        var notifyCount = 0;
        controller.addListener(() => notifyCount++);

        // Act
        await controller.setNote('d1', 'A note.');

        // Assert
        expect(notifyCount, 1);
      });

      test('setNote with a blank note clears it instead of storing an '
          'empty string', () async {
        // Arrange
        repository.stub(_ref, MenuFetched(menu: _menuOf([_dish('Steak')])));
        await controller.open(_ref);
        await controller.setNote('d1', 'First.');

        // Act
        await controller.setNote('d1', '   ');

        // Assert
        expect(controller.noteFor('d1'), isNull);
        expect(await notes.read(_ref, 'd1'), isNull);
      });

      test('clearNote removes the note through the store and from '
          'noteFor', () async {
        // Arrange
        repository.stub(_ref, MenuFetched(menu: _menuOf([_dish('Steak')])));
        await controller.open(_ref);
        await controller.setNote('d1', 'A note.');

        // Act
        await controller.clearNote('d1');

        // Assert
        expect(controller.noteFor('d1'), isNull);
        expect(await notes.read(_ref, 'd1'), isNull);
      });

      test('clearNote on a dish with no note is a no-op, including no '
          'notify', () async {
        // Arrange
        repository.stub(_ref, MenuFetched(menu: _menuOf([_dish('Steak')])));
        await controller.open(_ref);
        var notifyCount = 0;
        controller.addListener(() => notifyCount++);

        // Act
        await controller.clearNote('never_noted');

        // Assert
        expect(notifyCount, 0);
        expect(notes.deleteCalls, isEmpty);
      });

      test('setNote and clearNote before any open are no-ops, not a '
          'crash', () async {
        // Act & Assert
        await expectLater(controller.setNote('d1', 'x'), completes);
        await expectLater(controller.clearNote('d1'), completes);
        expect(controller.noteFor('d1'), isNull);
        expect(notes.writeCalls, isEmpty);
      });

      test('notes are scoped per venue: opening a second venue does not '
          "carry the first venue's notes over", () async {
        // Arrange
        const otherRef = VenueRef(source: MenuSource.wolt, platformId: 'v2');
        repository
          ..stub(_ref, MenuFetched(menu: _menuOf([_dish('Steak')])))
          ..stub(otherRef, MenuFetched(menu: _menuOf([_dish('Fish')])));
        await controller.open(_ref);
        await controller.setNote('d1', 'For venue one.');

        // Act
        await controller.open(otherRef);

        // Assert
        expect(controller.noteFor('d1'), isNull);
      });
    });

    group('search (issue #51)', () {
      test('query defaults to blank, so visibleRows narrows nothing by '
          'it', () {
        // Assert
        expect(controller.query, '');
      });

      test('setQuery narrows visibleRows by a case-insensitive match on '
          'the dish name', () async {
        // Arrange
        final steak = _dish('Grilled Steak', id: 'steak');
        final salad = _dish('Greek Salad', id: 'salad');
        repository.stub(_ref, MenuFetched(menu: _menuOf([steak, salad])));
        await controller.open(_ref);

        // Act
        controller.setQuery('STEAK');

        // Assert
        expect(controller.visibleRows.map((row) => row.dish.id), ['steak']);
      });

      test('setQuery matches Hebrew text regardless of niqqud, on either side '
          "— TextNormaliser's own pipeline, not a copy of it", () async {
        // Arrange: the menu carries niqqud; the typed query does not.
        final dish = _dish('סטֵייק');
        repository.stub(_ref, MenuFetched(menu: _menuOf([dish])));
        await controller.open(_ref);

        // Act
        controller.setQuery('סטייק');

        // Assert
        expect(controller.visibleRows.map((row) => row.dish.id), ['d1']);
      });

      test(
        'setQuery matches text found only in the dish description',
        () async {
          // Arrange
          const dish = Dish(
            id: 'd1',
            name: 'Chef special',
            description: 'Served with a side of asparagus',
            price: 10,
            options: <DishOption>[],
          );
          repository.stub(_ref, MenuFetched(menu: _menuOf([dish])));
          await controller.open(_ref);

          // Act
          controller.setQuery('asparagus');

          // Assert
          expect(controller.visibleRows.map((row) => row.dish.id), ['d1']);
        },
      );

      test('setQuery combines with the active verdict filter — both must '
          'match for a dish to show', () async {
        // Arrange: two dishes with the same searchable name, different
        // verdicts.
        final greenFries = _dish('Fries', id: 'green-fries');
        final yellowFries = _dish('Fries', id: 'yellow-fries');
        final menu = _menuOf([greenFries, yellowFries]);
        repository.stub(_ref, MenuFetched(menu: menu));
        classifier.respondWith(
          MenuAnalysed(
            dishes: [
              _verdictFor(greenFries, DishVerdict.orderAsIs),
              _verdictFor(
                yellowFries,
                DishVerdict.modifiable,
                modification: 'x',
              ),
            ],
            unclassified: const <String>[],
            engine: const RulesEngine(
              reason: MenuAnalysisFailureReason.notConfigured,
            ),
            analysedAt: clock.now(),
          ),
        );
        await controller.open(_ref);
        await controller.setFilter(MenuFilter.greenOnly);
        expect(controller.filter, MenuFilter.greenOnly);

        // Act: both dishes match the query, but only one matches the
        // filter too.
        controller.setQuery('fries');

        // Assert
        expect(controller.visibleRows.map((row) => row.dish.id), [
          'green-fries',
        ]);
      });

      test("clearing the query (setQuery('')) restores every row the filter "
          'alone would keep', () async {
        // Arrange
        final steak = _dish('Grilled Steak', id: 'steak');
        final salad = _dish('Greek Salad', id: 'salad');
        repository.stub(_ref, MenuFetched(menu: _menuOf([steak, salad])));
        await controller.open(_ref);
        controller.setQuery('steak');
        expect(controller.visibleRows, hasLength(1));

        // Act
        controller.setQuery('');

        // Assert
        expect(controller.query, '');
        expect(controller.visibleRows.map((row) => row.dish.id).toSet(), {
          'steak',
          'salad',
        });
      });

      test('setQuery notifies listeners', () async {
        // Arrange
        repository.stub(_ref, MenuFetched(menu: _menuOf([_dish('Steak')])));
        await controller.open(_ref);
        var notifyCount = 0;
        controller.addListener(() => notifyCount++);
        expect(notifyCount, 0);

        // Act
        controller.setQuery('steak');

        // Assert
        expect(notifyCount, 1);
      });

      test('visibleCategories lists only categories with a visible row, in '
          'menu order', () async {
        // Arrange: two categories, one of which the query removes
        // entirely.
        final steak = _dish('Steak', id: 'steak');
        final salad = _dish('Salad', id: 'salad');
        final menu = Menu(
          venueRef: _ref,
          currency: 'ILS',
          fetchedAt: DateTime.utc(2026),
          categories: [
            MenuCategory(id: 'c1', name: 'Mains', dishes: [steak]),
            MenuCategory(id: 'c2', name: 'Sides', dishes: [salad]),
          ],
        );
        repository.stub(_ref, MenuFetched(menu: menu));
        await controller.open(_ref);

        // Assert: both categories show with no query.
        expect(controller.visibleCategories, ['Mains', 'Sides']);

        // Act
        controller.setQuery('steak');

        // Assert: only the category with a matching row remains.
        expect(controller.visibleCategories, ['Mains']);
      });

      for (final (kind, id) in <(String, String)>[
        ('pasted', pastedCategoryId),
        ('scanned', scannedCategoryId),
      ]) {
        test('the dishes before the first heading of a $kind menu sit '
            'under no chip (issue #622)', () async {
          // Arrange: the placeholder category, then a real section.
          const ref = VenueRef(source: MenuSource.scan, platformId: 'abc');
          final menu = Menu(
            venueRef: ref,
            currency: 'ILS',
            fetchedAt: DateTime.utc(2026),
            categories: [
              MenuCategory(
                id: id,
                name: 'Placeholder',
                dishes: [_dish('Soup', id: 'soup')],
              ),
              MenuCategory(
                id: '$id-1',
                name: 'Mains',
                dishes: [_dish('Steak', id: 'steak')],
              ),
            ],
          );
          repository.stub(ref, MenuFetched(menu: menu));

          // Act
          await controller.open(ref);

          // Assert: no chip for it, but its dish is listed and the
          // sections after it are still headed.
          expect(controller.unheadedCategory, 'Placeholder');
          expect(controller.visibleCategories, ['Mains']);
          expect(controller.categoryCount, 2);
          expect(
            [for (final row in controller.visibleRows) row.dish.name],
            ['Soup', 'Steak'],
          );
        });
      }

      test('a platform menu, and a paste that opens with a heading, have '
          'no unheaded category (issue #622)', () async {
        // Arrange: a Wolt category that happens to use the paste's id.
        final wolt = Menu(
          venueRef: _ref,
          currency: 'ILS',
          fetchedAt: DateTime.utc(2026),
          categories: [
            MenuCategory(
              id: pastedCategoryId,
              name: 'Mains',
              dishes: [_dish('Steak', id: 'steak')],
            ),
            MenuCategory(
              id: 'c2',
              name: 'Sides',
              dishes: [_dish('Salad', id: 'salad')],
            ),
          ],
        );
        repository.stub(_ref, MenuFetched(menu: wolt));
        await controller.open(_ref);

        // Assert
        expect(controller.unheadedCategory, isNull);
        expect(controller.visibleCategories, ['Mains', 'Sides']);

        // Arrange: a paste whose first line is a heading.
        const ref = VenueRef(source: MenuSource.scan, platformId: 'abc');
        final paste = Menu(
          venueRef: ref,
          currency: 'ILS',
          fetchedAt: DateTime.utc(2026),
          categories: [
            MenuCategory(
              id: '$pastedCategoryId-1',
              name: 'Mains',
              dishes: [_dish('Steak', id: 'steak')],
            ),
          ],
        );
        repository.stub(ref, MenuFetched(menu: paste));

        // Act
        await controller.open(ref);

        // Assert
        expect(controller.unheadedCategory, isNull);
      });
    });
  });

  // Issue #29 adds MenuFilter.yellowOnly and MenuFilter.redOnly. Placed
  // here rather than in a `services/storage` test file (this file's own
  // ownership boundary for this issue) because `MenuController.open`
  // reads exactly this decoding path through its `SettingsStore` — a
  // regression here is a regression in what this controller reads on
  // every launch.
  group('AppSettings filter decoding (issue #29)', () {
    Map<String, Object?> settingsJson(String filter) => <String, Object?>{
      'languageTag': null,
      'filter': filter,
      'estimationConsentGiven': false,
      'lastVenue': null,
    };

    test('every current MenuFilter name, old and new, round-trips through '
        'AppSettings.tryFrom', () {
      for (final filter in MenuFilter.values) {
        // Act
        final decoded = AppSettings.tryFrom(settingsJson(filter.name));

        // Assert
        expect(decoded?.filter, filter, reason: 'for ${filter.name}');
      }
    });
  });

  // Issue #57: the cached analysis records the options it was made with,
  // and a mismatch on open re-analyses. Driven through the real
  // CachedMenuRepository over a FakeMenuCache, so the analysis the second
  // open finds is the one the first open actually persisted.
  group('MenuController options invalidation (issue #57)', () {
    final steak = _dish('Steak');
    final menu = _menuOf([steak]);

    late FakeMenuCache cache;
    late FakePlatformMenuAdapter adapter;
    late CachedMenuRepository repository;
    late FakeMenuClassifier classifier;
    late FakeSettingsStore settings;
    late MenuController controller;

    setUp(() {
      cache = FakeMenuCache();
      adapter = FakePlatformMenuAdapter()..queueFetched(menu);
      repository = CachedMenuRepository(
        adapters: [adapter],
        cache: cache,
        // Same instant as the menu's fetchedAt, so the second open is a
        // fresh cache hit and the menu itself is not refetched.
        clock: FakeClock(DateTime.utc(2026)),
      );
      classifier = FakeMenuClassifier()
        ..derivedEngine = const ModelEngine(
          model: 'served-model',
          version: '0.4',
        );
      settings = FakeSettingsStore();
      controller = MenuController(
        repository,
        classifier,
        settings,
        FakeNotesStore(),
      );
    });

    test('open passes the default limit and no dietary constraint, the '
        'settings that once changed them being gone', () async {
      // Act
      await controller.open(_ref);

      // Assert
      final options = classifier.calls.single.$2;
      expect(options.netCarbLimitGrams, equals(defaultNetCarbLimitGrams));
      expect(options.dietaryConstraints, isEmpty);
      expect(options.estimationConsentGiven, isTrue);
    });

    test('unchanged options reuse the cached analysis on the next open, '
        'spending no classifier call', () async {
      // Arrange
      await controller.open(_ref);
      final first = controller.analysis;

      // Act
      final reopened = MenuController(
        repository,
        classifier,
        settings,
        FakeNotesStore(),
      );
      await reopened.open(_ref);

      // Assert
      expect(classifier.calls, hasLength(1));
      expect(reopened.analysis, equals(first));
      expect(
        (reopened.analysis! as MenuAnalysed).options,
        equals(const AnalysisOptionsSnapshot(netCarbLimitGrams: 6)),
      );
    });

    test('a rules-engine result is never reused: the heuristic is free and '
        'the server may be reachable now', () async {
      // Arrange
      classifier.derivedEngine = const RulesEngine(
        reason: MenuAnalysisFailureReason.offline,
      );
      await controller.open(_ref);

      // Act
      await controller.open(_ref);

      // Assert
      expect(classifier.calls, hasLength(2));
    });

    test('a cached Keton result is still shown once consent is withdrawn, '
        'and nothing is classified for it (issue #641)', () async {
      // Arrange
      await controller.open(_ref);
      final first = controller.analysis;
      // D16 (issue #167) flipped AppSettings's default to true; state the
      // withdrawal explicitly rather than relying on the default.
      await settings.write(const AppSettings(estimationConsentGiven: false));

      // Act
      await controller.open(_ref);

      // Assert: the stored result, and no second classify call.
      expect(classifier.calls, hasLength(1));
      expect(controller.analysis, equals(first));
    });
  });

  group('MenuController reuse checks against the cached entry', () {
    final steak = _dish('Steak');
    final menu = _menuOf([steak]);

    /// A Keton analysis of [menu] recording [options], as a cache would
    /// hold it. Defaults to the current [MenuAnalysed.currentSchemaVersion]
    /// so tests that assert cache reuse read as intended (the reuse gate
    /// checks the version too since issue #213).
    MenuAnalysed ketonAnalysis({
      AnalysisOptionsSnapshot? options,
      int schemaVersion = MenuAnalysed.currentSchemaVersion,
    }) => MenuAnalysed(
      dishes: [_verdictFor(steak, DishVerdict.orderAsIs)],
      unclassified: const <String>[],
      engine: const ModelEngine(model: 'served-model', version: '0.4'),
      analysedAt: DateTime.utc(2026),
      options: options,
      schemaVersion: schemaVersion,
    );

    late FakeMenuRepository repository;
    late FakeMenuClassifier classifier;
    late FakeSettingsStore settings;
    late MenuController controller;

    setUp(() {
      repository = FakeMenuRepository()
        ..stub(_ref, MenuFetched(menu: menu, fromCache: true));
      classifier = FakeMenuClassifier();
      settings = FakeSettingsStore();
      controller = MenuController(
        repository,
        classifier,
        settings,
        FakeNotesStore(),
      );
    });

    test('an analysis cached before issue #57, with no options, is reused '
        'at the default limit it was made under', () async {
      // Arrange
      final legacy = ketonAnalysis();
      repository.seedCache(CachedMenu(menu: menu, analysis: legacy));

      // Act
      await controller.open(_ref);

      // Assert
      expect(classifier.calls, isEmpty);
      expect(controller.analysis, equals(legacy));
    });

    test('a dish nobody is sure was read right is not green in a reused '
        'analysis (D107)', () async {
      // Arrange
      final unsure = _menuOf([
        Dish(
          id: steak.id,
          name: steak.name,
          description: steak.description,
          price: steak.price,
          options: steak.options,
          unsure: true,
        ),
      ]);
      repository
        ..stub(_ref, MenuFetched(menu: unsure, fromCache: true))
        ..seedCache(CachedMenu(menu: unsure, analysis: ketonAnalysis()));

      // Act
      await controller.open(_ref);

      // Assert
      expect(classifier.calls, isEmpty);
      final shown = controller.analysis! as MenuAnalysed;
      expect(shown.dishes, isEmpty);
      expect(shown.unclassified, [steak.name]);
    });

    test('a reused analysis is told at once, under settling, before the '
        'visit is recorded, and never under a classifying phase (issue '
        '#626)', () async {
      // Arrange
      repository.seedCache(CachedMenu(menu: menu, analysis: ketonAnalysis()));
      final seen = <(LoadPhase, bool)>[];
      controller.addListener(
        () => seen.add((controller.phase, controller.analysis != null)),
      );

      // Act
      await controller.open(_ref);

      // Assert
      expect(classifier.calls, isEmpty);
      expect(seen, [
        (LoadPhase.fetching, false),
        (LoadPhase.settling, true),
        (LoadPhase.idle, true),
      ]);
    });

    test('a cached entry whose analysis could not be read — one a '
        'language model made before D32 — opens its menu and classifies '
        'it again (#557)', () async {
      // Arrange: the cache reads such an entry as its menu alone.
      repository.seedCache(CachedMenu(menu: menu));

      // Act
      await controller.open(_ref);

      // Assert
      expect(classifier.calls, hasLength(1));
      expect(controller.analysis, isA<MenuAnalysed>());
    });

    for (final (name, recorded) in <(String, AnalysisOptionsSnapshot)>[
      ('another limit', const AnalysisOptionsSnapshot(netCarbLimitGrams: 9)),
      (
        'a dietary toggle',
        const AnalysisOptionsSnapshot(
          netCarbLimitGrams: 6,
          dietaryConstraints: [dairyFreeConstraint],
        ),
      ),
    ]) {
      test('an analysis an older build cached under $name is re-analysed '
          'under the defaults', () async {
        // Arrange
        repository.seedCache(
          CachedMenu(
            menu: menu,
            analysis: ketonAnalysis(options: recorded),
          ),
        );

        // Act
        await controller.open(_ref);

        // Assert
        expect(classifier.calls, hasLength(1));
        expect(
          classifier.calls.single.$2.snapshot,
          equals(const ClassificationOptions().snapshot),
        );
      });
    }

    test('an analysis of different dish text is re-analysed even when its '
        'options match', () async {
      // Arrange: the cache holds an analysis of an older menu.
      repository.seedCache(
        CachedMenu(
          menu: _menuOf([_dish('Pasta', id: 'old')]),
          analysis: ketonAnalysis(
            options: const AnalysisOptionsSnapshot(netCarbLimitGrams: 6),
          ),
        ),
      );

      // Act
      await controller.open(_ref);

      // Assert
      expect(classifier.calls, hasLength(1));
    });

    test('a cached failed analysis is never reused', () async {
      // Arrange
      repository.seedCache(
        CachedMenu(
          menu: menu,
          analysis: const MenuAnalysisFailed(
            reason: MenuAnalysisFailureReason.timeout,
          ),
        ),
      );

      // Act
      await controller.open(_ref);

      // Assert
      expect(classifier.calls, hasLength(1));
    });
  });

  // Issue #89: a scan is read and classified once, by the vision engine,
  // and handed to the menu screen through the cache — the Scan tab stores
  // the transcription and saves its analysis, then opens its ref. The
  // menu screen must reuse that analysis, never re-classify the pages'
  // transcription through the text path, until the reuse check itself
  // says otherwise.
  group('MenuController over a scanned menu (issue #89)', () {
    late CachedMenuRepository repository;
    late FakeMenuClassifier classifier;
    late FakeSettingsStore settings;
    late ScannedMenuRead read;

    setUp(() async {
      final clock = FakeClock(DateTime.utc(2026, 9, 29));
      repository = CachedMenuRepository(
        adapters: const [],
        cache: FakeMenuCache(),
        clock: clock,
      );
      classifier = FakeMenuClassifier();
      settings = FakeSettingsStore();
      read = _scannedRead(clock.now());
      // The Scan tab's hand-off (issue #82).
      await repository.store(read.menu);
      await repository.saveAnalysis(read.menu.venueRef, read.analysis);
    });

    test('open reuses the vision analysis and never re-classifies', () async {
      // Arrange
      final controller = MenuController(
        repository,
        classifier,
        settings,
        FakeNotesStore(),
      );

      // Act
      await controller.open(read.menu.venueRef);

      // Assert
      expect(classifier.calls, isEmpty);
      expect(controller.menu, read.menu);
      expect(controller.analysis, read.analysis);
    });

    test('once consent is withdrawn, the stored vision analysis is still '
        'shown and nothing is sent (issue #641)', () async {
      // Arrange
      await settings.write(const AppSettings(estimationConsentGiven: false));
      final server = FakeMenuClassifier();
      final controller = MenuController(
        repository,
        RoutingMenuClassifier(
          server,
          HeuristicMenuClassifier(clock: FakeClock(DateTime.utc(2026))),
          FakeConnectivity(),
        ),
        settings,
        FakeNotesStore(),
      );

      // Act
      await controller.open(read.menu.venueRef);

      // Assert
      expect(server.calls, isEmpty);
      expect(controller.analysis, read.analysis);
    });

    test('with consent withdrawn and no stored analysis, the text router '
        'judges the transcription with the rule engine, never the '
        'model', () async {
      // Arrange: the transcription is kept, its analysis is not.
      await repository.saveAnalysis(
        read.menu.venueRef,
        const MenuAnalysisFailed(reason: MenuAnalysisFailureReason.timeout),
      );
      await settings.write(const AppSettings(estimationConsentGiven: false));
      final server = FakeMenuClassifier();
      final controller = MenuController(
        repository,
        RoutingMenuClassifier(
          server,
          HeuristicMenuClassifier(clock: FakeClock(DateTime.utc(2026))),
          FakeConnectivity(),
        ),
        settings,
        FakeNotesStore(),
      );

      // Act
      await controller.open(read.menu.venueRef);

      // Assert: every transcribed dish judged by the rules, none by the
      // model.
      expect(server.calls, isEmpty);
      final analysis = controller.analysis! as MenuAnalysed;
      expect(
        analysis.engine,
        const RulesEngine(reason: MenuAnalysisFailureReason.consentWithheld),
      );
      expect(
        analysis.dishes.map((dish) => dish.dishId),
        read.menu.allDishes.map((dish) => dish.id),
      );
      final carbonara = analysis.dishes.firstWhere(
        (dish) => dish.name == 'Spaghetti Carbonara',
      );
      expect(carbonara.verdict, DishVerdict.nonKeto);
    });
  });

  // ── Scanned pages (issue #300) ───────────────────────────────────────────

  group('MenuController scanned pages (issue #300)', () {
    const scanRef = VenueRef(source: MenuSource.scan, platformId: 'scan-1');
    late FakeMenuRepository repository;
    late FakeMenuClassifier classifier;
    late MenuController controller;

    setUp(() {
      repository = FakeMenuRepository();
      classifier = FakeMenuClassifier();
      controller = MenuController(
        repository,
        classifier,
        FakeSettingsStore(),
        FakeNotesStore(),
      );
    });

    /// A dish named [name] with id [id], printed on [page].
    Dish pagedDish(String name, String id, int? page) => Dish(
      id: id,
      name: name,
      description: _hebrewDescription,
      price: 0,
      options: const <DishOption>[],
      page: page,
    );

    /// A menu for [ref] holding [dishes] under one category.
    Menu menuFor(VenueRef ref, List<Dish> dishes) => Menu(
      venueRef: ref,
      currency: 'ILS',
      fetchedAt: DateTime.utc(2026),
      categories: <MenuCategory>[
        MenuCategory(id: 'c1', name: 'Scanned menu', dishes: dishes),
      ],
    );

    final salad = pagedDish('Salad', 's', 2);
    final mystery = pagedDish('Mystery', 'm', null);
    final steak = pagedDish('Steak', 't', 1);
    final pasta = pagedDish('Pasta', 'p', 1);

    /// Opens a scan of [salad, mystery, steak, pasta] (pages 2, null, 1,
    /// 1), with steak green, pasta red and the rest yellow.
    Future<void> openFourDishScan() async {
      repository.stub(
        scanRef,
        MenuFetched(menu: menuFor(scanRef, [salad, mystery, steak, pasta])),
      );
      classifier.respondWith(
        MenuAnalysed(
          dishes: [
            _verdictFor(salad, DishVerdict.modifiable, modification: 'm'),
            _verdictFor(mystery, DishVerdict.modifiable, modification: 'm'),
            _verdictFor(steak, DishVerdict.orderAsIs),
            _verdictFor(pasta, DishVerdict.nonKeto),
          ],
          unclassified: const <String>[],
          engine: const ModelEngine(model: 'keton', version: '0.4'),
          analysedAt: DateTime.utc(2026),
        ),
      );
      await controller.open(scanRef);
    }

    List<String> visibleNames() =>
        controller.visibleRows.map((row) => row.dish.name).toList();

    test('attributedPages lists distinct pages ascending and '
        'hasUnattributedDishes sees the null page', () async {
      // Act
      await openFourDishScan();

      // Assert
      expect(controller.attributedPages, [1, 2]);
      expect(controller.hasUnattributedDishes, isTrue);
      expect(controller.pageFilter, isNull);
    });

    test('visibleRows groups rows by page with the unknown page last, '
        'keeping menu order within a page', () async {
      // Act
      await openFourDishScan();

      // Assert
      expect(visibleNames(), ['Steak', 'Pasta', 'Salad', 'Mystery']);
      expect(controller.visibleRows.map((row) => row.dish.page), [
        1,
        1,
        2,
        null,
      ]);
    });

    test('setPageFilter keeps one page, the unknown page, or every '
        'page', () async {
      // Arrange
      await openFourDishScan();

      // Act / Assert
      controller.setPageFilter(1);
      expect(visibleNames(), ['Steak', 'Pasta']);

      controller.setPageFilter(scanPageUnknown);
      expect(visibleNames(), ['Mystery']);

      controller.setPageFilter(null);
      expect(visibleNames(), ['Steak', 'Pasta', 'Salad', 'Mystery']);
    });

    test('the page filter combines with a verdict filter', () async {
      // Arrange
      await openFourDishScan();

      // Act
      await controller.setFilter(MenuFilter.yellowOnly);
      controller.setPageFilter(2);

      // Assert
      expect(visibleNames(), ['Salad']);

      // Act: page 1 holds no yellow dish.
      controller.setPageFilter(1);

      // Assert
      expect(visibleNames(), isEmpty);
    });

    test('the page filter combines with a search query', () async {
      // Arrange
      await openFourDishScan();

      // Act
      controller
        ..setQuery('pa')
        ..setPageFilter(1);

      // Assert: "Pasta" is on page 1; nothing else on it matches "pa".
      expect(visibleNames(), ['Pasta']);

      // Act
      controller.setPageFilter(2);

      // Assert
      expect(visibleNames(), isEmpty);
    });

    test('a Wolt menu has no attributed pages and ignores a page '
        'filter', () async {
      // Arrange: pages set on a platform menu are not a scan's pages.
      final dishes = [salad, mystery, steak, pasta];
      repository.stub(_ref, MenuFetched(menu: menuFor(_ref, dishes)));
      await controller.open(_ref);
      final before = visibleNames();

      // Act
      controller.setPageFilter(1);

      // Assert
      expect(controller.attributedPages, isEmpty);
      expect(controller.hasUnattributedDishes, isFalse);
      expect(before, ['Salad', 'Mystery', 'Steak', 'Pasta']);
      expect(visibleNames(), before);
    });

    test('a one-page scan keeps menu order exactly', () async {
      // Arrange
      final dishes = [
        pagedDish('B', 'b', 1),
        pagedDish('A', 'a', 1),
        pagedDish('C', 'c', 1),
      ];
      repository.stub(scanRef, MenuFetched(menu: menuFor(scanRef, dishes)));

      // Act
      await controller.open(scanRef);

      // Assert
      expect(controller.attributedPages, [1]);
      expect(controller.hasUnattributedDishes, isFalse);
      expect(visibleNames(), ['B', 'A', 'C']);
    });

    test('a scan with no pages keeps menu order and offers no '
        'pages', () async {
      // Arrange
      final dishes = [pagedDish('B', 'b', null), pagedDish('A', 'a', null)];
      repository.stub(scanRef, MenuFetched(menu: menuFor(scanRef, dishes)));

      // Act
      await controller.open(scanRef);

      // Assert
      expect(controller.attributedPages, isEmpty);
      expect(controller.hasUnattributedDishes, isFalse);
      expect(visibleNames(), ['B', 'A']);
    });

    test('open of another ref resets pageFilter to null', () async {
      // Arrange
      await openFourDishScan();
      controller.setPageFilter(2);
      const otherRef = VenueRef(source: MenuSource.scan, platformId: 's2');
      repository.stub(
        otherRef,
        MenuFetched(menu: menuFor(otherRef, [steak, salad])),
      );

      // Act
      await controller.open(otherRef);

      // Assert
      expect(controller.pageFilter, isNull);
      expect(visibleNames(), ['Steak', 'Salad']);
    });

    test('setPageFilter notifies once per change and never on a '
        'no-op', () async {
      // Arrange
      await openFourDishScan();
      var notifications = 0;
      controller
        ..addListener(() => notifications++)
        // Act / Assert
        ..setPageFilter(null);
      expect(notifications, 0);

      controller.setPageFilter(1);
      expect(notifications, 1);

      controller.setPageFilter(1);
      expect(notifications, 1);

      controller.setPageFilter(scanPageUnknown);
      expect(notifications, 2);
      expect(controller.pageFilter, scanPageUnknown);
    });
  });

  // ── Visit history and menu upload (issue #312) ─────────────────────────

  group('MenuController visit history and menu upload (issue #312)', () {
    final steak = _dish('Steak');
    final salad = _dish('Salad', id: 'd2');

    late FakeMenuRepository repository;
    late FakeMenuClassifier classifier;
    late FakeSettingsStore settings;
    late FakeClock historyClock;
    late FakeVisitHistoryStore history;
    late FakeMenuStoreClient store;

    /// A controller over this group's fakes; a new one per open mirrors
    /// the app, which builds one per venue route.
    MenuController newController() => MenuController(
      repository,
      classifier,
      settings,
      FakeNotesStore(),
      history,
      store,
    );

    /// Opens [_storableRef] on a fresh controller, waits for its upload, and
    /// returns the controller.
    Future<MenuController> openOnce({VenueOpenHint? hint}) async {
      final controller = newController();
      await controller.open(_storableRef, hint: hint);
      await controller.lastUpload;
      return controller;
    }

    /// An entry for [_storableRef], last opened at [lastOpenedAt], put on
    /// the map at [_place] when [placed] (issue #651).
    VisitEntry visit({
      required DateTime lastOpenedAt,
      String? name,
      String? city,
      bool placed = false,
    }) => VisitEntry(
      ref: _storableRef,
      name: name,
      city: city,
      firstOpenedAt: DateTime.utc(2025),
      lastOpenedAt: lastOpenedAt,
      openCount: 1,
      place: placed ? _place : null,
      placeShared: placed,
    );

    /// Seeds the cache with a Keton analysis of [menu] made at [analysedAt]
    /// under the default settings, so the next open reuses it.
    void seedReusable(Menu menu, {required DateTime analysedAt}) {
      repository.seedCache(
        CachedMenu(
          menu: menu,
          analysis: MenuAnalysed(
            dishes: [
              for (final dish in menu.allDishes)
                _verdictFor(dish, DishVerdict.orderAsIs),
            ],
            unclassified: const <String>[],
            engine: const ModelEngine(model: 'cached-model', version: '0.4'),
            analysedAt: analysedAt,
            options: ClassificationOptions.fromSettings(const AppSettings())
                .snapshot,
            schemaVersion: MenuAnalysed.currentSchemaVersion,
          ),
        ),
      );
    }

    setUp(() {
      repository = FakeMenuRepository();
      classifier = FakeMenuClassifier();
      settings = FakeSettingsStore();
      historyClock = FakeClock(DateTime.utc(2026, 3));
      history = FakeVisitHistoryStore(historyClock);
      store = FakeMenuStoreClient();
    });

    test('a successful open records exactly one visit, with the dish '
        'count, the score and the verdict counts', () async {
      // Arrange
      final menu = _menuOf([steak, salad], ref: _storableRef);
      repository.stub(_storableRef, MenuFetched(menu: menu));
      classifier.respondWith(
        MenuAnalysed(
          dishes: [
            _verdictFor(steak, DishVerdict.orderAsIs),
            _verdictFor(salad, DishVerdict.modifiable, modification: 'No'),
          ],
          unclassified: const <String>[],
          engine: const ModelEngine(model: 'test-model', version: '0.4'),
          analysedAt: DateTime.utc(2026),
        ),
      );

      // Act
      final controller = await openOnce();

      // Assert
      final call = history.recordCalls.single;
      expect(call.ref, _storableRef);
      expect(call.dishCount, 2);
      expect(call.greenCount, 1);
      expect(call.yellowCount, 1);
      expect(call.redCount, 0);
      expect(call.score, controller.ketoScoreOutOfTen);
      expect(call.score, isNotNull);
      expect((await history.read(_storableRef))!.openCount, 1);
    });

    test('a failed analysis records the visit with its dish count but no '
        'score or counts', () async {
      // Arrange
      repository.stub(
        _storableRef,
        MenuFetched(menu: _menuOf([steak], ref: _storableRef)),
      );
      classifier.respondWith(
        const MenuAnalysisFailed(
          reason: MenuAnalysisFailureReason.noDishesFound,
        ),
      );

      // Act
      await openOnce();

      // Assert
      final call = history.recordCalls.single;
      expect(call.dishCount, 1);
      expect(call.score, isNull);
      expect(call.greenCount, isNull);
      expect(call.redCount, isNull);
      expect(call.yellowCount, isNull);
    });

    test('a failed fetch records nothing and uploads nothing', () async {
      // Arrange
      repository.stub(
        _storableRef,
        const MenuFetchFailed(reason: MenuFetchFailureReason.notFound),
      );

      // Act
      await openOnce(hint: const VenueOpenHint(name: 'Vitrina'));

      // Assert
      expect(history.recordCalls, isEmpty);
      expect(store.uploads, isEmpty);
    });

    test('refresh records nothing', () async {
      // Arrange
      repository.stub(
        _storableRef,
        MenuFetched(menu: _menuOf([steak], ref: _storableRef)),
      );
      final controller = await openOnce();

      // Act
      await controller.refresh();

      // Assert
      expect(history.recordCalls, hasLength(1));
    });

    test('the name the menu carries wins over the hint, and the city comes '
        'from the hint', () async {
      // Arrange
      final named = Menu(
        venueRef: _storableRef,
        venueName: 'Sunny Diner',
        currency: 'ILS',
        fetchedAt: DateTime.utc(2026),
        categories: <MenuCategory>[
          MenuCategory(id: 'c1', name: 'Mains', dishes: [steak]),
        ],
      );
      repository.stub(_storableRef, MenuFetched(menu: named));

      // Act
      final controller = await openOnce(
        hint: const VenueOpenHint(name: 'Vitrina', city: 'Tel Aviv'),
      );

      // Assert
      expect(history.recordCalls.single.name, 'Sunny Diner');
      expect(history.recordCalls.single.city, 'Tel Aviv');
      expect(controller.historyName, 'Sunny Diner');
      expect(controller.historyCity, 'Tel Aviv');
    });

    test('with no name on the menu the hint names the visit, and a later '
        'hint-less open keeps that name', () async {
      // Arrange
      repository.stub(
        _storableRef,
        MenuFetched(menu: _menuOf([steak], ref: _storableRef)),
      );
      await openOnce(
        hint: const VenueOpenHint(name: 'Vitrina', city: 'Tel Aviv'),
      );
      // Past the window inside which a reopening is the same visit (#591).
      historyClock.advance(sameVisitWindow);

      // Act
      final reopened = await openOnce();

      // Assert
      expect(history.recordCalls.first.name, 'Vitrina');
      expect(history.recordCalls.last.name, isNull);
      final entry = (await history.read(_storableRef))!;
      expect(entry.name, 'Vitrina');
      expect(entry.city, 'Tel Aviv');
      expect(entry.openCount, 2);
      expect(reopened.historyName, 'Vitrina');
      expect(reopened.historyCity, 'Tel Aviv');
    });

    group("a map restaurant's menu named by the store (issue #738)", () {
      const pin = VenueRef(
        source: MenuSource.scan,
        platformId: 'place/osm:node/42',
      );

      /// Stubs [pin]'s menu as the store answers it: no name of its own,
      /// the restaurant's beside it.
      void stubStored() => repository.stub(
        pin,
        MenuFetched(
          menu: _menuOf([steak], ref: pin),
          storedName: 'Grill',
        ),
      );

      test('on a device that never opened it, with no hint (a shared '
          "link), the store's name names the visit", () async {
        // Arrange
        stubStored();
        final controller = newController();

        // Act
        await controller.open(pin);

        // Assert
        expect(history.recordCalls.single.name, 'Grill');
        expect(controller.historyName, 'Grill');
        expect((await history.read(pin))!.name, 'Grill');
      });

      test("the opener's name outranks the store's", () async {
        // Arrange
        stubStored();
        final controller = newController();

        // Act
        await controller.open(pin, hint: const VenueOpenHint(name: 'Vitrina'));

        // Assert
        expect(history.recordCalls.single.name, 'Vitrina');
        expect(controller.historyName, 'Vitrina');
      });

      test('a name the visit already has, a rename, outranks the '
          "store's", () async {
        // Arrange
        history.seed(
          VisitEntry(
            ref: pin,
            name: 'Our place',
            firstOpenedAt: DateTime.utc(2025),
            lastOpenedAt: DateTime.utc(2025),
            openCount: 1,
          ),
        );
        stubStored();
        final controller = newController();

        // Act
        await controller.open(pin);

        // Assert: nothing written over it.
        expect(history.recordCalls.single.name, isNull);
        expect(controller.historyName, 'Our place');
        expect((await history.read(pin))!.name, 'Our place');
      });
    });

    test('historyName and historyCity are read before classification '
        'completes, and listeners hear of them', () async {
      // Arrange
      history.seed(
        visit(lastOpenedAt: DateTime.utc(2026), name: 'Vitrina', city: 'Haifa'),
      );
      repository.stub(
        _storableRef,
        MenuFetched(menu: _menuOf([steak], ref: _storableRef)),
      );
      final gate = Completer<void>();
      classifier.gate = gate.future;
      final controller = newController();
      final seen = <String?>[];
      controller.addListener(() => seen.add(controller.historyName));

      // Act
      final opening = controller.open(_storableRef);
      await pumpEventQueue();

      // Assert
      expect(controller.phase.isClassifying, isTrue);
      expect(controller.historyName, 'Vitrina');
      expect(controller.historyCity, 'Haifa');
      expect(seen, contains('Vitrina'));
      gate.complete();
      await opening;
    });

    test('a menu never put on the map is not uploaded, though its visit is '
        'recorded (issue #651)', () async {
      // Arrange: a Keton analysis, which used to make any first open news.
      repository.stub(
        _storableRef,
        MenuFetched(menu: _menuOf([steak], ref: _storableRef)),
      );
      classifier.derivedEngine = const ModelEngine(
        model: 'test-model',
        version: '0.4',
      );

      // Act
      await openOnce(
        hint: const VenueOpenHint(name: 'Vitrina', city: 'Tel Aviv'),
      );

      // Assert
      expect(store.uploads, isEmpty);
      expect(history.recordCalls, hasLength(1));
    });

    test('a menu named after a place but kept private is not uploaded '
        '(issue #651)', () async {
      // Arrange
      history.seed(
        VisitEntry(
          ref: _storableRef,
          firstOpenedAt: DateTime.utc(2025),
          lastOpenedAt: DateTime.utc(2026, 2),
          openCount: 1,
          place: _place,
        ),
      );
      repository.stub(
        _storableRef,
        MenuFetched(menu: _menuOf([steak], ref: _storableRef)),
      );
      classifier.derivedEngine = const ModelEngine(
        model: 'test-model',
        version: '0.4',
      );

      // Act
      final controller = await openOnce();

      // Assert
      expect(controller.place, _place);
      expect(controller.placeShared, isFalse);
      expect(store.uploads, isEmpty);
    });

    test('a Keton analysis rides along without the user options', () async {
      // Arrange
      history.seed(visit(lastOpenedAt: DateTime.utc(2026, 2), placed: true));
      repository.stub(
        _storableRef,
        MenuFetched(menu: _menuOf([steak], ref: _storableRef)),
      );
      classifier.derivedEngine = const ModelEngine(
        model: 'test-model',
        version: '0.4',
      );

      // Act
      final controller = await openOnce();

      // Assert
      final upload = store.uploads.single;
      expect(upload.analysis, controller.analysis);
      final body = upload.toJson();
      final analysis = body['analysis']! as Map<String, Object?>;
      expect(analysis.containsKey('options'), isFalse);
      expect(analysis['dishes'], isNotEmpty);
    });

    test('a shared place whose Keton analysis was made in this open is '
        'uploaded at the place, named after it (issue #651)', () async {
      // Arrange: the user's own label differs from the place's name.
      history.seed(
        visit(
          lastOpenedAt: DateTime.utc(2026, 2),
          name: 'My bistro',
          placed: true,
        ),
      );
      repository.stub(
        _storableRef,
        MenuFetched(menu: _menuOf([steak], ref: _storableRef)),
      );
      classifier.derivedEngine = const ModelEngine(
        model: 'test-model',
        version: '0.4',
      );

      // Act
      await openOnce();

      // Assert
      expect(classifier.calls, hasLength(1));
      final upload = store.uploads.single;
      expect(upload.venueName, _place.name);
      expect(upload.city, _place.city);
      expect(upload.place, _place);
      expect(upload.analysis, isNotNull);
      expect(upload.toJson()['platform_id'], 'place/osm:node/42');
    });

    test('a known venue whose rules analysis was made in this open is not '
        'uploaded: a rules result is never reused', () async {
      // Arrange: the fake classifier's default result is a rules one.
      history.seed(visit(lastOpenedAt: DateTime.utc(2026, 2), name: 'Vitrina'));
      repository.stub(
        _storableRef,
        MenuFetched(menu: _menuOf([steak], ref: _storableRef)),
      );

      // Act
      await openOnce();

      // Assert
      expect(classifier.calls, hasLength(1));
      expect(store.uploads, isEmpty);
    });

    test('a shared place only the rules judged is never uploaded on open: '
        'a rules result is not news (issue #651)', () async {
      // Arrange: the fake classifier's default result is a rules one.
      history.seed(visit(lastOpenedAt: DateTime.utc(2026, 2), placed: true));
      repository.stub(
        _storableRef,
        MenuFetched(menu: _menuOf([steak], ref: _storableRef)),
      );

      // Act
      await openOnce();
      historyClock.advance(const Duration(minutes: 5));
      await openOnce();

      // Assert
      expect(classifier.calls, hasLength(2));
      expect(store.uploads, isEmpty);
      expect(history.recordCalls, hasLength(2));
    });

    test('a known venue reusing an analysis older than its last visit is '
        'not uploaded', () async {
      // Arrange
      final menu = _menuOf([steak], ref: _storableRef);
      repository.stub(_storableRef, MenuFetched(menu: menu));
      seedReusable(menu, analysedAt: DateTime.utc(2026));
      history.seed(visit(lastOpenedAt: DateTime.utc(2026, 2)));

      // Act
      await openOnce();

      // Assert
      expect(classifier.calls, isEmpty);
      expect(store.uploads, isEmpty);
      expect(history.recordCalls, hasLength(1));
    });

    test('a known venue reusing an analysis newer than its last visit is '
        'uploaded with that analysis', () async {
      // Arrange
      final menu = _menuOf([steak], ref: _storableRef);
      repository.stub(_storableRef, MenuFetched(menu: menu));
      seedReusable(menu, analysedAt: DateTime.utc(2026, 2));
      history.seed(visit(lastOpenedAt: DateTime.utc(2026), placed: true));

      // Act
      final controller = await openOnce();

      // Assert
      expect(classifier.calls, isEmpty);
      expect(store.uploads.single.analysis, controller.analysis);
    });

    test('a Wolt or 10bis menu is never uploaded, though the visit is '
        'recorded (D39)', () async {
      // Arrange
      const tenbis = VenueRef(source: MenuSource.tenbis, platformId: '4242');
      repository
        ..stub(_ref, MenuFetched(menu: _menuOf([steak])))
        ..stub(tenbis, MenuFetched(menu: _menuOf([steak], ref: tenbis)));

      // Act
      for (final ref in [_ref, tenbis]) {
        final controller = newController();
        await controller.open(ref);
        await controller.lastUpload;
      }

      // Assert
      expect(store.uploads, isEmpty);
      expect(history.recordCalls, hasLength(2));
    });

    test('with AI-analysis consent off nothing is uploaded, though the '
        'visit is recorded', () async {
      // Arrange
      await settings.write(const AppSettings(estimationConsentGiven: false));
      repository.stub(
        _storableRef,
        MenuFetched(menu: _menuOf([steak], ref: _storableRef)),
      );

      // Act
      await openOnce(hint: const VenueOpenHint(name: 'Vitrina'));

      // Assert
      expect(store.uploads, isEmpty);
      expect(history.recordCalls, hasLength(1));
    });

    test('an unconfigured store is never asked to upload', () async {
      // Arrange
      store.isConfigured = false;
      repository.stub(
        _storableRef,
        MenuFetched(menu: _menuOf([steak], ref: _storableRef)),
      );

      // Act
      await openOnce();

      // Assert
      expect(store.uploads, isEmpty);
    });

    /// An analysis of [menu] by [engine] under the default settings, made
    /// at [analysedAt], as Komeet's backend answers with one (D25).
    MenuAnalysed arrivedAnalysis(
      Menu menu, {
      AnalysisEngine engine = const ModelEngine(
        model: 'server-model',
        version: '0.4',
      ),
      DateTime? analysedAt,
    }) => MenuAnalysed(
      dishes: [
        for (final dish in menu.allDishes)
          _verdictFor(dish, DishVerdict.orderAsIs),
      ],
      unclassified: const <String>[],
      engine: engine,
      analysedAt: analysedAt ?? DateTime.utc(2026, 3),
      options: ClassificationOptions.fromSettings(const AppSettings()).snapshot,
      schemaVersion: MenuAnalysed.currentSchemaVersion,
    );

    /// Stubs [_storableRef] to fetch [menu] with [analysis] riding on the
    /// fetch, cached beside it as the real repository does.
    void stubArrived(Menu menu, MenuAnalysed analysis) {
      repository
        ..stub(_storableRef, MenuFetched(menu: menu, analysis: analysis))
        ..seedCache(CachedMenu(menu: menu, analysis: analysis));
    }

    test('a new venue whose model analysis arrived with the fetch is shown '
        'without classifying and is not uploaded: the backend stored it '
        '(issue #331)', () async {
      // Arrange
      final menu = _menuOf([steak], ref: _storableRef);
      final analysis = arrivedAnalysis(menu);
      stubArrived(menu, analysis);

      // Act
      final controller = await openOnce(
        hint: const VenueOpenHint(name: 'Vitrina', city: 'Tel Aviv'),
      );

      // Assert
      expect(controller.analysis, analysis);
      expect(classifier.calls, isEmpty);
      expect(store.uploads, isEmpty);
      expect(history.recordCalls, hasLength(1));
    });

    test('a known venue whose fresh analysis arrived with the fetch is not '
        'uploaded either (issue #331)', () async {
      // Arrange: the analysis is newer than the last visit.
      history.seed(visit(lastOpenedAt: DateTime.utc(2026)));
      final menu = _menuOf([steak], ref: _storableRef);
      stubArrived(
        menu,
        arrivedAnalysis(menu, analysedAt: DateTime.utc(2026, 2)),
      );

      // Act
      await openOnce();

      // Assert
      expect(classifier.calls, isEmpty);
      expect(store.uploads, isEmpty);
    });

    test('a rules analysis that arrived with the fetch is shown at once, '
        'with no second model request and no upload (issue #483)', () async {
      // Arrange: the server's model timed out, so it answered with rules.
      final menu = _menuOf([steak], ref: _storableRef);
      final analysis = arrivedAnalysis(
        menu,
        engine: const RulesEngine(reason: MenuAnalysisFailureReason.timeout),
      );
      stubArrived(menu, analysis);

      // Act
      final controller = await openOnce();

      // Assert
      expect(controller.analysis, analysis);
      expect(classifier.calls, isEmpty);
      expect(store.uploads, isEmpty);
    });

    test('Retry on an arrived rules analysis still re-analyses '
        '(issue #483)', () async {
      // Arrange
      final menu = _menuOf([steak], ref: _storableRef);
      stubArrived(
        menu,
        arrivedAnalysis(
          menu,
          engine: const RulesEngine(
            reason: MenuAnalysisFailureReason.rateLimited,
          ),
        ),
      );
      final controller = await openOnce();

      // Act
      await controller.reanalyse();

      // Assert
      expect(classifier.calls, hasLength(1));
    });

    test(
      'a fetch with no analysis still classifies once (issue #483)',
      () async {
        // Arrange
        repository.stub(
          _storableRef,
          MenuFetched(menu: _menuOf([steak], ref: _storableRef)),
        );

        // Act
        await openOnce();

        // Assert
        expect(classifier.calls, hasLength(1));
      },
    );

    test('a refresh whose refetch carried a reusable analysis shows it '
        'without classifying again (issue #331)', () async {
      // Arrange: opened once, then the menu changed upstream.
      repository.stub(
        _storableRef,
        MenuFetched(menu: _menuOf([steak], ref: _storableRef)),
      );
      final controller = await openOnce();
      final changed = _menuOf([steak, salad], ref: _storableRef);
      final analysis = arrivedAnalysis(changed);
      stubArrived(changed, analysis);
      final callsBefore = classifier.calls.length;

      // Act
      await controller.refresh();

      // Assert
      expect(controller.analysis, analysis);
      expect(classifier.calls, hasLength(callsBefore));
    });

    test('a refresh whose refetch carried a rules analysis shows it '
        'without classifying again (issue #483)', () async {
      // Arrange
      repository.stub(
        _storableRef,
        MenuFetched(menu: _menuOf([steak], ref: _storableRef)),
      );
      final controller = await openOnce();
      final changed = _menuOf([steak, salad], ref: _storableRef);
      stubArrived(
        changed,
        arrivedAnalysis(
          changed,
          engine: const RulesEngine(reason: MenuAnalysisFailureReason.timeout),
        ),
      );
      final callsBefore = classifier.calls.length;

      // Act
      await controller.refresh();

      // Assert
      expect(classifier.calls, hasLength(callsBefore));
      expect((controller.analysis! as MenuAnalysed).engine, isA<RulesEngine>());
    });

    test('lastUpload completes only once the upload has finished', () async {
      // Arrange
      history.seed(visit(lastOpenedAt: DateTime.utc(2026, 2), placed: true));
      classifier.derivedEngine = const ModelEngine(
        model: 'test-model',
        version: '0.4',
      );
      repository.stub(
        _storableRef,
        MenuFetched(menu: _menuOf([steak], ref: _storableRef)),
      );
      final gate = Completer<void>();
      store.gate = gate;
      final controller = newController();
      expect(controller.lastUpload, completes);
      await controller.open(_storableRef);
      var finished = false;
      unawaited(controller.lastUpload.then((_) => finished = true));

      // Act and assert: held while the store is.
      await pumpEventQueue();
      expect(store.uploads, hasLength(1));
      expect(finished, isFalse);
      gate.complete();
      await controller.lastUpload;
      expect(finished, isTrue);
    });

    group('namePlace (issue #651)', () {
      /// [_storableRef]'s menu opened on a fresh controller.
      Future<MenuController> openStorable({List<Dish>? dishes}) {
        repository.stub(
          _storableRef,
          MenuFetched(menu: _menuOf(dishes ?? [steak], ref: _storableRef)),
        );
        return openOnce();
      }

      test('canNamePlace holds only for a loaded, storable menu with a '
          'store', () async {
        // Arrange
        repository.stub(_ref, MenuFetched(menu: _menuOf([steak])));
        final wolt = newController();
        await wolt.open(_ref);
        final website = await openStorable();

        // Assert: a Wolt menu is never stored (D39).
        expect(newController().canNamePlace, isFalse);
        expect(wolt.canNamePlace, isFalse);
        expect(website.canNamePlace, isTrue);
        expect(website.canSharePlace, isTrue);

        // Act: a build with no store has no map to put it on.
        store.isConfigured = false;

        // Assert
        expect(website.canNamePlace, isFalse);
      });

      test('canNamePlace is false for a menu the map opened by its place, '
          'whose restaurant is named already (issue #722)', () async {
        // Arrange
        const pinned = VenueRef(
          source: MenuSource.website,
          platformId: 'place/overture:0b5e1c',
        );
        repository.stub(
          pinned,
          MenuFetched(menu: _menuOf([steak], ref: pinned)),
        );
        final controller = newController();

        // Act
        await controller.open(
          pinned,
          hint: const VenueOpenHint(name: 'Example grill'),
        );

        // Assert
        expect(controller.menu, isNotNull);
        expect(controller.canNamePlace, isFalse);
        expect(controller.canSharePlace, isFalse);
        expect(controller.historyName, 'Example grill');
        expect(store.uploads, isEmpty);
      });

      test(
        'canSharePlace is false for a menu no engine answers (D40)',
        () async {
          // Arrange
          const english = Dish(
            id: 'e1',
            name: 'Grilled salmon',
            description: '',
            price: 10,
            options: <DishOption>[],
          );

          // Act
          final controller = await openStorable(dishes: [english]);

          // Assert
          expect(controller.canNamePlace, isTrue);
          expect(controller.canSharePlace, isFalse);
        },
      );

      test('kept private, the place is remembered and nothing is '
          'uploaded', () async {
        // Arrange
        final controller = await openStorable();

        // Act
        final outcome = await controller.namePlace(_place, share: false);

        // Assert
        expect(outcome, const PlaceNamedOnDevice(PlaceKeptReason.notShared));
        expect(store.uploads, isEmpty);
        expect(history.placeCalls.single.shared, isFalse);
        expect(controller.place, _place);
        expect(controller.placeShared, isFalse);
        expect(controller.historyName, _place.name);
        expect(controller.historyCity, _place.city);
      });

      test('shared, the menu is uploaded at the place, keyed by it', () async {
        // Arrange
        final controller = await openStorable();
        var notified = 0;
        controller.addListener(() => notified++);

        // Act
        final outcome = await controller.namePlace(_place, share: true);

        // Assert
        expect(outcome, const PlaceNamedAndShared(created: true));
        final upload = store.uploads.single;
        expect(upload.place, _place);
        expect(upload.toJson()['platform_id'], 'place/osm:node/42');
        expect(upload.toJson()['source'], 'website');
        expect(history.placeCalls.single.shared, isTrue);
        expect(controller.placeShared, isTrue);
        expect(notified, greaterThan(0));
      });

      test('a menu the store took is kept under the place too, as opening it '
          'from its pin would keep it (issue #810)', () async {
        // Arrange
        final controller = await openStorable();
        const onMap = VenueRef(
          source: MenuSource.website,
          platformId: 'place/osm:node/42',
        );

        // Act
        await controller.namePlace(_place, share: true);

        // Assert
        final kept = (await repository.cached(onMap))!;
        expect(kept.menu.categories, controller.menu!.categories);
        expect(kept.menu.venueName, _place.name);
        expect(repository.restoreCalls.single.pinned, isFalse);
        // The menu that is open is still its own.
        expect(controller.menu!.venueRef, _storableRef);
      });

      test('a menu that is not on the map is not kept under the place: '
          'private, waiting for review or refused (issue #810)', () async {
        // Arrange
        final controller = await openStorable();

        // Act
        await controller.namePlace(_place, share: false);
        for (final answer in const <MenuStoreResult>[
          MenuQueuedForReview(),
          MenuStoreFailed(reason: MenuStoreFailureReason.timeout),
        ]) {
          store.respondWith(answer);
          await controller.namePlace(_place, share: true);
        }

        // Assert
        expect(repository.restoreCalls, isEmpty);
      });

      test('a menu already kept offline under the place stays kept', () async {
        // Arrange
        final controller = await openStorable();
        await controller.namePlace(_place, share: true);
        await repository.pin(
          repository.restoreCalls.single.entry.menu.venueRef,
        );

        // Act
        await controller.namePlace(_place, share: true);

        // Assert
        expect(repository.restoreCalls.last.pinned, isTrue);
      });

      test('says when the store already had a menu of the place', () async {
        // Arrange
        final controller = await openStorable();
        store.respondWith(const MenuStored(created: false));

        // Act
        final outcome = await controller.namePlace(_place, share: true);

        // Assert
        expect(outcome, const PlaceNamedAndShared(created: false));
      });

      test('a replacement waiting for review says so (D62)', () async {
        // Arrange
        final controller = await openStorable();
        store.respondWith(const MenuQueuedForReview());

        // Act
        final outcome = await controller.namePlace(_place, share: true);

        // Assert
        expect(outcome, const PlaceSentForReview());
        expect(controller.place, _place);
      });

      test('signed out, the menu is named on the device only (D62)', () async {
        // Arrange
        final controller = await openStorable();
        store.respondWith(
          const MenuStoreFailed(reason: MenuStoreFailureReason.signedOut),
        );

        // Act
        final outcome = await controller.namePlace(_place, share: true);

        // Assert
        expect(outcome, const PlaceNamedOnDevice(PlaceKeptReason.signedOut));
        expect(controller.place, _place);
      });

      test('a failed upload keeps the place and reports its reason', () async {
        // Arrange
        final controller = await openStorable();
        store.respondWith(
          const MenuStoreFailed(reason: MenuStoreFailureReason.timeout),
        );

        // Act
        final outcome = await controller.namePlace(_place, share: true);

        // Assert
        expect(outcome, const PlaceShareFailed(MenuStoreFailureReason.timeout));
        expect(controller.place, _place);
      });

      test('with the consent off, nothing is uploaded', () async {
        // Arrange
        await settings.write(const AppSettings(estimationConsentGiven: false));
        final controller = await openStorable();

        // Act
        final outcome = await controller.namePlace(_place, share: true);

        // Assert
        expect(outcome, const PlaceNamedOnDevice(PlaceKeptReason.consentOff));
        expect(store.uploads, isEmpty);
        expect(controller.placeShared, isFalse);
      });

      test('a place outside the map is kept on the device', () async {
        // Arrange
        final controller = await openStorable();
        const abroad = RestaurantPlace(
          id: 'osm:node/7',
          name: 'Abroad',
          latitude: 48.85,
          longitude: 2.35,
        );

        // Act
        final outcome = await controller.namePlace(abroad, share: true);

        // Assert
        expect(outcome, const PlaceNamedOnDevice(PlaceKeptReason.outsideMap));
        expect(store.uploads, isEmpty);
      });

      test('a menu in a language no engine answers is never shared', () async {
        // Arrange
        const english = Dish(
          id: 'e1',
          name: 'Grilled salmon',
          description: '',
          price: 10,
          options: <DishOption>[],
        );
        final controller = await openStorable(dishes: [english]);

        // Act
        final outcome = await controller.namePlace(_place, share: true);

        // Assert
        expect(
          outcome,
          const PlaceNamedOnDevice(PlaceKeptReason.languageNotServed),
        );
        expect(store.uploads, isEmpty);
      });

      test('a Wolt menu has no store to go to', () async {
        // Arrange
        repository.stub(_ref, MenuFetched(menu: _menuOf([steak])));
        final controller = newController();
        await controller.open(_ref);

        // Act
        final outcome = await controller.namePlace(_place, share: true);

        // Assert
        expect(outcome, const PlaceNamedOnDevice(PlaceKeptReason.noStore));
        expect(store.uploads, isEmpty);
      });

      test('before open nothing is written', () async {
        // Act
        final outcome = await newController().namePlace(_place, share: true);

        // Assert
        expect(outcome, const PlaceNamedOnDevice(PlaceKeptReason.notShared));
        expect(history.placeCalls, isEmpty);
        expect(store.uploads, isEmpty);
      });

      test('the next open reads the place back from the history', () async {
        // Arrange
        final first = await openStorable();
        await first.namePlace(_place, share: true);

        // Act
        final second = await openOnce();

        // Assert
        expect(second.place, _place);
        expect(second.placeShared, isTrue);
        expect(second.historyName, _place.name);
      });
    });

    group('renameVisit (issue #315)', () {
      const scanRef = VenueRef(source: MenuSource.scan, platformId: 'abc');
      final scanMenu = Menu(
        venueRef: scanRef,
        currency: 'ILS',
        fetchedAt: DateTime.utc(2026),
        categories: <MenuCategory>[
          MenuCategory(id: 'c1', name: 'Mains', dishes: [steak]),
        ],
      );

      /// A scan opened on a fresh controller, its first upload awaited.
      Future<MenuController> openScan() async {
        repository.stub(scanRef, MenuFetched(menu: scanMenu));
        final controller = newController();
        await controller.open(scanRef);
        await controller.lastUpload;
        return controller;
      }

      test('canRename is true only for a scanned menu', () async {
        // Arrange
        repository.stub(_ref, MenuFetched(menu: _menuOf([steak])));
        final wolt = await openOnce();
        final scan = await openScan();

        // Assert
        expect(wolt.canRename, isFalse);
        expect(scan.canRename, isTrue);
        expect(newController().canRename, isFalse);
      });

      test('writes the trimmed name and city to the history and shows '
          'them', () async {
        // Arrange
        final controller = await openScan();
        var notified = 0;
        controller.addListener(() => notified++);

        // Act
        await controller.renameVisit(name: '  Café Noam ', city: ' Haifa  ');

        // Assert
        expect(history.renameCalls.single.ref, scanRef);
        expect(history.renameCalls.single.name, 'Café Noam');
        expect(history.renameCalls.single.city, 'Haifa');
        expect(controller.historyName, 'Café Noam');
        expect(controller.historyCity, 'Haifa');
        expect(notified, greaterThan(0));
        expect((await history.read(scanRef))!.name, 'Café Noam');
      });

      test('an empty or blank name or city is stored as null', () async {
        // Arrange
        final controller = await openScan();
        await controller.renameVisit(name: 'Café Noam', city: 'Haifa');

        // Act
        await controller.renameVisit(name: '   ', city: '');
        await controller.lastUpload;

        // Assert
        expect(history.renameCalls.last.name, isNull);
        expect(history.renameCalls.last.city, isNull);
        expect(controller.historyName, isNull);
        expect(controller.historyCity, isNull);
      });

      test("uploads nothing: the name is this device's own label "
          '(issue #651)', () async {
        // Arrange: a Keton analysis, which a rename used to send.
        classifier.derivedEngine = const ModelEngine(
          model: 'test-model',
          version: '0.4',
        );
        final controller = await openScan();

        // Act
        await controller.renameVisit(name: 'Café Noam', city: 'Haifa');
        await controller.lastUpload;

        // Assert
        expect(store.uploads, isEmpty);
        expect(controller.historyName, 'Café Noam');
      });

      test(
        'without AI-analysis consent it renames but uploads nothing',
        () async {
          // Arrange
          await settings.write(
            const AppSettings(estimationConsentGiven: false),
          );
          final controller = await openScan();

          // Act
          await controller.renameVisit(name: 'Café Noam', city: 'Haifa');
          await controller.lastUpload;

          // Assert
          expect(store.uploads, isEmpty);
          expect(history.renameCalls, hasLength(1));
          expect(controller.historyName, 'Café Noam');
        },
      );

      test(
        'with an unconfigured store it renames but uploads nothing',
        () async {
          // Arrange
          store.isConfigured = false;
          final controller = await openScan();

          // Act
          await controller.renameVisit(name: 'Café Noam', city: 'Haifa');
          await controller.lastUpload;

          // Assert
          expect(store.uploads, isEmpty);
          expect(controller.historyName, 'Café Noam');
        },
      );

      test('with no menu loaded it renames but uploads nothing', () async {
        // Arrange: the fetch fails, so no menu is loaded.
        repository.stub(
          scanRef,
          const MenuFetchFailed(reason: MenuFetchFailureReason.notFound),
        );
        final controller = newController();
        await controller.open(scanRef);

        // Act
        await controller.renameVisit(name: 'Café Noam', city: 'Haifa');
        await controller.lastUpload;

        // Assert
        expect(history.renameCalls, hasLength(1));
        expect(controller.historyName, 'Café Noam');
        expect(store.uploads, isEmpty);
      });

      test('before open it does nothing', () async {
        // Arrange
        final controller = newController();

        // Act
        await controller.renameVisit(name: 'Café Noam', city: 'Haifa');

        // Assert
        expect(history.renameCalls, isEmpty);
        expect(controller.historyName, isNull);
        expect(store.uploads, isEmpty);
      });
    });

    test('a freshly scanned menu is not uploaded until it is put on the map '
        '(issue #651)', () async {
      // Arrange: the Scan tab's hand-off, as the scanned-menu group does.
      final scanClock = FakeClock(DateTime.utc(2026, 9, 29));
      final scanRepository = CachedMenuRepository(
        adapters: const [],
        cache: FakeMenuCache(),
        clock: scanClock,
      );
      final read = _scannedRead(scanClock.now());
      await scanRepository.store(read.menu);
      await scanRepository.saveAnalysis(read.menu.venueRef, read.analysis);
      final scanHistory = FakeVisitHistoryStore(scanClock);
      MenuController scanController() => MenuController(
        scanRepository,
        classifier,
        settings,
        FakeNotesStore(),
        scanHistory,
        store,
      );

      // Act
      final first = scanController();
      await first.open(read.menu.venueRef);
      await first.lastUpload;
      scanClock.advance(const Duration(minutes: 5));
      final second = scanController();
      await second.open(read.menu.venueRef);
      await second.lastUpload;

      // Assert
      expect(classifier.calls, isEmpty);
      expect(store.uploads, isEmpty);
      expect(scanHistory.recordCalls, hasLength(2));
    });
  });

  // Issue #518: a Keton result (ModelEngine) counts as an analysis.
  group('MenuController and a Keton analysis (issue #518)', () {
    const keton = ModelEngine(model: 'keton', version: '0.4');
    final steak = _dish('Steak');
    final menu = _menuOf([steak]);

    /// [menu] read from a restaurant's website, which may be stored (D39).
    final storableMenu = _menuOf([steak], ref: _storableRef);

    late FakeMenuRepository repository;
    late FakeMenuClassifier classifier;
    late FakeSettingsStore settings;
    late FakeVisitHistoryStore history;
    late FakeMenuStoreClient store;

    /// A controller over this group's fakes, with every optional
    /// collaborator wired, as the app builds one per venue route.
    MenuController newController() => MenuController(
      repository,
      classifier,
      settings,
      FakeNotesStore(),
      history,
      store,
    );

    /// A Keton analysis of [of] as a cache would hold it: under the
    /// default settings, at the current schema version, unless told
    /// otherwise.
    MenuAnalysed ketonAnalysis(
      Menu of, {
      AnalysisOptionsSnapshot? options,
      int schemaVersion = MenuAnalysed.currentSchemaVersion,
      DateTime? analysedAt,
    }) => MenuAnalysed(
      dishes: [
        for (final dish in of.allDishes)
          _verdictFor(dish, DishVerdict.orderAsIs),
      ],
      unclassified: const <String>[],
      engine: keton,
      analysedAt: analysedAt ?? DateTime.utc(2026),
      options:
          options ??
          ClassificationOptions.fromSettings(const AppSettings()).snapshot,
      schemaVersion: schemaVersion,
    );

    setUp(() {
      repository = FakeMenuRepository()
        ..stub(_ref, MenuFetched(menu: menu))
        ..stub(_storableRef, MenuFetched(menu: storableMenu));
      classifier = FakeMenuClassifier();
      settings = FakeSettingsStore();
      history = FakeVisitHistoryStore(FakeClock(DateTime.utc(2026, 3)));
      store = FakeMenuStoreClient();
    });

    group('reuse from the cache', () {
      test('a cached Keton analysis of the same dishes under the same '
          'options, consent and schema version is reused', () async {
        // Arrange
        final cached = ketonAnalysis(menu);
        repository.seedCache(CachedMenu(menu: menu, analysis: cached));
        final controller = newController();

        // Act
        await controller.open(_ref);

        // Assert
        expect(classifier.calls, isEmpty);
        expect(controller.analysis, equals(cached));
      });

      test('a cached Keton analysis of other dishes is re-analysed', () async {
        // Arrange
        final older = _menuOf([_dish('Pasta', id: 'old')]);
        repository.seedCache(
          CachedMenu(menu: older, analysis: ketonAnalysis(older)),
        );

        // Act
        await newController().open(_ref);

        // Assert
        expect(classifier.calls, hasLength(1));
      });

      test(
        'a cached Keton analysis under other options is re-analysed',
        () async {
          // Arrange
          repository.seedCache(
            CachedMenu(
              menu: menu,
              analysis: ketonAnalysis(
                menu,
                options: const AnalysisOptionsSnapshot(netCarbLimitGrams: 9),
              ),
            ),
          );

          // Act
          await newController().open(_ref);

          // Assert
          expect(classifier.calls, hasLength(1));
        },
      );

      test('a cached Keton analysis is reused once consent is withdrawn: '
          'it is already on the device (issue #641)', () async {
        // Arrange
        final cached = ketonAnalysis(menu);
        repository.seedCache(CachedMenu(menu: menu, analysis: cached));
        await settings.write(const AppSettings(estimationConsentGiven: false));
        final controller = newController();

        // Act
        await controller.open(_ref);

        // Assert
        expect(classifier.calls, isEmpty);
        expect(controller.analysis, cached);
      });

      test('a cached Keton analysis from an older schema version is '
          're-analysed', () async {
        // Arrange
        repository.seedCache(
          CachedMenu(
            menu: menu,
            analysis: ketonAnalysis(
              menu,
              schemaVersion: MenuAnalysed.currentSchemaVersion - 1,
            ),
          ),
        );

        // Act
        await newController().open(_ref);

        // Assert
        expect(classifier.calls, hasLength(1));
      });
    });

    group('the shared menu store', () {
      test('a shared place whose Keton analysis was made in this open is '
          'uploaded with it', () async {
        // Arrange
        history.seed(
          VisitEntry(
            ref: _storableRef,
            firstOpenedAt: DateTime.utc(2025),
            lastOpenedAt: DateTime.utc(2026, 2),
            openCount: 1,
            place: _place,
            placeShared: true,
          ),
        );
        classifier.derivedEngine = keton;
        final controller = newController();

        // Act
        await controller.open(_storableRef);
        await controller.lastUpload;

        // Assert
        expect(classifier.calls, hasLength(1));
        expect(store.uploads.single.analysis, controller.analysis);
        expect(store.uploads.single.analysis!.engine, keton);
      });

      test('a shared place reusing a Keton analysis newer than its last '
          'visit is uploaded with it', () async {
        // Arrange
        history.seed(
          VisitEntry(
            ref: _storableRef,
            firstOpenedAt: DateTime.utc(2025),
            lastOpenedAt: DateTime.utc(2026),
            openCount: 1,
            place: _place,
            placeShared: true,
          ),
        );
        repository.seedCache(
          CachedMenu(
            menu: storableMenu,
            analysis: ketonAnalysis(
              storableMenu,
              analysedAt: DateTime.utc(2026, 2),
            ),
          ),
        );
        final controller = newController();

        // Act
        await controller.open(_storableRef);
        await controller.lastUpload;

        // Assert
        expect(classifier.calls, isEmpty);
        expect(store.uploads.single.analysis, controller.analysis);
      });

      test('naming a place uploads the Keton analysis with the menu '
          '(issue #651)', () async {
        // Arrange
        const scanRef = VenueRef(source: MenuSource.scan, platformId: 'abc');
        final scanMenu = Menu(
          venueRef: scanRef,
          currency: 'ILS',
          fetchedAt: DateTime.utc(2026),
          categories: <MenuCategory>[
            MenuCategory(id: 'c1', name: 'Mains', dishes: [steak]),
          ],
        );
        repository.stub(scanRef, MenuFetched(menu: scanMenu));
        classifier.derivedEngine = keton;
        final controller = newController();
        await controller.open(scanRef);
        await controller.lastUpload;

        // Act
        await controller.namePlace(_place, share: true);
        await controller.lastUpload;

        // Assert
        expect(store.uploads.last.venueName, _place.name);
        expect(store.uploads.last.analysis, controller.analysis);
        expect(store.uploads.last.analysis!.engine, keton);
      });
    });
  });

  group('MenuController and a menu no engine answers yet (D40, #579)', () {
    /// A dish written in English only.
    Dish english(String name, String id) => Dish(
      id: id,
      name: name,
      description: '',
      price: 10,
      options: const <DishOption>[],
    );

    final englishMenu = _menuOf([
      english('Grilled salmon', 'e1'),
      english('Caesar salad', 'e2'),
    ], ref: _storableRef);

    const unsupported = MenuAnalysisFailed(
      reason: MenuAnalysisFailureReason.unsupportedLanguage,
    );

    late FakeMenuRepository repository;
    late FakeMenuClassifier server;
    late FakeMenuClassifier rules;
    late FakeSettingsStore settings;
    late FakeVisitHistoryStore history;
    late FakeMenuStoreClient store;

    /// A controller over the real router, as the app wires it.
    MenuController newController() => MenuController(
      repository,
      RoutingMenuClassifier(server, rules, FakeConnectivity()),
      settings,
      FakeNotesStore(),
      history,
      store,
    );

    /// A Keton analysis of [englishMenu], as an older build or server made
    /// one before this decision.
    MenuAnalysed olderKetonAnalysis() => MenuAnalysed(
      dishes: [
        for (final dish in englishMenu.allDishes)
          _verdictFor(dish, DishVerdict.orderAsIs),
      ],
      unclassified: const <String>[],
      engine: const ModelEngine(model: 'keton', version: '0.4'),
      analysedAt: DateTime.utc(2026),
      options: ClassificationOptions.fromSettings(const AppSettings()).snapshot,
      schemaVersion: MenuAnalysed.currentSchemaVersion,
    );

    setUp(() {
      repository = FakeMenuRepository();
      server = FakeMenuClassifier();
      rules = FakeMenuClassifier();
      settings = FakeSettingsStore();
      history = FakeVisitHistoryStore(FakeClock(DateTime.utc(2026, 3)));
      store = FakeMenuStoreClient();
    });

    test('an English menu shows the notice, runs no engine and uploads '
        'nothing', () async {
      // Arrange
      repository.stub(_storableRef, MenuFetched(menu: englishMenu));
      final controller = newController();

      // Act
      await controller.open(_storableRef);
      await controller.lastUpload;

      // Assert
      expect(controller.menu, englishMenu);
      expect(controller.analysis, unsupported);
      expect(controller.ketoScoreOutOfTen, isNull);
      expect(server.calls, isEmpty);
      expect(rules.calls, isEmpty);
      expect(store.uploads, isEmpty);
      expect((await history.read(_storableRef))?.score, isNull);
    });

    test('a cached analysis an older build made is never shown', () async {
      // Arrange
      repository
        ..stub(_storableRef, MenuFetched(menu: englishMenu))
        ..seedCache(
          CachedMenu(menu: englishMenu, analysis: olderKetonAnalysis()),
        );
      final controller = newController();

      // Act
      await controller.open(_storableRef);

      // Assert
      expect(controller.analysis, unsupported);
      expect(server.calls, isEmpty);
    });

    test('an analysis that came with the fetch is never shown', () async {
      // Arrange: an older server answered the menu with verdicts.
      repository.stub(
        _storableRef,
        MenuFetched(menu: englishMenu, analysis: olderKetonAnalysis()),
      );
      final controller = newController();

      // Act
      await controller.open(_storableRef);

      // Assert
      expect(controller.analysis, unsupported);
    });

    test('Retry and a refresh end the same way', () async {
      // Arrange
      repository.stub(_storableRef, MenuFetched(menu: englishMenu));
      final controller = newController();
      await controller.open(_storableRef);

      // Act
      await controller.reanalyse();
      final afterRetry = controller.analysis;
      await controller.refresh();

      // Assert
      expect(afterRetry, unsupported);
      expect(controller.analysis, unsupported);
      expect(server.calls, isEmpty);
    });

    test('a rename uploads nothing', () async {
      // Arrange
      repository.stub(_storableRef, MenuFetched(menu: englishMenu));
      final controller = newController();
      await controller.open(_storableRef);
      await controller.lastUpload;

      // Act
      await controller.renameVisit(name: 'Café Noam', city: 'Haifa');
      await controller.lastUpload;

      // Assert
      expect(store.uploads, isEmpty);
    });

    test("a second pass's verdicts are not adopted", () async {
      // Arrange
      repository.stub(_storableRef, MenuFetched(menu: englishMenu));
      final controller = newController();
      await controller.open(_storableRef);

      // Act
      final adopted = await controller.adoptImprovement(
        englishMenu,
        olderKetonAnalysis(),
      );

      // Assert
      expect(adopted, isFalse);
      expect(controller.analysis, unsupported);
    });

    test(
      'a Hebrew menu with English dish names is analysed as before',
      () async {
        // Arrange
        final mixed = _menuOf([
          english('Caesar salad', 'e1'),
          _dish('סלמון על הגריל', id: 'h1'),
          _dish('שניצל', id: 'h2'),
        ], ref: _storableRef);
        repository.stub(_storableRef, MenuFetched(menu: mixed));
        final controller = newController();

        // Act
        await controller.open(_storableRef);

        // Assert: consent is on by default, so the server answers it.
        expect(server.calls, hasLength(1));
        expect(controller.analysis, isA<MenuAnalysed>());
      },
    );
  });
}

/// A scan read from the user's pages at [readAt], as Komeet's server
/// answers one (D33): four transcribed dishes under the scanned category,
/// with Keton's verdicts made under a consenting user's options. The Scan
/// tab's hand-off stores it as is.
ScannedMenuRead _scannedRead(DateTime readAt) {
  const options = ClassificationOptions(estimationConsentGiven: true);
  Dish read(int index, String name) => Dish(
    id: '$scannedDishIdPrefix$index',
    name: name,
    description: _hebrewDescription,
    price: 0,
    options: const <DishOption>[],
  );
  final salmon = read(1, 'Grilled Salmon');
  final ribeye = read(2, 'Ribeye Steak with Fries');
  final carbonara = read(3, 'Spaghetti Carbonara');
  final skewers = read(4, 'Chicken Skewers');
  final menu = Menu(
    venueRef: const VenueRef(source: MenuSource.scan, platformId: 'read-1'),
    currency: scannedMenuCurrency,
    fetchedAt: readAt,
    categories: <MenuCategory>[
      MenuCategory(
        id: scannedCategoryId,
        name: scannedCategoryNameEn,
        dishes: <Dish>[salmon, ribeye, carbonara, skewers],
      ),
    ],
  );
  return ScannedMenuRead(
    menu: menu,
    analysis: MenuAnalysed(
      dishes: <AnalysedDish>[
        _verdictFor(salmon, DishVerdict.orderAsIs),
        _verdictFor(
          ribeye,
          DishVerdict.modifiable,
          modification: 'Replace the fries with a green salad.',
        ),
        _verdictFor(carbonara, DishVerdict.nonKeto),
        _verdictFor(
          skewers,
          DishVerdict.modifiable,
          modification: 'Ask for the skewers without the honey glaze.',
        ),
      ],
      unclassified: const <String>[],
      engine: const ModelEngine(model: 'keton', version: '0.4'),
      analysedAt: readAt,
      options: options.snapshot,
      schemaVersion: MenuAnalysed.currentSchemaVersion,
    ),
  );
}
