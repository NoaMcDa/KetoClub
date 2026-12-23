import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/models/analysis.dart';
import 'package:ketoclub/models/menu.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/services/storage/menu_cache.dart';
import 'package:ketoclub/services/storage/settings_store.dart';
import 'package:ketoclub/services/storage/visit_history_store.dart';
import 'package:ketoclub/state/saved_controller.dart';
import 'package:ketoclub/utils/menu_name.dart';

import '../fakes/fake_clock.dart';
import '../fakes/fake_menu_repository.dart';
import '../fakes/fake_settings_store.dart';
import '../fakes/fake_visit_history_store.dart';

const VenueRef _woltRef = VenueRef(source: MenuSource.wolt, platformId: 'a');
const VenueRef _tenbisRef = VenueRef(
  source: MenuSource.tenbis,
  platformId: 'b',
);

/// A minimal, valid [Menu] for [ref] fetched at [fetchedAt], with one dish.
Menu _menuWith(VenueRef ref, DateTime fetchedAt, {String dish = 'סטייק'}) =>
    Menu(
      venueRef: ref,
      currency: 'ILS',
      fetchedAt: fetchedAt,
      categories: <MenuCategory>[
        MenuCategory(
          id: 'c1',
          name: 'Mains',
          dishes: <Dish>[
            Dish(
              id: 'd1',
              name: dish,
              description: '',
              price: 40,
              options: const [],
            ),
          ],
        ),
      ],
    );

/// A visit to [ref] last opened at [openedAt], with an optional snapshot.
VisitEntry _visit(
  VenueRef ref,
  DateTime openedAt, {
  int? dishCount,
  double? score,
  int? greenCount,
  int? yellowCount,
}) => VisitEntry(
  ref: ref,
  firstOpenedAt: openedAt,
  lastOpenedAt: openedAt,
  openCount: 1,
  dishCount: dishCount,
  score: score,
  greenCount: greenCount,
  yellowCount: yellowCount,
);

void main() {
  group('SavedController', () {
    late FakeMenuRepository repository;
    late FakeVisitHistoryStore history;
    late SavedController controller;

    /// Caches [ref]'s one-dish menu and records a visit to it, both at
    /// [at] — the state opening a menu leaves behind.
    void seedOpened(VenueRef ref, DateTime at, {MenuAnalysis? analysis}) {
      repository.seedCache(
        CachedMenu(menu: _menuWith(ref, at), analysis: analysis),
      );
      history.seed(_visit(ref, at));
    }

    setUp(() {
      repository = FakeMenuRepository();
      history = FakeVisitHistoryStore(FakeClock(DateTime.utc(2026)));
      controller = SavedController(repository, history);
    });

    test('entries is empty before load', () {
      expect(controller.entries, isEmpty);
      expect(controller.isLoading, isFalse);
    });

    test('load lists a visit joined with its cached menu', () async {
      // Arrange
      seedOpened(_woltRef, DateTime.utc(2026));

      // Act
      await controller.load();

      // Assert
      final entry = controller.entries.single;
      expect(entry.ref, _woltRef);
      expect(entry.isCached, isTrue);
      expect(entry.cached?.ref, _woltRef);
      expect(entry.dishCount, 1);
    });

    test('load does not list a cached menu with no visit', () async {
      // Arrange
      repository.seedCache(
        CachedMenu(menu: _menuWith(_woltRef, DateTime.utc(2026))),
      );

      // Act
      await controller.load();

      // Assert
      expect(controller.entries, isEmpty);
    });

    test('load lists a visit with no cached menu, with the snapshot '
        'counts', () async {
      // Arrange
      history.seed(
        _visit(
          _woltRef,
          DateTime.utc(2026),
          dishCount: 12,
          score: 6.5,
          greenCount: 4,
          yellowCount: 3,
        ),
      );

      // Act
      await controller.load();

      // Assert
      final entry = controller.entries.single;
      expect(entry.isCached, isFalse);
      expect(entry.cached, isNull);
      expect(entry.isPinned, isFalse);
      expect(entry.dishCount, 12);
      expect(entry.score, 6.5);
      expect(entry.greenCount, 4);
      expect(entry.yellowCount, 3);
      expect(entry.engine, isNull);
    });

    test('a cached analysis wins over the visit snapshot', () async {
      // Arrange
      repository.seedCache(
        CachedMenu(
          menu: _menuWith(_woltRef, DateTime.utc(2026)),
          analysis: MenuAnalysed(
            dishes: const <AnalysedDish>[
              AnalysedDish(
                dishId: 'd1',
                name: 'סטייק',
                verdict: DishVerdict.orderAsIs,
                why: 'No starch.',
              ),
            ],
            unclassified: const <String>[],
            engine: const ModelEngine(model: 'test/model', version: '0.4'),
            analysedAt: DateTime.utc(2026),
          ),
        ),
      );
      history.seed(
        _visit(
          _woltRef,
          DateTime.utc(2026),
          dishCount: 9,
          score: 2,
          greenCount: 0,
          yellowCount: 2,
        ),
      );

      // Act
      await controller.load();

      // Assert
      final entry = controller.entries.single;
      expect(entry.score, 10.0);
      expect(entry.greenCount, 1);
      expect(entry.yellowCount, 0);
      expect(entry.dishCount, 1);
      expect(
        entry.engine,
        const ModelEngine(model: 'test/model', version: '0.4'),
      );
    });

    test(
      'an unanalysed cached menu falls back to the snapshot score',
      () async {
        // Arrange
        repository.seedCache(
          CachedMenu(menu: _menuWith(_woltRef, DateTime.utc(2026))),
        );
        history.seed(
          _visit(
            _woltRef,
            DateTime.utc(2026),
            score: 5,
            greenCount: 1,
            yellowCount: 1,
          ),
        );

        // Act
        await controller.load();

        // Assert
        final entry = controller.entries.single;
        expect(entry.score, 5.0);
        expect(entry.greenCount, 1);
        expect(entry.yellowCount, 1);
      },
    );

    group('an English menu (issue #610)', () {
      test('is flagged and shows no score, counts or engine, even from an '
          'older snapshot', () async {
        // Arrange: no analysis (D40), but a visit an older build scored.
        repository.seedCache(
          CachedMenu(
            menu: _menuWith(_woltRef, DateTime.utc(2026), dish: 'Ribeye steak'),
          ),
        );
        history.seed(
          _visit(
            _woltRef,
            DateTime.utc(2026),
            dishCount: 1,
            score: 5,
            greenCount: 1,
            yellowCount: 1,
          ),
        );

        // Act
        await controller.load();

        // Assert
        final entry = controller.entries.single;
        expect(entry.inUnservedLanguage, isTrue);
        expect(entry.dishCount, 1);
        expect(entry.score, isNull);
        expect(entry.greenCount, isNull);
        expect(entry.yellowCount, isNull);
        expect(entry.redCount, isNull);
        expect(entry.engine, isNull);
      });

      test('a Hebrew menu is not flagged', () async {
        // Arrange
        seedOpened(_woltRef, DateTime.utc(2026));

        // Act
        await controller.load();

        // Assert
        expect(controller.entries.single.inUnservedLanguage, isFalse);
      });

      test('a gone menu is not flagged: its language is unknown', () async {
        // Arrange
        history.seed(_visit(_woltRef, DateTime.utc(2026), score: 5));

        // Act
        await controller.load();

        // Assert
        final entry = controller.entries.single;
        expect(entry.inUnservedLanguage, isFalse);
        expect(entry.score, 5.0);
      });
    });

    test('a scan names its origin from the cached menu (issue #609)', () async {
      // Arrange
      const scanRef = VenueRef(source: MenuSource.scan, platformId: 'abc');
      seedOpened(scanRef, DateTime.utc(2026));

      // Act
      await controller.load();

      // Assert: no dish has a page, so it was pasted.
      expect(controller.entries.single.scanOrigin, ScanOrigin.paste);
    });

    test('score and counts are null when neither side has them', () async {
      // Arrange
      seedOpened(_woltRef, DateTime.utc(2026));

      // Act
      await controller.load();

      // Assert
      final entry = controller.entries.single;
      expect(entry.score, isNull);
      expect(entry.greenCount, isNull);
      expect(entry.yellowCount, isNull);
    });

    test(
      'a scan with no cached copy is gone; a platform menu is not',
      () async {
        // Arrange
        const scanRef = VenueRef(source: MenuSource.scan, platformId: 'ff');
        // A restaurant's on the map: the shared store serves it again.
        const placeRef = VenueRef(
          source: MenuSource.scan,
          platformId: 'place/osm:node/1',
        );
        history
          ..seed(_visit(scanRef, DateTime.utc(2026)))
          ..seed(_visit(placeRef, DateTime.utc(2026)))
          ..seed(_visit(_woltRef, DateTime.utc(2026, 1, 2)));

        // Act
        await controller.load();

        // Assert
        final byRef = {for (final e in controller.entries) e.ref: e};
        expect(byRef[scanRef]!.isGone, isTrue);
        expect(byRef[_woltRef]!.isGone, isFalse);
        expect(byRef[placeRef]!.isGone, isFalse);
      },
    );

    test('load orders entries by when they were last opened, not '
        'fetched', () async {
      // Arrange: the wolt menu was fetched later but opened earlier.
      repository
        ..seedCache(
          CachedMenu(menu: _menuWith(_woltRef, DateTime.utc(2026, 1, 9))),
        )
        ..seedCache(
          CachedMenu(menu: _menuWith(_tenbisRef, DateTime.utc(2026))),
        );
      history
        ..seed(_visit(_woltRef, DateTime.utc(2026, 1, 3)))
        ..seed(_visit(_tenbisRef, DateTime.utc(2026, 1, 5)));

      // Act
      await controller.load();

      // Assert
      expect(controller.entries.map((e) => e.ref).toList(), [
        _tenbisRef,
        _woltRef,
      ]);
    });

    test('load toggles isLoading true then false', () async {
      // Arrange
      final states = <bool>[];
      controller.addListener(() => states.add(controller.isLoading));

      // Act
      await controller.load();

      // Assert
      expect(states, [true, false]);
    });

    test('with no history store, nothing is listed', () async {
      // Arrange
      repository.seedCache(
        CachedMenu(menu: _menuWith(_woltRef, DateTime.utc(2026))),
      );
      final bare = SavedController(repository);

      // Act
      await bare.load();

      // Assert
      expect(bare.entries, isEmpty);
    });

    group('remove and its undo (issue #640)', () {
      const scanRef = VenueRef(source: MenuSource.scan, platformId: 'beef');

      test('remove takes the row out at once and returns it', () async {
        // Arrange
        seedOpened(_woltRef, DateTime.utc(2026));
        await controller.load();
        var notified = 0;
        controller.addListener(() => notified++);

        // Act: read before any write has had a turn.
        final removal = controller.remove(_woltRef);

        // Assert
        expect(removal?.entry.ref, _woltRef);
        expect(controller.entries, isEmpty);
        expect(notified, 1);
      });

      group("Explore's last venue (R5 T3)", () {
        late FakeSettingsStore settings;

        setUp(() {
          settings = FakeSettingsStore(
            initial: const AppSettings(lastVenue: _woltRef),
          );
          controller = SavedController(repository, history, settings);
        });

        test('removing the last venue clears it, and Undo writes it '
            'back', () async {
          // Arrange
          seedOpened(_woltRef, DateTime.utc(2026));
          await controller.load();

          // Act
          final removal = controller.remove(_woltRef)!;
          await controller.written;

          // Assert
          expect((await settings.read()).lastVenue, isNull);

          // Act: undo.
          await controller.restore(removal);

          // Assert
          expect((await settings.read()).lastVenue, _woltRef);
        });

        test('removing another menu leaves the last venue alone', () async {
          // Arrange
          seedOpened(_woltRef, DateTime.utc(2026));
          seedOpened(_tenbisRef, DateTime.utc(2026, 1, 2));
          await controller.load();

          // Act
          final removal = controller.remove(_tenbisRef)!;
          await controller.written;
          await controller.restore(removal);

          // Assert
          expect((await settings.read()).lastVenue, _woltRef);
        });

        test('an Undo after another menu was opened keeps that one as the '
            'last venue', () async {
          // Arrange
          seedOpened(_woltRef, DateTime.utc(2026));
          await controller.load();
          final removal = controller.remove(_woltRef)!;
          await controller.written;
          await settings.update(
            (latest) => latest.copyWith(lastVenue: _tenbisRef),
          );

          // Act
          await controller.restore(removal);

          // Assert
          expect((await settings.read()).lastVenue, _tenbisRef);
        });
      });

      test('remove deletes the visit and the cached menu straight away, '
          'with nothing else asked of it', () async {
        // Arrange
        seedOpened(_woltRef, DateTime.utc(2026));
        await controller.load();

        // Act: no undo window is waited out and nothing commits it.
        controller.remove(_woltRef);
        await controller.written;

        // Assert: a controller made afresh, as after a reload, lists
        // nothing.
        expect(history.removedRefs, [_woltRef]);
        expect(repository.removedRefs, [_woltRef]);
        expect(await history.read(_woltRef), isNull);
        expect(await repository.cached(_woltRef), isNull);
        final reloaded = SavedController(repository, history);
        await reloaded.load();
        expect(reloaded.entries, isEmpty);
      });

      test('the history has the menu gone before any timer or frame: only '
          'microtasks stand between the tap and the delete', () async {
        // Arrange
        seedOpened(_woltRef, DateTime.utc(2026));
        seedOpened(_tenbisRef, DateTime.utc(2026, 1, 2));
        await controller.load();

        // Act
        controller.remove(_woltRef);
        for (var turn = 0; turn < 10; turn++) {
          await Future<void>.microtask(() {});
        }

        // Assert: what Settings counts (the history's entries) is right.
        expect((await history.entries()).map((e) => e.ref), [_tenbisRef]);
      });

      test('remove returns null and changes nothing for an absent '
          'ref', () async {
        // Arrange
        seedOpened(_woltRef, DateTime.utc(2026));
        await controller.load();

        // Act
        final removal = controller.remove(_tenbisRef);
        await controller.written;

        // Assert
        expect(removal, isNull);
        expect(controller.entries, hasLength(1));
        expect(history.removedRefs, isEmpty);
        expect(repository.removedRefs, isEmpty);
      });

      test('restore puts the row back at once, keeping most-recent-first '
          'order', () async {
        // Arrange
        seedOpened(_woltRef, DateTime.utc(2026));
        seedOpened(_tenbisRef, DateTime.utc(2026, 1, 2));
        await controller.load();
        final removal = controller.remove(_tenbisRef)!;

        // Act: read before the writes have run.
        final restored = controller.restore(removal);

        // Assert
        expect(controller.entries.map((e) => e.ref).toList(), [
          _tenbisRef,
          _woltRef,
        ]);
        await restored;
      });

      test('restore writes the visit, the cached menu, its analysis and '
          'its Keep pin back as they were', () async {
        // Arrange: a kept, analysed menu opened three times under a name.
        final analysis = MenuAnalysed(
          dishes: const <AnalysedDish>[
            AnalysedDish(
              dishId: 'd1',
              name: 'סטייק',
              verdict: DishVerdict.orderAsIs,
              why: 'בשר.',
            ),
          ],
          unclassified: const <String>[],
          engine: const ModelEngine(model: 'served-model', version: '0.4'),
          analysedAt: DateTime.utc(2026),
        );
        final cached = CachedMenu(
          menu: _menuWith(_woltRef, DateTime.utc(2026)),
          analysis: analysis,
        );
        repository.seedCache(cached);
        final visit = VisitEntry(
          ref: _woltRef,
          name: 'Vitrina',
          city: 'Tel Aviv',
          firstOpenedAt: DateTime.utc(2025, 12),
          lastOpenedAt: DateTime.utc(2026),
          openCount: 3,
          dishCount: 1,
          score: 10,
          greenCount: 1,
          yellowCount: 0,
          redCount: 0,
        );
        history.seed(visit);
        await repository.pin(_woltRef);
        await controller.load();
        final before = controller.entries.single;
        expect(before.isPinned, isTrue);

        // Act
        final removal = controller.remove(_woltRef)!;
        await controller.written;
        expect(await repository.cached(_woltRef), isNull);
        await controller.restore(removal);

        // Assert: both stores hold what they held, and a fresh read lists
        // the very same row.
        expect(await history.read(_woltRef), visit);
        expect(await repository.cached(_woltRef), cached);
        expect(repository.restoreCalls.single, (entry: cached, pinned: true));
        final reloaded = SavedController(repository, history);
        await reloaded.load();
        expect(reloaded.entries.single, before);
        expect(reloaded.entries.single.isPinned, isTrue);
      });

      test('an Undo pressed before the delete has been written still '
          'leaves the menu in both stores', () async {
        // Arrange
        seedOpened(_woltRef, DateTime.utc(2026));
        await controller.load();

        // Act: both asked for in the same turn; the writes run in order.
        final removal = controller.remove(_woltRef)!;
        await controller.restore(removal);

        // Assert
        expect(history.removedRefs, [_woltRef]);
        expect(await history.read(_woltRef), isNotNull);
        expect(await repository.cached(_woltRef), isNotNull);
        expect(controller.entries.single.ref, _woltRef);
      });

      test('a row with no cached copy is restored to the history '
          'alone', () async {
        // Arrange
        history.seed(_visit(_woltRef, DateTime.utc(2026), dishCount: 4));
        await controller.load();

        // Act
        final removal = controller.remove(_woltRef)!;
        await controller.restore(removal);

        // Assert
        expect((await history.read(_woltRef))!.dishCount, 4);
        expect(repository.restoreCalls, isEmpty);
      });

      test('a scan, the only copy of its menu, comes back while its undo '
          'is offered', () async {
        // Arrange
        seedOpened(scanRef, DateTime.utc(2026));
        await controller.load();

        // Act
        final removal = controller.remove(scanRef)!;
        await controller.written;
        await controller.restore(removal);

        // Assert
        expect(await repository.cached(scanRef), isNotNull);
        expect(controller.entries.single.isGone, isFalse);
      });

      test('once forgotten, a removal cannot be undone and its copy is '
          'gone', () async {
        // Arrange
        seedOpened(scanRef, DateTime.utc(2026));
        await controller.load();
        final removal = controller.remove(scanRef)!;
        await controller.written;

        // Act: the undo is no longer offered; a late Undo changes nothing.
        controller.forget(removal);
        await controller.restore(removal);

        // Assert
        expect(controller.entries, isEmpty);
        expect(await history.read(scanRef), isNull);
        expect(await repository.cached(scanRef), isNull);
        expect(history.restoredEntries, isEmpty);
        expect(repository.restoreCalls, isEmpty);
      });

      test('forgetting a removal before its delete was written keeps no '
          'copy', () async {
        // Arrange
        seedOpened(scanRef, DateTime.utc(2026));
        await controller.load();

        // Act
        final removal = controller.remove(scanRef)!;
        controller.forget(removal);
        await controller.written;
        await controller.restore(removal);

        // Assert
        expect(await repository.cached(scanRef), isNull);
        expect(repository.restoreCalls, isEmpty);
      });

      test('a removal is undone once: a second Undo, and a forget after '
          'the Undo, change nothing', () async {
        // Arrange
        seedOpened(_woltRef, DateTime.utc(2026));
        await controller.load();
        final removal = controller.remove(_woltRef)!;

        // Act: Undo, then the bar closes (forget) before the write-back
        // has run, then a stray second Undo.
        final restored = controller.restore(removal);
        controller.forget(removal);
        await restored;
        await controller.restore(removal);

        // Assert: the cached menu was written back exactly once.
        expect(repository.restoreCalls, hasLength(1));
        expect(history.restoredEntries, hasLength(1));
        expect(controller.entries.single.ref, _woltRef);
      });

      test('removing the same menu again after an Undo is its own removal: '
          'forgetting the first does not settle the second', () async {
        // Arrange
        seedOpened(_woltRef, DateTime.utc(2026));
        await controller.load();
        final first = controller.remove(_woltRef)!;
        await controller.restore(first);

        // Act: removed again while the first bar is still closing.
        final second = controller.remove(_woltRef)!;
        controller.forget(first);
        await controller.restore(second);

        // Assert
        expect(await history.read(_woltRef), isNotNull);
        expect(await repository.cached(_woltRef), isNotNull);
        expect(controller.entries.single.ref, _woltRef);
      });

      test('two removals are each written, and each has its own '
          'undo', () async {
        // Arrange
        seedOpened(_woltRef, DateTime.utc(2026));
        seedOpened(_tenbisRef, DateTime.utc(2026, 1, 2));
        await controller.load();

        // Act
        final first = controller.remove(_woltRef)!;
        final second = controller.remove(_tenbisRef)!;
        controller.forget(first);
        await controller.restore(second);

        // Assert
        expect(history.removedRefs, [_woltRef, _tenbisRef]);
        expect(await history.read(_woltRef), isNull);
        expect(await history.read(_tenbisRef), isNotNull);
        expect(controller.entries.single.ref, _tenbisRef);
      });

      test('an Undo for a menu opened again since keeps the newer visit '
          'and shows it', () async {
        // Arrange
        final clock = FakeClock(DateTime.utc(2026, 2));
        history = FakeVisitHistoryStore(clock);
        controller = SavedController(repository, history);
        seedOpened(_woltRef, DateTime.utc(2026));
        await controller.load();
        final removal = controller.remove(_woltRef)!;
        await controller.written;
        // Opened again some other way: a new visit and a new cached menu.
        repository.seedCache(
          CachedMenu(menu: _menuWith(_woltRef, DateTime.utc(2026, 2))),
        );
        await history.recordVisit(_woltRef, dishCount: 1);

        // Act
        await controller.restore(removal);

        // Assert: nothing written over the newer visit; one row, the new.
        expect(history.restoredEntries, isEmpty);
        expect(repository.restoreCalls, isEmpty);
        expect(
          controller.entries.single.visit.lastOpenedAt,
          DateTime.utc(2026, 2),
        );
      });

      test('a load asked for while a removal is being written does not '
          'list the removed row again', () async {
        // Arrange
        seedOpened(_woltRef, DateTime.utc(2026));
        seedOpened(_tenbisRef, DateTime.utc(2026, 1, 2));
        await controller.load();

        // Act
        controller.remove(_woltRef);
        await controller.load(showLoading: false);

        // Assert
        expect(controller.entries.map((e) => e.ref), [_tenbisRef]);
      });
    });

    test('setPinned flips the row at once and tells the repository', () async {
      // Arrange
      seedOpened(_woltRef, DateTime.utc(2026));
      await controller.load();
      expect(controller.entries.single.isPinned, isFalse);

      // Act
      await controller.setPinned(_woltRef, pinned: true);

      // Assert
      expect(controller.entries.single.isPinned, isTrue);
      expect(repository.pinCalls.single, (ref: _woltRef, pinned: true));
      await controller.load();
      expect(controller.entries.single.isPinned, isTrue);
    });

    test('setPinned false unpins', () async {
      // Arrange
      seedOpened(_woltRef, DateTime.utc(2026));
      await controller.load();
      await controller.setPinned(_woltRef, pinned: true);

      // Act
      await controller.setPinned(_woltRef, pinned: false);

      // Assert
      expect(controller.entries.single.isPinned, isFalse);
    });

    test('setPinned on an unlisted ref changes nothing', () async {
      // Act
      await controller.setPinned(_tenbisRef, pinned: true);

      // Assert
      expect(repository.pinCalls, isEmpty);
    });

    test('setPinned on an uncached entry is ignored', () async {
      // Arrange
      history.seed(_visit(_woltRef, DateTime.utc(2026)));
      await controller.load();
      var notified = 0;
      controller.addListener(() => notified++);

      // Act
      await controller.setPinned(_woltRef, pinned: true);

      // Assert
      expect(repository.pinCalls, isEmpty);
      expect(controller.entries.single.isPinned, isFalse);
      expect(notified, 0);
    });

    group('rename (issue #315)', () {
      const scanRef = VenueRef(source: MenuSource.scan, platformId: 'beef');

      test('writes the trimmed values to the store and rebuilds the '
          'row', () async {
        // Arrange
        seedOpened(scanRef, DateTime.utc(2026));
        await controller.load();
        var notified = 0;
        controller.addListener(() => notified++);

        // Act
        await controller.rename(scanRef, name: '  Café Noam ', city: ' Haifa ');

        // Assert
        expect(history.renameCalls.single.name, 'Café Noam');
        expect(history.renameCalls.single.city, 'Haifa');
        final entry = controller.entries.single;
        expect(entry.venueName, 'Café Noam');
        expect(entry.city, 'Haifa');
        expect(entry.isCached, isTrue);
        expect(entry.visit.openCount, 1);
        expect(notified, 1);
        expect((await history.read(scanRef))!.name, 'Café Noam');
      });

      test('an empty or blank value clears the field', () async {
        // Arrange
        history.seed(
          VisitEntry(
            ref: scanRef,
            name: 'Old',
            city: 'Lod',
            firstOpenedAt: DateTime.utc(2026),
            lastOpenedAt: DateTime.utc(2026),
            openCount: 1,
          ),
        );
        await controller.load();

        // Act
        await controller.rename(scanRef, name: '  ', city: '');

        // Assert
        expect(controller.entries.single.venueName, isNull);
        expect(controller.entries.single.city, isNull);
        expect((await history.read(scanRef))!.name, isNull);
      });

      test('keeps the row where it was in the list', () async {
        // Arrange
        seedOpened(_woltRef, DateTime.utc(2026, 1, 2));
        seedOpened(scanRef, DateTime.utc(2026));
        await controller.load();

        // Act
        await controller.rename(scanRef, name: 'Café Noam', city: null);

        // Assert
        expect(controller.entries.map((e) => e.ref), [_woltRef, scanRef]);
      });

      test('a gone scan row can be renamed', () async {
        // Arrange
        history.seed(_visit(scanRef, DateTime.utc(2026)));
        await controller.load();
        expect(controller.entries.single.isGone, isTrue);

        // Act
        await controller.rename(scanRef, name: 'Café Noam', city: 'Haifa');

        // Assert
        expect(controller.entries.single.venueName, 'Café Noam');
        expect(controller.entries.single.isGone, isTrue);
      });

      test('a ref that is not listed is still written to the store', () async {
        // Act
        await controller.rename(scanRef, name: 'Café Noam', city: null);

        // Assert
        expect(history.renameCalls, hasLength(1));
        expect(controller.entries, isEmpty);
      });
    });
  });

  group('SavedController after the Recent route closes (issue #287)', () {
    late FakeMenuRepository repository;
    late FakeVisitHistoryStore history;
    late SavedController controller;

    setUp(() async {
      repository = FakeMenuRepository();
      history = FakeVisitHistoryStore(FakeClock(DateTime.utc(2026)));
      repository.seedCache(
        CachedMenu(menu: _menuWith(_woltRef, DateTime.utc(2026))),
      );
      history.seed(_visit(_woltRef, DateTime.utc(2026)));
      controller = SavedController(repository, history);
      await controller.load();
    });

    test('a removal made just before the route closes is still written '
        '(issue #640)', () async {
      // Arrange / Act: removed, and the route closes in the same turn.
      controller
        ..remove(_woltRef)
        ..dispose();
      await controller.written;

      // Assert: each store was asked once.
      expect(repository.removedRefs, [_woltRef]);
      expect(history.removedRefs, [_woltRef]);
      expect(await history.read(_woltRef), isNull);
    });

    test('Undo after dispose still puts the menu back, and notifies no '
        'one (issue #640)', () async {
      // Arrange: removed, then the route closes before Undo is pressed.
      final removal = controller.remove(_woltRef)!;
      var notified = 0;
      controller
        ..addListener(() => notified++)
        ..dispose();

      // Act
      await controller.restore(removal);

      // Assert: no throw from a disposed notifier, and never an Undo that
      // does nothing.
      expect(notified, 0);
      expect(await history.read(_woltRef), isNotNull);
      expect(await repository.cached(_woltRef), isNotNull);
    });

    test('a load that resumes after dispose notifies no one', () async {
      // Arrange
      var notified = 0;
      controller.addListener(() => notified++);
      final loading = controller.load(showLoading: false);

      // Act
      controller.dispose();
      await loading;

      // Assert
      expect(notified, 0);
    });
  });
}
