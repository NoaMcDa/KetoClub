import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/l10n/generated/app_localizations_en.dart';
import 'package:ketoclub/l10n/generated/app_localizations_he.dart';
import 'package:ketoclub/models/analysis.dart';
import 'package:ketoclub/models/diet_profile.dart';
import 'package:ketoclub/models/failures.dart';
import 'package:ketoclub/models/menu.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/services/menu/text/text_menu_source.dart';
import 'package:ketoclub/utils/constants.dart';
import 'package:ketoclub/utils/menu_share_text.dart';
import 'package:ketoclub/widgets/diet_profile_copy.dart';

/// The venue every test builds its menu against.
const VenueRef _ref = VenueRef(source: MenuSource.wolt, platformId: 'v1');

/// A minimal, valid [Dish] named [name] with [description], under [id].
Dish _dish(String name, {String id = 'd1', String description = ''}) => Dish(
  id: id,
  name: name,
  description: description,
  price: 10,
  options: const <DishOption>[],
);

/// [dish], marked as one that may be misread (D107).
Dish _unsure(Dish dish) => Dish(
  id: dish.id,
  name: dish.name,
  description: dish.description,
  price: dish.price,
  options: dish.options,
  unsure: true,
);

/// A minimal, valid [Menu] for [_ref], containing [dishes] under one
/// category.
Menu _menuOf(List<Dish> dishes) => Menu(
  venueRef: _ref,
  currency: 'ILS',
  fetchedAt: DateTime.utc(2026),
  categories: <MenuCategory>[
    MenuCategory(id: 'c1', name: 'Mains', dishes: dishes),
  ],
);

/// A verdict for [dish], carrying [modification] only when [verdict] is
/// [DishVerdict.modifiable].
AnalysedDish _verdictFor(
  Dish dish,
  DishVerdict verdict, {
  String? modification,
}) => AnalysedDish(
  dishId: dish.id,
  name: dish.name,
  verdict: verdict,
  why: 'why',
  modification: modification,
);

/// A [MenuAnalysed] for [dishes], from a rules-engine result — the engine
/// tag itself is never read by [MenuShareText.build].
MenuAnalysed _analysisOf(List<AnalysedDish> dishes) => MenuAnalysed(
  dishes: dishes,
  unclassified: const <String>[],
  engine: const RulesEngine(reason: MenuAnalysisFailureReason.notConfigured),
  analysedAt: DateTime.utc(2026),
);

void main() {
  group('MenuShareText.hasContent', () {
    test('is false when the only green line is a notice (issue #460)', () {
      // Arrange
      final notice = _dish('Allergen information', id: 'n1');
      final menu = Menu(
        venueRef: _ref,
        currency: 'ILS',
        fetchedAt: DateTime.utc(2026),
        categories: <MenuCategory>[
          MenuCategory(id: 'c0', name: 'Please note', dishes: [notice]),
        ],
      );

      // Act & Assert
      expect(
        MenuShareText.hasContent(
          menu,
          _analysisOf([_verdictFor(notice, DishVerdict.orderAsIs)]),
        ),
        isFalse,
      );
    });

    test('ends with a line to check the menu when a listed dish was copied '
        'off a photo (D107)', () {
      final plain = _dish('סלט ירוק');
      const copied = Dish(
        id: 'copied',
        name: 'פילה סלמון',
        description: '',
        price: 0,
        options: <DishOption>[],
        copied: true,
      );
      String shared(List<Dish> dishes) => MenuShareText.build(
        venueName: 'Cafe',
        preferences: const ['Keto'],
        safety: null,
        menu: _menuOf(dishes),
        analysis: _analysisOf([
          for (final dish in dishes) _verdictFor(dish, DishVerdict.orderAsIs),
        ]),
      );

      expect(shared([plain, copied]), endsWith('\n\n$shareCopiedNoteHe'));
      expect(shared([plain]), isNot(contains(shareCopiedNoteHe)));
    });

    test('is false when the only dish to order may be misread (D107)', () {
      final dish = _unsure(_dish('Grilled fish'));
      final analysis = _analysisOf([
        _verdictFor(dish, DishVerdict.modifiable, modification: 'No sauce'),
      ]);
      expect(MenuShareText.hasContent(_menuOf([dish]), analysis), isFalse);
    });

    test('is true for a green dish and false when all are red', () {
      // Arrange
      final steak = _dish('Grilled Steak');
      final menu = _menuOf([steak]);

      // Act & Assert
      expect(
        MenuShareText.hasContent(
          menu,
          _analysisOf([_verdictFor(steak, DishVerdict.orderAsIs)]),
        ),
        isTrue,
      );
      expect(
        MenuShareText.hasContent(
          menu,
          _analysisOf([_verdictFor(steak, DishVerdict.nonKeto)]),
        ),
        isFalse,
      );
    });
  });

  group('MenuShareText.build', () {
    test('leaves a notice line out even when it was judged green '
        '(issue #445)', () {
      // Arrange: "Please note" is a notice heading, so its line is not a
      // dish, whatever verdict the classifier gave it.
      final steak = _dish('Grilled Steak');
      final notice = _dish('Allergen information', id: 'n1');
      final menu = Menu(
        venueRef: _ref,
        currency: 'ILS',
        fetchedAt: DateTime.utc(2026),
        categories: <MenuCategory>[
          MenuCategory(id: 'c0', name: 'Please note', dishes: [notice]),
          MenuCategory(id: 'c1', name: 'Mains', dishes: [steak]),
        ],
      );

      // Act
      final text = MenuShareText.build(
        venueName: 'Cafe',
        preferences: const ['Keto'],
        safety: null,
        menu: menu,
        analysis: _analysisOf([
          _verdictFor(notice, DishVerdict.orderAsIs),
          _verdictFor(steak, DishVerdict.orderAsIs),
        ]),
      );

      // Assert
      expect(text, contains('- Grilled Steak'));
      expect(text, isNot(contains('Allergen information')));
    });

    test('leaves out the lines about the whole menu a paste ends with, '
        'under a drinks heading (issue #613)', () {
      // Arrange: a paste whose last section is drinks, closed by two
      // notice lines; the classifier judged them as it judged the dishes.
      final menu = TextMenuSource.parse(
        'עיקריות:\nסטייק אנטריקוט\nשתייה:\nמים מוגזים\n\n'
        'כל המנות מוגשות עם סלט טרי ופיתה\nמחירים כוללים מע"מ',
        now: DateTime.utc(2026, 12, 8),
      )!;
      final dishes = menu.allDishes.toList();
      final verdicts = [
        for (final dish in dishes)
          if (dish.name.startsWith('כל'))
            _verdictFor(dish, DishVerdict.modifiable, modification: 'בלי פיתה')
          else
            _verdictFor(dish, DishVerdict.orderAsIs),
      ];

      // Act
      final text = MenuShareText.build(
        venueName: 'מסעדה',
        preferences: const ['Keto'],
        safety: null,
        menu: menu,
        analysis: _analysisOf(verdicts),
      );

      // Assert: both lines were read, and neither is shared.
      expect(dishes, hasLength(4));
      expect(text, contains('סטייק אנטריקוט'));
      expect(text, contains('מים מוגזים'));
      expect(text, isNot(contains('כל המנות')));
      expect(text, isNot(contains('מחירים')));
      expect(text, isNot(contains('בלי פיתה')));
    });

    test('lists green dishes under an English heading for an English menu', () {
      // Arrange
      final steak = _dish('Grilled Steak');
      final salad = _dish('Greek Salad', id: 'd2');
      final menu = _menuOf([steak, salad]);
      final analysis = _analysisOf([
        _verdictFor(steak, DishVerdict.orderAsIs),
        _verdictFor(salad, DishVerdict.orderAsIs),
      ]);

      // Act
      final text = MenuShareText.build(
        venueName: 'Sunny Diner',
        preferences: const ['Keto'],
        safety: null,
        menu: menu,
        analysis: analysis,
      );

      // Assert
      expect(text, contains('Sunny Diner'));
      expect(text, contains('Order as-is:'));
      expect(text, contains('Grilled Steak'));
      expect(text, contains('Greek Salad'));
    });

    test('lists each yellow dish followed by its waiter script', () {
      // Arrange
      final fries = _dish('Burger with fries');
      final menu = _menuOf([fries]);
      final analysis = _analysisOf([
        _verdictFor(
          fries,
          DishVerdict.modifiable,
          modification: 'Ask for a salad instead of fries.',
        ),
      ]);

      // Act
      final text = MenuShareText.build(
        venueName: 'Sunny Diner',
        preferences: const ['Keto'],
        safety: null,
        menu: menu,
        analysis: analysis,
      );

      // Assert
      expect(text, contains('With changes:'));
      final lines = text.split('\n');
      final nameIndex = lines.indexOf('- Burger with fries');
      expect(nameIndex, greaterThanOrEqualTo(0));
      expect(
        lines[nameIndex + 1],
        contains('Ask for a salad instead of fries.'),
      );
    });

    test('uses Hebrew headings for a menu written in Hebrew', () {
      // Arrange: the dish text (not the venue name) carries the Hebrew.
      final salad = _dish('סלט יווני', description: 'עגבניות ומלפפונים');
      final menu = _menuOf([salad]);
      final analysis = _analysisOf([_verdictFor(salad, DishVerdict.orderAsIs)]);

      // Act
      final text = MenuShareText.build(
        venueName: 'Sunny Diner',
        preferences: const ['Keto'],
        safety: null,
        menu: menu,
        analysis: analysis,
      );

      // Assert
      expect(text, contains('להזמין כמו שהוא:'));
      expect(text, isNot(contains('Order as-is:')));
      expect(text, contains('סלט יווני'));
    });

    test('a Hebrew yellow dish gets the Hebrew yellow heading', () {
      // Arrange
      final dish = _dish('צ׳יפס עם בשר', description: 'מוגש עם רוטב ברביקיו');
      final menu = _menuOf([dish]);
      final analysis = _analysisOf([
        _verdictFor(
          dish,
          DishVerdict.modifiable,
          modification: 'בלי הצ׳יפס, בבקשה.',
        ),
      ]);

      // Act
      final text = MenuShareText.build(
        venueName: 'מסעדה',
        preferences: const ['Keto'],
        safety: null,
        menu: menu,
        analysis: analysis,
      );

      // Assert
      expect(text, contains('עם שינויים:'));
      expect(text, contains('בלי הצ׳יפס, בבקשה.'));
    });

    test('excludes red (non-keto) dishes entirely', () {
      // Arrange
      final steak = _dish('Grilled Steak');
      final pasta = _dish('Spaghetti Carbonara', id: 'd2');
      final menu = _menuOf([steak, pasta]);
      final analysis = _analysisOf([
        _verdictFor(steak, DishVerdict.orderAsIs),
        _verdictFor(pasta, DishVerdict.nonKeto),
      ]);

      // Act
      final text = MenuShareText.build(
        venueName: 'Sunny Diner',
        preferences: const ['Keto'],
        safety: null,
        menu: menu,
        analysis: analysis,
      );

      // Assert
      expect(text, contains('Grilled Steak'));
      expect(text, isNot(contains('Spaghetti Carbonara')));
    });

    test('omits the yellow heading and lines when no dish is yellow', () {
      // Arrange
      final steak = _dish('Grilled Steak');
      final menu = _menuOf([steak]);
      final analysis = _analysisOf([_verdictFor(steak, DishVerdict.orderAsIs)]);

      // Act
      final text = MenuShareText.build(
        venueName: 'Sunny Diner',
        preferences: const ['Keto'],
        safety: null,
        menu: menu,
        analysis: analysis,
      );

      // Assert
      expect(text, isNot(contains('With changes:')));
    });

    test('omits the green heading and lines when no dish is green', () {
      // Arrange
      final fries = _dish('Fries');
      final menu = _menuOf([fries]);
      final analysis = _analysisOf([
        _verdictFor(fries, DishVerdict.modifiable, modification: 'x'),
      ]);

      // Act
      final text = MenuShareText.build(
        venueName: 'Sunny Diner',
        preferences: const ['Keto'],
        safety: null,
        menu: menu,
        analysis: analysis,
      );

      // Assert
      expect(text, isNot(contains('Order as-is:')));
      expect(text, contains('With changes:'));
    });

    test('lists nothing when neither group has a dish', () {
      // Arrange
      final pasta = _dish('Spaghetti Carbonara');
      final menu = _menuOf([pasta]);
      final analysis = _analysisOf([_verdictFor(pasta, DishVerdict.nonKeto)]);

      // Act
      final text = MenuShareText.build(
        venueName: 'Sunny Diner',
        preferences: const ['Keto'],
        safety: null,
        menu: menu,
        analysis: analysis,
      );

      // Assert
      expect(
        text,
        'Sunny Diner\nDietary preferences: Keto\n\n$shareLeftOutNoteEn',
      );
    });

    test('excludes unclassified dish names', () {
      // Arrange
      final steak = _dish('Grilled Steak');
      final menu = _menuOf([steak]);
      final analysis = MenuAnalysed(
        dishes: [_verdictFor(steak, DishVerdict.orderAsIs)],
        unclassified: const <String>['Mystery bowl'],
        engine: const RulesEngine(
          reason: MenuAnalysisFailureReason.notConfigured,
        ),
        analysedAt: DateTime.utc(2026),
      );

      // Act
      final text = MenuShareText.build(
        venueName: 'Sunny Diner',
        preferences: const ['Keto'],
        safety: null,
        menu: menu,
        analysis: analysis,
      );

      // Assert
      expect(text, isNot(contains('Mystery bowl')));
    });

    test('keeps the menu order rather than re-sorting', () {
      // Arrange: analysis.dishes is already in menu order, matching what
      // every real MenuClassifier produces.
      final zebra = _dish('Zebra Salad');
      final apple = _dish('Apple Tart Salad', id: 'd2');
      final menu = _menuOf([zebra, apple]);
      final analysis = _analysisOf([
        _verdictFor(zebra, DishVerdict.orderAsIs),
        _verdictFor(apple, DishVerdict.orderAsIs),
      ]);

      // Act
      final text = MenuShareText.build(
        venueName: 'Sunny Diner',
        preferences: const ['Keto'],
        safety: null,
        menu: menu,
        analysis: analysis,
      );

      // Assert
      expect(
        text.indexOf('Zebra Salad'),
        lessThan(text.indexOf('Apple Tart Salad')),
      );
    });
  });

  group('MenuShareText.build names the preferences (issue #930)', () {
    // The green heading, the dish and the note, for each menu language.
    final languages = <String, (AppLocalizations, String, String, String)>{
      'en': (
        AppLocalizationsEn(),
        'Grilled fish',
        'Dietary preferences:',
        '$shareGreenHeadingEn\n- Grilled fish\n\n$shareLeftOutNoteEn',
      ),
      'he': (
        AppLocalizationsHe(),
        'דג על הגריל',
        'העדפות תזונה:',
        '$shareGreenHeadingHe\n- דג על הגריל\n\n$shareLeftOutNoteHe',
      ),
    };
    for (final MapEntry(key: language, value: (l10n, name, heading, dishes))
        in languages.entries) {
      String shared(Set<DietProfile> chosen) {
        final dish = _dish(name);
        final menu = _menuOf([dish]);
        expect(MenuShareText.languageOf(menu), language);
        return MenuShareText.build(
          venueName: 'Cafe',
          menu: menu,
          analysis: _analysisOf([_verdictFor(dish, DishVerdict.orderAsIs)]),
          preferences: [for (final one in chosen) dietProfileName(l10n, one)],
          safety: dietSafetyText(l10n, chosen),
        );
      }

      test('$language: keto alone, with no warning', () {
        expect(
          shared(const {DietProfile.keto}),
          'Cafe\n$heading ${l10n.dietProfileKeto}\n\n$dishes',
        );
      });

      test('$language: gluten-free, with the warning before the dishes', () {
        const chosen = {DietProfile.glutenFree};
        expect(
          shared(chosen),
          'Cafe\n$heading ${l10n.dietProfileGlutenFree}\n\n'
          '${dietSafetyText(l10n, chosen)}\n\n$dishes',
        );
      });

      test('$language: several, each by its name', () {
        const chosen = {DietProfile.glutenFree, DietProfile.vegan};
        expect(
          shared(chosen),
          startsWith(
            'Cafe\n$heading ${l10n.dietProfileGlutenFree}, '
            '${l10n.dietProfileVegan}\n\n${dietSafetyText(l10n, chosen)}\n',
          ),
        );
      });
    }
  });
}
