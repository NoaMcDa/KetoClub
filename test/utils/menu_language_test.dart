import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/models/menu.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/utils/menu_language.dart';

/// A dish named [name], described by [description].
Dish _dish(String id, String name, {String description = ''}) => Dish(
  id: id,
  name: name,
  description: description,
  price: 40,
  options: const <DishOption>[],
);

/// A menu of [dishes] under one [heading].
Menu _menu(List<Dish> dishes, {String heading = 'Menu'}) => Menu(
  venueRef: const VenueRef(source: MenuSource.scan, platformId: 'x'),
  currency: 'ILS',
  fetchedAt: DateTime.utc(2026),
  categories: <MenuCategory>[
    MenuCategory(id: 'c', name: heading, dishes: dishes),
  ],
);

/// A menu of [latin] Latin-only dishes and [hebrew] Hebrew ones.
Menu _mix({required int latin, required int hebrew}) => _menu(<Dish>[
  for (var i = 0; i < latin; i++) _dish('l$i', 'Grilled steak $i'),
  for (var i = 0; i < hebrew; i++) _dish('h$i', 'סטייק על הגריל $i'),
]);

void main() {
  group('the threshold (D40)', () {
    test('is a strict majority', () {
      // Assert
      expect(englishShareThreshold, 0.5);
    });

    test('a tie stays Hebrew', () {
      // Act
      final language = menuLanguageOf(_mix(latin: 2, hebrew: 2));

      // Assert
      expect(language, MenuLanguage.he);
    });

    test('one Latin dish over the tie makes the menu English', () {
      // Act
      final language = menuLanguageOf(_mix(latin: 3, hebrew: 2));

      // Assert
      expect(language, MenuLanguage.en);
    });

    test('a Hebrew menu with a few English dish names stays Hebrew', () {
      // Act
      final language = menuLanguageOf(_mix(latin: 4, hebrew: 6));

      // Assert
      expect(language, MenuLanguage.he);
    });

    test('a menu with no Hebrew dish at all is English', () {
      // Act
      final language = menuLanguageOf(_mix(latin: 1, hebrew: 0));

      // Assert
      expect(language, MenuLanguage.en);
    });
  });

  group('what a dish counts as', () {
    test('an English name over a Hebrew description is a Hebrew dish', () {
      // Arrange
      final menu = _menu(<Dish>[
        _dish('a', 'Caesar salad', description: 'חסה, פרמזן'),
        _dish('b', 'Burger', description: 'לחמנייה וצ׳יפס'),
        _dish('c', 'Pad thai'),
      ]);

      // Act
      final tally = menuScriptTally(menu);

      // Assert
      expect(tally, const MenuScriptTally(hebrew: 2, latin: 1, foodOnly: true));
      expect(tally.language, MenuLanguage.he);
    });

    test('an English word inside a Hebrew name is a Hebrew dish', () {
      // Act
      final language = menuLanguageOf(
        _menu(<Dish>[_dish('a', 'המבורגר BBQ'), _dish('b', 'Ribs')]),
      );

      // Assert
      expect(language, MenuLanguage.he);
    });

    test('accented Latin letters are Latin', () {
      // Act
      final language = menuLanguageOf(
        _menu(<Dish>[_dish('a', 'Crème brûlée'), _dish('b', 'Jalapeño')]),
      );

      // Assert
      expect(language, MenuLanguage.en);
    });

    test('a menu with no letter at all is unknown', () {
      // Act
      final digits = menuLanguageOf(
        _menu(<Dish>[_dish('a', '1/2'), _dish('b', '№ 5 — 300')]),
      );

      // Assert
      expect(digits, MenuLanguage.unknown);
    });
  });

  group('another language (#632)', () {
    test('a Russian or an Arabic menu is other', () {
      // Act
      final russian = menuLanguageOf(
        _menu(<Dish>[_dish('a', 'Борщ'), _dish('b', 'Шницель')]),
      );
      final arabic = menuLanguageOf(
        _menu(<Dish>[_dish('a', 'سلطة يونانية'), _dish('b', 'سلمون مشوي')]),
      );

      // Assert
      expect(russian, MenuLanguage.other);
      expect(arabic, MenuLanguage.other);
    });

    test('Latin and another script together, with no Hebrew, is other', () {
      // Act
      final tally = menuScriptTally(
        _menu(<Dish>[
          _dish('a', 'Шницель'),
          _dish('b', 'Борщ'),
          _dish('c', 'Caesar'),
        ]),
      );

      // Assert
      expect(tally.otherScript, 2);
      expect(tally.latin, 1);
      expect(tally.language, MenuLanguage.other);
    });

    test('a Latin majority stays English, whatever else it holds', () {
      // Act
      final language = menuLanguageOf(
        _menu(<Dish>[
          _dish('a', 'Steak'),
          _dish('b', 'Burger'),
          _dish('c', 'Борщ'),
        ]),
      );

      // Assert
      expect(language, MenuLanguage.en);
    });

    test('a half-Hebrew menu stays Hebrew', () {
      // Act
      final language = menuLanguageOf(
        _menu(<Dish>[
          _dish('a', 'שניצל'),
          _dish('b', 'סלט יווני'),
          _dish('c', 'Борщ'),
          _dish('d', 'Пельмени'),
        ]),
      );

      // Assert
      expect(language, MenuLanguage.he);
    });

    test('an empty menu is unknown', () {
      // Act
      final language = menuLanguageOf(_menu(const <Dish>[]));

      // Assert
      expect(language, MenuLanguage.unknown);
    });
  });

  group('which dishes are counted', () {
    test('only food when a food dish has a letter: a bar stays Hebrew', () {
      // Arrange: three English cocktails, two Hebrew dishes to eat.
      final menu = Menu(
        venueRef: const VenueRef(source: MenuSource.scan, platformId: 'x'),
        currency: 'ILS',
        fetchedAt: DateTime.utc(2026),
        categories: <MenuCategory>[
          MenuCategory(
            id: 'drinks',
            name: 'קוקטיילים',
            dishes: <Dish>[
              _dish('d1', 'Negroni'),
              _dish('d2', 'Aperol spritz'),
              _dish('d3', 'Mojito'),
            ],
          ),
          MenuCategory(
            id: 'food',
            name: 'אוכל',
            dishes: <Dish>[_dish('f1', 'כנפיים'), _dish('f2', 'צ׳יפס')],
          ),
        ],
      );

      // Act
      final tally = menuScriptTally(menu);

      // Assert
      expect(tally, const MenuScriptTally(hebrew: 2, latin: 0, foodOnly: true));
      expect(tally.language, MenuLanguage.he);
    });

    test('every dish but a notice when no food dish has a letter', () {
      // Act
      final tally = menuScriptTally(
        _menu(<Dish>[
          _dish('a', 'Cola'),
          _dish('b', 'Lemonade'),
        ], heading: 'Drinks'),
      );

      // Assert
      expect(
        tally,
        const MenuScriptTally(hebrew: 0, latin: 2, foodOnly: false),
      );
      expect(tally.language, MenuLanguage.en);
    });

    test('a heading is never read, so the UI language cannot decide', () {
      // Arrange: a pasted menu's first heading is named in the UI language.
      final hebrewUi = _menu(<Dish>[
        _dish('a', 'Steak'),
        _dish('b', 'Burger'),
      ], heading: 'סרוק');
      final englishUi = _menu(<Dish>[
        _dish('a', 'סטייק'),
        _dish('b', 'המבורגר'),
      ], heading: 'Scanned');

      // Act + Assert
      expect(menuLanguageOf(hebrewUi), MenuLanguage.en);
      expect(menuLanguageOf(englishUi), MenuLanguage.he);
    });

    test('a dish listed twice is counted once', () {
      // Arrange
      final steak = _dish('s', 'Steak');
      final menu = Menu(
        venueRef: const VenueRef(source: MenuSource.scan, platformId: 'x'),
        currency: 'ILS',
        fetchedAt: DateTime.utc(2026),
        categories: <MenuCategory>[
          MenuCategory(id: 'a', name: 'Mains', dishes: <Dish>[steak]),
          MenuCategory(
            id: 'b',
            name: 'Specials',
            dishes: <Dish>[steak, _dish('h', 'חומוס')],
          ),
        ],
      );

      // Act
      final tally = menuScriptTally(menu);

      // Assert
      expect(tally.latin, 1);
      expect(tally.language, MenuLanguage.he);
    });
  });
}
