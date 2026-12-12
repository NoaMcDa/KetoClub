/// The words added from the labelled menus (issue #525): carb sides,
/// breads, sweet sauces, fruit, coatings and sweets the vocabulary used
/// to call keto, and the guards that keep their keto look-alikes green.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/models/menu.dart';
import 'package:ketoclub/utils/classification_rules.dart';
import 'package:ketoclub/utils/constants.dart';

/// Asserts [result] is green: no base and no waiter sentence.
void _expectGreen(RuleMatch result) {
  expect(result.isNonKeto, isFalse, reason: '$result');
  expect(result.instructions, isEmpty, reason: '$result');
}

/// Asserts [result] is red, labelled [label] when one is given.
void _expectRed(RuleMatch result, {String? label}) {
  expect(result.isNonKeto, isTrue, reason: '$result');
  if (label != null) expect(result.baseLabel, label);
}

/// Asserts [result] is yellow with exactly [sentences].
void _expectYellow(RuleMatch result, List<String?> sentences) {
  expect(result.isNonKeto, isFalse, reason: '$result');
  expect(result.instructions, sentences);
}

/// A dish with one option group named [group] holding [values].
Dish _dish(
  String name, {
  String description = '',
  String group = 'בחרו תוספת',
  List<String> values = const [],
}) => Dish(
  id: 'd',
  name: name,
  description: description,
  price: 10,
  options: [if (values.isNotEmpty) DishOption(name: group, values: values)],
);

void main() {
  group('labelled words (issue #525) — sides offered as a choice', () {
    test('a potato side offered as a choice makes the dish yellow', () {
      for (final side in ['הום פרייז', 'פוטטוס', 'קרינקל פרייז']) {
        final result = ClassificationRules.matchDish(
          _dish('סטייק אנטריקוט', values: [side, 'סלט ירוק']),
        );
        expect(result.isNonKeto, isFalse, reason: side);
        expect(result.instructions, hasLength(1), reason: side);
      }
    });

    test('a potato side named alone is the carb itself', () {
      _expectRed(
        ClassificationRules.matchDish(_dish('הום פרייז')),
        label: 'הום פרייז',
      );
      _expectRed(ClassificationRules.matchDish(_dish('פוטטוס')));
    });

    test('הום פרייז asks once though פרייז fires inside it', () {
      _expectYellow(ClassificationRules.match('אנטריקוט עם הום פרייז'), [
        carbModifiersHe['הום פרייז'],
      ]);
    });

    test('white, black and red beans are a carb side; green beans are '
        'not', () {
      for (final beans in ['שעועית לבנה', 'שעועית שחורה', 'שעועית אדומה']) {
        _expectYellow(ClassificationRules.match('פרגית עם $beans'), [
          carbModifiersHe[beans],
        ]);
      }
      _expectGreen(ClassificationRules.match('פרגית עם שעועית ירוקה'));
      _expectGreen(ClassificationRules.match('סטייק, שעועית מוקפצת בשום'));
    });

    test('sticky rice is rice, and fried rice is the dish', () {
      _expectYellow(ClassificationRules.match('עוף עם סטיקי רייס'), [
        carbModifiersHe['אורז'],
      ]);
      _expectRed(ClassificationRules.match('פרייד רייס עוף'));
      _expectRed(ClassificationRules.match('Chicken fried rice'));
    });
  });

  group('labelled words (issue #525) — breads', () {
    test('the commoner spelling of baguette is a bread carrier', () {
      _expectYellow(
        ClassificationRules.matchDish(
          _dish('שווארמה בבגט', description: 'שווארמה הודו, טחינה וסלט'),
        ),
        [carbModifiersHe['באגט']],
      );
    });

    test('a bread named alone is red, and a carrier once it is filled', () {
      for (final bread in ['בגט', "ג'בטה", 'פרנה', 'לחוח', 'פרעצל']) {
        _expectRed(ClassificationRules.matchDish(_dish(bread)));
        final filled = ClassificationRules.matchDish(
          _dish(bread, description: 'אנטריקוט על האש וסלט'),
        );
        expect(filled.isNonKeto, isFalse, reason: bread);
        expect(filled.instructions, isNotEmpty, reason: bread);
      }
    });

    test('toast points and crackers are left out, not red', () {
      _expectYellow(ClassificationRules.match('טרטר סלמון עם טוסטונים'), [
        carbModifiersHe['טוסטונים'],
      ]);
      _expectYellow(ClassificationRules.match('פלטת גבינות וקרקרים'), [
        carbModifiersHe['קרקרים'],
      ]);
    });
  });

  group('labelled words (issue #525) — sweet sauces', () {
    test('amba is yellow in a dish, as a choice and on its own', () {
      final sentence = carbModifiersHe['עמבה'];
      _expectYellow(ClassificationRules.match('שווארמה עם טחינה ועמבה'), [
        sentence,
      ]);
      _expectYellow(
        ClassificationRules.matchDish(
          _dish(
            'שווארמה בצלחת',
            group: 'בחרו רטבים',
            values: ['טחינה', 'עמבה'],
          ),
        ),
        [sentence],
      );
      // The owner's rule Y8: a small amount, never "cannot be made keto".
      _expectYellow(ClassificationRules.matchDish(_dish('עמבה')), [sentence]);
      _expectYellow(
        ClassificationRules.match('Shawarma with tahini and amba'),
        [carbModifiersEn['amba']],
      );
    });

    test('the sweet sauces of the labelling rules each ask to be left '
        'out', () {
      for (final sauce in [
        'שזיפים',
        'חמוץ מתוק',
        'סילאן',
        "גוצ'וג'אנג",
        'סאטה',
        'רוטב בוטנים',
        'מירין',
        'בלסמי מצומצם',
        'קרם בלסמי',
        'רוטב צדפות',
        'תמרינדי',
        'גלייז',
        'ברבקיו',
      ]) {
        _expectYellow(ClassificationRules.match('כנפיים ברוטב $sauce'), [
          carbModifiersHe[sauce],
        ]);
      }
    });

    test('a jam and a caramelised onion are yellow; a caramel is the '
        'dessert', () {
      _expectYellow(ClassificationRules.match('המבורגר עם ריבת בצל'), [
        carbModifiersHe['המבורגר'],
        carbModifiersHe['ריבת'],
      ]);
      _expectYellow(ClassificationRules.match('כבד עוף עם בצל מקורמל'), [
        carbModifiersHe['מקורמל'],
      ]);
      _expectRed(ClassificationRules.match('קרמל מלוח'), label: 'קרמל');
      _expectRed(ClassificationRules.match('ריבת חלב'), label: 'ריבת חלב');
    });

    test('a sauce the menu calls sweetish is yellow; sweet cream is '
        'cream', () {
      _expectYellow(ClassificationRules.match('פרגית ברוטב מתקתק'), [
        carbModifiersHe['מתקתק'],
      ]);
      _expectGreen(ClassificationRules.match('מולים בשמנת מתוקה וחמאה'));
    });

    test('a chutney is yellow unless it is mint, coriander or coconut', () {
      _expectYellow(ClassificationRules.match("עוף טנדורי עם צ'אטני"), [
        carbModifiersHe["צ'אטני"],
      ]);
      _expectGreen(ClassificationRules.match("עוף טנדורי עם צ'אטני נענע"));
      _expectGreen(ClassificationRules.match('Tandoori chicken, mint chutney'));
      _expectYellow(ClassificationRules.match('Tandoori chicken, chutney'), [
        carbModifiersEn['chutney'],
      ]);
    });

    test('sugar is yellow, and "no sugar" is not sugar', () {
      _expectYellow(ClassificationRules.match('יוגורט עם סוכר חום'), [
        carbModifiersHe['סוכר'],
      ]);
      _expectGreen(ClassificationRules.match('יוגורט ללא סוכר'));
      _expectGreen(ClassificationRules.match('יוגורט ללא תוספת סוכר'));
      _expectGreen(ClassificationRules.match('קולה זירו סוכר'));
    });
  });

  group('labelled words (issue #525) — fruit', () {
    test('a fruit on a dish is yellow, with one sentence for several', () {
      _expectYellow(ClassificationRules.match('סלט עוף עם מנגו ואננס'), [
        carbModifiersHe['מנגו'],
      ]);
      _expectYellow(ClassificationRules.match('Chicken salad with fruit'), [
        carbModifiersEn['fruit'],
      ]);
    });

    test('seafood is not fruit, and neither is a rustic dish', () {
      _expectGreen(ClassificationRules.match('מחבת פירות ים בחמאה ושום'));
      _expectGreen(ClassificationRules.match('פלטת גבינות ללא פירות'));
      _expectGreen(ClassificationRules.match('סלט כפרי עם פטה וזיתים'));
      _expectYellow(ClassificationRules.match('סלט עלים עם פרי עונתי'), [
        carbModifiersHe['פרי עונתי'],
      ]);
    });

    test('berries stay green: a plain portion is labelled keto', () {
      _expectGreen(ClassificationRules.match('תות קפוא'));
      _expectGreen(ClassificationRules.match('אוכמניות'));
    });
  });

  group('labelled words (issue #525) — red dishes', () {
    test('falafel is red in the name and yellow as an option', () {
      _expectRed(ClassificationRules.matchDish(_dish('כדורי פלאפל | 6 יח׳')));
      final optional = ClassificationRules.matchDish(
        _dish('סלט ירקות', values: ['ביצה קשה', 'פלאפל']),
      );
      expect(optional.isNonKeto, isFalse);
      expect(optional.instructions, hasLength(1));
      expect(optional.instructions.single, contains('פלאפל'));
    });

    test('dishes that are dough, legumes, rice or a starch soup', () {
      for (final name in [
        'סיגר בשר',
        'נאמס עוף',
        'מפרום',
        'עלי גפן ממולאים',
        'קרפלך',
        'חינקלי בקר',
        'דים סאם',
        'פפרדלה בולונז',
        'קיש ברוקולי',
        'מרק שעועית',
        'תבשיל שעועית',
        'מרק תירס',
        'מרק כתום',
        'בורשט',
        'אוניגירי סלמון',
        'טוקבוקי',
        'ביבימבאפ',
        'סום טאם',
      ]) {
        expect(
          ClassificationRules.matchDish(_dish(name)).isNonKeto,
          isTrue,
          reason: name,
        );
      }
    });

    test('a steamed bun is red; a burger in one is a burger', () {
      _expectRed(ClassificationRules.matchDish(_dish('באן אסאדו')));
      final burger = ClassificationRules.matchDish(
        _dish('באן בורגר', description: 'המבורגר בלחמניית באן וחסה'),
      );
      expect(burger.isNonKeto, isFalse);
      expect(burger.instructions, [carbModifiersHe['בורגר']]);
      _expectGreen(ClassificationRules.match('סלט באן באן עם עוף'));
    });

    test('a coating is red, unless it is nuts, seeds, cheese or bacon', () {
      _expectRed(ClassificationRules.match('חזה עוף בציפוי פריך'));
      _expectRed(ClassificationRules.match('כרובית בציפוי'), label: 'ציפוי');
      _expectRed(ClassificationRules.match('גבינה מצופה ומטוגנת'));
      _expectRed(ClassificationRules.match('שניצלונים עם צ׳יפס'));
      _expectRed(ClassificationRules.match('סטריפס עוף'));
      _expectRed(ClassificationRules.match('עוף בפנקו'), label: 'פאנקו');
      _expectRed(ClassificationRules.match('כדורי פירה'));
      _expectGreen(ClassificationRules.match('סלמון בציפוי פיסטוקים'));
      _expectGreen(ClassificationRules.match('טונה בציפוי שומשום'));
    });

    test('sweets and fruit bowls are red; lotus root is not the '
        'biscuit', () {
      for (final name in [
        'טפיוקה',
        "מוצ'י",
        'מרנג',
        "צ'ורוס",
        'קינוח לוטוס',
        'אוראו',
        'כנאפה',
        'בקלוואה',
        'שיבולת שועל',
        'פודינג',
        'קערת אסאי',
        'Acai bowl',
      ]) {
        expect(ClassificationRules.match(name).isNonKeto, isTrue, reason: name);
      }
      _expectGreen(ClassificationRules.match('סלט עם שורש לוטוס'));
    });

    test('a crustless quiche stays out of the red', () {
      expect(
        ClassificationRules.matchDish(_dish('קיש ללא בצק')).isNonKeto,
        isFalse,
      );
    });
  });

  group('labelled words (issue #525) — drinks', () {
    test('soft drinks by brand are red, and their zero ones are not', () {
      for (final drink in ['סבן אפ', 'פפסי', 'פנטה', 'נסטי', 'מאלטי']) {
        expect(ClassificationRules.match(drink).isNonKeto, isTrue);
      }
      _expectGreen(ClassificationRules.match('סבן אפ זירו'));
      _expectGreen(ClassificationRules.match('דיאט סבן אפ'));
      _expectGreen(ClassificationRules.match('פפסי מקס'));
      _expectGreen(ClassificationRules.match('פנטה זירו'));
    });

    test('a shake, chocolate milk and a syrup soda are red', () {
      for (final drink in ['שייק וניל', 'שוקו', 'גזוז', 'Vanilla shake']) {
        expect(ClassificationRules.match(drink).isNonKeto, isTrue);
      }
    });
  });
}
