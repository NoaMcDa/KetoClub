import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/models/menu.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/utils/no_changes.dart';

Dish _dish(
  String id,
  String name, {
  String description = '',
  double price = 50,
}) => Dish(
  id: id,
  name: name,
  description: description,
  price: price,
  options: const <DishOption>[],
);

Menu _menu(Map<String, List<Dish>> categories) => Menu(
  venueRef: const VenueRef(source: MenuSource.scan, platformId: 'x'),
  currency: 'ILS',
  fetchedAt: DateTime.utc(2026, 12, 23),
  categories: <MenuCategory>[
    for (final MapEntry(key: name, value: dishes) in categories.entries)
      MenuCategory(id: name, name: name, dishes: dishes),
  ],
);

/// The dishes that [line], a line of its own above two invented dishes,
/// says cannot be changed.
Set<String> _under(String line) => dishesWithNoChanges(
  _menu({
    'עיקריות': [
      _dish('line', line, price: 0),
      _dish('a', 'פרגית על האש'),
      _dish('b', 'סלט הבית'),
    ],
  }),
).difference({'line'});

void main() {
  group('a line of its own', () {
    for (final line in <String>[
      'אין אפשרות לשינויים',
      'אין אפשרות לשינויים במנות',
      'אין אפשרות לבצע שינויים.',
      'שימו לב: אין שינויים במנות!',
      'לקוחות יקרים, לא ניתן לבצע שינויים או החלפות במנות. תודה על ההבנה',
      'לצערנו לא מתאפשרים שינויים',
      'לא מבצעים שינויים במנות',
      'שינויים/החלפות לא יתאפשרו',
      'ללא שינויים',
      'לא ניתן לשנות את הרכב המנות',
      'No substitutions',
      'No substitutions, please',
      'Please note: no changes or modifications to the menu',
      "Sorry, we don't allow substitutions",
      'We do not accept modifications.',
      'Substitutions politely declined',
      'No changes/substitutions',
    ]) {
      test('covers the whole menu: "$line"', () {
        expect(_under(line), {'a', 'b'});
      });
    }

    for (final line in <String>[
      'אין שינויים במשלוחים',
      'אין שינויים במנות, במשלוחים בלבד',
      'אין אפשרות לשינויים בעסקית צהריים',
      'ארוחת עסקית: ללא שינויים',
      'אין אפשרות לשינויים במנות, למעט אלרגיות',
      'אין אפשרות לשינויים לאחר ההזמנה',
      'ללא שינוי במחיר',
      'אפשר לבקש שינויים במנות',
      'אין בעיה לשנות את המנות',
      'No changes to the business lunch',
      'Lunch menu: no substitutions',
      'No substitutions on weekends',
      'No changes after ordering',
      'No changes on delivery orders',
      'No substitutions except for allergies',
      'No added sugar',
      'Substitutions welcome',
      'סלט הבית',
    ]) {
      test('covers nothing when it limits itself or says another thing: '
          '"$line"', () {
        expect(_under(line), isEmpty);
      });
    }
  });

  test('a notice that says more than that covers the whole menu', () {
    final menu = _menu({
      'לקוחות יקרים': [
        _dish(
          'notice',
          'הודעה',
          description: 'המחירים כוללים מע"מ. אין אפשרות לשינויים במנות.',
          price: 0,
        ),
      ],
      'עיקריות': [_dish('a', 'פרגית על האש')],
    });

    expect(dishesWithNoChanges(menu), {'notice', 'a'});
  });

  test('a heading covers the dishes under it, and the menu when it is a '
      'line of its own', () {
    expect(
      dishesWithNoChanges(
        _menu({
          'פסטות (ללא שינויים)': [_dish('p', 'פסטה')],
          'עיקריות': [_dish('a', 'פרגית')],
        }),
      ),
      {'p'},
    );
    expect(
      dishesWithNoChanges(
        _menu({
          'אין אפשרות לשינויים במנות': const [],
          'עיקריות': [_dish('a', 'פרגית')],
        }),
      ),
      {'a'},
    );
    expect(
      dishesWithNoChanges(
        _menu({
          'ללא שינויים': [_dish('p', 'מגש היום')],
          'עיקריות': [_dish('a', 'פרגית')],
        }),
      ),
      {'p'},
    );
  });

  test('a dish that says so speaks for itself', () {
    expect(
      dishesWithNoChanges(
        _menu({
          'עיקריות': [
            _dish('a', 'מגש השף', description: 'חמש מנות, ללא שינויים'),
            _dish('b', 'Chef’s plate (no substitutions)'),
            _dish('c', 'פרגית', description: 'ללא שינויים במשלוחים'),
            _dish('d', 'סלט הבית'),
          ],
        }),
      ),
      {'a', 'b'},
    );
  });

  test('a menu that says nothing of it has none', () {
    expect(
      dishesWithNoChanges(
        _menu({
          'עיקריות': [_dish('a', 'פרגית'), _dish('b', '', description: '...')],
        }),
      ),
      isEmpty,
    );
  });
}
