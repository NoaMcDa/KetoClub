import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/models/analysis.dart';
import 'package:ketoclub/models/failures.dart';
import 'package:ketoclub/models/menu.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/services/menu/platform_menu_adapter.dart';
import 'package:ketoclub/services/storage/menu_cache.dart';
import 'package:ketoclub/services/storage/settings_store.dart';
import 'package:ketoclub/state/menu_controller.dart';
import 'package:ketoclub/utils/verdict_counts.dart';

import '../fakes/fake_clock.dart';
import '../fakes/fake_menu_classifier.dart';
import '../fakes/fake_menu_repository.dart';
import '../fakes/fake_menu_store_client.dart';
import '../fakes/fake_notes_store.dart';
import '../fakes/fake_settings_store.dart';
import '../fakes/fake_visit_history_store.dart';

/// The first reading's reference.
const VenueRef _first = VenueRef(source: MenuSource.scan, platformId: 'aa11');

/// The better reading's reference.
const VenueRef _better = VenueRef(source: MenuSource.scan, platformId: 'bb22');

/// When the scan was read.
final DateTime _readAt = DateTime.utc(2026, 12, 7, 12);

/// A scan at [ref] with one invented dish per name in [names].
Menu _scan(VenueRef ref, List<String> names) => Menu(
  venueRef: ref,
  currency: 'ILS',
  fetchedAt: _readAt,
  categories: <MenuCategory>[
    MenuCategory(
      id: 'scanned',
      name: 'Scanned',
      dishes: <Dish>[
        for (final (i, name) in names.indexed)
          Dish(
            id: 's$i',
            name: name,
            // Hebrew, so the scan is in a language an engine answers (D40).
            description: 'מנה מהתפריט',
            price: 0,
            options: const <DishOption>[],
          ),
      ],
    ),
  ],
);

/// A Keton analysis placing every dish of [menu] green.
MenuAnalysed _green(Menu menu) => MenuAnalysed(
  dishes: <AnalysedDish>[
    for (final dish in menu.allDishes)
      AnalysedDish(
        dishId: dish.id,
        name: dish.name,
        verdict: DishVerdict.orderAsIs,
        why: 'why',
      ),
  ],
  unclassified: const <String>[],
  engine: const ModelEngine(model: 'keton', version: '0.4'),
  analysedAt: _readAt,
);

void main() {
  group('MenuController.adoptImprovement (issue #568)', () {
    late FakeMenuRepository repository;
    late FakeSettingsStore settings;
    late FakeVisitHistoryStore history;
    late FakeMenuStoreClient store;
    late MenuController controller;
    final firstMenu = _scan(_first, <String>['Stek', 'Salat']);
    final betterMenu = _scan(_better, <String>['Steak', 'Salad', 'Eggs']);

    setUp(() async {
      repository = FakeMenuRepository();
      settings = FakeSettingsStore();
      history = FakeVisitHistoryStore(FakeClock(_readAt));
      store = FakeMenuStoreClient();
      // As the Scan tab leaves it: the first reading and its analysis.
      await repository.store(firstMenu);
      await repository.saveAnalysis(_first, _green(firstMenu));
      controller = MenuController(
        repository,
        FakeMenuClassifier(),
        settings,
        FakeNotesStore(),
        history,
        store,
      );
      await controller.open(_first);
      await controller.lastUpload;
    });

    tearDown(() => controller.dispose());

    test('replaces the menu in place, once, and tells listeners', () async {
      // Arrange
      var notified = 0;
      controller.addListener(() => notified++);

      // Act
      final replaced = await controller.adoptImprovement(
        betterMenu,
        _green(betterMenu),
      );

      // Assert
      expect(replaced, isTrue);
      expect(controller.menu, betterMenu);
      expect(controller.analysis, _green(betterMenu));
      expect(controller.ref, _better);
      expect(controller.totalDishCount, 3);
      expect(controller.isLoading, isFalse);
      expect(notified, 1);
    });

    test('the cache holds the better reading only', () async {
      // Act
      await controller.adoptImprovement(betterMenu, _green(betterMenu));

      // Assert
      expect(await repository.cached(_first), isNull);
      final cached = await repository.cached(_better);
      expect(cached?.menu, betterMenu);
      expect(cached?.analysis, _green(betterMenu));
    });

    test('the history lists the scan once, under the new reference', () async {
      // Act
      await controller.adoptImprovement(betterMenu, _green(betterMenu));

      // Assert
      final entries = await history.entries();
      expect(entries, hasLength(1));
      expect(entries.single.ref, _better);
      expect(entries.single.dishCount, 3);
      expect(entries.single.greenCount, 3);
    });

    test('keeps the name and city the user gave the scan', () async {
      // Arrange
      await controller.renameVisit(name: 'Café Noam', city: 'Haifa');

      // Act
      await controller.adoptImprovement(betterMenu, _green(betterMenu));

      // Assert
      final entry = (await history.entries()).single;
      expect(entry.ref, _better);
      expect(entry.name, 'Café Noam');
      expect(entry.city, 'Haifa');
      expect(controller.historyName, 'Café Noam');
      expect(controller.historyCity, 'Haifa');
    });

    test('moves the last venue with it, and uploads nothing', () async {
      // Arrange
      final uploads = store.uploads.length;

      // Act
      await controller.adoptImprovement(betterMenu, _green(betterMenu));

      // Assert
      expect((await settings.read()).lastVenue, _better);
      expect(store.uploads, hasLength(uploads));
    });

    test('leaves another last venue alone', () async {
      // Arrange
      const other = VenueRef(source: MenuSource.wolt, platformId: 'cafe');
      await settings.update((latest) => latest.copyWith(lastVenue: other));

      // Act
      await controller.adoptImprovement(betterMenu, _green(betterMenu));

      // Assert
      expect((await settings.read()).lastVenue, other);
    });

    test('the same reference: replaced, nothing removed', () async {
      // Arrange
      final same = _scan(_first, <String>['Stek', 'Salat']);

      // Act
      final replaced = await controller.adoptImprovement(same, _green(same));

      // Assert
      expect(replaced, isTrue);
      expect(await repository.cached(_first), isNotNull);
      expect((await history.entries()).single.ref, _first);
    });

    test('a menu that is not a scan is refused', () async {
      // Arrange
      final wolt = _scan(
        const VenueRef(source: MenuSource.wolt, platformId: 'cafe'),
        <String>['Steak'],
      );

      // Act
      final replaced = await controller.adoptImprovement(wolt, _green(wolt));

      // Assert
      expect(replaced, isFalse);
      expect(controller.ref, _first);
      expect(controller.menu, firstMenu);
    });

    test('nothing open: refused', () async {
      // Arrange
      final fresh = MenuController(
        repository,
        FakeMenuClassifier(),
        settings,
        FakeNotesStore(),
      );

      // Act
      final replaced = await fresh.adoptImprovement(
        betterMenu,
        _green(betterMenu),
      );

      // Assert
      expect(replaced, isFalse);
      expect(fresh.menu, isNull);
      fresh.dispose();
    });

    test('a platform menu open: refused', () async {
      // Arrange
      const wolt = VenueRef(source: MenuSource.wolt, platformId: 'cafe');
      repository.stub(wolt, MenuFetched(menu: _scan(wolt, <String>['Steak'])));
      final other = MenuController(
        repository,
        FakeMenuClassifier(),
        settings,
        FakeNotesStore(),
      );
      await other.open(wolt);

      // Act
      final replaced = await other.adoptImprovement(
        betterMenu,
        _green(betterMenu),
      );

      // Assert
      expect(replaced, isFalse);
      expect(other.ref, wolt);
      other.dispose();
    });

    test('disposed meanwhile: the screen is not changed', () async {
      // Arrange
      final pending = controller.adoptImprovement(
        betterMenu,
        _green(betterMenu),
      );
      controller.dispose();

      // Act
      final replaced = await pending;

      // Assert
      expect(replaced, isFalse);
      // The stores were written before the screen went away.
      expect((await history.entries()).single.ref, _better);
      // Re-created so tearDown has something to dispose.
      controller = MenuController(
        repository,
        FakeMenuClassifier(),
        settings,
        FakeNotesStore(),
      );
    });

    test('a scan whose dishes were judged again keeps its reading', () async {
      // The second pass (D38) answers the same scan, every dish judged.
      final judged = _green(firstMenu);

      final replaced = await controller.adoptImprovement(firstMenu, judged);

      expect(replaced, isTrue);
      expect(controller.ref, _first);
      expect(controller.analysis, judged);
    });

    test('a cached entry for the first reading was an analysed one', () async {
      // Guards the setup: the first reading is what the Scan tab stored.
      expect(
        await repository.cached(_first),
        isA<CachedMenu>().having(
          (cached) => cached.analysis,
          'analysis',
          isA<MenuAnalysed>(),
        ),
      );
      expect((await settings.read()).lastVenue, _first);
      expect(const AppSettings().lastVenue, isNull);
    });
  });

  group('MenuController and the second pass (D38)', () {
    const wolt = VenueRef(source: MenuSource.wolt, platformId: 'long-menu');
    final woltMenu = _scan(wolt, <String>['Steak', 'Pasta', 'Fish']);
    late FakeMenuRepository repository;
    late FakeMenuClassifier classifier;
    late FakeVisitHistoryStore history;
    late MenuController controller;

    /// Keton's verdicts for the first dish, the rule engine's for the
    /// rest: the first answer to a menu past the server's limit.
    final firstAnswer = MenuAnalysed(
      dishes: <AnalysedDish>[
        for (final dish in woltMenu.allDishes)
          AnalysedDish(
            dishId: dish.id,
            name: dish.name,
            verdict: DishVerdict.nonKeto,
            why: 'rules',
          ),
      ],
      unclassified: const <String>[],
      engine: const ModelEngine(model: 'keton', version: '0.4'),
      analysedAt: _readAt,
      schemaVersion: MenuAnalysed.currentSchemaVersion,
    );

    setUp(() {
      repository = FakeMenuRepository()
        ..stub(wolt, MenuFetched(menu: woltMenu));
      classifier = FakeMenuClassifier()
        ..respondWith(firstAnswer)
        ..dishesJob = 'job-1';
      history = FakeVisitHistoryStore(FakeClock(_readAt));
      controller = MenuController(
        repository,
        classifier,
        FakeSettingsStore(),
        FakeNotesStore(),
        history,
      );
    });

    tearDown(() => controller.dispose());

    test('the classifier names the open menu its job', () async {
      await controller.open(wolt);

      expect(controller.dishesJob, 'job-1');
      expect(controller.analysis, firstAnswer);
    });

    test('the job named with the fetch is kept, nothing classified', () async {
      repository.stub(
        wolt,
        MenuFetched(menu: woltMenu, analysis: firstAnswer, dishesJob: 'job-2'),
      );

      await controller.open(wolt);

      expect(controller.dishesJob, 'job-2');
      expect(classifier.calls, isEmpty);
    });

    test('a new open with no job forgets the last one', () async {
      await controller.open(wolt);
      classifier.dishesJob = null;

      await controller.open(wolt);

      expect(controller.dishesJob, isNull);
    });

    test('every dish judged: the verdicts swap in, the menu stays', () async {
      await controller.open(wolt);
      var notified = 0;
      controller.addListener(() => notified++);
      // The server's copy of the menu, as the status route answers it.
      final serverCopy = _scan(wolt, <String>['Steak', 'Pasta', 'Fish']);
      final judged = _green(woltMenu);

      final replaced = await controller.adoptImprovement(serverCopy, judged);

      expect(replaced, isTrue);
      expect(controller.analysis, judged);
      expect(identical(controller.menu, woltMenu), isTrue);
      expect(controller.dishesJob, isNull);
      expect(notified, 1);
      expect(repository.savedAnalyses.last.analysis, judged);
      final entry = (await history.entries()).single;
      expect(entry.ref, wolt);
      expect(entry.greenCount, 3);
    });

    test('#578: 150 dishes, the first 100 keep their verdicts and each '
        'tail verdict lands on its own dish', () async {
      // Arrange: Keton judged the first 100 (a confidence each), the rules
      // the 50 past the server's limit.
      const long = VenueRef(source: MenuSource.scan, platformId: 'long');
      final menu = _scan(long, <String>[
        for (var i = 0; i < 150; i++) 'מנה $i',
      ]);
      final dishes = menu.allDishes;
      const verdicts = DishVerdict.values;
      AnalysedDish verdictOf(Dish dish, DishVerdict verdict, double? sure) =>
          AnalysedDish(
            dishId: dish.id,
            name: dish.name,
            verdict: verdict,
            why: 'why',
            modification: verdict == DishVerdict.modifiable ? 'swap' : null,
            confidence: sure,
          );
      final first = MenuAnalysed(
        dishes: <AnalysedDish>[
          for (final (i, dish) in dishes.indexed)
            if (i < 100)
              verdictOf(dish, verdicts[i % 3], 0.8)
            else
              verdictOf(dish, DishVerdict.orderAsIs, null),
        ],
        unclassified: const <String>[],
        engine: const ModelEngine(model: 'keton', version: '0.4'),
        analysedAt: _readAt,
        schemaVersion: MenuAnalysed.currentSchemaVersion,
      );
      repository.stub(long, MenuFetched(menu: menu, analysis: first));
      await controller.open(long);
      // The job's answer, in reverse order, with every head verdict
      // different from the one on screen: what a merge by position would
      // have made of it. The tail's verdict follows each dish's own index.
      final job = MenuAnalysed(
        dishes: <AnalysedDish>[
          for (final (i, dish) in dishes.indexed.toList().reversed)
            if (i < 100)
              verdictOf(dish, verdicts[(i + 1) % 3], 0.99)
            else
              verdictOf(dish, verdicts[(i * 7) % 3], 0.9),
        ],
        unclassified: const <String>[],
        engine: const ModelEngine(model: 'keton', version: '0.4'),
        analysedAt: _readAt.add(const Duration(minutes: 1)),
        schemaVersion: MenuAnalysed.currentSchemaVersion,
      );

      // Act
      final replaced = await controller.adoptImprovement(menu, job);

      // Assert
      expect(replaced, isTrue);
      final shown = <String, AnalysedDish?>{
        for (final row in controller.visibleRows) row.dish.id: row.analysis,
      };
      for (final (i, dish) in dishes.indexed) {
        final verdict = shown[dish.id];
        expect(verdict?.dishId, dish.id);
        expect(verdict?.name, dish.name);
        if (i < 100) {
          expect(verdict, first.dishes[i], reason: 'dish ${i + 1} kept');
        } else {
          expect(verdict?.verdict, verdicts[(i * 7) % 3], reason: dish.id);
          expect(verdict?.confidence, 0.9);
        }
      }
      final adopted = controller.analysis! as MenuAnalysed;
      expect(
        adopted.dishes.map((dish) => dish.dishId),
        dishes.map((dish) => dish.id),
      );
      expect(adopted.analysedAt, job.analysedAt);
      expect(repository.savedAnalyses.last.analysis, adopted);
    });

    group('a 140-dish menu while the 40 past the limit are checked '
        '(issue #605)', () {
      const long = VenueRef(source: MenuSource.scan, platformId: 'long605');
      final menu = _scan(long, <String>[
        for (var i = 0; i < 140; i++) 'מנה $i',
      ]);
      const turns = <DishVerdict>[
        DishVerdict.orderAsIs,
        DishVerdict.modifiable,
        DishVerdict.nonKeto,
      ];
      AnalysedDish verdictOf(Dish dish, DishVerdict verdict, double? sure) =>
          AnalysedDish(
            dishId: dish.id,
            name: dish.name,
            verdict: verdict,
            why: 'why',
            modification: verdict == DishVerdict.modifiable ? 'swap' : null,
            confidence: sure,
          );
      MenuAnalysed analysed(List<AnalysedDish> dishes) => MenuAnalysed(
        dishes: dishes,
        unclassified: const <String>[],
        engine: const ModelEngine(model: 'keton', version: '0.4'),
        analysedAt: _readAt,
        schemaVersion: MenuAnalysed.currentSchemaVersion,
      );
      // Keton judged the first 100 in turn: 34 green, 33 yellow, 33 red.
      // The rules gave the 40 past the server's limit a quick red each.
      final first = analysed(<AnalysedDish>[
        for (final (i, dish) in menu.allDishes.indexed)
          if (i < 100)
            verdictOf(dish, turns[i % 3], 0.8)
          else
            verdictOf(dish, DishVerdict.nonKeto, null),
      ]);
      // Keton's verdicts for the 40: every one green.
      final judged = analysed(<AnalysedDish>[
        for (final (i, dish) in menu.allDishes.indexed)
          if (i < 100)
            first.dishes[i]
          else
            verdictOf(dish, DishVerdict.orderAsIs, 0.9),
      ]);
      const firstHundred = VerdictCounts(
        green: 34,
        yellow: 33,
        hiddenCarbYellow: 0,
        red: 33,
      );
      const allOfThem = VerdictCounts(
        green: 74,
        yellow: 33,
        hiddenCarbYellow: 0,
        red: 33,
      );

      /// The counts and score [controller] shows.
      (int, int, int, int, double?) shown() => (
        controller.greenCount,
        controller.yellowCount,
        controller.redCount,
        controller.stillCheckingCount,
        controller.ketoScoreOutOfTen,
      );

      setUp(() async {
        repository.stub(
          long,
          MenuFetched(menu: menu, analysis: first, dishesJob: 'job-605'),
        );
        await controller.open(long);
      });

      test('the tiles and the score count the first 100 until the swap, '
          'then all 140', () async {
        // Arrange and act: the screen's watcher follows the job, and says
        // so twice, as a watcher may.
        var notified = 0;
        controller
          ..addListener(() => notified++)
          ..followSecondPass(following: true)
          ..followSecondPass(following: true);

        // Assert: the 40 quick verdicts are in no count, told once.
        expect(notified, 1);
        expect(controller.checkingRest, isTrue);
        expect(shown(), (34, 33, 33, 40, firstHundred.score));
        expect(controller.isStillChecking(first.dishes[0]), isFalse);
        expect(controller.isStillChecking(first.dishes[100]), isTrue);
        expect(controller.isStillChecking(null), isFalse);
        // A tile lists exactly its count; every dish is listed under All.
        await controller.setFilter(MenuFilter.redOnly);
        expect(controller.visibleRows, hasLength(33));
        expect(controller.uncountedRows, isEmpty);
        await controller.setFilter(MenuFilter.all);
        expect(controller.visibleRows, hasLength(140));

        // Act: Keton's verdicts arrive.
        final replaced = await controller.adoptImprovement(menu, judged);

        // Assert: all 140 counted, before the watcher even says it is done.
        expect(replaced, isTrue);
        expect(shown(), (74, 33, 33, 0, allOfThem.score));
        expect(controller.isStillChecking(judged.dishes[100]), isFalse);
        await controller.setFilter(MenuFilter.greenOnly);
        expect(controller.visibleRows, hasLength(74));
        controller.followSecondPass(following: false);
        expect(shown(), (74, 33, 33, 0, allOfThem.score));
      });

      test('a job that ends without an answer counts the quick verdicts '
          'again', () async {
        // Act: followed, then the job ended with no answer.
        controller
          ..followSecondPass(following: true)
          ..followSecondPass(following: false);

        // Assert
        expect(controller.checkingRest, isFalse);
        expect(controller.isStillChecking(first.dishes[100]), isFalse);
        expect(shown(), (34, 33, 73, 0, VerdictCounts.of(menu, first).score));
      });

      test('a rules analysis is never still being checked', () async {
        // Arrange: the same verdicts, from the rules.
        final rules = MenuAnalysed(
          dishes: first.dishes,
          unclassified: const <String>[],
          engine: const RulesEngine(reason: MenuAnalysisFailureReason.timeout),
          analysedAt: _readAt,
          schemaVersion: MenuAnalysed.currentSchemaVersion,
        );
        repository.stub(long, MenuFetched(menu: menu, analysis: rules));
        await controller.open(long);

        // Act
        controller.followSecondPass(following: true);

        // Assert
        expect(controller.checkingRest, isFalse);
        expect(controller.redCount, 73);
        expect(controller.stillCheckingCount, 0);
      });
    });

    test('verdicts naming a dish the menu lacks are refused', () async {
      await controller.open(wolt);
      final stranger = _scan(wolt, <String>['Steak', 'Pasta', 'Fish', 'Eggs']);

      final replaced = await controller.adoptImprovement(
        stranger,
        _green(stranger),
      );

      expect(replaced, isFalse);
      expect(controller.analysis, firstAnswer);
    });
  });
}
