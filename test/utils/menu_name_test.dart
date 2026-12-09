import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/models/menu.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/utils/dish_kind.dart';
import 'package:ketoclub/utils/menu_name.dart';

const VenueRef _scanRef = VenueRef(source: MenuSource.scan, platformId: 'ab');

/// A dish named [name], on scanned [page] when given.
Dish _dish(String id, String name, {int? page}) => Dish(
  id: id,
  name: name,
  description: '',
  price: 0,
  options: const <DishOption>[],
  page: page,
);

/// A scanned or pasted menu of [categories].
Menu _menu(List<MenuCategory> categories) => Menu(
  venueRef: _scanRef,
  currency: 'ILS',
  fetchedAt: DateTime.utc(2026),
  categories: categories,
);

/// A menu of one "Mains" category holding [dishes].
Menu _mains(List<Dish> dishes) =>
    _menu(<MenuCategory>[MenuCategory(id: 'c', name: 'Mains', dishes: dishes)]);

void main() {
  group('firstDishNamesOf (issue #609)', () {
    test('takes the first two dish names, trimmed', () {
      // Arrange
      final menu = _mains([
        _dish('a', '  סלט יווני '),
        _dish('b', 'חומוס'),
        _dish('c', 'שניצל'),
      ]);

      // Act / Assert
      expect(firstDishNamesOf(menu), ['סלט יווני', 'חומוס']);
    });

    test('skips blank names and a notice category', () {
      // Arrange
      final menu = _menu(<MenuCategory>[
        MenuCategory(
          id: 'n',
          name: 'Dear customers',
          dishes: [_dish('n1', 'We close at ten')],
        ),
        MenuCategory(
          id: 'c',
          name: 'Mains',
          dishes: [_dish('a', '   '), _dish('b', 'Steak')],
        ),
      ]);

      // Act / Assert
      expect(firstDishNamesOf(menu), ['Steak']);
    });

    test('uses the kinds it is given', () {
      // Arrange: every dish a notice, by the caller's kinds.
      final menu = _mains([_dish('a', 'Steak'), _dish('b', 'Fries')]);

      // Act
      final names = firstDishNamesOf(
        menu,
        kinds: const {'a': DishKind.notice, 'b': DishKind.food},
      );

      // Assert
      expect(names, ['Fries']);
    });

    test('an empty menu has no names', () {
      expect(firstDishNamesOf(_menu(const <MenuCategory>[])), isEmpty);
    });
  });

  group('dishesTitle (issue #609)', () {
    test('joins the names, with an ellipsis only when there are more', () {
      expect(dishesTitle(['A', 'B'], dishCount: 2), 'A, B');
      expect(dishesTitle(['A', 'B'], dishCount: 5), 'A, B…');
      expect(dishesTitle(['A']), 'A');
    });

    test('no names, no title', () {
      expect(dishesTitle(const <String>[], dishCount: 3), isNull);
    });

    test('names the dishes without their ingredient lists (issue #624)', () {
      expect(
        dishesTitle([
          'סלט יווני - עגבניות, מלפפון, פטה, זיתים',
          'חומוס עם פיתה',
        ], dishCount: 6),
        'סלט יווני, חומוס עם פיתה…',
      );
    });
  });

  group('dishNameOnly (issue #624)', () {
    for (final (line, name) in const [
      ('סלט יווני - עגבניות, מלפפון, פטה, זיתים', 'סלט יווני'),
      ('סלט יווני – עגבניות ומלפפון', 'סלט יווני'),
      ('סלט יווני — עגבניות ומלפפון', 'סלט יווני'),
      ('שקשוקה: ביצים, עגבניות, פלפלים', 'שקשוקה'),
      ('המבורגר (200 גרם, עם צ׳יפס)', 'המבורגר'),
      ('אנטריקוט, חמאת שום, ירקות צלויים', 'אנטריקוט'),
      ('Greek salad | tomato, cucumber', 'Greek salad'),
      ('Steak [300g]', 'Steak'),
    ]) {
      test('"$line" is "$name"', () {
        expect(dishNameOnly(line), name);
      });
    }

    test('a name with no list after it is kept whole, trimmed', () {
      expect(dishNameOnly('  חומוס עם פיתה '), 'חומוס עם פיתה');
      expect(dishNameOnly('Fish & chips'), 'Fish & chips');
    });

    test('a hyphen or a maqaf inside a word starts no list', () {
      expect(dishNameOnly('קפה-מאפה'), 'קפה-מאפה');
      expect(dishNameOnly('בית־קפה בוקר'), 'בית־קפה בוקר');
      expect(dishNameOnly('T-bone steak'), 'T-bone steak');
    });

    test('a line that starts with the separator is kept whole', () {
      expect(dishNameOnly('- סלט יווני'), '- סלט יווני');
      expect(dishNameOnly('(חדש) סלט'), '(חדש) סלט');
    });
  });

  group('ScanOrigin.of (issue #609)', () {
    test('a dish with a page means the menu was read from pages', () {
      // Arrange
      final menu = _mains([_dish('a', 'Steak'), _dish('b', 'Fries', page: 2)]);

      // Act / Assert
      expect(ScanOrigin.of(menu), ScanOrigin.pages);
    });

    test('dishes with no page mean the menu was pasted', () {
      expect(ScanOrigin.of(_mains([_dish('a', 'Steak')])), ScanOrigin.paste);
    });

    test('pages still held win, even before the menu loads', () {
      expect(ScanOrigin.of(null, pagesHeld: true), ScanOrigin.pages);
      expect(
        ScanOrigin.of(_mains([_dish('a', 'Steak')]), pagesHeld: true),
        ScanOrigin.pages,
      );
    });

    test('no menu, or no dish, tells nothing', () {
      expect(ScanOrigin.of(null), ScanOrigin.unknown);
      expect(ScanOrigin.of(_mains(const <Dish>[])), ScanOrigin.unknown);
    });
  });
}
