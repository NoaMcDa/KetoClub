import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/models/menu.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/utils/text_normaliser.dart';

Dish _dish({
  String name = 'Dish',
  String description = '',
  List<DishOption> options = const <DishOption>[],
}) => Dish(
  id: 'd1',
  name: name,
  description: description,
  price: 10,
  options: options,
);

Menu _menu(List<Dish> dishes) => Menu(
  venueRef: const VenueRef(source: MenuSource.wolt, platformId: 'slug'),
  currency: 'ILS',
  fetchedAt: DateTime.utc(2024),
  categories: [MenuCategory(id: 'c1', name: 'Mains', dishes: dishes)],
);

void main() {
  group('TextNormaliser.normalise', () {
    test('normalise strips bidi control characters (step 1)', () {
      // Arrange: LRM, RLM, LRE, PDF, LRI, PDI around a plain word. Built
      // from code points rather than embedded as literal characters, so
      // the source file itself never contains a character that changes
      // how the surrounding text renders.
      final raw = String.fromCharCodes(const <int>[
        0x200E, 0x200F, 0x202A, 0x202C,
        0x50, 0x41, 0x53, 0x54, 0x41, // "PASTA"
        0x2066, 0x2069,
      ]);
      // Act
      final result = TextNormaliser.normalise(raw);
      // Assert
      expect(result, equals('pasta'));
    });

    test('normalise strips Hebrew points and teamim (step 2)', () {
      // Arrange: "שָׁלוֹם" with niqqud.
      const raw = 'שָׁלוֹם';
      // Act
      final result = TextNormaliser.normalise(raw);
      // Assert: the ם final folds to מ in step 7.
      expect(result, equals('שלומ'));
    });

    test('normalise deletes a Hebrew geresh (step 3)', () {
      // Act
      final result = TextNormaliser.normalise("צ'יפס");
      // Assert
      expect(result, equals('ציפס'));
      expect(result, equals(TextNormaliser.normalise('ציפס')));
    });

    test('normalise deletes a Hebrew gershayim (step 3)', () {
      // Act
      final result = TextNormaliser.normalise('תפו"א');
      // Assert
      expect(result, equals('תפוא'));
    });

    test('normalise deletes ASCII quote, backtick and smart quotes '
        '(step 3)', () {
      // Act, Assert
      expect(TextNormaliser.normalise("don't"), equals('dont'));
      expect(TextNormaliser.normalise('don’t'), equals('dont'));
      expect(
        TextNormaliser.normalise('the "chef" special'),
        equals('the chef special'),
      );
      expect(TextNormaliser.normalise('rock`n roll'), equals('rockn roll'));
    });

    test('normalise folds a Latin-1 diacritic (step 4)', () {
      // Act, Assert: README's own worked example.
      expect(TextNormaliser.normalise('purée'), equals('puree'));
      expect(TextNormaliser.normalise('café'), equals('cafe'));
      expect(TextNormaliser.normalise('jalapeño'), equals('jalapeno'));
    });

    test('normalise lower-cases Latin text (step 5)', () {
      // Act
      final result = TextNormaliser.normalise('PASTA Bolognese');
      // Assert
      expect(result, equals('pasta bolognese'));
    });

    test('normalise is a no-op case fold on Hebrew (step 5)', () {
      // Act
      final result = TextNormaliser.normalise('פסטה');
      // Assert
      expect(result, equals('פסטה'));
    });

    test('normalise collapses a hyphen into one space (step 6)', () {
      // Act
      final result = TextNormaliser.normalise('תפוחי-אדמה');
      // Assert
      expect(result, equals('תפוחי אדמה'));
    });

    test('normalise turns a Hebrew maqaf into one space, as a hyphen '
        '(issue #275)', () {
      // Arrange: the maqaf is U+05BE, inside the points block step 2
      // strips; built from its code point so the source shows which.
      final maqaf = String.fromCharCode(0x05BE);
      // Act
      final result = TextNormaliser.normalise('תפוחי$maqafאדמה');
      // Assert: the two-word potato trigger is visible again.
      expect(result, equals('תפוחי אדמה'));
      expect(result, equals(TextNormaliser.normalise('תפוחי-אדמה')));
    });

    test('normalise spaces the other Hebrew punctuation in the points '
        'block: paseq, sof pasuq, nun hafukha (issue #275)', () {
      // Arrange
      final raw = String.fromCharCodes(const <int>[
        0x05D0, 0x05C0, 0x05D1, // paseq
        0x05D2, 0x05C3, 0x05D3, // sof pasuq
        0x05D4, 0x05C6, 0x05D5, // nun hafukha
      ]);
      // Act
      final result = TextNormaliser.normalise(raw);
      // Assert
      expect(result, equals('א בג דה ו'));
    });

    test('normalise deletes every geresh stand-in inside צ׳יפס '
        '(issue #275)', () {
      // Arrange: the left and right curly quotes, the acute accent, the
      // primes and the double-quote forms, between צ and יפס.
      const marks = <int>[
        0x05F3, 0x0027, 0x2018, 0x2019, 0x02BC, 0x00B4, 0x2032, //
        0x0022, 0x05F4, 0x201C, 0x201D, 0x2033, 0x0060,
      ];
      for (final mark in marks) {
        // Act
        final result = TextNormaliser.normalise(
          'צ${String.fromCharCode(mark)}יפס',
        );
        // Assert
        expect(
          result,
          equals('ציפס'),
          reason: 'U+${mark.toRadixString(16).toUpperCase()}',
        );
      }
    });

    test('normalise collapses a run of punctuation into one space '
        '(step 6)', () {
      // Act
      final result = TextNormaliser.normalise('salad,,,  with!!  corn');
      // Assert
      expect(result, equals('salad with corn'));
    });

    test('normalise trims leading and trailing punctuation (step 6)', () {
      // Act
      final result = TextNormaliser.normalise('  -- pasta! -- ');
      // Assert
      expect(result, equals('pasta'));
    });

    test('normalise folds every Hebrew final letter (step 7)', () {
      // Act, Assert: ך→כ, ם→מ, ן→נ, ף→פ, ץ→צ.
      expect(TextNormaliser.normalise('ך'), equals('כ'));
      expect(TextNormaliser.normalise('ם'), equals('מ'));
      expect(TextNormaliser.normalise('ן'), equals('נ'));
      expect(TextNormaliser.normalise('ף'), equals('פ'));
      expect(TextNormaliser.normalise('ץ'), equals('צ'));
    });

    test('normalise is idempotent', () {
      // Arrange
      const inputs = <String>[
        "Café Purée! צ'יפס",
        '  -- PASTA -- ',
        'תפו"א מטוגן‎',
        'שָׁלוֹם עוֹלָם',
        '',
      ];
      // Act, Assert
      for (final input in inputs) {
        final once = TextNormaliser.normalise(input);
        final twice = TextNormaliser.normalise(once);
        expect(
          twice,
          equals(once),
          reason: 'normalise("$input") is not idempotent',
        );
      }
    });

    test('normalise returns an empty string for an empty input', () {
      // Act
      final result = TextNormaliser.normalise('');
      // Assert
      expect(result, isEmpty);
    });
  });

  group('TextNormaliser.containsHebrew', () {
    test('containsHebrew returns true for Hebrew text', () {
      // Assert
      expect(TextNormaliser.containsHebrew('פסטה'), isTrue);
    });

    test('containsHebrew returns true for mixed-script text', () {
      // Assert
      expect(TextNormaliser.containsHebrew('Beef Burger בלחמנייה'), isTrue);
    });

    test('containsHebrew returns false for Latin-only text', () {
      // Assert
      expect(TextNormaliser.containsHebrew('Grilled salmon'), isFalse);
    });

    test('containsHebrew returns false for an empty string', () {
      // Assert
      expect(TextNormaliser.containsHebrew(''), isFalse);
    });
  });

  group('TextNormaliser.words', () {
    test('words returns the normalised words of the input', () {
      // Act
      final result = TextNormaliser.words('Grilled Salmon Fillet');
      // Assert
      expect(result, equals(['grilled', 'salmon', 'fillet']));
    });

    test('words filters out words shorter than minLength', () {
      // Act
      final result = TextNormaliser.words('a big ox on ice', minLength: 3);
      // Assert
      expect(result, equals(['big', 'ice']));
    });

    test('words returns an empty list for an empty input', () {
      // Act
      final result = TextNormaliser.words('');
      // Assert
      expect(result, isEmpty);
    });

    test('words returns an empty list for punctuation-only input', () {
      // Act
      final result = TextNormaliser.words('!!! ---');
      // Assert
      expect(result, isEmpty);
    });
  });

  group('TextNormaliser.dishSearchText', () {
    test('dishSearchText joins the normalised name and description', () {
      // Arrange
      final dish = _dish(name: 'Café Steak', description: 'With Purée');
      // Act
      final result = TextNormaliser.dishSearchText(dish);
      // Assert
      expect(result, equals('cafe steak with puree'));
    });

    test('dishSearchText includes option group names and value labels', () {
      // Arrange
      final dish = _dish(
        name: 'Burger',
        options: const [
          DishOption(name: 'Choice of side', values: ['Fries', 'Salad']),
        ],
      );
      // Act
      final result = TextNormaliser.dishSearchText(dish);
      // Assert
      expect(result, equals('burger choice of side fries salad'));
    });

    test('dishSearchText omits empty parts', () {
      // Arrange
      final dish = _dish(name: 'Soup');
      // Act
      final result = TextNormaliser.dishSearchText(dish);
      // Assert
      expect(result, equals('soup'));
    });
  });

  group('TextNormaliser.menuFingerprint', () {
    test('menuFingerprint is equal for two menus with identical dish text', () {
      // Arrange
      final menuA = _menu([_dish(name: 'Steak', description: 'Rare')]);
      final menuB = _menu([_dish(name: 'Steak', description: 'Rare')]);
      // Act, Assert
      expect(
        TextNormaliser.menuFingerprint(menuA),
        equals(TextNormaliser.menuFingerprint(menuB)),
      );
    });

    test('menuFingerprint is unaffected by a whitespace-only difference — '
        'the case the menu-cache staleness comparison relies on '
        '(architecture.md §6.4, issue #49)', () {
      // Arrange
      final before = _menu([_dish(name: 'Steak', description: 'Rare cut')]);
      final after = _menu([
        _dish(name: '  Steak  ', description: 'Rare   cut\n'),
      ]);
      // Act, Assert
      expect(
        TextNormaliser.menuFingerprint(before),
        equals(TextNormaliser.menuFingerprint(after)),
      );
    });

    test('menuFingerprint changes when a dish name changes', () {
      // Arrange
      final before = _menu([_dish(name: 'Steak', description: 'Rare')]);
      final after = _menu([_dish(name: 'Chicken', description: 'Rare')]);
      // Act, Assert
      expect(
        TextNormaliser.menuFingerprint(before),
        isNot(equals(TextNormaliser.menuFingerprint(after))),
      );
    });

    test('menuFingerprint is order-sensitive', () {
      // Arrange
      final first = _menu([_dish(name: 'Steak'), _dish(name: 'Salad')]);
      final second = _menu([_dish(name: 'Salad'), _dish(name: 'Steak')]);
      // Act, Assert
      expect(
        TextNormaliser.menuFingerprint(first),
        isNot(equals(TextNormaliser.menuFingerprint(second))),
      );
    });

    test('menuFingerprint ignores required and paid (#516)', () {
      // Arrange: the same menu with and without the Wolt option facts.
      final without = _menu([
        _dish(
          name: 'Steak',
          options: const [
            DishOption(name: 'Choice of side', values: ['Fries', 'Salad']),
          ],
        ),
      ]);
      final withFacts = _menu([
        _dish(
          name: 'Steak',
          options: const [
            DishOption(
              name: 'Choice of side',
              values: ['Fries', 'Salad'],
              required: true,
              paid: [true, false],
            ),
          ],
        ),
      ]);
      // Act, Assert
      expect(
        TextNormaliser.menuFingerprint(withFacts),
        equals(TextNormaliser.menuFingerprint(without)),
      );
    });
  });

  group('TextNormaliser.dishCoreText (issue #192)', () {
    test('joins the name and description and ignores every option', () {
      // Arrange
      final dish = _dish(
        name: 'Burger',
        description: 'With Purée',
        options: const [
          DishOption(name: 'Choice of side', values: ['Fries', 'Salad']),
        ],
      );
      // Act
      final result = TextNormaliser.dishCoreText(dish);
      // Assert
      expect(result, equals('burger with puree'));
    });
  });

  group('TextNormaliser.dishRulesText (issue #192)', () {
    test('keeps option names and ordinary values', () {
      // Arrange
      final dish = _dish(
        name: 'Burger',
        options: const [
          DishOption(name: 'Choice of side', values: ['Fries', 'Salad']),
        ],
      );
      // Act
      final result = TextNormaliser.dishRulesText(dish);
      // Assert
      expect(result, equals('burger choice of side fries salad'));
    });

    test('drops removal values in either language', () {
      // Arrange
      final dish = _dish(
        name: 'המבורגר',
        options: const [
          DishOption(
            name: 'שינויים',
            values: ['ללא חסה', 'בלי אלף האיים', 'No onions', 'Without bun'],
          ),
        ],
      );
      // Act
      final result = TextNormaliser.dishRulesText(dish);
      // Assert
      // Final letters fold (ם → מ), like every normalised string.
      expect(result, equals('המבורגר שינויימ'));
    });

    test('is a prefix-free subset of dishSearchText for a dish with no '
        'removals', () {
      // Arrange
      final dish = _dish(
        name: 'Café Steak',
        description: 'With Purée',
        options: const [
          DishOption(name: 'Side', values: ['Rice']),
        ],
      );
      // Act & Assert
      expect(
        TextNormaliser.dishRulesText(dish),
        equals(TextNormaliser.dishSearchText(dish)),
      );
    });
  });

  group('TextNormaliser.isRemovalOptionValue (issue #192)', () {
    test('recognises a leading removal word in either language', () {
      expect(TextNormaliser.isRemovalOptionValue('ללא חסה'), isTrue);
      expect(TextNormaliser.isRemovalOptionValue('בלי בצל'), isTrue);
      expect(TextNormaliser.isRemovalOptionValue('No onions'), isTrue);
      expect(TextNormaliser.isRemovalOptionValue('Without the bun'), isTrue);
      expect(TextNormaliser.isRemovalOptionValue('  WITHOUT bun'), isTrue);
    });

    test('does not flag an ingredient, a blank, or a removal word inside '
        'the value', () {
      expect(TextNormaliser.isRemovalOptionValue('Potato purée'), isFalse);
      expect(TextNormaliser.isRemovalOptionValue('צ׳יפס'), isFalse);
      expect(TextNormaliser.isRemovalOptionValue(''), isFalse);
      expect(TextNormaliser.isRemovalOptionValue('Bun, no sesame'), isFalse);
    });
  });
}
