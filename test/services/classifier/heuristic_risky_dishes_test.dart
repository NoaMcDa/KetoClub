// The dishes the rules called "order as it is" though their name alone says
// bread, rice, a coating, sugar or fruit (issue #926), with the split the
// owner chose (D109), and the dishes that must stay as they were.

import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/models/analysis.dart';
import 'package:ketoclub/models/menu.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/services/classifier/heuristic_menu_classifier.dart';

import '../../fakes/fake_clock.dart';

/// Judges a dish that has a [name] and no description.
Future<AnalysedDish> _judge(String name) async {
  final menu = Menu(
    venueRef: const VenueRef(
      source: MenuSource.scan,
      platformId: 'risky-dishes',
    ),
    currency: 'ILS',
    fetchedAt: DateTime.utc(2026),
    categories: [
      MenuCategory(
        id: 'c',
        name: 'תפריט',
        dishes: [
          Dish(
            id: 'd',
            name: name,
            description: '',
            price: 50,
            options: const [],
          ),
        ],
      ),
    ],
  );
  final result = await HeuristicMenuClassifier(
    clock: FakeClock(DateTime.utc(2026)),
  ).classify(menu);
  return (result as MenuAnalysed).dishes.single;
}

const List<String> _withAChange = <String>[
  'סביח',
  'פוקה סלמון',
  'פוקה טונה',
  'דג מטוגן',
  'גבינה מטוגנת',
  'עוף ברוטב תפוזים',
  'ברווז בתפוזים',
  'עוף ברוטב רימונים',
  'עוף קונג פאו',
  'בקר מונגולי',
  'סלמון במיסו',
  'עוף בסויה',
  'קציצות ברוטב עגבניות',
  'קציצות דגים',
  'קציצות עוף',
  'כדורי בשר',
  'קבב',
  'קבב טלה',
  'סלט רוקפור ותפוחים',
  'פלטת גבינות וריבות',
  'תה קר',
  'וודקה רד בול',
  'Vodka Red Bull',
  'Salmon poke',
  'Lamb kebab',
];

const List<String> _skip = <String>[
  'מוצרלה סטיקס',
  'כדורי גבינה',
  'כרובית פריכה',
  "עוף ג'נרל טסו",
  'כרוב ממולא',
  'קישוא ממולא',
  'סלט אבטיח',
  'אבטיח ובולגרית',
  'סלט פירות',
  'בטטה בתנור',
  'שעועית ברוטב',
  'אייס קפה',
  'יין פורט',
  'General Tso chicken',
  'Watermelon and feta',
];

const List<String> _asItIs = <String>[
  'סטייק אנטריקוט',
  'דג בגריל',
  'פילה סלמון',
  "קרפצ'יו בקר",
  'סלט יווני',
  'סלט פירות ים',
  'שעועית ירוקה',
  'כרובית בתנור',
  'סביח בצלחת',
  'חזה עוף על הגריל',
  'פלטת גבינות',
  'יין אדום',
  'וודקה',
  'תה',
  'Grilled salmon',
  'Greek salad',
];

void main() {
  for (final name in _withAChange) {
    test('given "$name", then it needs a change and says which', () async {
      final dish = await _judge(name);

      expect(dish.verdict, DishVerdict.modifiable);
      expect(dish.modification, isNotEmpty);
    });
  }

  for (final name in _skip) {
    test('given "$name", then it is a dish to skip', () async {
      expect((await _judge(name)).verdict, DishVerdict.nonKeto);
    });
  }

  for (final name in _asItIs) {
    test('given "$name", then it is still order as it is', () async {
      expect((await _judge(name)).verdict, DishVerdict.orderAsIs);
    });
  }

  test('given a sabich in a pita, then the waiter hears it once', () async {
    final dish = await _judge('סביח בפיתה');

    expect(dish.modification, 'אפשר בבקשה את הסביח בצלחת, בלי הפיתה?');
  });
}
