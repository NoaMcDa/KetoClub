import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/services/storage/my_places_store.dart';
import 'package:ketoclub/services/storage/visit_history_store.dart';
import 'package:ketoclub/state/my_places_controller.dart';

import '../fakes/fake_clock.dart';
import '../fakes/fake_my_places_store.dart';
import '../fakes/fake_visit_history_store.dart';

const VenueRef _grill = VenueRef(source: MenuSource.wolt, platformId: 'g');
const VenueRef _sushi = VenueRef(source: MenuSource.wolt, platformId: 's');
const VenueRef _scan = VenueRef(source: MenuSource.scan, platformId: 'ab12');

final DateTime _t = DateTime.utc(2026, 12);

DishMemory _dish(String name, {bool worked = true, int day = 0}) => DishMemory(
  name: name,
  category: '',
  worked: worked,
  markedAt: _t.add(Duration(days: day)),
);

void main() {
  late FakeMyPlacesStore store;
  late FakeVisitHistoryStore history;
  late MyPlacesController controller;

  setUp(() {
    store = FakeMyPlacesStore();
    history = FakeVisitHistoryStore(FakeClock(_t));
    controller = MyPlacesController(store, history);
  });

  group('MyPlacesController (issue #655)', () {
    test('an empty store lists nothing and is loaded after load', () async {
      // Arrange
      final notified = <bool>[];
      controller.addListener(() => notified.add(controller.isLoading));

      // Act
      expect(controller.loaded, isFalse);
      await controller.load();

      // Assert
      expect(controller.loaded, isTrue);
      expect(controller.isEmpty, isTrue);
      expect(notified, [true, false]);
    });

    test('liked places, newest like first, joined to their visits', () async {
      // Arrange
      store
        ..seed(
          const PlaceMemory(ref: _grill)
              .withLiked(_t, name: 'Old name', city: 'TA'),
        )
        ..seed(
          const PlaceMemory(ref: _sushi)
              .withLiked(_t.add(const Duration(days: 2)), name: 'Sushi'),
        )
        ..seed(const PlaceMemory(ref: _scan).withDish(_dish('Salad')));
      history.seed(
        VisitEntry(
          ref: _grill,
          name: 'Grill bar',
          city: 'Herzliya',
          firstOpenedAt: _t,
          lastOpenedAt: _t,
          openCount: 3,
          score: 8.6,
        ),
      );

      // Act
      await controller.load();

      // Assert
      final liked = controller.liked;
      expect(liked.map((p) => p.ref), [_sushi, _grill]);
      final grill = liked.last;
      expect(grill.name, 'Grill bar');
      expect(grill.city, 'Herzliya');
      expect(grill.visits, 3);
      expect(grill.score, 8.6);
      expect(liked.first.name, 'Sushi');
      expect(liked.first.visits, isNull);
      expect(liked.first.score, isNull);
      expect(grill, LikedPlace(memory: grill.memory, visit: grill.visit));
      expect(grill.hashCode, isNotNull);
    });

    test('dishes split into worked and did not, newest first, named by '
        'their place', () async {
      // Arrange
      store
        ..seed(
          const PlaceMemory(ref: _grill)
              .withLiked(_t, name: 'Grill')
              .withDish(_dish('Entrecote'))
              .withDish(_dish('Kebab', worked: false)),
        )
        ..seed(
          const PlaceMemory(ref: _sushi).withDish(_dish('Sashimi', day: 1)),
        );

      // Act
      await controller.load(showLoading: false);

      // Assert
      expect(controller.worked.map((d) => d.dish.name), [
        'Sashimi',
        'Entrecote',
      ]);
      expect(controller.worked.last.placeName, 'Grill');
      expect(controller.worked.first.placeName, isNull);
      expect(controller.didNotWork.single.dish.name, 'Kebab');
      expect(controller.didNotWork.single.place, _grill);
      expect(
        controller.didNotWork.single,
        RememberedDish(
          place: _grill,
          placeName: 'Grill',
          dish: _dish('Kebab', worked: false),
        ),
      );
      expect(controller.isEmpty, isFalse);
    });

    test('a load after dispose notifies no one', () async {
      // Arrange
      controller
        ..addListener(() => fail('notified after dispose'))
        ..dispose();

      // Act
      await controller.load();
    });
  });
}
