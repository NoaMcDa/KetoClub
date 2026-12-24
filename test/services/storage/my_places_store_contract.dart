import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/services/storage/my_places_store.dart';

/// A restaurant this suite keeps memories for.
const VenueRef _woltRef = VenueRef(source: MenuSource.wolt, platformId: 'x');

/// The same platform id on another platform: a different menu.
const VenueRef _tenbisRef = VenueRef(
  source: MenuSource.tenbis,
  platformId: 'x',
);

/// A scan, addressed by its content fingerprint (D23).
const VenueRef _scanRef = VenueRef(
  source: MenuSource.scan,
  platformId: '0123456789abcdef',
);

final DateTime _at = DateTime.utc(2026, 12, 3, 19);

/// A memory of [ref] that keeps one worked dish.
PlaceMemory _withDish(VenueRef ref) => PlaceMemory(ref: ref).withDish(
  DishMemory(
    name: 'Entrecote',
    category: 'Grill',
    worked: true,
    markedAt: _at,
    waiterLine: 'Salad instead of fries, please.',
  ),
);

/// Asserts the [MyPlacesStore] contract against the implementation
/// [build] returns: a fresh, empty instance on every call.
void runMyPlacesStoreContract(String name, MyPlacesStore Function() build) {
  group('$name (MyPlacesStore contract)', () {
    late MyPlacesStore store;

    setUp(() => store = build());

    test('read on an empty store returns null', () async {
      expect(await store.read(_woltRef), isNull);
      expect(await store.entries(), isEmpty);
    });

    test('write then read returns the same memory', () async {
      // Arrange
      final memory = _withDish(_woltRef).withLiked(_at, name: 'Grill bar');

      // Act
      await store.write(memory);

      // Assert
      expect(await store.read(_woltRef), memory);
      expect(await store.entries(), [memory]);
    });

    test('a venue ref and a scan ref are kept apart', () async {
      // Act
      await store.write(_withDish(_woltRef));
      await store.write(_withDish(_scanRef));
      await store.write(const PlaceMemory(ref: _tenbisRef).withLiked(_at));

      // Assert
      expect(await store.entries(), hasLength(3));
      expect((await store.read(_scanRef))!.dishes, hasLength(1));
      expect((await store.read(_tenbisRef))!.dishes, isEmpty);
    });

    test('a write replaces the memory of the same ref', () async {
      // Arrange
      await store.write(_withDish(_woltRef));

      // Act
      await store.write(const PlaceMemory(ref: _woltRef).withLiked(_at));

      // Assert
      final read = await store.read(_woltRef);
      expect(read!.liked, isTrue);
      expect(read.dishes, isEmpty);
    });

    test('writing a memory that keeps nothing removes it', () async {
      // Arrange
      final liked = const PlaceMemory(ref: _woltRef).withLiked(_at);
      await store.write(liked);

      // Act
      await store.write(liked.withLiked(null));

      // Assert
      expect(await store.read(_woltRef), isNull);
      expect(await store.entries(), isEmpty);
    });

    test('update changes what is stored, or starts from nothing', () async {
      // Act: two changes asked for at once, then one that empties it.
      await Future.wait(<Future<void>>[
        store.update(_woltRef, (memory) => memory.withLiked(_at)),
        store.update(
          _woltRef,
          (memory) => memory.withUsual(
            UsualOrder(dishName: 'Soup', category: '', savedAt: _at),
          ),
        ),
      ]);
      final both = await store.read(_woltRef);
      await store.update(
        _woltRef,
        (memory) => memory.withLiked(null).withUsual(null),
      );

      // Assert: neither overwrote the other.
      expect(both!.liked, isTrue);
      expect(both.usual!.dishName, 'Soup');
      expect(await store.read(_woltRef), isNull);
    });

    test('clear removes every memory', () async {
      // Arrange
      await store.write(_withDish(_woltRef));
      await store.write(_withDish(_scanRef));

      // Act
      await store.clear();

      // Assert
      expect(await store.entries(), isEmpty);
      expect(await store.read(_woltRef), isNull);
    });
  });
}
