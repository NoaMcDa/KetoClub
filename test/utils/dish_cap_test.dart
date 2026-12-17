import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/models/menu.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/services/menu/text/text_menu_source.dart';
import 'package:ketoclub/utils/constants.dart';
import 'package:ketoclub/utils/dish_cap.dart';

/// A menu of [count] dishes from [source], under one category.
Menu _menuOf(int count, MenuSource source) => Menu(
  venueRef: VenueRef(source: source, platformId: 'm1'),
  currency: 'ILS',
  fetchedAt: DateTime.utc(2026),
  categories: <MenuCategory>[
    MenuCategory(
      id: 'c1',
      name: 'Mains',
      dishes: <Dish>[
        for (var i = 0; i < count; i++)
          Dish(
            id: 'd$i',
            name: 'Dish $i',
            description: '',
            price: 0,
            options: const <DishOption>[],
          ),
      ],
    ),
  ],
);

/// [count] pasted lines, one dish each.
String _lines(int count) =>
    [for (var i = 0; i < count; i++) 'Dish number $i x'].join('\n');

void main() {
  group('reachedDishCap (#581)', () {
    for (final source in <MenuSource>[MenuSource.scan, MenuSource.website]) {
      test('a ${source.name} menu at the cap reached it', () {
        expect(reachedDishCap(_menuOf(maxAnalysedDishes, source)), isTrue);
      });

      test('a ${source.name} menu under the cap did not', () {
        expect(reachedDishCap(_menuOf(maxAnalysedDishes - 1, source)), isFalse);
      });
    }

    test('a Wolt or 10bis menu is never cut, however long', () {
      for (final source in <MenuSource>[MenuSource.wolt, MenuSource.tenbis]) {
        expect(reachedDishCap(_menuOf(maxAnalysedDishes + 5, source)), isFalse);
      }
    });

    test('a paste longer than the cap keeps the first dishes and is '
        'flagged', () {
      // Act: 1,500 lines, the QA round's paste.
      final menu = TextMenuSource.parse(_lines(1500), now: DateTime.utc(2026))!;

      // Assert
      expect(menu.allDishes, hasLength(maxAnalysedDishes));
      expect(menu.allDishes.last.name, 'Dish number 999 x');
      expect(reachedDishCap(menu), isTrue);
    });

    test('a paste under the cap is not flagged', () {
      // Act
      final menu = TextMenuSource.parse(
        _lines(maxAnalysedDishes - 1),
        now: DateTime.utc(2026),
      )!;

      // Assert
      expect(reachedDishCap(menu), isFalse);
    });
  });
}
