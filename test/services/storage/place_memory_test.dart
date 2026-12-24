import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/models/diet_profile.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/services/storage/my_places_store.dart';

void main() {
  const ref = VenueRef(source: MenuSource.wolt, platformId: 'grill');
  final t1 = DateTime.utc(2026, 12, 1, 20);
  final t2 = DateTime.utc(2026, 12, 3, 20);

  DishMemory dish(
    String name, {
    String category = 'Grill',
    bool worked = true,
    DateTime? at,
    String? line,
    String? note,
  }) => DishMemory(
    name: name,
    category: category,
    worked: worked,
    markedAt: at ?? t1,
    waiterLine: line,
    note: note,
  );

  group('dishMemoryKey (issue #655)', () {
    test('a dish keeps its identity through case, punctuation and '
        'Hebrew niqqud and final letters', () {
      expect(
        dishMemoryKey('Grill', 'Entrecote, 300g'),
        dishMemoryKey('GRILL', 'entrecote 300g'),
      );
      expect(
        dishMemoryKey('עיקריות', 'סטייק פרגית'),
        dishMemoryKey('עיקריוֹת', 'סטייק־פרגית'),
      );
    });

    test('the same name under another heading is another dish', () {
      expect(
        dishMemoryKey('Starters', 'Salad'),
        isNot(dishMemoryKey('Mains', 'Salad')),
      );
    });
  });

  group('the preferences beside a line', () {
    test('survive a round trip', () {
      final memory = const PlaceMemory(ref: ref)
          .withDish(
            DishMemory(
              name: 'Entrecote',
              category: 'Grill',
              worked: true,
              markedAt: t1,
              preferences: const {DietProfile.vegan, DietProfile.keto},
            ),
          )
          .withUsual(
            UsualOrder(
              dishName: 'Entrecote',
              category: 'Grill',
              savedAt: t1,
              preferences: const {DietProfile.vegan},
            ),
          );

      expect(
        PlaceMemory.tryFrom(
          jsonDecode(jsonEncode(memory.toJson())) as Map<String, Object?>,
        ),
        memory,
      );
    });

    test('one that this build does not know makes them all unknown', () {
      final json = dish('Entrecote').toJson()
        ..['preferences'] = ['keto', 'moon_food'];

      expect(DishMemory.tryFrom(json)!.preferences, isNull);
    });
  });

  group('PlaceMemory JSON', () {
    test('a full memory survives a round trip', () {
      // Arrange
      final memory = const PlaceMemory(ref: ref)
          .withLiked(t1, name: 'Grill bar', city: 'Tel Aviv')
          .withDish(dish('Entrecote', line: 'No fries, please.'))
          .withDish(dish('Kebab', worked: false, note: 'Breadcrumbs.'))
          .withUsual(
            UsualOrder(
              dishName: 'Entrecote',
              category: 'Grill',
              savedAt: t2,
              waiterLine: 'No fries, please.',
            ),
          );

      // Act
      final decoded = PlaceMemory.tryFrom(
        jsonDecode(jsonEncode(memory.toJson())) as Map<String, Object?>,
      );

      // Assert
      expect(decoded, memory);
      expect(decoded.hashCode, memory.hashCode);
      expect(decoded.toString(), contains('wolt/grill'));
    });

    test('a scan ref survives a round trip', () {
      const scan = VenueRef(source: MenuSource.scan, platformId: 'abc123');
      final memory = const PlaceMemory(ref: scan).withLiked(t1);
      expect(PlaceMemory.tryFrom(memory.toJson()), memory);
    });

    test('a malformed ref or field reads as null, never a throw', () {
      expect(PlaceMemory.tryFrom(<String, Object?>{}), isNull);
      expect(
        PlaceMemory.tryFrom(<String, Object?>{
          'source': 'nowhere',
          'platformId': 'x',
        }),
        isNull,
      );
      for (final field in <String, Object?>{
        'name': 1,
        'city': true,
        'likedAt': 3,
        'dishes': 'x',
      }.entries) {
        expect(
          PlaceMemory.tryFrom(<String, Object?>{
            'source': 'wolt',
            'platformId': 'x',
            field.key: field.value,
          }),
          isNull,
          reason: field.key,
        );
      }
    });

    test('a malformed dish or usual order is left out, the rest kept', () {
      // Act
      final memory = PlaceMemory.tryFrom(<String, Object?>{
        'source': 'wolt',
        'platformId': 'x',
        'usual': <String, Object?>{'dishName': 'A'},
        'dishes': <Object?>[
          'nonsense',
          <String, Object?>{'name': '', 'category': '', 'worked': true},
          <String, Object?>{
            'name': 'B',
            'category': '',
            'worked': true,
            'markedAt': 'not a time',
          },
          <String, Object?>{
            'name': 'C',
            'category': '',
            'worked': true,
            'markedAt': t1.toIso8601String(),
            'note': 3,
          },
          dish('Kept').toJson(),
        ],
      });

      // Assert
      expect(memory!.usual, isNull);
      expect(memory.dishes.map((d) => d.name), ['Kept']);
    });

    test('a blank note or line reads as none', () {
      final read = DishMemory.tryFrom(<String, Object?>{
        'name': 'A',
        'category': '',
        'worked': false,
        'markedAt': t1.toIso8601String(),
        'note': '  ',
        'waiterLine': '',
      });
      expect(read!.note, isNull);
      expect(read.waiterLine, isNull);
      expect(read.toString(), contains('worked: false'));
      expect(
        UsualOrder.tryFrom(<String, Object?>{
          'dishName': 'A',
          'category': '',
          'savedAt': t1.toIso8601String(),
          'waiterLine': 4,
        }),
        isNull,
      );
    });
  });

  group('PlaceMemory changes', () {
    test('a dish marked again replaces its earlier mark', () {
      // Act
      final memory = const PlaceMemory(ref: ref)
          .withDish(dish('Entrecote', at: t1))
          .withDish(dish('entrecote', worked: false, at: t2));

      // Assert
      expect(memory.dishes, hasLength(1));
      expect(memory.dishes.single.worked, isFalse);
    });

    test('lastWorked is the newest dish that worked', () {
      final memory = const PlaceMemory(ref: ref)
          .withDish(dish('A', at: t2))
          .withDish(dish('B', at: t1))
          .withDish(dish('C', worked: false, at: t2.add(_day)));
      expect(memory.lastWorked!.name, 'A');
      expect(const PlaceMemory(ref: ref).lastWorked, isNull);
    });

    test('marking the usual dish as not working drops the usual order, '
        'another dish keeps it', () {
      // Arrange
      final usual = UsualOrder(
        dishName: 'Entrecote',
        category: 'Grill',
        savedAt: t1,
      );
      final memory = const PlaceMemory(ref: ref)
          .withDish(dish('Entrecote'))
          .withUsual(usual);

      // Act & Assert
      expect(memory.withDish(dish('Kebab', worked: false)).usual, usual);
      expect(memory.withDish(dish('Entrecote', worked: false)).usual, isNull);
    });

    test('withoutDish forgets the dish, and the usual order when it is '
        'that dish', () {
      final memory = const PlaceMemory(ref: ref)
          .withDish(dish('Entrecote'))
          .withDish(dish('Kebab'))
          .withUsual(
            UsualOrder(dishName: 'Entrecote', category: 'Grill', savedAt: t1),
          );
      final withoutKebab = memory.withoutDish(dishMemoryKey('Grill', 'Kebab'));
      expect(withoutKebab.usual, isNotNull);
      final withoutUsual = memory.withoutDish(
        dishMemoryKey('Grill', 'Entrecote'),
      );
      expect(withoutUsual.usual, isNull);
      expect(withoutUsual.dishes.map((d) => d.name), ['Kebab']);
    });

    test('isEmpty once nothing is kept', () {
      final liked = const PlaceMemory(ref: ref).withLiked(t1, name: 'Grill');
      expect(liked.isEmpty, isFalse);
      expect(liked.withLiked(null).isEmpty, isTrue);
      expect(liked.withLiked(null).name, 'Grill');
    });

    test('dish(key) finds by identity', () {
      final memory = const PlaceMemory(ref: ref).withDish(dish('Entrecote'));
      expect(memory.dish(dishMemoryKey('grill', 'ENTRECOTE')), isNotNull);
      expect(memory.dish(dishMemoryKey('grill', 'Kebab')), isNull);
    });

    test('value equality', () {
      final a = UsualOrder(dishName: 'A', category: '', savedAt: t1);
      final b = UsualOrder(dishName: 'A', category: '', savedAt: t1);
      expect(a, b);
      expect(a.hashCode, b.hashCode);
      expect(a.toString(), contains('A'));
      expect(dish('A'), dish('A'));
      expect(dish('A').hashCode, dish('A').hashCode);
    });
  });
}

const Duration _day = Duration(days: 1);
