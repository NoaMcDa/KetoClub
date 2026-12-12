import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/models/place.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/services/storage/visit_history_store.dart';

import '../../fakes/fake_clock.dart';

/// A venue this suite records visits for.
const VenueRef _woltRef = VenueRef(source: MenuSource.wolt, platformId: 'x');

/// The same platform id on another platform: a different menu.
const VenueRef _tenbisRef = VenueRef(
  source: MenuSource.tenbis,
  platformId: 'x',
);

/// A restaurant a menu can be named after (issue #651).
const RestaurantPlace _place = RestaurantPlace(
  id: 'osm:node/42',
  name: 'Vitrina',
  address: 'Herzl 10, Tel Aviv',
  city: 'Tel Aviv',
  latitude: 32.0625,
  longitude: 34.7698,
);

/// The time every suite's clock starts at.
final DateTime _start = DateTime.utc(2026, 10, 8, 12);

/// Asserts the [VisitHistoryStore] contract against the implementation
/// [build] returns. Call this from each implementation's own test file —
/// including the fake — passing a factory that returns a fresh, virgin
/// instance stamped by the given clock on every call (architecture.md
/// §18.1, Liskov).
void runVisitHistoryStoreContract(
  String name,
  VisitHistoryStore Function(FakeClock clock) build,
) {
  group('$name (VisitHistoryStore contract)', () {
    late FakeClock clock;
    late VisitHistoryStore store;

    setUp(() {
      clock = FakeClock(_start);
      store = build(clock);
    });

    test('read on a virgin store returns null', () async {
      expect(await store.read(_woltRef), isNull);
    });

    test('entries on a virgin store is empty', () async {
      expect(await store.entries(), isEmpty);
    });

    test('the first visit opens and last-opens now, once', () async {
      // Act
      await store.recordVisit(_woltRef, name: 'Vitrina');

      // Assert
      final entry = await store.read(_woltRef);
      expect(entry, isNotNull);
      expect(entry!.ref, _woltRef);
      expect(entry.name, 'Vitrina');
      expect(entry.firstOpenedAt, _start);
      expect(entry.lastOpenedAt, _start);
      expect(entry.openCount, 1);
      expect(await store.entries(), <VisitEntry>[entry]);
    });

    test('a later visit counts again and moves only the last-opened '
        'time', () async {
      // Arrange
      await store.recordVisit(_woltRef);
      clock.advance(const Duration(hours: 3));

      // Act
      await store.recordVisit(_woltRef);

      // Assert
      final entry = (await store.read(_woltRef))!;
      expect(entry.openCount, 2);
      expect(entry.firstOpenedAt, _start);
      expect(entry.lastOpenedAt, _start.add(const Duration(hours: 3)));
    });

    test('a reopening within the window is the same visit: it counts no '
        'new opening but moves the last-opened time (issue #591)', () async {
      // Arrange: a reload, a moment before the window closes.
      await store.recordVisit(_woltRef);
      clock.advance(sameVisitWindow - const Duration(minutes: 1));

      // Act
      await store.recordVisit(_woltRef, redCount: 3);

      // Assert
      final entry = (await store.read(_woltRef))!;
      expect(entry.openCount, 1);
      expect(entry.lastOpenedAt, clock.now());
      expect(entry.redCount, 3);

      // Act: once the window has passed, it is a visit again.
      clock.advance(sameVisitWindow);
      await store.recordVisit(_woltRef);

      // Assert
      expect((await store.read(_woltRef))!.openCount, 2);
    });

    test('a null never erases a recorded value', () async {
      // Arrange
      await store.recordVisit(
        _woltRef,
        name: 'Vitrina',
        city: 'Tel Aviv',
        dishCount: 20,
        score: 7.5,
        greenCount: 4,
        yellowCount: 6,
      );

      // Act
      await store.recordVisit(_woltRef);

      // Assert
      final entry = (await store.read(_woltRef))!;
      expect(entry.name, 'Vitrina');
      expect(entry.city, 'Tel Aviv');
      expect(entry.dishCount, 20);
      expect(entry.score, 7.5);
      expect(entry.greenCount, 4);
      expect(entry.yellowCount, 6);
    });

    test('a non-null value replaces the recorded one', () async {
      // Arrange
      await store.recordVisit(
        _woltRef,
        name: 'Vitrina',
        city: 'Tel Aviv',
        dishCount: 20,
        score: 7.5,
        greenCount: 4,
        yellowCount: 6,
      );

      // Act
      await store.recordVisit(
        _woltRef,
        name: 'Vitrina Lilienblum',
        city: 'Jaffa',
        dishCount: 22,
        score: 6,
        greenCount: 3,
        yellowCount: 7,
      );

      // Assert
      final entry = (await store.read(_woltRef))!;
      expect(entry.name, 'Vitrina Lilienblum');
      expect(entry.city, 'Jaffa');
      expect(entry.dishCount, 22);
      expect(entry.score, 6);
      expect(entry.greenCount, 3);
      expect(entry.yellowCount, 7);
    });

    test('rename sets both name and city', () async {
      // Arrange
      await store.recordVisit(_woltRef, name: 'Old', city: 'Haifa');

      // Act
      await store.rename(_woltRef, name: 'New', city: 'Tel Aviv');

      // Assert
      final entry = (await store.read(_woltRef))!;
      expect(entry.name, 'New');
      expect(entry.city, 'Tel Aviv');
      expect(entry.openCount, 1);
      expect(entry.lastOpenedAt, _start);
    });

    test('rename with nulls clears both name and city', () async {
      // Arrange
      await store.recordVisit(_woltRef, name: 'Old', city: 'Haifa');

      // Act
      await store.rename(_woltRef, name: null, city: null);

      // Assert
      final entry = (await store.read(_woltRef))!;
      expect(entry.name, isNull);
      expect(entry.city, isNull);
    });

    test('setPlace names the entry after the place and keeps it, shared '
        'or not (issue #651)', () async {
      // Arrange
      await store.recordVisit(_woltRef, name: 'Old', city: 'Haifa');

      // Act
      await store.setPlace(_woltRef, _place, shared: true);

      // Assert
      final entry = (await store.read(_woltRef))!;
      expect(entry.place, _place);
      expect(entry.placeShared, isTrue);
      expect(entry.name, 'Vitrina');
      expect(entry.city, 'Tel Aviv');
      expect(entry.openCount, 1);
    });

    test('setPlace keeps the city when the place names none, and a later '
        'visit or rename keeps the place', () async {
      // Arrange
      await store.recordVisit(_woltRef, name: 'Old', city: 'Haifa');
      const noCity = RestaurantPlace(
        id: 'hand:32.00000,34.80000:0000abcd',
        name: 'Corner',
        latitude: 32,
        longitude: 34.8,
      );

      // Act
      await store.setPlace(_woltRef, noCity, shared: false);
      clock.advance(const Duration(hours: 1));
      await store.recordVisit(_woltRef, dishCount: 3);
      await store.rename(_woltRef, name: 'Mine', city: null);

      // Assert
      final entry = (await store.read(_woltRef))!;
      expect(entry.place, noCity);
      expect(entry.placeShared, isFalse);
      expect(entry.name, 'Mine');
      expect(entry.dishCount, 3);
    });

    test('setPlace of a ref with no entry creates none', () async {
      // Act
      await store.setPlace(_woltRef, _place, shared: true);

      // Assert
      expect(await store.read(_woltRef), isNull);
    });

    test('rename of a ref with no entry creates none', () async {
      // Act
      await store.rename(_woltRef, name: 'New', city: 'Tel Aviv');

      // Assert
      expect(await store.read(_woltRef), isNull);
      expect(await store.entries(), isEmpty);
    });

    test('remove deletes only that entry', () async {
      // Arrange
      await store.recordVisit(_woltRef);
      await store.recordVisit(_tenbisRef);

      // Act
      await store.remove(_woltRef);

      // Assert
      expect(await store.read(_woltRef), isNull);
      expect(await store.read(_tenbisRef), isNotNull);
      expect(await store.entries(), hasLength(1));
    });

    test('remove of a ref with no entry completes', () async {
      await expectLater(store.remove(_woltRef), completes);
    });

    test('restore puts a removed entry back exactly as it was '
        '(issue #640)', () async {
      // Arrange: opened twice, then removed a day later.
      await store.recordVisit(_woltRef, name: 'Vitrina', dishCount: 3);
      clock.advance(const Duration(days: 2));
      await store.recordVisit(_woltRef);
      final before = (await store.read(_woltRef))!;
      await store.remove(_woltRef);
      clock.advance(const Duration(days: 1));

      // Act
      await store.restore(before);

      // Assert: no time stamped and no opening counted.
      expect(await store.read(_woltRef), before);
      expect(await store.entries(), <VisitEntry>[before]);
    });

    test('clear removes every entry', () async {
      // Arrange
      await store.recordVisit(_woltRef);
      await store.recordVisit(_tenbisRef);

      // Act
      await store.clear();

      // Assert
      expect(await store.entries(), isEmpty);
      expect(await store.read(_woltRef), isNull);
    });

    test('entries are keyed by the whole ref, platform included', () async {
      // Act
      await store.recordVisit(_woltRef, name: 'On Wolt');
      await store.recordVisit(_tenbisRef, name: 'On 10bis');

      // Assert
      expect((await store.read(_woltRef))!.name, 'On Wolt');
      expect((await store.read(_tenbisRef))!.name, 'On 10bis');
      final refs = (await store.entries()).map((e) => e.ref).toSet();
      expect(refs, <VenueRef>{_woltRef, _tenbisRef});
    });
  });
}
