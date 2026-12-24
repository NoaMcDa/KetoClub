import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/models/analysis.dart';
import 'package:ketoclub/models/diet_profile.dart';
import 'package:ketoclub/models/dish_facts.dart';
import 'package:ketoclub/models/menu.dart';
import 'package:ketoclub/models/menu_fit.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/utils/constants.dart';
import 'package:ketoclub/utils/diet_menu.dart';
import 'package:ketoclub/utils/diet_rules.dart';
import 'package:ketoclub/utils/verdict_counts.dart';

import '../fakes/fake_menu_facts_service.dart';

/// A menu of one category holding a dish for each of [names], by id.
Menu _menu(Map<String, String> names, {String category = 'עיקריות'}) => Menu(
  venueRef: const VenueRef(source: MenuSource.scan, platformId: 'x'),
  currency: 'ILS',
  fetchedAt: DateTime.utc(2026, 12, 22),
  categories: <MenuCategory>[
    MenuCategory(
      id: 'c',
      name: category,
      dishes: <Dish>[
        for (final MapEntry(key: id, value: name) in names.entries)
          Dish(
            id: id,
            name: name,
            description: '',
            price: 0,
            options: const <DishOption>[],
          ),
      ],
    ),
  ],
);

/// The verdict and report of one Hebrew dish holding [facts].
({AnalysedDish? dish, DietDishReport? report}) _judge(
  DishFacts facts,
  Set<DietProfile> profiles, {
  String name = 'סלט עוף',
  String category = 'עיקריות',
}) {
  final report = judgeByPreferences(
    _menu({'d': name}, category: category),
    menuFacts({'d': facts}),
    profiles,
  );
  return (dish: report.analysis.dishes.firstOrNull, report: report.byDish['d']);
}

void main() {
  group('needsDishFacts', () {
    test('is false for keto alone and true for any other choice', () {
      expect(needsDishFacts({DietProfile.keto}), isFalse);
      expect(needsDishFacts({DietProfile.vegan}), isTrue);
      expect(needsDishFacts({DietProfile.keto, DietProfile.vegan}), isTrue);
    });
  });

  group('judgeByPreferences', () {
    test('a dish with nothing against the choice is suitable, with no '
        'reason and nothing for the waiter', () {
      final (:dish, :report) = _judge(dishFacts(), {DietProfile.dairyFree});

      expect(dish?.verdict, DishVerdict.orderAsIs);
      expect(dish?.modification, isNull);
      expect(report?.reasons, isEmpty);
      expect(report?.askFirst, isFalse);
    });

    test('what can be left out is named in the words of the menu, in its '
        'language', () {
      final facts = dishFacts(
        groups: {FactGroup.dairy: FactRole.removable},
        evidence: {FactGroup.dairy: 'פרמזן'},
      );

      final (:dish, :report) = _judge(facts, {DietProfile.dairyFree});

      expect(dish?.verdict, DishVerdict.modifiable);
      expect(dish?.modification, 'בלי פרמזן');
      expect(report?.reasons, [
        const IngredientReason(FactGroup.dairy, evidence: 'פרמזן'),
      ]);
      expect(report?.askFirst, isFalse);

      final english = _judge(
        dishFacts(groups: {FactGroup.dairy: FactRole.removable}),
        {DietProfile.dairyFree},
        name: 'Chicken salad',
      );
      expect(english.dish?.modification, 'Without dairy');
    });

    test('a hidden ingredient is a question first', () {
      final (:dish, :report) = _judge(
        dishFacts(groups: {FactGroup.gluten: FactRole.possible}),
        {DietProfile.glutenFree},
      );

      expect(dish?.verdict, DishVerdict.modifiable);
      expect(dish?.modification, dietGroupQuestionsHe['gluten']);
      expect(report?.askFirst, isTrue);
      expect(report?.reasons, [
        const IngredientReason(FactGroup.gluten, possible: true),
      ]);
    });

    test('a change beside a question is not "ask first"', () {
      final (dish: _, :report) = _judge(
        dishFacts(
          groups: {
            FactGroup.gluten: FactRole.possible,
            FactGroup.dairy: FactRole.removable,
          },
        ),
        {DietProfile.glutenFree, DietProfile.dairyFree},
      );

      expect(report?.askFirst, isFalse);
    });

    test('an ingredient the dish is made of refuses it, with the reason and '
        'no line for the waiter', () {
      final (:dish, :report) = _judge(
        dishFacts(
          groups: {
            FactGroup.dairy: FactRole.core,
            FactGroup.gluten: FactRole.possible,
          },
          evidence: {FactGroup.dairy: 'רוטב שמנת'},
        ),
        {DietProfile.glutenFree, DietProfile.dairyFree},
      );

      expect(dish?.verdict, DishVerdict.nonKeto);
      expect(dish?.modification, isNull);
      // Only the preference that refused it speaks.
      expect(report?.reasons, [
        const IngredientReason(FactGroup.dairy, evidence: 'רוטב שמנת'),
      ]);
    });

    test('bread the menu offers without is ordered on a plate', () {
      final facts = dishFacts(
        groups: {FactGroup.gluten: FactRole.removable},
        optionExists: {FactGroup.gluten},
        carbFacts: {CarbFact.ketoCore, CarbFact.inBread},
        carbLoad: CarbLoad.moderate,
      );

      expect(
        _judge(facts, {DietProfile.glutenFree}).dish?.modification,
        dietChoosePlateHe,
      );
      // Any other option of the menu is chosen by name.
      expect(
        _judge(
          dishFacts(
            groups: {FactGroup.dairy: FactRole.removable},
            optionExists: {FactGroup.dairy},
          ),
          {DietProfile.dairyFree},
        ).dish?.modification,
        'את האפשרות בלי מוצרי חלב, בבקשה',
      );
    });

    group('bread (D80)', () {
      const wheat = {
        FactGroup.gluten: FactRole.core,
        FactGroup.grains: FactRole.core,
        FactGroup.refinedGrain: FactRole.core,
      };
      final sandwich = dishFacts(
        groups: {
          ...wheat,
          FactGroup.meat: FactRole.core,
          FactGroup.dairy: FactRole.removable,
        },
        evidence: {FactGroup.dairy: 'גבינה'},
        carbFacts: {CarbFact.inBread},
        carbLoad: CarbLoad.high,
        bread: DishBread.isTheDish,
      );
      final pita = dishFacts(
        groups: {
          for (final group in wheat.keys) group: FactRole.removable,
          FactGroup.meat: FactRole.core,
        },
        evidence: {FactGroup.gluten: 'פיתה'},
        carbFacts: {CarbFact.ketoCore, CarbFact.inBread},
        bread: DishBread.askForPlate,
      );

      test('a sandwich is refused, and the card points to a similar '
          'dish', () {
        for (final profile in [
          DietProfile.keto,
          DietProfile.lowCarb,
          DietProfile.glutenFree,
          DietProfile.paleo,
          DietProfile.wholeFood,
        ]) {
          final (:dish, :report) = _judge(sandwich, {
            profile,
          }, name: 'כריך עוף וגבינה');
          expect(dish?.verdict, DishVerdict.nonKeto, reason: '$profile');
          // Paleo refuses the sandwich, not the cheese that can go.
          expect(report?.breadIsTheDish, isTrue, reason: '$profile');
          expect(dish?.modification, isNull);
        }
      });

      test('the hint is not given where something else refuses the dish '
          'too', () {
        final both = _judge(sandwich, {
          DietProfile.glutenFree,
          DietProfile.vegan,
        });
        expect(both.dish?.verdict, DishVerdict.nonKeto);
        expect(both.report?.breadIsTheDish, isFalse);
        expect(
          _judge(sandwich, {DietProfile.vegan}).report?.breadIsTheDish,
          isFalse,
        );
        // The cheese is a change, and the bread is what refuses the dish.
        expect(
          _judge(sandwich, {
            DietProfile.glutenFree,
            DietProfile.dairyFree,
          }).report?.breadIsTheDish,
          isTrue,
        );
        final dough = dishFacts(
          groups: wheat,
          carbFacts: {CarbFact.carbBody},
          carbLoad: CarbLoad.high,
        );
        expect(
          _judge(dough, {DietProfile.glutenFree}).report?.breadIsTheDish,
          isFalse,
        );
      });

      test('cheese in a sandwich is still left out for dairy-free', () {
        final (:dish, :report) = _judge(sandwich, {DietProfile.dairyFree});
        expect(dish?.modification, 'בלי גבינה');
        expect(report?.breadIsTheDish, isFalse);
      });

      test('a filling in a pita is asked for on a plate, once', () {
        for (final chosen in [
          {DietProfile.glutenFree},
          {DietProfile.lowCarb},
          {DietProfile.paleo, DietProfile.wholeFood},
          {DietProfile.keto, DietProfile.glutenFree, DietProfile.lowCarb},
        ]) {
          for (final heading in ['עיקריות', 'עיקריות (ללא שינויים)']) {
            final (:dish, :report) = _judge(
              pita,
              chosen,
              name: 'שווארמה בפיתה',
              category: heading,
            );
            expect(dish?.verdict, DishVerdict.modifiable);
            expect(dish?.modification, 'יש את זה בצלחת?', reason: '$chosen');
            expect(report?.askFirst, isTrue);
            expect(report?.breadIsTheDish, isFalse);
          }
        }
        expect(
          _judge(pita, {
            DietProfile.glutenFree,
          }, name: 'Shawarma in a pita').dish?.modification,
          'Do you have this on a plate?',
        );
        expect(
          _judge(pita, {DietProfile.lowCarb}).report?.reasons.single,
          isA<CarbsReason>(),
        );
      });

      test('gluten-free bread that the menu offers is chosen, and is no '
          'plate', () {
        for (final bread in [DishBread.isTheDish, DishBread.none]) {
          final offered = dishFacts(
            groups: {
              FactGroup.gluten: FactRole.removable,
              FactGroup.grains: FactRole.core,
              FactGroup.meat: FactRole.core,
            },
            optionExists: {FactGroup.gluten},
            carbFacts: {CarbFact.inBread},
            carbLoad: CarbLoad.high,
            bread: bread,
          );
          final line = _judge(offered, {
            DietProfile.glutenFree,
          }).dish?.modification;
          expect(line, 'את האפשרות בלי גלוטן, בבקשה');
        }
      });

      test('a vegan soup of the day fits a vegan and is asked about for '
          'gluten', () {
        final soup = dishFacts(
          proteinLevel: ProteinLevel.unknown,
          carbLoad: CarbLoad.unknown,
          carbFacts: {CarbFact.missingInfo},
          ruledOut: {
            FactGroup.meat,
            FactGroup.fishSeafood,
            FactGroup.egg,
            FactGroup.dairy,
            FactGroup.honey,
            FactGroup.gelatin,
          },
        );
        expect(
          _judge(soup, {DietProfile.vegan}).dish?.verdict,
          DishVerdict.orderAsIs,
        );
        expect(
          _judge(soup, {DietProfile.glutenFree}).dish?.modification,
          dietAskContentsHe,
        );
      });
    });

    test('low carb gives its own lines and says the reason is carbs', () {
      final (:dish, :report) = _judge(
        dishFacts(
          carbFacts: {
            CarbFact.ketoCore,
            CarbFact.inBread,
            CarbFact.fixedCarbSide,
            CarbFact.carbBaseOrTopping,
          },
          carbLoad: CarbLoad.moderate,
        ),
        {DietProfile.lowCarb},
      );

      expect(dish?.modification?.split('\n'), [
        ketonWaiterLinesHe['in_bread'],
        dietSwapSideHe,
        dietWithoutToppingHe,
      ]);
      expect(report?.reasons.single, isA<CarbsReason>());
    });

    test('sugar cooked in is the reason for low carb, not starch', () {
      final (:dish, :report) = _judge(
        dishFacts(groups: {FactGroup.addedSugar: FactRole.core}),
        {DietProfile.lowCarb},
      );

      expect(dish?.verdict, DishVerdict.nonKeto);
      expect(report?.reasons, [const IngredientReason(FactGroup.addedSugar)]);
    });

    test('keto among others speaks with the lines and the reasons of '
        'Keton', () {
      final (:dish, :report) = _judge(
        dishFacts(
          carbFacts: {CarbFact.ketoCore, CarbFact.fixedCarbSide},
          carbFlags: {CarbFlag.checkBinder},
          carbLoad: CarbLoad.moderate,
        ),
        {DietProfile.keto, DietProfile.dairyFree},
      );

      expect(dish?.modification?.split('\n'), [
        ketonWaiterLinesHe['fixed_carb_side'],
        ketonHiddenCarbQuestionsHe['check_binder'],
      ]);
      expect(report?.reasons, [const KetoReason('Y1')]);
      expect(ketonWhyEn, contains('Y1'));
    });

    test('a line two preferences share is said once', () {
      final (:dish, :report) = _judge(
        dishFacts(
          carbFacts: {CarbFact.ketoCore, CarbFact.inBread},
          carbLoad: CarbLoad.moderate,
        ),
        {DietProfile.keto, DietProfile.lowCarb},
      );

      expect(dish?.modification, ketonWaiterLinesHe['in_bread']);
      expect(report?.reasons, hasLength(2));
    });

    group('one change is said once across preferences', () {
      /// The lines for the waiter about a dish named [name].
      List<String>? lines(
        DishFacts facts,
        Set<DietProfile> profiles, {
        String name = 'מנת הבית',
      }) => _judge(facts, profiles, name: name).dish?.modification?.split('\n');

      DishFacts burger(String bun) => dishFacts(
        groups: {
          for (final group in breadGroups) group: FactRole.removable,
          FactGroup.deepFried: FactRole.removable,
        },
        evidence: {FactGroup.gluten: bun},
        carbFacts: {
          CarbFact.ketoCore,
          CarbFact.inBread,
          CarbFact.fixedCarbSide,
        },
      );

      DishFacts topped(
        Map<FactGroup, String> evidence, {
        Map<FactGroup, FactRole> groups = const <FactGroup, FactRole>{},
        bool potato = false,
      }) => dishFacts(
        groups: {
          for (final group in breadGroups) group: FactRole.removable,
          ...groups,
        },
        evidence: evidence,
        carbFacts: {CarbFact.ketoCore, CarbFact.carbBaseOrTopping},
        potato: potato,
      );

      const ketoAndGluten = {DietProfile.keto, DietProfile.glutenFree};
      final onPlate = ketonWaiterLinesHe[CarbFact.inBread.wire]!;
      final swapSide = ketonWaiterLinesHe[CarbFact.fixedCarbSide.wire]!;
      final noTopping = ketonWaiterLinesHe[CarbFact.carbBaseOrTopping.wire]!;

      test('the bun of a burger, and its side keeps a line', () {
        expect(lines(burger('לחמנייה'), ketoAndGluten), [
          swapSide,
          'בלי לחמנייה',
        ]);
        expect(
          lines(burger('brioche bun'), ketoAndGluten, name: 'House burger'),
          [ketonWaiterLinesEn['fixed_carb_side'], 'Without brioche bun'],
        );
      });

      test('but bread that no line names keeps its own', () {
        for (final other in ['פירורי לחם', 'רוטב סויה', 'צלחת']) {
          expect(
            lines(burger(other), ketoAndGluten),
            containsAll([onPlate, 'בלי $other']),
          );
        }
      });

      test('the croutons of a salad', () {
        expect(lines(topped({FactGroup.gluten: 'קרוטונים'}), ketoAndGluten), [
          'בלי קרוטונים',
        ]);
      });

      test('the noodles under tofu, which is a legume but no topping', () {
        final facts = topped(
          {FactGroup.gluten: 'נודלס', FactGroup.legumes: 'טופו'},
          groups: {FactGroup.legumes: FactRole.core},
        );
        expect(lines(facts, ketoAndGluten), ['בלי נודלס']);
      });

      test('but another starch beside them keeps the general line', () {
        final kept = [noTopping, 'בלי קרוטונים'];
        expect(
          lines(
            topped({FactGroup.gluten: 'קרוטונים', FactGroup.grains: 'אורז'}),
            ketoAndGluten,
          ),
          kept,
        );
        expect(
          lines(
            topped({FactGroup.gluten: 'קרוטונים'}, potato: true),
            ketoAndGluten,
          ),
          kept,
        );
        expect(
          lines(
            topped({FactGroup.gluten: 'קרוטונים'}),
            ketoAndGluten,
            name: 'סלט עם קרוטונים ופירה',
          ),
          kept,
        );
        expect(
          lines(
            topped(
              {FactGroup.gluten: 'קרוטונים', FactGroup.legumes: 'עדשים'},
              groups: {FactGroup.legumes: FactRole.removable},
            ),
            ketoAndGluten,
          ),
          kept,
        );
      });

      test('the side that keto and low carb both swap', () {
        expect(
          lines(burger('לחמנייה'), {DietProfile.keto, DietProfile.lowCarb}),
          [onPlate, swapSide],
        );
      });

      test('a question about a menu that makes no changes', () {
        final asked = _judge(
          burger('לחמנייה'),
          ketoAndGluten,
          category: 'עיקריות (ללא שינויים)',
        ).dish?.modification;

        expect(asked?.split('\n'), [
          dietMaySwapSideHe,
          'אפשר לקבל את המנה בלי לחמנייה?',
        ]);
      });

      test('words written under gluten name the food for grains too', () {
        final bun = burger('לחמנייה');
        expect(lines(bun, {DietProfile.paleo}), ['בלי לחמנייה']);
        expect(lines(bun, {DietProfile.paleo, DietProfile.glutenFree}), [
          'בלי לחמנייה',
        ]);
        expect(
          lines(
            topped({FactGroup.gluten: 'קרוטונים', FactGroup.grains: 'תירס'}),
            {DietProfile.paleo},
          ),
          ['בלי קרוטונים, תירס'],
        );
      });

      test('but not when the other group plays another part', () {
        final facts = dishFacts(
          groups: {
            FactGroup.meat: FactRole.core,
            FactGroup.processedMeat: FactRole.removable,
          },
          evidence: {FactGroup.meat: 'סטייק'},
        );
        expect(lines(facts, {DietProfile.wholeFood}), [
          'בלי ${dietGroupNamesHe['processed_meat']}',
        ]);
      });
    });

    test('high protein alone is a verdict; among others it is a badge', () {
      final medium = dishFacts(proteinLevel: ProteinLevel.medium);

      final alone = _judge(medium, {DietProfile.highProtein});
      expect(alone.dish?.verdict, DishVerdict.modifiable);
      expect(alone.dish?.modification, dietMoreProteinHe);
      expect(alone.report?.reasons, [const ProteinReason(ProteinLevel.medium)]);
      expect(alone.report?.highProtein, isFalse);

      const both = {DietProfile.highProtein, DietProfile.vegan};
      final beside = _judge(medium, both);
      expect(beside.dish?.verdict, DishVerdict.orderAsIs);
      expect(beside.report?.highProtein, isFalse);
      expect(_judge(dishFacts(), both).report?.highProtein, isTrue);

      final unknown = _judge(dishFacts(proteinLevel: ProteinLevel.unknown), {
        DietProfile.highProtein,
      });
      expect(unknown.dish?.modification, dietAskContentsHe);
      expect(unknown.report?.askFirst, isTrue);
    });

    test('a remark goes with the verdict', () {
      final (dish: _, :report) = _judge(
        dishFacts(groups: {FactGroup.honey: FactRole.core}),
        {DietProfile.paleo},
      );

      expect(report?.notes, [DietNote.paleoHoney]);
    });

    group('a dish the menu says too little about (D78)', () {
      const unread = {CarbFact.missingInfo, CarbFact.fixedCarbSide};

      test('is asked about after what the menu does say', () {
        final (:dish, :report) = _judge(
          dishFacts(
            groups: {FactGroup.deepFried: FactRole.removable},
            evidence: {FactGroup.deepFried: "צ'יפס"},
            carbFacts: unread,
            carbLoad: CarbLoad.unknown,
          ),
          {DietProfile.wholeFood},
          name: "ספיישל השף עם צ'יפס",
        );

        expect(dish?.verdict, DishVerdict.modifiable);
        final lines = dish!.modification!.split('\n');
        expect(lines, hasLength(2));
        expect(lines.first, "בלי צ'יפס");
        expect(report?.askFirst, isTrue);
        expect(report?.reasons, [
          const IngredientReason(FactGroup.deepFried, evidence: "צ'יפס"),
          isA<UnknownContentsReason>(),
        ]);
      });

      test('keeps its starch for low carb', () {
        final (:dish, :report) = _judge(
          dishFacts(carbFacts: unread, carbLoad: CarbLoad.unknown),
          {DietProfile.lowCarb},
        );

        expect(dish?.modification?.split('\n').first, dietSwapSideHe);
        expect(report?.askFirst, isTrue);
        expect(report?.reasons, [
          isA<CarbsReason>(),
          isA<UnknownContentsReason>(),
        ]);
      });

      test('says only that when the menu says nothing else', () {
        final (dish: _, :report) = _judge(
          dishFacts(
            carbFacts: {CarbFact.missingInfo},
            carbLoad: CarbLoad.unknown,
          ),
          {DietProfile.lowCarb},
        );

        expect(report?.reasons.single, isA<UnknownContentsReason>());
        expect(report?.askFirst, isTrue);
      });
    });

    test('what is written here and hidden there is said twice: the change, '
        'then the question (D78)', () {
      final (:dish, :report) = _judge(
        dishFacts(
          groups: {FactGroup.gluten: FactRole.removable},
          evidence: {FactGroup.gluten: 'פיתה'},
          carbFacts: {CarbFact.carbBody, CarbFact.inBread},
          carbLoad: CarbLoad.moderate,
          alsoPossible: {FactGroup.gluten},
        ),
        {DietProfile.glutenFree},
        name: 'פלאפל בפיתה',
      );

      expect(dish?.verdict, DishVerdict.modifiable);
      expect(dish?.modification?.split('\n'), [
        'בלי פיתה',
        dietGroupQuestionsHe['gluten'],
      ]);
      expect(report?.askFirst, isFalse);
      expect(report?.reasons, const [
        IngredientReason(FactGroup.gluten, evidence: 'פיתה'),
        IngredientReason(FactGroup.gluten, possible: true),
      ]);
    });

    test('mozzarella suits lactose-free, with a note that names it '
        '(D78)', () {
      final (:dish, :report) = _judge(
        dishFacts(
          groups: {FactGroup.dairy: FactRole.core},
          dairyKind: DairyKind.lowLactose,
          evidence: {FactGroup.dairy: 'מוצרלה'},
        ),
        {DietProfile.lactoseFree},
      );

      expect(dish?.verdict, DishVerdict.orderAsIs);
      expect(report?.notes, [DietNote.lowLactose]);
      expect(report?.dairyWords, 'מוצרלה');
    });

    group('a menu that makes no changes (D78)', () {
      const heading = 'עיקריות (ללא שינויים)';

      test('turns a change into a question, asked first', () {
        final facts = dishFacts(
          groups: {
            FactGroup.dairy: FactRole.removable,
            FactGroup.gluten: FactRole.possible,
          },
          evidence: {FactGroup.dairy: 'פרמזן'},
        );
        const both = {DietProfile.dairyFree, DietProfile.glutenFree};

        final (:dish, :report) = _judge(facts, both, category: heading);

        expect(dish?.verdict, DishVerdict.modifiable);
        expect(dish?.modification?.split('\n'), [
          'אפשר לקבל את המנה בלי פרמזן?',
          dietGroupQuestionsHe['gluten'],
        ]);
        expect(report?.askFirst, isTrue);
        expect(_judge(facts, both).dish?.modification, startsWith('בלי פרמזן'));
        expect(
          _judge(
            facts,
            {DietProfile.dairyFree},
            name: 'Chicken salad',
            category: 'Mains (no substitutions)',
          ).dish?.modification,
          'Could I have it without פרמזן?',
        );
      });

      test('leaves a dish that suits, and one that does not, as they '
          'are', () {
        final suits = _judge(dishFacts(), {
          DietProfile.vegan,
        }, category: heading);
        expect(suits.dish?.verdict, DishVerdict.orderAsIs);
        expect(suits.dish?.modification, isNull);

        final refused = _judge(
          dishFacts(groups: {FactGroup.meat: FactRole.core}),
          {DietProfile.vegan},
          category: heading,
        );
        expect(refused.dish?.verdict, DishVerdict.nonKeto);
        expect(refused.dish?.modification, isNull);
      });

      test('every line of every preference is a question', () {
        for (final profile in DietProfile.values) {
          for (final fact in CarbFact.values) {
            for (final offered in [false, true]) {
              final facts = dishFacts(
                groups: {
                  for (final group in FactGroup.values)
                    group: FactRole.removable,
                },
                optionExists: {if (offered) ...FactGroup.values},
                carbFacts: {fact},
                carbLoad: CarbLoad.moderate,
                proteinLevel: ProteinLevel.medium,
              );
              final (:dish, :report) = _judge(facts, {
                profile,
              }, category: heading);
              if (dish?.verdict != DishVerdict.modifiable) continue;
              expect(report?.askFirst, isTrue, reason: '$profile $fact');
              // Keton's own checks are requests to ask already.
              if (profile == DietProfile.keto) continue;
              for (final line in dish!.modification!.split('\n')) {
                expect(line, endsWith('?'), reason: '$profile $fact: $line');
              }
            }
          }
        }
      });
    });

    test('a dish that was not read, or is not a dish, has no verdict', () {
      final menu = _menu({
        'read': 'סטייק',
        'unread': 'קינוח',
        'not': 'המבורגר',
        'line': 'הודעה',
      });
      final notADish = dishFacts(itemType: DishItemType.notADish);

      final report = judgeByPreferences(
        menu,
        menuFacts(
          {'read': dishFacts(), 'not': notADish, 'line': notADish},
          unread: ['unread'],
        ),
        {DietProfile.vegetarian},
      );

      expect(report.analysis.dishes.map((dish) => dish.dishId), ['read']);
      // A line that does not read as food is left out, as Keton leaves it.
      expect(report.analysis.unclassified, ['קינוח', 'המבורגר']);
      expect(report.byDish.keys, ['read']);
    });

    test('the verdicts are stamped as never to be kept', () {
      final report = judgeByPreferences(
        _menu({'d': 'סטייק'}),
        menuFacts({'d': dishFacts()}),
        {DietProfile.vegan},
      );

      const engine = FactsEngine(model: 'test-reader');
      expect(report.analysis.engine, engine);
      expect(engine.countsAsAnalysis, isFalse);
      expect(MenuAnalysed.tryFrom(report.analysis.toJson()), isNull);
    });

    test('every dish that needs a change has a line for the waiter, for '
        'every preference', () {
      for (final profile in DietProfile.values) {
        for (final fact in <CarbFact?>[null, ...CarbFact.values]) {
          for (final role in FactRole.values) {
            for (final load in CarbLoad.values) {
              final facts = dishFacts(
                groups: {for (final group in FactGroup.values) group: role},
                carbFacts: {?fact},
                carbLoad: load,
                proteinLevel: ProteinLevel.medium,
              );
              final dish = _judge(facts, {profile}).dish;
              expect(
                dish?.modification?.isNotEmpty ?? false,
                dish?.verdict == DishVerdict.modifiable,
                reason: '$profile $fact $role $load',
              );
            }
          }
        }
      }
    });
  });

  group('menuFitOf (issue #779)', () {
    /// Dishes that suit, need a change, are refused, and are left out.
    final facts = <String, DishFacts>{
      'plain': dishFacts(),
      'cheese': dishFacts(groups: {FactGroup.dairy: FactRole.removable}),
      'pasta': dishFacts(
        groups: {FactGroup.gluten: FactRole.core, FactGroup.dairy: .possible},
        carbLoad: CarbLoad.high,
        carbFacts: {CarbFact.carbBody},
        proteinLevel: ProteinLevel.low,
      ),
      'steak': dishFacts(groups: {FactGroup.meat: FactRole.core}),
      'ad': dishFacts(itemType: DishItemType.notADish),
    };
    final menu = _menu({for (final id in facts.keys) id: 'מנה $id'});

    test('counts what the menu screen counts, for every choice', () {
      final fit = menuFitOf(menu, menuFacts(facts))!;

      for (final one in DietProfile.values) {
        for (final other in DietProfile.values) {
          final profiles = {one, other};
          final counts = VerdictCounts.of(
            menu,
            judgeByPreferences(menu, menuFacts(facts), profiles).analysis,
          );
          expect(
            fit.countsFor(profiles),
            FitCounts(
              suitable: counts.green,
              withChange: counts.yellow,
              notSuitable: counts.red,
            ),
            reason: '$profiles',
          );
        }
      }
      expect(fit.countsFor({DietProfile.vegan}).total, 4);
    });

    test('is none with no food dish read', () {
      expect(menuFitOf(menu, menuFacts({})), isNull);
      expect(
        menuFitOf(
          _menu({'cola': 'קולה'}, category: 'שתייה קלה'),
          menuFacts({'cola': dishFacts()}),
        ),
        isNull,
      );
    });
  });

  group("the waiter's copy", () {
    test('has a name and a question for every ingredient group, in both '
        'languages', () {
      final groups = [for (final group in FactGroup.values) group.wire];
      expect(dietGroupNamesEn.keys, groups);
      expect(dietGroupNamesHe.keys, groups);
      expect(dietGroupQuestionsEn.keys, groups);
      expect(dietGroupQuestionsHe.keys, groups);
    });
  });
}
