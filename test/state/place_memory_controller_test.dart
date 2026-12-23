import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/models/analysis.dart';
import 'package:ketoclub/models/menu.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/services/storage/my_places_store.dart';
import 'package:ketoclub/state/place_memory_controller.dart';

import '../fakes/fake_clock.dart';
import '../fakes/fake_my_places_store.dart';

const VenueRef _ref = VenueRef(source: MenuSource.wolt, platformId: 'grill');

DishRow _row(String name, {String category = 'Grill', String id = '1'}) =>
    DishRow(
      dish: Dish(
        id: id,
        name: name,
        description: '',
        price: 80,
        options: const <DishOption>[],
      ),
      category: category,
    );

void main() {
  late FakeMyPlacesStore store;
  late FakeClock clock;
  late PlaceMemoryController controller;

  setUp(() {
    store = FakeMyPlacesStore();
    clock = FakeClock(DateTime.utc(2026, 12, 3, 20));
    controller = PlaceMemoryController(store, clock);
  });

  tearDown(() => controller.dispose());

  group('PlaceMemoryController (issue #655)', () {
    test('before load nothing is liked and changes do nothing', () async {
      // Act
      await controller.toggleLiked();
      await controller.saveFeedback(_row('A'), (
        worked: true,
        waiterLine: null,
        note: null,
        asUsual: false,
      ));
      await controller.clearFeedback(_row('A'));

      // Assert
      expect(controller.liked, isFalse);
      expect(controller.ref, isNull);
      expect(store.writeCalls, isEmpty);
    });

    test('load reads what is kept for the menu', () async {
      // Arrange
      store.seed(const PlaceMemory(ref: _ref).withLiked(clock.now()));
      var notified = 0;
      controller.addListener(() => notified++);

      // Act
      await controller.load(_ref);

      // Assert
      expect(controller.liked, isTrue);
      expect(notified, 1);
    });

    test('toggleLiked likes with the name and city, then unlikes', () async {
      // Arrange
      await controller.load(_ref);

      // Act
      await controller.toggleLiked(name: 'Grill bar', city: 'Tel Aviv');

      // Assert
      expect(controller.liked, isTrue);
      final kept = await store.read(_ref);
      expect(kept!.name, 'Grill bar');
      expect(kept.city, 'Tel Aviv');
      expect(kept.likedAt, clock.now());

      // Act: again.
      await controller.toggleLiked();

      // Assert: nothing left, so the record goes.
      expect(controller.liked, isFalse);
      expect(await store.read(_ref), isNull);
    });

    test('saveFeedback keeps the outcome, the line and the note, and finds '
        'the dish again after a refresh gives it a new id', () async {
      // Arrange
      await controller.load(_ref);

      // Act
      await controller.saveFeedback(_row('Entrecote'), (
        worked: true,
        waiterLine: '  Salad instead of fries.  ',
        note: '',
        asUsual: false,
      ));

      // Assert
      final outcome = controller.outcomeFor(_row('entrecote', id: '99'));
      expect(outcome!.worked, isTrue);
      expect(outcome.waiterLine, 'Salad instead of fries.');
      expect(outcome.note, isNull);
      expect(controller.lastWorked!.name, 'Entrecote');
      expect(controller.usual, isNull);
    });

    test('asUsual on a dish that worked makes it the usual order; saving '
        'it again without asUsual drops it', () async {
      // Arrange
      await controller.load(_ref);
      final row = _row('Entrecote');

      // Act
      await controller.saveFeedback(row, (
        worked: true,
        waiterLine: 'No fries.',
        note: null,
        asUsual: true,
      ));

      // Assert
      expect(controller.usual!.dishName, 'Entrecote');
      expect(controller.usual!.waiterLine, 'No fries.');
      expect(controller.isUsual(row), isTrue);
      expect(controller.isUsual(_row('Kebab')), isFalse);

      // Act
      await controller.saveFeedback(row, (
        worked: true,
        waiterLine: 'No fries.',
        note: null,
        asUsual: false,
      ));

      // Assert
      expect(controller.usual, isNull);
    });

    test('a dish that did not work is never the usual order', () async {
      // Arrange
      await controller.load(_ref);

      // Act
      await controller.saveFeedback(_row('Kebab'), (
        worked: false,
        waiterLine: null,
        note: 'Breadcrumbs.',
        asUsual: true,
      ));

      // Assert
      expect(controller.usual, isNull);
      expect(controller.outcomeFor(_row('Kebab'))!.note, 'Breadcrumbs.');
      expect(controller.lastWorked, isNull);
    });

    test('clearFeedback forgets the dish and its usual order', () async {
      // Arrange
      await controller.load(_ref);
      final row = _row('Entrecote');
      await controller.saveFeedback(row, (
        worked: true,
        waiterLine: null,
        note: null,
        asUsual: true,
      ));

      // Act
      await controller.clearFeedback(row);
      await controller.written;

      // Assert
      expect(controller.outcomeFor(row), isNull);
      expect(controller.usual, isNull);
      expect(await store.read(_ref), isNull);
    });

    test('writes reach the store in the order they were asked for', () async {
      // Arrange
      await controller.load(_ref);

      // Act: not awaited one by one.
      final first = controller.toggleLiked();
      final second = controller.saveFeedback(_row('A'), (
        worked: true,
        waiterLine: null,
        note: null,
        asUsual: false,
      ));
      await Future.wait([first, second]);

      // Assert
      expect(store.writeCalls, hasLength(2));
      expect(store.writeCalls.last.liked, isTrue);
      expect(store.writeCalls.last.dishes, hasLength(1));
    });

    test('a load that finishes after dispose notifies no one', () async {
      // Arrange
      final closing = PlaceMemoryController(store, clock)
        ..addListener(() => fail('notified after dispose'));

      // Act
      final pending = closing.load(_ref);
      closing.dispose();
      await pending;
    });

    test('a slower earlier load does not overwrite a later one', () async {
      // Arrange
      const other = VenueRef(source: MenuSource.wolt, platformId: 'other');
      store.seed(const PlaceMemory(ref: other).withLiked(clock.now()));

      // Act
      final first = controller.load(_ref);
      final second = controller.load(other);
      await Future.wait([first, second]);

      // Assert
      expect(controller.ref, other);
      expect(controller.liked, isTrue);
    });
  });
}
