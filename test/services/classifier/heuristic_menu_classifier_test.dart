import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/models/analysis.dart';
import 'package:ketoclub/models/failures.dart';
import 'package:ketoclub/models/menu.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/services/classifier/heuristic_menu_classifier.dart';
import 'package:ketoclub/services/classifier/menu_classifier.dart';
import 'package:ketoclub/utils/constants.dart';

import '../../fakes/fake_clock.dart';
import 'menu_classifier_contract.dart';

/// The venue every menu built by this file is addressed to.
const VenueRef _venueRef = VenueRef(
  source: MenuSource.wolt,
  platformId: 'heuristic-classifier-test-venue',
);

/// A dish carrying [name] and nothing else, for tests that only care
/// about one piece of text.
Dish _dishNamed(String id, String name) =>
    Dish(id: id, name: name, description: '', price: 10, options: const []);

/// A menu addressed to [_venueRef] containing [dishes] in one category.
Menu _menuOf(List<Dish> dishes) => Menu(
  venueRef: _venueRef,
  currency: 'ILS',
  fetchedAt: DateTime.utc(2026),
  categories: [MenuCategory(id: 'cat-1', name: 'Mains', dishes: dishes)],
);

/// Classifies [menu] with a classifier ticking from [FakeClock] at
/// [now], returning the typed result (never a [MenuAnalysisFailed] —
/// this engine never produces one).
Future<MenuAnalysed> _classify(Menu menu, {DateTime? now}) async {
  final classifier = HeuristicMenuClassifier(
    clock: FakeClock(now ?? DateTime.utc(2026)),
  );
  final result = await classifier.classify(menu);
  return result as MenuAnalysed;
}

void main() {
  runMenuClassifierContract(
    'HeuristicMenuClassifier',
    () => HeuristicMenuClassifier(clock: FakeClock(DateTime.utc(2026))),
  );

  group('HeuristicMenuClassifier', () {
    group('classify given an English non-keto base returns nonKeto', () {
      for (final trigger in nonKetoBasesEn) {
        test('for the "$trigger" trigger', () async {
          // Arrange
          final dish = _dishNamed('dish-1', 'Test dish with $trigger on it');
          final menu = _menuOf([dish]);

          // Act
          final result = await _classify(menu);

          // Assert
          final analysed = result.dishes.single;
          expect(
            analysed.verdict,
            DishVerdict.nonKeto,
            reason: 'English base trigger "$trigger" did not turn red',
          );
          expect(analysed.modification, isNull);
          expect(analysed.why, isNotEmpty);
        });
      }
    });

    group('classify given a Hebrew non-keto base returns nonKeto', () {
      for (final trigger in nonKetoBasesHe) {
        test('for the "$trigger" trigger', () async {
          // Arrange
          final dish = _dishNamed('dish-1', 'מנה עם $trigger בתפריט');
          final menu = _menuOf([dish]);

          // Act
          final result = await _classify(menu);

          // Assert
          final analysed = result.dishes.single;
          expect(
            analysed.verdict,
            DishVerdict.nonKeto,
            reason: 'Hebrew base trigger "$trigger" did not turn red',
          );
          expect(analysed.modification, isNull);
          expect(analysed.why, isNotEmpty);
        });
      }
    });

    group('classify given an English carb modifier returns modifiable', () {
      for (final entry in carbModifiersEn.entries) {
        test('for the "${entry.key}" trigger', () async {
          // Arrange
          final dish = _dishNamed(
            'dish-1',
            'Test dish with ${entry.key} on the side',
          );
          final menu = _menuOf([dish]);

          // Act
          final result = await _classify(menu);

          // Assert
          final analysed = result.dishes.single;
          expect(
            analysed.verdict,
            DishVerdict.modifiable,
            reason:
                'English carb trigger "${entry.key}" did not turn '
                'yellow',
          );
          expect(analysed.modification, isNotNull);
          expect(analysed.modification!.trim(), isNotEmpty);
          expect(
            analysed.modification,
            contains(entry.value),
            reason:
                'English carb trigger "${entry.key}" did not carry its '
                'own waiter sentence',
          );
          expect(analysed.why, yellowWhyEn);
        });
      }
    });

    group('classify given a Hebrew carb modifier returns modifiable', () {
      for (final entry in carbModifiersHe.entries) {
        test('for the "${entry.key}" trigger', () async {
          // Arrange
          final dish = _dishNamed('dish-1', 'מנה עם ${entry.key} בתפריט');
          final menu = _menuOf([dish]);

          // Act
          final result = await _classify(menu);

          // Assert
          final analysed = result.dishes.single;
          expect(
            analysed.verdict,
            DishVerdict.modifiable,
            reason:
                'Hebrew carb trigger "${entry.key}" did not turn '
                'yellow',
          );
          expect(analysed.modification, isNotNull);
          expect(analysed.modification!.trim(), isNotEmpty);
          expect(
            analysed.modification,
            contains(entry.value),
            reason:
                'Hebrew carb trigger "${entry.key}" did not carry its '
                'own waiter sentence',
          );
          expect(analysed.why, yellowWhyHe);
        });
      }
    });

    test('classify given the README entrecôte with potato purée returns '
        'modifiable with the purée swap', () async {
      // Arrange
      const dish = Dish(
        id: 'dish-entrecote-300',
        name: 'Prime Entrecôte 300g',
        description: 'Served with butter-infused potato purée and baby carrots',
        price: 189,
        options: [
          DishOption(
            name: 'Choice of side',
            values: ['Potato Purée', 'Green Salad'],
          ),
        ],
      );
      final menu = _menuOf([dish]);

      // Act
      final result = await _classify(menu);

      // Assert
      final analysed = result.dishes.single;
      expect(analysed.verdict, DishVerdict.modifiable);
      expect(analysed.modification, contains(carbModifiersEn['puree']));
      expect(analysed.why, yellowWhyEn);
    });

    test('classify given the README pizza returns nonKeto', () async {
      // Arrange
      const dish = Dish(
        id: 'dish-pizza',
        name: 'Margherita Pizza',
        description: 'Tomato, mozzarella, fresh basil',
        price: 52,
        options: [],
      );
      final menu = _menuOf([dish]);

      // Act
      final result = await _classify(menu);

      // Assert
      final analysed = result.dishes.single;
      expect(analysed.verdict, DishVerdict.nonKeto);
      expect(analysed.modification, isNull);
      expect(analysed.why, redWhyEn.replaceAll('{base}', 'pizza'));
    });

    test('classify reads a maqaf compound as two words (issue #275)', () async {
      // Arrange: U+05BE between פסטה and בולונז, as Wolt menus print it.
      final maqaf = String.fromCharCode(0x05BE);
      final menu = _menuOf([_dishNamed('d1', 'פסטה$maqafבולונז')]);

      // Act
      final result = await _classify(menu);

      // Assert: the pasta base is found, as it is with a hyphen.
      expect(result.dishes.single.verdict, DishVerdict.nonKeto);
    });

    test('classify reads a curly-quote geresh in צ׳יפס (issue #275)', () async {
      // Arrange: a left single curly quote (U+2018) stands in for the
      // geresh.
      final menu = _menuOf([_dishNamed('d1', 'סטייק אנטריקוט עם צ${'‘'}יפס')]);

      // Act
      final result = await _classify(menu);

      // Assert: the chips side is found, so the steak needs a change.
      expect(result.dishes.single.verdict, DishVerdict.modifiable);
    });

    test('classify writes an English dish with Hebrew option labels in '
        'English (issue #279)', () async {
      // Arrange
      final menu = _menuOf([
        const Dish(
          id: 'd1',
          name: 'Pasta Bolognese',
          description: '',
          price: 50,
          options: [
            DishOption(name: 'תוספות', values: ['פרמזן']),
          ],
        ),
      ]);

      // Act
      final result = await _classify(menu);

      // Assert
      final dish = result.dishes.single;
      expect(dish.verdict, DishVerdict.nonKeto);
      expect(dish.why, redWhyEn.replaceAll('{base}', 'pasta'));
    });

    test('classify given a plain grilled protein returns orderAsIs', () async {
      // Arrange
      const dish = Dish(
        id: 'dish-salmon',
        name: 'Grilled Salmon',
        description: 'Served with lemon butter and steamed greens',
        price: 68,
        options: [],
      );
      final menu = _menuOf([dish]);

      // Act
      final result = await _classify(menu);

      // Assert
      final analysed = result.dishes.single;
      expect(analysed.verdict, DishVerdict.orderAsIs);
      expect(analysed.modification, isNull);
      expect(analysed.why, greenWhyEn);
    });

    test('classify given a plain salad returns orderAsIs', () async {
      // Arrange
      const dish = Dish(
        id: 'dish-salad',
        name: 'Greek Salad',
        description: 'Feta, olives, cucumber, tomato, olive oil dressing',
        price: 38,
        options: [],
      );
      final menu = _menuOf([dish]);

      // Act
      final result = await _classify(menu);

      // Assert
      final analysed = result.dishes.single;
      expect(analysed.verdict, DishVerdict.orderAsIs);
      expect(analysed.modification, isNull);
      expect(analysed.why, greenWhyEn);
    });

    test('classify given a carb trigger only in an option value returns '
        'modifiable', () async {
      // Arrange
      const dish = Dish(
        id: 'dish-chicken',
        name: 'Grilled chicken',
        description: '',
        price: 45,
        options: [
          DishOption(
            name: 'Choice of side',
            values: ['Potato purée', 'Green salad'],
          ),
        ],
      );
      final menu = _menuOf([dish]);

      // Act
      final result = await _classify(menu);

      // Assert
      final analysed = result.dishes.single;
      expect(analysed.verdict, DishVerdict.modifiable);
      expect(analysed.modification, contains(carbModifiersEn['puree']));
      expect(analysed.why, yellowWhyEn);
    });

    test('classify given a mixed-script menu gives each dish its own '
        'language', () async {
      // Arrange: the name alone, with no description to lean on — the
      // construct form `עוגת` is what must make it red (issue #274).
      const hebrewDish = Dish(
        id: 'dish-cake-he',
        name: 'עוגת שוקולד',
        description: '',
        price: 32,
        options: [],
      );
      const englishDish = Dish(
        id: 'dish-salmon-en',
        name: 'Grilled Salmon',
        description: 'Served with lemon butter and steamed greens',
        price: 68,
        options: [],
      );
      final menu = _menuOf([hebrewDish, englishDish]);

      // Act
      final result = await _classify(menu);

      // Assert
      final byId = {for (final dish in result.dishes) dish.dishId: dish};
      final cake = byId['dish-cake-he']!;
      final salmon = byId['dish-salmon-en']!;
      expect(cake.verdict, DishVerdict.nonKeto);
      expect(cake.why, redWhyHe.replaceAll('{base}', 'עוגה'));
      expect(salmon.verdict, DishVerdict.orderAsIs);
      expect(salmon.why, greenWhyEn);
    });

    test('classify writes every reason in both interface languages, and '
        "the script in the dish's alone (issue #601)", () async {
      // Arrange: a Hebrew red, an English yellow and a Hebrew green.
      final menu = _menuOf([
        _dishNamed('he-red', 'עוגת שוקולד'),
        _dishNamed('en-yellow', 'Steak with fries'),
        _dishNamed('he-green', 'סלט ירוק'),
      ]);

      // Act
      final result = await _classify(menu);

      // Assert
      final byId = {for (final dish in result.dishes) dish.dishId: dish};
      final red = byId['he-red']!;
      final yellow = byId['en-yellow']!;
      final green = byId['he-green']!;
      // The base is named as the menu wrote it, in either sentence.
      expect(red.whyByLanguage, {
        'en': redWhyEn.replaceAll('{base}', 'עוגה'),
        'he': redWhyHe.replaceAll('{base}', 'עוגה'),
      });
      expect(red.why, red.whyByLanguage!['he']);
      expect(yellow.whyByLanguage, {'en': yellowWhyEn, 'he': yellowWhyHe});
      expect(yellow.why, yellowWhyEn);
      expect(yellow.whyIn('he'), yellowWhyHe);
      expect(yellow.modification, carbModifiersEn['fries']);
      expect(green.whyByLanguage, {'en': greenWhyEn, 'he': greenWhyHe});
      expect(green.whyIn('en'), greenWhyEn);
      for (final dish in result.dishes) {
        expect(dish.whyByLanguage!.keys.toList(), reasonLanguages);
      }
    });

    test('classify writes a dietary-rule reason in both languages (issue '
        '#601)', () async {
      // Arrange: a dish only the dairy-free rule makes yellow.
      final menu = _menuOf([_dishNamed('cheese', 'Cheese platter')]);
      final classifier = HeuristicMenuClassifier(
        clock: FakeClock(DateTime.utc(2026)),
      );

      // Act
      final result = await classifier.classify(
        menu,
        options: const ClassificationOptions(
          dietaryConstraints: <String>[dairyFreeConstraint],
        ),
      ) as MenuAnalysed;

      // Assert
      final dish = result.dishes.single;
      expect(dish.verdict, DishVerdict.modifiable);
      expect(dish.whyByLanguage, {
        'en': dietaryRuleWhyEn,
        'he': dietaryRuleWhyHe,
      });
      expect(dish.why, dietaryRuleWhyEn);
      expect(dish.modification, dairyFreeModificationEn);
    });

    test('classify given two carb triggers joins both sentences in match '
        'order', () async {
      // Arrange
      const dish = Dish(
        id: 'dish-teriyaki-honey',
        name: 'Teriyaki Salmon',
        description: 'Glazed with teriyaki and served with honey drizzle',
        price: 60,
        options: [],
      );
      final menu = _menuOf([dish]);

      // Act
      final result = await _classify(menu);

      // Assert
      final analysed = result.dishes.single;
      // One instruction per line: the waiter script's separator
      // (architecture.md §6.3), which WaiterScriptWidget numbers.
      final expected =
          '${carbModifiersEn['teriyaki']}\n${carbModifiersEn['honey']}';
      expect(analysed.modification, expected);
    });

    test('classify given a dish never invents its dishId or name', () async {
      // Arrange
      final dish = _dishNamed('dish-original-id', 'Grilled halloumi');
      final menu = _menuOf([dish]);

      // Act
      final result = await _classify(menu);

      // Assert
      final analysed = result.dishes.single;
      expect(analysed.dishId, 'dish-original-id');
      expect(analysed.name, 'Grilled halloumi');
    });

    test(
      'classify given any menu returns an empty unclassified list',
      () async {
        // Arrange
        final menu = _menuOf([
          _dishNamed('dish-1', 'Spaghetti Carbonara'),
          _dishNamed('dish-2', 'Grilled halloumi'),
        ]);

        // Act
        final result = await _classify(menu);

        // Assert
        expect(result.unclassified, isEmpty);
      },
    );

    test('classify given an empty menu returns an empty dish list', () async {
      // Arrange
      final menu = _menuOf(const []);

      // Act
      final result = await _classify(menu);

      // Assert
      expect(result.dishes, isEmpty);
      expect(result.unclassified, isEmpty);
    });

    test(
      'classify given a menu stamps analysedAt from the injected clock',
      () async {
        // Arrange
        final fixedNow = DateTime.utc(2026, 3, 4, 5, 6);
        final menu = _menuOf([_dishNamed('dish-1', 'Grilled halloumi')]);

        // Act
        final result = await _classify(menu, now: fixedNow);

        // Assert
        expect(result.analysedAt, fixedNow);
      },
    );

    test('classify given any menu stamps the engine as rules with reason '
        'notConfigured', () async {
      // Arrange
      final menu = _menuOf([_dishNamed('dish-1', 'Grilled halloumi')]);

      // Act
      final result = await _classify(menu);

      // Assert
      expect(
        result.engine,
        const RulesEngine(reason: MenuAnalysisFailureReason.notConfigured),
      );
    });
  });

  // Issue #56: each "Your keto rules" toggle adds a rule, active only
  // while it is on. Table tests per rule set, in both languages, through
  // the options MenuController actually builds.
  group('HeuristicMenuClassifier dietary toggles (issue #56)', () {
    /// Options with only the seed-oil toggle on.
    final seedOilOnly = ClassificationOptions(
      dietaryConstraints: ClassificationOptions.dietaryConstraintsFor(
        seedOilFree: true,
        dairyFree: false,
        carnivoreOnly: false,
      ),
    );

    /// Options with only the dairy-free toggle on.
    final dairyOnly = ClassificationOptions(
      dietaryConstraints: ClassificationOptions.dietaryConstraintsFor(
        seedOilFree: false,
        dairyFree: true,
        carnivoreOnly: false,
      ),
    );

    /// Options with only the carnivore toggle on.
    final carnivoreOnly = ClassificationOptions(
      dietaryConstraints: ClassificationOptions.dietaryConstraintsFor(
        seedOilFree: false,
        dairyFree: false,
        carnivoreOnly: true,
      ),
    );

    /// Options with all three toggles on.
    final allRules = ClassificationOptions(
      dietaryConstraints: ClassificationOptions.dietaryConstraintsFor(
        seedOilFree: true,
        dairyFree: true,
        carnivoreOnly: true,
      ),
    );

    /// Classifies a one-dish menu named [name] under [options].
    Future<AnalysedDish> classifyOne(
      String name,
      ClassificationOptions options,
    ) async {
      final classifier = HeuristicMenuClassifier(
        clock: FakeClock(DateTime.utc(2026)),
      );
      final result = await classifier.classify(
        _menuOf([_dishNamed('dish-1', name)]),
        options: options,
      );
      return (result as MenuAnalysed).dishes.single;
    }

    /// One rule set: its options, its triggers in each language, and its
    /// sentence in each language.
    final ruleSets =
        <
          ({
            String name,
            ClassificationOptions options,
            List<String> triggersEn,
            List<String> triggersHe,
            String sentenceEn,
            String sentenceHe,
          })
        >[
          (
            name: 'seed-oil free',
            options: seedOilOnly,
            triggersEn: seedOilTriggersEn,
            triggersHe: seedOilTriggersHe,
            sentenceEn: seedOilFreeModificationEn,
            sentenceHe: seedOilFreeModificationHe,
          ),
          (
            name: 'dairy-free',
            options: dairyOnly,
            triggersEn: dairyTriggersEn,
            triggersHe: dairyTriggersHe,
            sentenceEn: dairyFreeModificationEn,
            sentenceHe: dairyFreeModificationHe,
          ),
          (
            name: 'carnivore only',
            options: carnivoreOnly,
            triggersEn: plantTriggersEn,
            triggersHe: plantTriggersHe,
            sentenceEn: carnivoreOnlyModificationEn,
            sentenceHe: carnivoreOnlyModificationHe,
          ),
        ];

    for (final rule in ruleSets) {
      group('${rule.name}, English triggers', () {
        for (final trigger in rule.triggersEn) {
          test('"$trigger" makes the dish modifiable with the English '
              'sentence', () async {
            // Act
            final analysed = await classifyOne(
              'Test steak with $trigger on the side',
              rule.options,
            );

            // Assert
            expect(
              analysed.verdict,
              DishVerdict.modifiable,
              reason: '"$trigger" did not turn yellow under ${rule.name}',
            );
            expect(analysed.modification, contains(rule.sentenceEn));
            expect(analysed.modification, isNot(contains(rule.sentenceHe)));
          });
        }
      });

      group('${rule.name}, Hebrew triggers', () {
        for (final trigger in rule.triggersHe) {
          test('"$trigger" makes the dish modifiable with the Hebrew '
              'sentence', () async {
            // Act
            final analysed = await classifyOne(
              'סטייק עם $trigger בתפריט',
              rule.options,
            );

            // Assert
            expect(
              analysed.verdict,
              DishVerdict.modifiable,
              reason: '"$trigger" did not turn yellow under ${rule.name}',
            );
            expect(analysed.modification, contains(rule.sentenceHe));
            expect(analysed.modification, isNot(contains(rule.sentenceEn)));
          });
        }
      });
    }

    for (final (name, text) in <(String, String)>[
      ('seed-oil', 'Fried eggs'),
      ('dairy', 'Grilled salmon with feta'),
      ('plant', 'Grilled salmon with spinach'),
    ]) {
      test('with every toggle off, the $name dish "$text" stays '
          'orderAsIs', () async {
        // Act
        final analysed = await classifyOne(text, const ClassificationOptions());

        // Assert
        expect(analysed.verdict, DishVerdict.orderAsIs);
        expect(analysed.modification, isNull);
        expect(analysed.why, greenWhyEn);
      });
    }

    for (final (options, text, why)
        in <(ClassificationOptions, String, String)>[
          (seedOilOnly, 'Fried eggs', dietaryRuleWhyEn),
          (dairyOnly, 'Grilled salmon with feta', dietaryRuleWhyEn),
          (carnivoreOnly, 'Grilled salmon with spinach', dietaryRuleWhyEn),
          (seedOilOnly, 'ביצים מטוגנות', dietaryRuleWhyHe),
          (dairyOnly, 'סלמון על האש עם פטה', dietaryRuleWhyHe),
          (carnivoreOnly, 'סלמון על האש עם תרד', dietaryRuleWhyHe),
        ]) {
      test('a green dish "$text" a rule alone makes yellow carries the '
          'dietary-rule why, not the carb one', () async {
        // Act
        final analysed = await classifyOne(text, options);

        // Assert
        expect(analysed.verdict, DishVerdict.modifiable);
        expect(analysed.why, why);
      });
    }

    for (final (options, text) in <(ClassificationOptions, String)>[
      (seedOilOnly, 'Deep fried pizza'),
      (dairyOnly, 'Four cheese pizza'),
      (carnivoreOnly, 'Vegetable lasagna'),
      (seedOilOnly, 'שניצל מטוגן'),
      (dairyOnly, 'פסטה ברוטב שמנת'),
      (carnivoreOnly, 'פיצה ירקות'),
    ]) {
      test('a red dish "$text" stays nonKeto with no script', () async {
        // Act
        final analysed = await classifyOne(text, options);

        // Assert
        expect(analysed.verdict, DishVerdict.nonKeto);
        expect(analysed.modification, isNull);
      });
    }

    test('a yellow dish keeps its carb sentence and the carb why, and gains '
        'the rule sentence after it', () async {
      // Act: not "fried chicken" (red, #274) or "fried fish" (#926).
      final analysed = await classifyOne('Fried steak with rice', seedOilOnly);

      // Assert
      expect(analysed.verdict, DishVerdict.modifiable);
      expect(analysed.why, yellowWhyEn);
      expect(
        analysed.modification,
        equals('${carbModifiersEn['rice']}\n$seedOilFreeModificationEn'),
      );
    });

    test('with every toggle on, the sentences follow in the order seed-oil, '
        'dairy, carnivore', () async {
      // Act
      final analysed = await classifyOne('Fried halloumi salad', allRules);

      // Assert
      expect(analysed.verdict, DishVerdict.modifiable);
      expect(
        analysed.modification,
        equals(
          '$seedOilFreeModificationEn\n$dairyFreeModificationEn\n'
          '$carnivoreOnlyModificationEn',
        ),
      );
    });

    test('a toggle only fires its own rule: dairy-free leaves a salad '
        'green and carnivore leaves cheese green', () async {
      // Act
      final salad = await classifyOne('Grilled chicken salad', dairyOnly);
      final cheese = await classifyOne('Grilled halloumi', carnivoreOnly);

      // Assert
      expect(salad.verdict, DishVerdict.orderAsIs);
      expect(cheese.verdict, DishVerdict.orderAsIs);
    });

    test('a plain steak stays orderAsIs with every toggle on', () async {
      // Act
      final analysed = await classifyOne('Ribeye steak', allRules);

      // Assert
      expect(analysed.verdict, DishVerdict.orderAsIs);
      expect(analysed.why, greenWhyEn);
    });

    test('a guarded dairy word does not fire the dairy-free rule', () async {
      // Act
      final english = await classifyOne(
        'Chicken curry in coconut cream',
        dairyOnly,
      );
      final hebrew = await classifyOne('עוף בחלב קוקוס', dairyOnly);

      // Assert
      expect(english.verdict, DishVerdict.orderAsIs);
      expect(hebrew.verdict, DishVerdict.orderAsIs);
    });

    test('the rule reads option values too, like every other rule', () async {
      // Arrange
      const dish = Dish(
        id: 'dish-1',
        name: 'Ribeye steak',
        description: '',
        price: 120,
        options: [
          DishOption(name: 'Side', values: ['Grilled vegetables']),
        ],
      );
      final classifier = HeuristicMenuClassifier(
        clock: FakeClock(DateTime.utc(2026)),
      );

      // Act
      final result = await classifier.classify(
        _menuOf([dish]),
        options: carnivoreOnly,
      );

      // Assert
      final analysed = (result as MenuAnalysed).dishes.single;
      expect(analysed.verdict, DishVerdict.modifiable);
      expect(analysed.modification, contains(carnivoreOnlyModificationEn));
    });
  });

  group('HeuristicMenuClassifier carb-only dishes and options (issues #191, '
      '#192)', () {
    test(
      'the Aroma bread counter is red, not "order without the bread"',
      () async {
        // Arrange: the rows from the owner's 2026-09-28 screenshots.
        final menu = _menuOf([
          _dishNamed('d1', 'פיתה רגילה'),
          _dishNamed('d2', 'לחמניה ללא גלוטן'),
          _dishNamed('d3', 'לחמניית מחמצת'),
          _dishNamed('d4', "מגש צ'יפס"),
          _dishNamed('d5', "שקית צ'יפס"),
          _dishNamed('d6', 'דניש קינמון'),
          _dishNamed('d7', 'שמרים גבינה'),
        ]);

        // Act
        final result = await _classify(menu);

        // Assert
        for (final analysed in result.dishes) {
          expect(
            analysed.verdict,
            DishVerdict.nonKeto,
            reason: '${analysed.name} should be red',
          );
          expect(analysed.modification, isNull);
          expect(analysed.why, contains('המנה מבוססת על'));
        }
      },
    );

    test('a removal option adds no waiter line', () async {
      // Arrange
      const burger = Dish(
        id: 'burger',
        name: 'המבורגר',
        description: '',
        price: 62,
        options: [
          DishOption(
            name: 'שינויים אפשריים',
            values: ['ללא חסה', 'ללא אלף האיים'],
          ),
        ],
      );

      // Act
      final result = await _classify(_menuOf([burger]));

      // Assert
      final analysed = result.dishes.single;
      expect(analysed.verdict, DishVerdict.modifiable);
      expect(analysed.modification, equals(carbModifiersHe['לחמנייה']));
    });

    test('a dietary rule ignores a removal option value too', () async {
      // Arrange: "no cheese" is not cheese on the plate.
      const steak = Dish(
        id: 'steak',
        name: 'Ribeye steak',
        description: '',
        price: 120,
        options: [
          DishOption(name: 'Changes', values: ['No cheese']),
        ],
      );
      final classifier = HeuristicMenuClassifier(
        clock: FakeClock(DateTime.utc(2026)),
      );

      // Act
      final result = await classifier.classify(
        _menuOf([steak]),
        options: const ClassificationOptions(
          dietaryConstraints: [dairyFreeConstraint],
        ),
      );

      // Assert
      final analysed = (result as MenuAnalysed).dishes.single;
      expect(analysed.verdict, DishVerdict.orderAsIs);
    });

    // §3 wrong-green fix (#216): common Wolt drink names —
    // קוקה קולה, קוקה קולה זירו, and בירה שחורה — with the new drink
    // vocabulary the first and third must be nonKeto and the second must
    // remain green (the זירו guard rescues it).
    test(
      'Wolt fixture drinks: קוקה קולה is nonKeto (§3 wrong-green fix)',
      () async {
        // Arrange — a common Wolt drink name
        final menu = _menuOf([_dishNamed('cola', 'קוקה קולה')]);

        // Act
        final result = await _classify(menu);

        // Assert
        expect(
          result.dishes.single.verdict,
          DishVerdict.nonKeto,
          reason: 'קוקה קולה must be red — it contains the קולה base trigger',
        );
      },
    );

    test('Wolt fixture drinks: קוקה קולה זירו is orderAsIs '
        '(זירו guard rescues it)', () async {
      // Arrange — a common Wolt drink name
      final menu = _menuOf([_dishNamed('cola-zero', 'קוקה קולה זירו')]);

      // Act
      final result = await _classify(menu);

      // Assert — זירו guard fires; dish is green
      expect(
        result.dishes.single.verdict,
        DishVerdict.orderAsIs,
        reason: 'קוקה קולה זירו must be green — the זירו guard rescues קולה',
      );
    });

    test(
      'Wolt fixture drinks: בירה שחורה is nonKeto (dark beer is red)',
      () async {
        // Arrange — a common Wolt drink name
        final menu = _menuOf([_dishNamed('dark-beer', 'בירה שחורה')]);

        // Act
        final result = await _classify(menu);

        // Assert
        expect(
          result.dishes.single.verdict,
          DishVerdict.nonKeto,
          reason: 'בירה שחורה must be red — it contains the בירה base trigger',
        );
      },
    );
  });

  group('HeuristicMenuClassifier — rule engine verdicts (issues #273, '
      '#274)', () {
    /// One dish per name in [names], with no description, classified
    /// together; returns the verdict of each.
    Future<Map<String, DishVerdict>> verdicts(Iterable<String> names) async {
      final dishes = [
        for (final (index, name) in names.indexed)
          Dish(
            id: 'dish-$index',
            name: name,
            description: '',
            price: 40,
            options: const [],
          ),
      ];
      final result = await _classify(_menuOf(dishes));
      final byId = {for (final dish in result.dishes) dish.dishId: dish};
      return {
        for (final (index, name) in names.indexed)
          name: byId['dish-$index']!.verdict,
      };
    }

    test('the false reds of issue #273 are no longer red', () async {
      // Arrange
      const expected = <String, DishVerdict>{
        'Grilled salmon, olive oil, lemon juice': DishVerdict.orderAsIs,
        'דג עם מיץ לימון': DishVerdict.orderAsIs,
        'סלמון עם עור קריספי': DishVerdict.orderAsIs,
        'בייקון קריספי': DishVerdict.orderAsIs,
        'Pizza with cauliflower crust': DishVerdict.orderAsIs,
        'פיצה על בסיס כרובית': DishVerdict.orderAsIs,
        'Zucchini pasta': DishVerdict.orderAsIs,
        'Shirataki pasta': DishVerdict.orderAsIs,
        'פסטת קישואים': DishVerdict.orderAsIs,
        'גבינה מחלבה': DishVerdict.orderAsIs,
        'מרק עוף שמוגש בלילה': DishVerdict.orderAsIs,
        'Beer-braised short rib': DishVerdict.orderAsIs,
        'צלע בקר מבושלת בבירה': DishVerdict.orderAsIs,
        'Port wine reduction': DishVerdict.modifiable,
        'חזה ברווז ברוטב יין פורט': DishVerdict.modifiable,
        'Corn-fed chicken': DishVerdict.orderAsIs,
        'עוף מוזן תירס': DishVerdict.orderAsIs,
        'Salad with rice vinegar dressing': DishVerdict.orderAsIs,
        'סלט ברוטב חומץ אורז': DishVerdict.orderAsIs,
      };

      // Act
      final actual = await verdicts(expected.keys);

      // Assert
      expect(actual, expected);
    });

    test('the false greens of issue #274 are no longer green', () async {
      // Arrange
      const expected = <String, DishVerdict>{
        'Dumplings': DishVerdict.nonKeto,
        'Cheesecake': DishVerdict.nonKeto,
        'Cupcake': DishVerdict.nonKeto,
        'Tacos': DishVerdict.nonKeto,
        'Burritos': DishVerdict.nonKeto,
        'Croissants': DishVerdict.nonKeto,
        'Bagels': DishVerdict.nonKeto,
        'Donuts': DishVerdict.nonKeto,
        'Brownies': DishVerdict.nonKeto,
        'Cookies': DishVerdict.nonKeto,
        'Crepes': DishVerdict.nonKeto,
        'Empanadas': DishVerdict.nonKeto,
        'Croquettes': DishVerdict.nonKeto,
        'עוגת שוקולד': DishVerdict.nonKeto,
        'עוגת גבינה': DishVerdict.nonKeto,
        "עוגיית שוקולד צ'יפס": DishVerdict.nonKeto,
        'פיתות': DishVerdict.nonKeto,
        'טורטיות': DishVerdict.nonKeto,
        'Lentil soup': DishVerdict.nonKeto,
        'Turkey with cranberry sauce': DishVerdict.modifiable,
        'Hash browns': DishVerdict.nonKeto,
        'Eggs with hash browns': DishVerdict.modifiable,
        'Onion rings': DishVerdict.nonKeto,
        'Nachos': DishVerdict.nonKeto,
        'Lamb flatbread': DishVerdict.modifiable,
        'Garlic naan': DishVerdict.nonKeto,
        'Butter chicken with naan': DishVerdict.modifiable,
        'Salmon sushi': DishVerdict.nonKeto,
        'Salmon nigiri': DishVerdict.nonKeto,
        'סושי סלמון': DishVerdict.nonKeto,
        'Tiramisu': DishVerdict.nonKeto,
        'Crème brûlée': DishVerdict.nonKeto,
        'Fried chicken': DishVerdict.nonKeto,
        'Popcorn chicken': DishVerdict.nonKeto,
        'French toast': DishVerdict.nonKeto,
        "Fish 'n' Chips": DishVerdict.nonKeto,
      };

      // Act
      final actual = await verdicts(expected.keys);

      // Assert
      expect(actual, expected);
    });

    test("a challah sandwich written חלה'ס is red, in every geresh "
        'form (issue #694)', () async {
      // Arrange: ASCII apostrophe, Hebrew geresh, curly apostrophe.
      const expected = <String, DishVerdict>{
        "חלה'ס עוף": DishVerdict.nonKeto,
        "חלה'ס אסאדו": DishVerdict.nonKeto,
        'חלה׳ס חביתה': DishVerdict.nonKeto,
        'חלה’ס טונה': DishVerdict.nonKeto,
        "בייגל'ס סלמון": DishVerdict.nonKeto,
      };

      // Act
      final actual = await verdicts(expected.keys);

      // Assert
      expect(actual, expected);
    });

    test("a word that only contains challah's letters stays green "
        '(issue #694)', () async {
      // Arrange: disease, began/commencement, diseases, disease of,
      // applying — none of them is bread.
      const expected = <String, DishVerdict>{
        'מרק עוף נגד מחלה': DishVerdict.orderAsIs,
        'סלט שהחלה העונה שלו': DishVerdict.orderAsIs,
        'סטייק בלי מחלות': DishVerdict.orderAsIs,
        'סלט מחלת הים': DishVerdict.orderAsIs,
        'סלמון עם החלת שמן זית': DishVerdict.orderAsIs,
      };

      // Act
      final actual = await verdicts(expected.keys);

      // Assert
      expect(actual, expected);
    });
  });
}
