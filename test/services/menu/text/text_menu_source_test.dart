import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/models/menu.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/services/menu/text/text_menu_source.dart';
import 'package:ketoclub/utils/constants.dart';
import 'package:ketoclub/utils/dish_kind.dart';
import 'package:ketoclub/utils/text_normaliser.dart';

final DateTime _now = DateTime.utc(2026, 9, 29, 12);

Menu _parse(String text) => TextMenuSource.parse(text, now: _now)!;

List<String> _names(Menu menu) => [for (final d in menu.allDishes) d.name];

/// A Hebrew paste whose descriptions each end on a short wrapped line
/// right before the next priced dish (#576).
const String _pastedWrappedDescriptions =
    'סלט ירוק 42\nעגבניות, מלפפון, בצל סגול\nושמן זית\n'
    'דג על הגריל 88\nלימון, עשבים שום קונפי\nופלפל\n'
    'מרק 30\nירקות העונה ולחם';

void main() {
  group('TextMenuSource.parse', () {
    test('turns one line per dish into dishes with no price or options', () {
      // Act
      final menu = _parse('Grilled salmon\nCaesar salad\nPasta carbonara');

      // Assert
      expect(_names(menu), [
        'Grilled salmon',
        'Caesar salad',
        'Pasta carbonara',
      ]);
      for (final dish in menu.allDishes) {
        expect(dish.price, 0);
        expect(dish.options, isEmpty);
        expect(dish.description, isEmpty);
      }
      expect(menu.currency, 'ILS');
      expect(menu.fetchedAt, _now);
      expect(menu.venueName, isNull);
    });

    test('numbers dish ids p1..pN in line order', () {
      // Act
      final menu = _parse('A one\nB two\nC three');

      // Assert
      expect([for (final d in menu.allDishes) d.id], ['p1', 'p2', 'p3']);
    });

    test('puts headerless dishes in the pasted category', () {
      // Act
      final menu = _parse('Steak\nSalmon');

      // Assert
      expect(menu.categories, hasLength(1));
      expect(menu.categories.single.id, 'pasted');
      expect(menu.categories.single.name, 'Pasted menu');
    });

    test('names the headerless category after uncategorisedName', () {
      // Act
      final menu = TextMenuSource.parse(
        'Steak\nSalmon',
        now: _now,
        uncategorisedName: 'תפריט שהודבק',
      )!;

      // Assert
      expect(menu.categories.single.name, 'תפריט שהודבק');
    });

    test('handles Windows and old-Mac line breaks and stray whitespace', () {
      // Act
      final menu = _parse('  Steak \r\n  Salmon\r  Tuna  ');

      // Assert
      expect(_names(menu), ['Steak', 'Salmon', 'Tuna']);
    });

    group('prices', () {
      final cases = <String, String>{
        'Grilled salmon 45': 'Grilled salmon',
        'Grilled salmon 45 ₪': 'Grilled salmon',
        'Grilled salmon 45₪': 'Grilled salmon',
        'Grilled salmon ₪45': 'Grilled salmon',
        'Grilled salmon - 45': 'Grilled salmon',
        'Grilled salmon – 45.90 NIS': 'Grilled salmon',
        'Grilled salmon 45,50 ILS': 'Grilled salmon',
        'Grilled salmon 45 nis': 'Grilled salmon',
        'סלמון על הגריל 68 ₪': 'סלמון על הגריל',
      };
      for (final MapEntry(key: line, value: expected) in cases.entries) {
        test('strips the price from "$line"', () {
          // Act
          final menu = _parse('$line\nSteak');

          // Assert
          expect(menu.allDishes.first.name, expected);
        });
      }

      test('leaves a digit inside a word, and a non-final number, alone', () {
        // Act
        final menu = _parse('Vitamin B12 shake\nPizza 4 formaggi\nSteak');

        // Assert
        expect(_names(menu), [
          'Vitamin B12 shake',
          'Pizza 4 formaggi',
          'Steak',
        ]);
      });

      test('drops a line that is only a price', () {
        // Act
        final menu = _parse('Steak\n45 ₪\nSalmon');

        // Assert
        expect(_names(menu), ['Steak', 'Salmon']);
      });

      test('never lets a price into any dish text', () {
        // Act
        final menu = _parse('Steak 89\nwith fries 12 ₪\nSalmon 75 NIS');

        // Assert
        for (final dish in menu.allDishes) {
          expect('${dish.name} ${dish.description}', isNot(contains('₪')));
          expect(dish.name, isNot(matches(r'\d')));
        }
        // A line with a price of its own is a dish, lowercase or not
        // (#630).
        expect(_names(menu), ['Steak', 'with fries', 'Salmon']);
      });
    });

    group('section headers', () {
      test('a line ending in a colon starts a category', () {
        // Act
        final menu = _parse('Starters:\nHummus\nSoup\nMains:\nSteak');

        // Assert
        expect(
          [for (final c in menu.categories) c.name],
          ['Starters', 'Mains'],
        );
        expect(_names(menu), ['Hummus', 'Soup', 'Steak']);
        expect(menu.categories.first.dishes, hasLength(2));
      });

      test('a long line before a blank line stays a dish', () {
        // Act
        final menu = _parse(
          'Grilled salmon with lemon butter sauce\n\nSteak\nTuna',
        );

        // Assert
        expect(_names(menu).first, 'Grilled salmon with lemon butter sauce');
      });

      test('a short line with a digit before a blank line stays a dish', () {
        // Act: the trailing 1 is read as a price, the 2 stays.
        final menu = _parse('Combo 2 for 1\n\nSteak\nTuna');

        // Assert
        expect(_names(menu).first, 'Combo 2 for');
      });

      test('a priced first line before a blank line stays a dish (#696)', () {
        // Act
        final menu = _parse(
          'Omelette with salad 60\n\nShakshuka with bread\n'
          'Grilled entrecote 150',
        );

        // Assert
        expect(_names(menu), [
          'Omelette with salad',
          'Shakshuka with bread',
          'Grilled entrecote',
        ]);
        expect([for (final c in menu.categories) c.name], ['Pasted menu']);
      });

      test('a priced Hebrew first line before a blank line stays a dish '
          '(#696)', () {
        // Act
        final menu = _parse('חביתה עם סלט 60\n\nשקשוקה עם לחם\nאנטריקוט 150');

        // Assert
        expect(_names(menu), ['חביתה עם סלט', 'שקשוקה עם לחם', 'אנטריקוט']);
        expect([for (final c in menu.categories) c.name], ['Pasted menu']);
      });

      test('the last dish of a group is not a header', () {
        // Act: Soup is followed by a blank line but has a dish above it.
        final menu = _parse('Starters\n\nHummus\nSoup\n\nMains\n\nSteak');

        // Assert
        expect(_names(menu), ['Hummus', 'Soup', 'Steak']);
        expect(
          [for (final c in menu.categories) c.name],
          ['Starters', 'Mains'],
        );
      });

      test('a last short line is a dish, not a header for nothing', () {
        // Act
        final menu = _parse('Steak\nSalmon\n\nDessert\n\n');

        // Assert
        expect(_names(menu), ['Steak', 'Salmon', 'Dessert']);
        expect(menu.categories, hasLength(1));
      });

      test('a double-spaced paste is all dishes, not all headers', () {
        // Act
        final menu = _parse('Steak\n\nSalmon\n\nTuna');

        // Assert
        expect(_names(menu), ['Steak', 'Salmon', 'Tuna']);
      });

      test('a header with nothing under it is an unsure dish (#928)', () {
        // Act
        final menu = _parse('From the grill:\nMains:\nSteak\nLast one:');

        // Assert
        expect(_names(menu), ['From the grill', 'Steak', 'Last one']);
        expect(
          [for (final dish in menu.allDishes) dish.unsure],
          [true, false, true],
        );
        expect(menu.categories.last.name, 'Mains');
      });

      test('a section name or a title with nothing under it is dropped', () {
        // Act
        final menu = _parse('תפריט ערב\nעיקריות\nדגים\nסלמון בגריל');

        // Assert
        expect(_names(menu), ['סלמון בגריל']);
        expect([for (final c in menu.categories) c.name], ['דגים']);
      });

      test('a header ids each category apart', () {
        // Act
        final menu = _parse('A:\nSteak\nB:\nSalmon');

        // Assert
        final ids = [for (final c in menu.categories) c.id];
        expect(ids.toSet(), hasLength(2));
      });
    });

    group('wrapped lines', () {
      test('a lowercase, dash or parenthesis line joins the dish above', () {
        // Act
        final menu = _parse(
          'Grilled salmon\nwith lemon and herbs\n- served with greens\n'
          '(gluten free)\nCaesar salad',
        );

        // Assert
        expect(_names(menu), ['Grilled salmon', 'Caesar salad']);
        expect(
          menu.allDishes.first.description,
          'with lemon and herbs served with greens (gluten free)',
        );
      });

      test('a Hebrew wrapped line joins through a dash or parenthesis', () {
        // Act
        final menu = _parse('סלמון על הגריל\n- עם ירקות\nסלט קיסר');

        // Assert
        expect(_names(menu), ['סלמון על הגריל', 'סלט קיסר']);
        expect(menu.allDishes.first.description, 'עם ירקות');
      });

      test('a blank line stops a wrapped line from joining', () {
        // Act
        final menu = _parse('Steak\nSalmon\n\nwith rice');

        // Assert
        expect(_names(menu), ['Steak', 'Salmon', 'with rice']);
      });

      test('a wrapped line straight after a header is a dish of its own', () {
        // Act
        final menu = _parse('Mains:\nwith rice');

        // Assert
        expect(_names(menu), ['with rice']);
      });

      test('a parenthesis line is not mistaken for a short header', () {
        // Act
        final menu = _parse('Steak\n(200g)\n\nSalmon\nTuna');

        // Assert
        expect(_names(menu), ['Steak', 'Salmon', 'Tuna']);
        expect(menu.allDishes.first.description, '(200g)');
      });
    });

    group('no menu', () {
      for (final text in <String>['', '   ', '\n\n\n', '45 ₪\n12', ':\n:']) {
        test('returns null for ${text.isEmpty ? 'empty text' : '"$text"'}', () {
          expect(TextMenuSource.parse(text, now: _now), isNull);
        });
      }

      test('returns null when there are only headers', () {
        expect(TextMenuSource.parse('Starters:\nMains:', now: _now), isNull);
      });

      // Issue #580: one word is not a menu, however it was pasted.
      for (final text in <String>[
        'hello',
        'https://example.com',
        '  www.cafe.co.il  \n\n',
        'שקשוקה',
        '- Steak',
      ]) {
        test('returns null for the one word "${text.trim()}" (#580)', () {
          expect(TextMenuSource.parse(text, now: _now), isNull);
        });
      }

      test('keeps one word with a price, or one line of two words', () {
        // Act
        final priced = _parse('Steak 89');
        final twoWords = _parse('Grilled salmon');

        // Assert
        expect(_names(priced), ['Steak']);
        expect(_names(twoWords), ['Grilled salmon']);
      });
    });

    group('cap', () {
      test('keeps at most maxAnalysedDishes dishes', () {
        // Arrange
        final text = [
          for (var i = 0; i < maxAnalysedDishes + 25; i++) 'Dish number $i x',
        ].join('\n');

        // Act
        final menu = _parse(text);

        // Assert
        expect(menu.allDishes, hasLength(maxAnalysedDishes));
        expect(menu.allDishes.last.id, 'p$maxAnalysedDishes');
      });

      test('keeps every dish of a menu exactly at the cap', () {
        // Arrange
        final text = [
          for (var i = 0; i < maxAnalysedDishes; i++) 'Dish number $i x',
        ].join('\n');

        // Act
        final menu = _parse(text);

        // Assert
        expect(menu.allDishes, hasLength(maxAnalysedDishes));
      });
    });

    group('reference', () {
      test('is a scan ref whose id is the hex fingerprint of the dishes', () {
        // Act
        final menu = _parse('Steak\nSalmon');

        // Assert
        final expected = TextNormaliser.menuFingerprint(menu)
            .toRadixString(16)
            .padLeft(8, '0');
        expect(menu.venueRef.source, MenuSource.scan);
        expect(menu.venueRef.platformId, expected);
        expect(menu.venueRef.platformId, hasLength(8));
      });

      test('is the same for the same text pasted twice, at any time', () {
        // Act
        final first = TextMenuSource.parse('Steak\nSalmon', now: _now)!;
        final second = TextMenuSource.parse(
          'Steak\nSalmon',
          now: _now.add(const Duration(days: 3)),
        )!;

        // Assert
        expect(second.venueRef, first.venueRef);
      });

      test('ignores the price a repeat paste carries', () {
        // Act
        final plain = _parse('Steak\nSalmon');
        final priced = _parse('Steak 89\nSalmon 75 ₪');

        // Assert
        expect(priced.venueRef, plain.venueRef);
      });

      test('differs for different dishes', () {
        // Act
        final a = _parse('Steak\nSalmon');
        final b = _parse('Steak\nTuna');

        // Assert
        expect(a.venueRef, isNot(b.venueRef));
      });

      test('survives a JSON round trip through the cache form', () {
        // Act
        final menu = _parse('Starters:\nHummus\nwith tahini\nMains:\nSteak');
        final decoded = Menu.tryFrom(menu.toJson());

        // Assert
        expect(decoded, menu);
      });
    });

    group('price shapes (#282)', () {
      final cases = <String, String>{
        'סלט יווני 48 ש"ח': 'סלט יווני',
        'סלט יווני 48 ש״ח': 'סלט יווני',
        'סלט יווני 48 שקלים': 'סלט יווני',
        'Tuna 67 shkalim': 'Tuna',
        'Cod מחיר: 89': 'Cod',
        '45 Pasta': 'Pasta',
        '₪38 Omelette': 'Omelette',
        'NIS 64 Burger': 'Burger',
        'Steak (128)': 'Steak',
        'Soup 32.-': 'Soup',
        'Wings 48/56': 'Wings',
        'Salad small 38 / large 52': 'Salad small / large',
        'Greek salad ........ 48': 'Greek salad',
        'Caesar salad | 52': 'Caesar salad',
      };
      for (final MapEntry(key: line, value: expected) in cases.entries) {
        test('strips the price from "$line"', () {
          // Act
          final menu = _parse('$line\nSteak');

          // Assert
          expect(menu.allDishes.first.name, expected);
        });
      }

      test('reads a 200 KB run of marks or spaces in linear time', () {
        for (final run in const ['-', ':', '.', ' ', ' .']) {
          // Arrange
          final text = 'Steak 45\nSalad${run * (200000 ~/ run.length)}x';
          final watch = Stopwatch()..start();

          // Act
          TextMenuSource.parse(text, now: _now);

          // Assert
          expect(watch.elapsed, lessThan(const Duration(seconds: 2)));
        }
      });

      group('a price followed by symbols (#697)', () {
        final trailing = <String, String>{
          'Steak with butter 140 🔥': 'Steak with butter',
          'Steak with butter 140🔥🔥': 'Steak with butter',
          'Steak with butter 140 ₪ 🔥': 'Steak with butter',
          'Steak with butter 140 NIS ⭐️': 'Steak with butter',
          'Salad 48 ✨ 👨‍🍳': 'Salad',
          'סטייק בחמאה 140 🔥': 'סטייק בחמאה',
          'סטייק בחמאה 140 ש"ח 😋': 'סטייק בחמאה',
        };
        for (final MapEntry(key: line, value: expected) in trailing.entries) {
          test('strips the price and symbols from "$line"', () {
            // Act
            final menu = _parse('$line\nSalmon');

            // Assert
            expect(menu.allDishes.first.name, expected);
          });
        }

        test('keeps an emoji that follows no price', () {
          // Act
          final menu = _parse('Spicy wings 🔥\nSalmon');

          // Assert
          expect(menu.allDishes.first.name, 'Spicy wings 🔥');
        });

        test('reads a 200 KB run of emoji after a price in linear time', () {
          // Arrange
          final text = 'Steak 45\nSalad 45${' 🔥' * 66000}x';
          final watch = Stopwatch()..start();

          // Act
          TextMenuSource.parse(text, now: _now);

          // Assert
          expect(watch.elapsed, lessThan(const Duration(seconds: 2)));
        });
      });

      test('keeps a leading weight and a single leading digit', () {
        // Act
        final menu = _parse('300 גרם אנטריקוט 120\n200 g steak\n2 eggs');

        // Assert
        expect(_names(menu), ['300 גרם אנטריקוט', '200 g steak', '2 eggs']);
      });
    });

    group('bullets (#282)', () {
      test('a dashed list is one dish per line, without the dash', () {
        // Act
        final menu = _parse(
          '- Caesar salad 48\n- Greek salad 42\n- Steak frites 98',
        );

        // Assert
        expect(_names(menu), ['Caesar salad', 'Greek salad', 'Steak frites']);
        expect(menu.allDishes.first.description, isEmpty);
      });

      test('symbol and numbered bullets are removed', () {
        // Act
        final menu = _parse(
          '\u{1F538} סלט יווני 48\n▪\u{FE0F} Burger 64\n• Soup\n'
          '1. Caesar salad 48\n2) Pasta 52',
        );

        // Assert
        expect(_names(menu), [
          'סלט יווני',
          'Burger',
          'Soup',
          'Caesar salad',
          'Pasta',
        ]);
      });

      test('an all-lowercase list is one dish per line', () {
        // Act
        final menu = _parse('caesar salad\ngreek salad\nsteak');

        // Assert
        expect(_names(menu), ['caesar salad', 'greek salad', 'steak']);
      });
    });

    group('priced pastes (#479)', () {
      test('a price-less line under a priced dish is its description', () {
        // Act
        final menu = _parse(
          'סלט יווני 48\nעגבניות, מלפפון, בצל ופטה\n\nהמבורגר 68\n'
          'לחמניית בריוש, צ׳יפס בצד\n\nפסטה ברוטב עגבניות 52\n'
          'פנה, רוטב עגבניות, בזיליקום',
        );

        // Assert
        expect(_names(menu), ['סלט יווני', 'המבורגר', 'פסטה ברוטב עגבניות']);
        expect(
          menu.allDishes.elementAt(1).description,
          'לחמניית בריוש, צ׳יפס בצד',
        );
      });

      test('a capitalised English description joins its dish', () {
        // Act
        final menu = _parse(
          'Burger 64\nWith brioche bun and fries\nSteak 98\nSalad 42',
        );

        // Assert
        expect(_names(menu), ['Burger', 'Steak', 'Salad']);
        expect(menu.allDishes.first.description, 'With brioche bun and fries');
      });

      test('a price-less short line before priced dishes is a header', () {
        // Act
        final menu = _parse(
          'ראשונות\nחומוס 32\nמרק 28\n\nמנות עיקריות\nסטייק 120\nשניצל 68',
        );

        // Assert
        expect(
          [for (final c in menu.categories) c.name],
          ['ראשונות', 'מנות עיקריות'],
        );
        expect(_names(menu), ['חומוס', 'מרק', 'סטייק', 'שניצל']);
      });

      test('an all-capitals line after a dish is a header', () {
        // Act
        final menu = _parse(
          'STARTERS\nHummus 32\nSoup 28\nMAINS\nSteak 120\nSchnitzel 68',
        );

        // Assert
        expect(
          [for (final c in menu.categories) c.name],
          ['STARTERS', 'MAINS'],
        );
        expect(_names(menu), ['Hummus', 'Soup', 'Steak', 'Schnitzel']);
      });

      test('a paste without prices keeps one dish per line', () {
        // Act
        final menu = _parse('Burger\nWith brioche bun and fries\nSteak');

        // Assert
        expect(_names(menu), ['Burger', 'With brioche bun and fries', 'Steak']);
      });
    });

    group('headings between priced dishes (#576)', () {
      List<String> categoryNames(Menu menu) => [
        for (final category in menu.categories) category.name,
      ];
      List<String> descriptions(Menu menu) => [
        for (final dish in menu.allDishes) dish.description,
      ];

      test("a Hebrew heading after a priced dish heads the next (the issue's "
          'paste)', () {
        // Act
        final menu = _parse(
          'מנות ראשונות\nחומוס עם פיתה 32\nסלט ירוק 28\nעיקריות\nשניצל 58',
        );

        // Assert: two sections, three dishes, no heading as a description.
        expect(categoryNames(menu), ['מנות ראשונות', 'עיקריות']);
        expect(_names(menu), ['חומוס עם פיתה', 'סלט ירוק', 'שניצל']);
        expect(descriptions(menu), ['', '', '']);
      });

      test('a title-case English heading heads the next dish', () {
        // Act: the QA round's paste.
        final menu = _parse(
          'Starters\nGreek salad - tomatoes, cucumber, feta, olives 38\n'
          'Hummus with pita 32\nMains\n'
          'Grilled entrecote with butter and steamed broccoli 98\n'
          'Spaghetti bolognese 62\nChicken schnitzel with fries 64\n'
          'Salmon fillet with mashed potatoes 89',
        );

        // Assert
        expect(categoryNames(menu), ['Starters', 'Mains']);
        expect(menu.categories.first.dishes, hasLength(2));
        expect(menu.allDishes.elementAt(1).name, 'Hummus with pita');
        expect(menu.allDishes.elementAt(1).description, isEmpty);
      });

      test('every heading of a longer Hebrew menu heads its section', () {
        // Act
        final menu = _parse(
          'סלטים\nסלט יווני 48\nסלט קיסר 52\nעיקריות\nסטייק 120\nשניצל 68\n'
          'קינוחים\nעוגת שוקולד 38\nשתייה קלה\nקולה 12',
        );

        // Assert
        expect(categoryNames(menu), [
          'סלטים',
          'עיקריות',
          'קינוחים',
          'שתייה קלה',
        ]);
        expect(menu.allDishes, hasLength(6));
        expect(descriptions(menu).toSet(), {''});
      });

      test('a heading after a dish that has a description heads the next', () {
        // Act: the dishes carry descriptions; a second line under one is
        // the next section's name.
        final menu = _parse(
          'סלטים\nסלט יווני 48\nעגבניות, מלפפון ופטה\nסלט קיסר 52\n'
          'חסה, פרמזן וקרוטונים\nעיקריות\nסטייק 120\nאנטריקוט 300 גרם',
        );

        // Assert
        expect(categoryNames(menu), ['סלטים', 'עיקריות']);
        expect(descriptions(menu), [
          'עגבניות, מלפפון ופטה',
          'חסה, פרמזן וקרוטונים',
          'אנטריקוט 300 גרם',
        ]);
      });

      test('the wrapped end of every description stays a description', () {
        // Act: each description runs onto a short last line, as a PDF's
        // text layer wraps it; Hebrew has no lowercase to show the wrap.
        final menu = _parse(_pastedWrappedDescriptions);

        // Assert
        expect(menu.categories, hasLength(1));
        expect(_names(menu), ['סלט ירוק', 'דג על הגריל', 'מרק']);
        expect(descriptions(menu), [
          'עגבניות, מלפפון, בצל סגול ושמן זית',
          'לימון, עשבים שום קונפי ופלפל',
          'ירקות העונה ולחם',
        ]);
      });

      test('short descriptions under every dish stay descriptions', () {
        // Act: nothing is listed bare, so a short line is a description.
        final menu = _parse(
          'חומוס 32\nעם פיתה\nסלט 28\nעגבניות ומלפפון\nשניצל 58\nעם צ׳יפס',
        );

        // Assert
        expect(menu.categories, hasLength(1));
        expect(_names(menu), ['חומוס', 'סלט', 'שניצל']);
        expect(descriptions(menu), ['עם פיתה', 'עגבניות ומלפפון', 'עם צ׳יפס']);
      });

      test('a line with a comma or a weight, or with no dish after it, '
          'stays a description', () {
        // Act
        final menu = _parse(
          'Hummus 32\nSoup 28\nSalad 30\nTomato, cucumber\nSteak 120\n'
          '300 g\nFish 90\nHouse special',
        );

        // Assert
        expect(menu.categories, hasLength(1));
        expect(descriptions(menu), [
          '',
          '',
          'Tomato, cucumber',
          '300 g',
          'House special',
        ]);
      });
    });

    group('WhatsApp copies (#479)', () {
      test('a bold or italic line is a header, without its markers', () {
        // Act
        final menu = _parse(
          '*סלטים*\nסלט יווני 48\nסלט קיסר 52\n_עיקריות_\nסטייק 120\n'
          '*Burger* 64',
        );

        // Assert
        expect([for (final c in menu.categories) c.name], ['סלטים', 'עיקריות']);
        expect(_names(menu), ['סלט יווני', 'סלט קיסר', 'סטייק', 'Burger']);
      });

      test('the sender and time are removed from each line', () {
        // Act
        final menu = _parse(
          '[12/11/2026, 14:02] Dana: Caesar salad 48\n'
          '[12/11/2026, 14:03:09 PM] Dana: Steak 98\n'
          '‎12.11.26, 14:04 - Dana Cohen: Soup 32',
        );

        // Assert
        expect(_names(menu), ['Caesar salad', 'Steak', 'Soup']);
      });
    });

    group('markup (#600)', () {
      test('Markdown bold leaves no asterisk, in a line or around it', () {
        // Act
        final menu = _parse(
          '**Bold steak** with fries ₪68\n**סלטים**\nסלט יווני 48\n'
          '__Mains__\nSteak 98',
        );

        // Assert
        expect(
          [for (final c in menu.categories) c.name],
          ['Pasted menu', 'סלטים', 'Mains'],
        );
        expect(_names(menu), ['Bold steak with fries', 'סלט יווני', 'Steak']);
      });

      test('HTML tags go, and the text between them stays', () {
        // Act
        final menu = _parse(
          'Steak with <b>fries</b> ₪68\n'
          '<span class="dish">Salmon</span>  &  <em>rice</em><br/>\n'
          'Tuna <5g carbs',
        );

        // Assert
        expect(_names(menu), [
          'Steak with fries',
          'Salmon & rice',
          'Tuna <5g carbs',
        ]);
      });

      test('a script or style element goes whole, whatever its case', () {
        // Act
        final menu = _parse(
          '<script>alert(1)</script> chicken wings\n'
          '<STYLE type="x">p { color: red }</Style > Soup',
        );

        // Assert
        expect(_names(menu), ['chicken wings', 'Soup']);
      });

      test('a line that was only markup is no dish', () {
        // Act
        final menu = _parse('Steak\n<br/>\n<p></p>\nSalmon');

        // Assert
        expect(_names(menu), ['Steak', 'Salmon']);
      });
    });

    group('headings in every form (#612)', () {
      List<String> categoryNames(Menu menu) => [
        for (final category in menu.categories) category.name,
      ];

      test('a Markdown heading line is a heading, not a dish', () {
        // Act: the QA paste, a heading marker before a priced dish.
        final menu = _parse(
          '**סלמון בגריל** 78\n<b>סלט קיסר</b> ללא קרוטונים 52\n'
          '# ראשונות\n- פסטה קרבונרה 64\n'
          '<p>המבורגר ללא לחמנייה</p> 70',
        );

        // Assert
        expect(categoryNames(menu), ['Pasted menu', 'ראשונות']);
        expect(_names(menu), isNot(contains('ראשונות')));
        expect(_names(menu), contains('פסטה קרבונרה'));
      });

      test('every Markdown level is a heading; a priced one and a hashtag '
          'are dishes', () {
        // Act
        final menu = _parse(
          '## Mains\nSteak 98\n### Sides\n# Fries 20\n#1 Burger',
        );

        // Assert
        expect(categoryNames(menu), ['Mains', 'Sides']);
        expect(_names(menu), ['Steak', 'Fries', '1 Burger']);
      });

      test('Starters and Mains head a paste with no prices', () {
        // Act: the QA paste.
        final menu = _parse(
          'Starters\nGrilled salmon with asparagus\n'
          'Caesar salad, no croutons\nMains\nPasta carbonara\n'
          'Ribeye steak with butter\nMargherita pizza\nFries\nCheesecake',
        );

        // Assert
        expect(categoryNames(menu), ['Starters', 'Mains']);
        expect(_names(menu), hasLength(7));
        expect(_names(menu), isNot(contains('Starters')));
      });

      test('a Hebrew section name heads a paste with no prices, whatever '
          'its spelling, emoji or bidi marks', () {
        // Act
        final menu = _parse(
          'מנות ראשונות\nחומוס\nמרק עדשים\n'
          '\u202Bשתייה קלה\nקולה\n🍰 קינוחים 🍰\nעוגת גבינה',
        );

        // Assert
        expect(categoryNames(menu), ['מנות ראשונות', 'שתייה קלה', 'קינוחים']);
        expect(_names(menu), ['חומוס', 'מרק עדשים', 'קולה', 'עוגת גבינה']);
      });

      test("a menu's title is a heading and heads nothing when a section "
          'follows it', () {
        // Act
        final menu = _parse(
          'תפריט פסח\nמנות ראשונות\nהלחם שלנו\nסלט קיסר\nLunch menu\nNuggets',
        );

        // Assert
        expect(categoryNames(menu), ['מנות ראשונות', 'Lunch menu']);
        expect(_names(menu), ['הלחם שלנו', 'סלט קיסר', 'Nuggets']);
      });

      test('a section name in a dish, a singular, a priced or a listed one '
          'stays a dish', () {
        // Act
        final menu = _parse(
          '- עיקריות\n- סטייק\nסלט מנות ראשונות\nקינוח\nקינוחים 30',
        );

        // Assert
        expect(categoryNames(menu), ['Pasted menu']);
        expect(_names(menu), [
          'עיקריות',
          'סטייק',
          'סלט מנות ראשונות',
          'קינוח',
          'קינוחים',
        ]);
      });

      test('an emoji heading between priced dishes is a heading', () {
        // Act
        final menu = _parse(
          '🥗 סלטים\nסלט יווני 42\nסלט קיסר 48\n'
          '🍖 מהגריל\nאנטריקוט 120\nפרגית 78',
        );

        // Assert
        expect(categoryNames(menu), ['סלטים', 'מהגריל']);
        expect(_names(menu), ['סלט יווני', 'סלט קיסר', 'אנטריקוט', 'פרגית']);
      });

      test('where dishes start with emoji, an unpriced one stays a dish, '
          'and an asterisk note is never a heading', () {
        // Act: the emoji mark dishes here (two priced, one not), so the
        // unpriced one is a dish whose price was left out.
        final menu = _parse(
          'סלט יווני 42\n🌱 סלט טבעוני 46\n🌱 מארז טבעוני\nסטייק 120\n'
          '🌶 כנפיים חריפות 58\n*מגיע מפורק\nפרגית 78',
        );

        // Assert
        expect(categoryNames(menu), ['Pasted menu']);
        expect(_names(menu), containsAllInOrder(['מארז טבעוני', 'סטייק']));
        expect(_names(menu), contains('מגיע מפורק'));
      });

      test('an emoji-bulleted list keeps its unpriced item a dish', () {
        // Act: every line is bulleted, so the bullet is the list's.
        final menu = _parse(
          '🔸 סלט יווני 42\n🔸 חומוס\n🔸 סטייק 120\n🔸 פרגית 78',
        );

        // Assert
        expect(categoryNames(menu), ['Pasted menu']);
        expect(_names(menu), ['סלט יווני', 'חומוס', 'סטייק', 'פרגית']);
      });
    });

    group('notice lines (#620)', () {
      List<String> categoryNames(Menu menu) => [
        for (final category in menu.categories) category.name,
      ];

      /// The names of the lines `dishKindOf` reads as notices.
      List<String> notices(Menu menu) {
        final kinds = dishKindsOf(menu);
        return [
          for (final dish in menu.allDishes)
            if (kinds[dish.id] == DishKind.notice) dish.name,
        ];
      }

      test('between priced dishes it is a notice, and the dish above keeps '
          'no description', () {
        // Act: the QA paste.
        final menu = _parse(
          'סלמון בגריל 78\nסלט יווני 42\nמחירים כוללים מע"מ\n'
          'המסעדה אינה כשרה\nשניצל 60',
        );

        // Assert
        expect(categoryNames(menu), ['Pasted menu']);
        expect(notices(menu), ['מחירים כוללים מע"מ', 'המסעדה אינה כשרה']);
        expect(_names(menu), containsAllInOrder(['סלט יווני', 'שניצל']));
        for (final dish in menu.allDishes) {
          expect(dish.description, isEmpty, reason: dish.name);
        }
      });

      test('as the first line it is a notice, not a heading and not lost', () {
        // Act
        final menu = _parse(
          'מחירים כוללים מע"מ\nסלמון בגריל 78\nסלט יווני 42\nשניצל 60',
        );

        // Assert
        expect(categoryNames(menu), ['Pasted menu']);
        expect(notices(menu), ['מחירים כוללים מע"מ']);
        expect(_names(menu), hasLength(4));
      });

      test('after a blank line it is a notice, and the dishes after it stay '
          'in their section', () {
        // Act
        final menu = _parse(
          'ראשונות\nסלמון בגריל 78\nסלט יווני 42\n\nמחירים כוללים מע"מ\n\n'
          'שניצל 60',
        );

        // Assert
        expect(categoryNames(menu), ['ראשונות']);
        expect(notices(menu), ['מחירים כוללים מע"מ']);
        expect(menu.categoryNameOf('p4'), 'ראשונות');
      });

      test('as the last line it is a notice, not the description of the '
          'last dish', () {
        // Act: the cross-cutting QA paste's ending.
        final menu = _parse(
          'פילה סלמון 78\nסטייק 120\nקולה 12\nמחירים כוללים מע"מ',
        );

        // Assert
        expect(notices(menu), ['מחירים כוללים מע"מ']);
        final cola = menu.allDishes.elementAt(2);
        expect(cola.name, 'קולה');
        expect(cola.description, isEmpty);
      });

      test('a service charge, booking, kashrut, allergies and a marking '
          'legend are notices, with a bullet or bold marks or without', () {
        // Act: the QA pastes' wordings.
        final menu = _parse(
          'סטייק 120\nשירות 12% לא כלול\n'
          '* מנות צמחוניות מסומנות בעלה ירוק\n'
          'יש להזמין מראש לקבוצות מעל 8 סועדים\nשניצל 60\n'
          'אין מנות ללא גלוטן\nדג 90\n*המחירים כוללים מע"מ*\nמרק 30\n'
          'Tips not included\nSalad 30',
        );

        // Assert
        expect(categoryNames(menu), ['Pasted menu']);
        expect(notices(menu), [
          'שירות 12% לא כלול',
          'מנות צמחוניות מסומנות בעלה ירוק',
          'יש להזמין מראש לקבוצות מעל 8 סועדים',
          'אין מנות ללא גלוטן',
          'המחירים כוללים מע"מ',
          'Tips not included',
        ]);
        expect(
          _names(menu),
          containsAllInOrder(['סטייק', 'שניצל', 'דג', 'מרק', 'Salad']),
        );
      });

      test('a note about one dish stays with that dish', () {
        // Act: none of these is about the whole menu.
        final menu = _parse(
          'פיתות מיני (בהזמנה מראש) 20\nפסטה ללא גלוטן 58\n'
          'עוגת גבינה כשרה לפסח 38\nארוחה עסקית (לא כולל שתייה) 79',
        );

        // Assert
        expect(notices(menu), isEmpty);
        expect(_names(menu), hasLength(4));
      });

      test('a heading before a notice still heads the dishes after it', () {
        // Act: the notice is read around, so the short line before it is
        // still a short line before a priced dish.
        final menu = _parse(
          'מהגריל\nכל המנות מוגשות עם צ׳יפס\nסטייק 120\nקבב 68\n'
          'מחירים כוללים מע"מ\nקינוחים\nעוגה 38',
        );

        // Assert
        expect(categoryNames(menu), ['מהגריל', 'קינוחים']);
        expect(notices(menu), [
          'כל המנות מוגשות עם צ׳יפס',
          'מחירים כוללים מע"מ',
        ]);
        expect(menu.categoryNameOf('p2'), 'מהגריל');
      });

      test('a paste of nothing but notices holds no dish (#630)', () {
        // Act
        final menu = TextMenuSource.parse(
          'מחירים כוללים מע"מ\nשירות לא כלול\nהמסעדה אינה כשרה',
          now: _now,
        );

        // Assert
        expect(menu, isNull);
      });

      test('a priced dish that carries a booking note is a dish, the note '
          'its description (#629)', () {
        // Act: the QA paste.
        final menu = _parse(
          'כתף טלה בתנור - יש להזמין מראש 320\n'
          'מגש פירות ים לזוג, בתיאום מראש 290\nסלמון בגריל 78\n'
          'עסקית צהריים 79\nכוללת מנה ראשונה ועיקרית, שתייה לא כלולה\n'
          'המבורגר 68\nתוספת צ׳יפס אינה כלולה במחיר\n'
          'עוגת יום הולדת (יש להזמין מראש) 180',
        );

        // Assert
        expect(notices(menu), [
          'כוללת מנה ראשונה ועיקרית, שתייה לא כלולה',
          'תוספת צ׳יפס אינה כלולה במחיר',
        ]);
        final dishes = {
          for (final dish in menu.allDishes) dish.name: dish.description,
        };
        expect(dishes['כתף טלה בתנור'], 'יש להזמין מראש');
        expect(dishes['מגש פירות ים לזוג'], 'בתיאום מראש');
        expect(dishes['עוגת יום הולדת'], '(יש להזמין מראש)');
        expect(dishes, hasLength(8));
      });

      test('a priced line that is nothing but a notice stays a notice', () {
        // Act
        final menu = _parse('מינימום הזמנה 350 ש"ח\nסטייק 120\nקבב 68');

        // Assert
        expect(notices(menu), ['מינימום הזמנה']);
      });

      test('a serving sentence under a priced dish is its description, '
          'notice words and all (#629)', () {
        // Act
        final menu = _parse(
          'סלמון בגריל 78\nמוגש עם אורז וסלט. לא כלול בעסקית',
        );

        // Assert
        expect(notices(menu), isEmpty);
        expect(_names(menu), ['סלמון בגריל']);
        expect(
          menu.allDishes.single.description,
          'מוגש עם אורז וסלט. לא כלול בעסקית',
        );
      });

      test('phone, chef, greeting and social lines are notices (#631)', () {
        // Act
        final menu = _parse(
          'סטייק אנטריקוט על הגריל 120\nברוכים הבאים למסעדת הגפן\n'
          'טלפון להזמנות 03-5551234\nשף המסעדה: דני כהן\n'
          'עקבו אחרינו באינסטגרם\n052-1234567\nסלט יווני 42\nשניצל 60',
        );

        // Assert
        expect(notices(menu), [
          'ברוכים הבאים למסעדת הגפן',
          'טלפון להזמנות 03-5551234',
          'שף המסעדה: דני כהן',
          'עקבו אחרינו באינסטגרם',
          '052-1234567',
        ]);
        expect(
          _names(menu),
          containsAllInOrder(['סטייק אנטריקוט על הגריל', 'סלט יווני', 'שניצל']),
        );
      });

      test("the chef's dish and a welcome drink stay dishes (#631)", () {
        // Act
        final menu = _parse(
          'סלט השף 48\nמנת השף 98\nWelcome drink 20\nChef salad 44',
        );

        // Assert
        expect(notices(menu), isEmpty);
      });
    });

    group('the shapes of #630', () {
      List<String> categoryNames(Menu menu) => [
        for (final category in menu.categories) category.name,
      ];

      test('a dash line with a price of its own is a dish', () {
        // Act
        final menu = _parse(
          '~~~ דגים ~~~\nסלמון בגריל 78\n- סלט ירוק 30\n* סלט קיסר 44',
        );

        // Assert
        expect(_names(menu), ['סלמון בגריל', 'סלט ירוק', 'סלט קיסר']);
        expect(menu.allDishes.first.description, isEmpty);
      });

      test('a dash line with no price still describes the dish above', () {
        // Act
        final menu = _parse('סלמון בגריל 78\n- עם סלט ירוק\nשניצל 60');

        // Assert
        expect(_names(menu), ['סלמון בגריל', 'שניצל']);
        expect(menu.allDishes.first.description, 'עם סלט ירוק');
      });

      test('two dishes on one line, as two columns copy, are two', () {
        // Act
        final menu = _parse(
          'סלמון בגריל 78    סלט יווני 42\n'
          'שניצל 60\tסטייק אנטרקוט 120\nפסטה 55    מרק עוף 34',
        );

        // Assert
        expect(_names(menu), [
          'סלמון בגריל',
          'סלט יווני',
          'שניצל',
          'סטייק אנטרקוט',
          'פסטה',
          'מרק עוף',
        ]);
      });

      test('a dish whose name holds a number is not split', () {
        // Act
        final menu = _parse('פיצה 4 גבינות  58\nסטייק 300 גרם  120\nקבב 68');

        // Assert
        expect(_names(menu), ['פיצה 4 גבינות', 'סטייק 300 גרם', 'קבב']);
      });

      test('direction marks are removed before a line is read', () {
        // Act
        final menu = _parse(
          'סלט יווני 42\u200E\n\u202Bשניצל 60\u202C\n\u2067קבב 68\u2069',
        );

        // Assert
        expect(_names(menu), ['סלט יווני', 'שניצל', 'קבב']);
      });

      test('headings lose the marks around them, a mixed run included', () {
        // Act
        final menu = _parse(
          '★ בשרים ★\nאנטרקוט 130\n_סלטים_\nסלט יווני 42\n'
          '-= ילדים =-\nשניצלונים 45\nמרקים ==\nמרק עוף 34',
        );

        // Assert
        expect(categoryNames(menu), ['בשרים', 'סלטים', 'ילדים', 'מרקים']);
        expect(_names(menu), ['אנטרקוט', 'סלט יווני', 'שניצלונים', 'מרק עוף']);
      });

      test('a heading keeps a closing bracket', () {
        // Act
        final menu = _parse('סלטים (טבעוני):\nסלט ירוק 30\nסלט יווני 42');

        // Assert
        expect(categoryNames(menu), ['סלטים (טבעוני)']);
      });
    });

    group('QA round 5', () {
      /// The names of the lines `dishKindOf` reads as notices.
      List<String> notices(Menu menu) {
        final kinds = dishKindsOf(menu);
        return [
          for (final dish in menu.allDishes)
            if (kinds[dish.id] == DishKind.notice) dish.name,
        ];
      }

      /// The names of the lines `dishKindOf` reads as anything but notices.
      List<String> orderable(Menu menu) {
        final kinds = dishKindsOf(menu);
        return [
          for (final dish in menu.allDishes)
            if (kinds[dish.id] != DishKind.notice) dish.name,
        ];
      }

      test('hours and address lines are notices, digits and all (T1)', () {
        // Act
        final menu = _parse(
          'ברוכים הבאים למסעדת הגפן\nטלפון להזמנות 03-5551234\n'
          "רחוב הרצל 12, תל אביב\nפתוח א'-ה' 12:00-23:00\n"
          'סטייק אנטריקוט על הגריל 130\nסלט השף 48\nפסטה ברוטב עגבניות 55',
        );

        // Assert
        expect(orderable(menu), [
          'סטייק אנטריקוט על הגריל',
          'סלט השף',
          'פסטה ברוטב עגבניות',
        ]);
        expect(
          notices(menu),
          containsAll(['רחוב הרצל 12, תל אביב', "פתוח א'-ה' 12:00-23:00"]),
        );
      });

      test('every shape of opening hours is a notice (T1)', () {
        // Act
        final menu = _parse(
          "סטייק 120\nפתוח מ-12:00 עד 23:00\nרח' דיזנגוף 50\n"
          "א'-ה' 12:00-23:00, ו' 09:00-15:00\nשעות פתיחה: א'-ה' 12:00-23:00\n"
          'Open daily 12:00-23:00\nSun-Thu 12:00-23:00\n12 Herzl Street\n'
          'סלט 42\nשניצל 60',
        );

        // Assert
        expect(orderable(menu), ['סטייק', 'סלט', 'שניצל']);
        expect(notices(menu), [
          'פתוח מ-12:00 עד 23:00',
          "רח' דיזנגוף 50",
          "א'-ה' 12:00-23:00, ו' 09:00-15:00",
          "שעות פתיחה: א'-ה' 12:00-23:00",
          'Open daily 12:00-23:00',
          'Sun-Thu 12:00-23:00',
          '12 Herzl Street',
        ]);
      });

      test('a time is no price, and a serving time describes its dish '
          '(T1)', () {
        // Act
        final menu = _parse(
          'שקשוקה 52\nמוגשת עד השעה 12:00\nעסקית צהריים 12:00-17:00 79\n'
          'סלט 42',
        );

        // Assert
        expect(_names(menu), ['שקשוקה', 'עסקית צהריים 12:00-17:00', 'סלט']);
        expect(menu.allDishes.first.description, 'מוגשת עד השעה 12:00');
        expect(notices(menu), isEmpty);
      });

      test('words after a price are the description (T4)', () {
        // Act
        final menu = _parse(
          "סלט יווני 42\nהמבורגר 68 כולל צ'יפס\n"
          'שניצל 60 ₪ - מוגש עם פירה\nסטייק 130\nקבב 58  עם טחינה',
        );

        // Assert
        expect(_names(menu), ['סלט יווני', 'המבורגר', 'שניצל', 'סטייק', 'קבב']);
        expect(
          [for (final d in menu.allDishes) d.description],
          ['', "כולל צ'יפס", 'מוגש עם פירה', '', 'עם טחינה'],
        );
      });

      test('after a line priced in ש"ח the next dish is its own (T4)', () {
        // Act
        final menu = _parse(
          'סלט יווני 42  ש"ח\nהמבורגר 68  כולל צ\'יפס\nשניצל 60  ₪\n'
          'סטייק 300 גרם 120',
        );

        // Assert
        expect(_names(menu), [
          'סלט יווני',
          'המבורגר',
          'שניצל',
          'סטייק 300 גרם',
        ]);
        expect(menu.allDishes.first.description, isEmpty);
        expect(menu.allDishes.elementAt(1).description, "כולל צ'יפס");
      });

      test('a quantity in the middle of a line is no price (T4)', () {
        // Act
        final menu = _parse(
          'אנטריקוט 300 גרם על הגריל\nויסקי 12 שנה\nפיצה 30 ס"מ משפחתית\n'
          'Vitamin B12 shake\nמגש 24 יחידות סושי\nקפה 2 כוסות',
        );

        // Assert
        expect(_names(menu), [
          'אנטריקוט 300 גרם על הגריל',
          'ויסקי 12 שנה',
          'פיצה 30 ס"מ משפחתית',
          'Vitamin B12 shake',
          'מגש 24 יחידות סושי',
          'קפה 2 כוסות',
        ]);
      });

      test('a dash-bulleted serving line describes the dash-bulleted dish '
          '(T6)', () {
        // Act
        final menu = _parse(
          '- סלמון בגריל 78\n- מוגש עם אורז ולימון\n- סלט ירוק 30\n'
          '* סלט קיסר 44\n* מוגש עם קרוטונים',
        );

        // Assert
        expect(_names(menu), ['סלמון בגריל', 'סלט ירוק', 'סלט קיסר']);
        expect(menu.allDishes.first.description, 'מוגש עם אורז ולימון');
        expect(menu.allDishes.last.description, 'מוגש עם קרוטונים');
      });

      test('what may be asked of a dish is a note, or the description of '
          'the dish above it (T7)', () {
        // Act
        final above = _parse('טוסט 48\nניתן להחליף בטונה בתוספת\nסלט 42');
        final alone = _parse(
          'פסטה ברוטב שמנת\nניתן להזמין את המנה כצמחונית או כטבעונית\n'
          'ניתן להחליף בטונה בתוספת',
        );

        // Assert
        expect(_names(above), ['טוסט', 'סלט']);
        expect(above.allDishes.first.description, 'ניתן להחליף בטונה בתוספת');
        expect(orderable(alone), ['פסטה ברוטב שמנת']);
      });
    });

    group('headings wrapped in marks (#621)', () {
      List<String> categoryNames(Menu menu) => [
        for (final category in menu.categories) category.name,
      ];

      test('a run of one mark on both sides is stripped and the line heads '
          'a section', () {
        // Act: the QA paste's three, and the other marks.
        final menu = _parse(
          '== דגים ==\nדג סלמון בתנור\nפילה דג מוסר\n--- תוספות ---\n'
          'אורז לבן\n*** שתייה ***\nמים מינרלים\n~ קינוחים ~\nמוס שוקולד\n'
          '### סלטים ###\nסלט ירוק\n# Mains #\nSteak\n__ Sides __\nFries',
        );

        // Assert
        expect(categoryNames(menu), [
          'דגים',
          'תוספות',
          'שתייה',
          'קינוחים',
          'סלטים',
          'Mains',
          'Sides',
        ]);
        expect(_names(menu), [
          'דג סלמון בתנור',
          'פילה דג מוסר',
          'אורז לבן',
          'מים מינרלים',
          'מוס שוקולד',
          'סלט ירוק',
          'Steak',
          'Fries',
        ]);
        for (final dish in menu.allDishes) {
          expect(dish.description, isEmpty, reason: dish.name);
        }
      });

      test('a list item, a lone dash on each side and a priced wrapped line '
          'are dishes', () {
        // Act
        final menu = _parse(
          '- Steak\n* Salmon\n- Soup -\n== Burger 64 ==\n-- Tuna',
        );

        // Assert
        expect(categoryNames(menu), ['Pasted menu']);
        expect(
          _names(menu),
          containsAll(<String>['Steak', 'Salmon', 'Burger']),
        );
      });

      test('a sentence between stars is a line of the menu, not a heading '
          'over the dishes after it', () {
        // Act: under a "שימו לב" heading every line would be a notice.
        final menu = _parse(
          '*** שימו לב המנה שונתה לרצועות קריספי ***\nהמבורגר 62\n'
          'נקניקייה 48',
        );

        // Assert
        expect(categoryNames(menu), ['Pasted menu']);
        expect(_names(menu), containsAllInOrder(['המבורגר', 'נקניקייה']));
      });
    });

    group('a plural section name before its dishes (#621)', () {
      List<String> categoryNames(Menu menu) => [
        for (final category in menu.categories) category.name,
      ];

      test('סלטים followed by salads heads them, with no prices', () {
        // Act: the QA paste.
        final menu = _parse(
          'סלטים\nסלט יווני\nסלט קפרזה\nמנות ראשונות\nחומוס\n'
          'מנות עיקריות\nסלמון בגריל\nשניצל\nקינוחים\nעוגת שוקולד\n'
          'שתייה\nקולה',
        );

        // Assert
        expect(categoryNames(menu), [
          'סלטים',
          'מנות ראשונות',
          'מנות עיקריות',
          'קינוחים',
          'שתייה',
        ]);
        expect(_names(menu), isNot(contains('סלטים')));
        expect(_names(menu).first, 'סלט יווני');
      });

      test('it heads them between priced dishes too', () {
        // Act: straight after a priced dish with a description.
        final menu = _parse(
          'סטייק 120\nעם צ׳יפס וירקות\nסלטים\nסלט יווני 42\nסלט קיסר 48\n'
          'רטבים\nרוטב שום 5',
        );

        // Assert
        expect(categoryNames(menu), ['Pasted menu', 'סלטים', 'רטבים']);
        expect(menu.allDishes.first.description, 'עם צ׳יפס וירקות');
      });

      test('among other dishes, with a price of its own or as the last '
          'line it is a dish', () {
        // Act: a grill's sides; a priced line; nothing after it.
        final menu = _parse(
          'תוספות\nצ׳יפס\nסלטים\nחומוס\nסלטים 25\nסלט יווני 42\nרטבים',
        );

        // Assert
        expect(categoryNames(menu), ['תוספות']);
        expect(_names(menu), [
          'צ׳יפס',
          'סלטים',
          'חומוס',
          'סלטים',
          'סלט יווני',
          'רטבים',
        ]);
      });
    });

    group('a price on its own line (#927)', () {
      const salmon = 'סלמון בגריל';
      const crumbs = 'בציפוי פירורי לחם';
      const chicken = 'סטייק פרגית';
      const bun = 'מוגש בלחמנייה';

      for (final (layout, text) in <(String, String)>[
        ('with a sign', '$salmon\n$crumbs\n98 ₪\n$chicken\n$bun\n78 ₪'),
        ('without one', '$salmon\n$crumbs\n98\n$chicken\n$bun\n78'),
        (
          'with a blank line between dishes',
          '$salmon\n$crumbs\n98 ₪\n\n$chicken\n$bun\n78 ₪',
        ),
        (
          'with a blank line between all lines',
          '$salmon\n\n$crumbs\n\n98 ₪\n\n$chicken\n\n$bun\n\n78 ₪',
        ),
        (
          'before the description',
          '$salmon\n98 ₪\n$crumbs\n$chicken\n78 ₪\n$bun',
        ),
        (
          'before the description, with a blank line between dishes',
          '$salmon\n98\n$crumbs\n\n$chicken\n78\n$bun',
        ),
        (
          'before the description, with blank lines everywhere',
          '$salmon\n\n98 ₪\n\n$crumbs\n\n$chicken\n\n78 ₪\n\n$bun',
        ),
        ('before the name', '98 ₪\n$salmon\n$crumbs\n78 ₪\n$chicken\n$bun'),
        (
          'before the name, with a blank line between dishes',
          '98 ₪\n$salmon\n$crumbs\n\n78 ₪\n$chicken\n$bun',
        ),
      ]) {
        test('$layout gives two dishes with their descriptions', () {
          // Act
          final menu = _parse(text);

          // Assert
          expect(_names(menu), [salmon, chicken]);
          expect(
            [for (final dish in menu.allDishes) dish.description],
            [crumbs, bun],
          );
        });
      }

      test('headings stay headings, and a dish may have no description', () {
        // Act
        final tight = _parse(
          'ראשונות\nסלט יווני\n42\nסלט חסה\n38\nעיקריות:\nקבב\nעם פיתה\n78',
        );
        final spaced = _parse(
          'מהגינה\n\nסלט יווני\nעגבנייה, מלפפון ובצל\n42\n\nסלט חסה\n38\n\n'
          'מהמעשנה\n\nאסאדו\n120',
        );

        // Assert
        expect(
          [for (final c in tight.categories) c.name],
          ['ראשונות', 'עיקריות'],
        );
        expect(_names(tight), ['סלט יווני', 'סלט חסה', 'קבב']);
        expect(tight.allDishes.last.description, 'עם פיתה');
        expect(
          [for (final c in spaced.categories) c.name],
          ['מהגינה', 'מהמעשנה'],
        );
        expect(_names(spaced), ['סלט יווני', 'סלט חסה', 'אסאדו']);
      });

      test('a notice or a year between the lines changes nothing', () {
        // Act
        final menu = _parse(
          '2026\n$salmon\n$crumbs. לא כלול בעסקית\n98 ₪\n'
          'מחירים כוללים מע"מ\n$chicken\n$bun\n78 ₪',
        );

        // Assert
        final dishes = {
          for (final dish in menu.allDishes) dish.name: dish.description,
        };
        expect(dishes[salmon], '$crumbs. לא כלול בעסקית');
        expect(dishes[chicken], bun);
      });

      test('lone numbers among priced lines are ignored', () {
        // Act: a page number under a menu with its prices on the line.
        final menu = _parse('$salmon 98\n$crumbs\n$chicken 78\n$bun\n12');

        // Assert
        expect(_names(menu), [salmon, chicken]);
        expect(menu.allDishes.first.description, crumbs);
      });
    });

    group('no dish is lost (#928)', () {
      test('dishes between blank lines, one with a description', () {
        for (final description in [
          'עם פיתה',
          'חומוס, סלט ופיתה',
          'מנה גדולה וטעימה מאוד של הבית',
        ]) {
          // Act
          final menu = _parse(
            'סלט יווני\n\nקבב\n$description\n\nסטייק\n\nפילה סלמון\n\nמרק היום',
          );

          // Assert: the first may still be a heading, so it is unsure.
          expect(_names(menu), [
            'סלט יווני',
            'קבב',
            'סטייק',
            'פילה סלמון',
            'מרק היום',
          ]);
          expect(menu.categories, hasLength(1));
          expect(menu.allDishes.elementAt(1).description, description);
          expect(
            [for (final dish in menu.allDishes) dish.unsure],
            [true, false, false, false, false],
          );
        }
      });

      test('lone lines over lists of dishes are headings', () {
        // Act
        final menu = _parse('מהמעשנה\n\nאסאדו\nבריסקט\n\nמהים\n\nדניס\nלברק');

        // Assert
        expect([for (final c in menu.categories) c.name], ['מהמעשנה', 'מהים']);
        expect(_names(menu), ['אסאדו', 'בריסקט', 'דניס', 'לברק']);
      });

      test('two lone lines over a list keep the first as an unsure dish', () {
        // Act
        final menu = _parse(
          'ראשונות\nחסה\nסלק\n\nפילה דניס\n\nמהמעשנה\n\nאסאדו\nבריסקט',
        );

        // Assert
        expect(_names(menu), ['חסה', 'סלק', 'פילה דניס', 'אסאדו', 'בריסקט']);
        expect(menu.allDishes.elementAt(2).unsure, isTrue);
        expect(menu.categories.last.name, 'מהמעשנה');
      });

      test('a price before a comma is a price', () {
        // Act
        final menu = _parse(
          "סלט יווני 42\nקבב 62, עם פיתה\nשניצל 58, כולל צ'יפס\n"
          'סטייק 120, 300 גרם\nפילה סלמון 98\nמרק היום 32',
        );

        // Assert
        expect(
          {for (final dish in menu.allDishes) dish.name: dish.description},
          {
            'סלט יווני': '',
            'קבב': 'עם פיתה',
            'שניצל': "כולל צ'יפס",
            'סטייק': '300 גרם',
            'פילה סלמון': '',
            'מרק היום': '',
          },
        );
      });

      test('a comma inside a number is no separator', () {
        expect(_names(_parse('Combo 10,500 points\nSteak')), [
          'Combo 10,500 points',
          'Steak',
        ]);
      });
    });

    test('reads a Hebrew menu the same way', () {
      // Act
      final menu = _parse(
        'ראשונות:\nחומוס 32 ₪\nמרק היום\n\nעיקריות:\nסטייק 120',
      );

      // Assert
      expect(_names(menu), ['חומוס', 'מרק היום', 'סטייק']);
      expect([for (final c in menu.categories) c.name], ['ראשונות', 'עיקריות']);
    });
  });
}
