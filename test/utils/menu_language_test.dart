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

  group('a menu with a Hebrew part of its own (#725)', () {
    test('the part is 40% of the counted dishes and at least three', () {
      // Assert
      expect(hebrewPartShare, 0.4);
      expect(hebrewPartMinDishes, 3);
    });

    test('a menu printed in Hebrew and then English is Hebrew', () {
      // Act: Anastasia's tally, 52 Hebrew to 58 Latin food dishes.
      final tally = menuScriptTally(_mix(latin: 58, hebrew: 52));

      // Assert
      expect(tally.language, MenuLanguage.he);
      expect(tally.bilingual, isTrue);
    });

    test('at the share it is Hebrew, below it English as before', () {
      // Act
      final atTheShare = menuScriptTally(_mix(latin: 6, hebrew: 4));
      final below = menuScriptTally(_mix(latin: 5, hebrew: 3));

      // Assert
      expect(atTheShare.language, MenuLanguage.he);
      expect(atTheShare.bilingual, isTrue);
      expect(below.language, MenuLanguage.en);
      expect(below.bilingual, isFalse);
    });

    test('two Hebrew dishes are no part of their own, whatever the share', () {
      // Act: 40% of five, but only two.
      final tally = menuScriptTally(_mix(latin: 3, hebrew: 2));

      // Assert
      expect(tally.language, MenuLanguage.en);
      expect(tally.bilingual, isFalse);
    });

    test('a Hebrew part beside another script is Hebrew too', () {
      // Act
      final tally = menuScriptTally(
        _menu(<Dish>[
          _dish('h1', 'שניצל'),
          _dish('h2', 'סלט יווני'),
          _dish('h3', 'מרק עוף'),
          _dish('r1', 'Шницель'),
          _dish('r2', 'Борщ'),
          _dish('r3', 'Пельмени'),
          _dish('r4', 'Суп'),
        ]),
      );

      // Assert
      expect(tally.language, MenuLanguage.he);
      expect(tally.bilingual, isTrue);
    });

    test('a Hebrew menu, a tie and a purely English one are not bilingual', () {
      // Act + Assert
      expect(menuScriptTally(_mix(latin: 4, hebrew: 6)).bilingual, isFalse);
      expect(menuScriptTally(_mix(latin: 3, hebrew: 3)).bilingual, isFalse);
      expect(menuScriptTally(_mix(latin: 9, hebrew: 0)).bilingual, isFalse);
      expect(menuScriptTally(_menu(const <Dish>[])).bilingual, isFalse);
    });
  });

  group('servedPartOf (#725)', () {
    test('a bilingual menu withholds every dish with no Hebrew letter', () {
      // Arrange: a Hebrew half, then an English half with a drink.
      final menu = Menu(
        venueRef: const VenueRef(source: MenuSource.website, platformId: 'x'),
        currency: 'ILS',
        fetchedAt: DateTime.utc(2026),
        venueName: 'Bistro',
        categories: <MenuCategory>[
          MenuCategory(
            id: 'he',
            name: 'עיקריות',
            dishes: <Dish>[
              _dish('h1', 'סטייק'),
              _dish('h2', 'Caesar', description: 'חסה ופרמזן'),
              _dish('h3', 'שניצל'),
            ],
          ),
          MenuCategory(
            id: 'en',
            name: 'Mains',
            dishes: <Dish>[
              _dish('l1', 'Steak'),
              _dish('l2', 'Caesar salad'),
              _dish('l3', 'Schnitzel'),
              _dish('n1', '½'),
            ],
          ),
          MenuCategory(
            id: 'drinks',
            name: 'Drinks',
            dishes: <Dish>[_dish('d1', 'Lemonade')],
          ),
          MenuCategory(
            id: 'more',
            name: 'Specials',
            dishes: <Dish>[_dish('l4', 'Fish of the day')],
          ),
        ],
      );

      // Act
      final part = servedPartOf(menu);

      // Assert: names in menu order; a category left empty is gone, and
      // a dish with no letter stays with the engines.
      expect(part.withheld, <String>[
        'Steak',
        'Caesar salad',
        'Schnitzel',
        'Lemonade',
        'Fish of the day',
      ]);
      expect(part.menu.categories.map((c) => c.id), <String>['he', 'en']);
      expect(part.menu.allDishes.map((d) => d.id), <String>[
        'h1',
        'h2',
        'h3',
        'n1',
      ]);
      expect(part.menu.venueRef, menu.venueRef);
      expect(part.menu.venueName, 'Bistro');
      expect(menuLanguageOf(part.menu), MenuLanguage.he);
    });

    test('any other menu is served whole', () {
      // Arrange
      final hebrew = _mix(latin: 4, hebrew: 6);
      final english = _mix(latin: 5, hebrew: 3);

      // Act + Assert
      expect(servedPartOf(hebrew).menu, same(hebrew));
      expect(servedPartOf(hebrew).withheld, isEmpty);
      expect(servedPartOf(english).menu, same(english));
      expect(servedPartOf(english).withheld, isEmpty);
    });

    test('a dish listed twice is withheld at each listing', () {
      // Arrange
      final steak = _dish('l1', 'Steak');
      final menu = Menu(
        venueRef: const VenueRef(source: MenuSource.scan, platformId: 'x'),
        currency: 'ILS',
        fetchedAt: DateTime.utc(2026),
        categories: <MenuCategory>[
          MenuCategory(
            id: 'a',
            name: 'עיקריות',
            dishes: <Dish>[
              _dish('h1', 'סטייק'),
              _dish('h2', 'שניצל'),
              _dish('h3', 'סלמון'),
            ],
          ),
          MenuCategory(
            id: 'b',
            name: 'Mains',
            dishes: <Dish>[
              steak,
              _dish('l2', 'Schnitzel'),
              _dish('l3', 'Salmon'),
              _dish('l4', 'Burger'),
            ],
          ),
          MenuCategory(id: 'c', name: 'Specials', dishes: <Dish>[steak]),
        ],
      );

      // Act
      final part = servedPartOf(menu);

      // Assert
      expect(part.withheld, <String>[
        'Steak',
        'Schnitzel',
        'Salmon',
        'Burger',
        'Steak',
      ]);
      expect(part.menu.categories.map((c) => c.id), <String>['a']);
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
