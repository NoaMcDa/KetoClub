import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/utils/constants.dart';

void main() {
  group('browserUserAgent', () {
    test('browserUserAgent looks like a real Chrome desktop UA', () {
      // Arrange, Act: browserUserAgent is a compile-time constant.
      // Assert
      expect(browserUserAgent, contains('Mozilla/5.0'));
      expect(browserUserAgent, contains('Chrome/120'));
      expect(browserUserAgent, contains('AppleWebKit'));
    });
  });

  group('prompt text', () {
    test('promptVerdictDefinitionsTemplate names all three verdicts', () {
      // Assert
      expect(promptVerdictDefinitionsTemplate, contains('orderAsIs'));
      expect(promptVerdictDefinitionsTemplate, contains('modifiable'));
      expect(promptVerdictDefinitionsTemplate, contains('nonKeto'));
    });

    test('both templates carry the limit placeholder and no fixed figure', () {
      // Assert: the green threshold is the placeholder, never a
      // hard-coded 6g the user's limit would silently fail to replace.
      expect(promptVerdictDefinitionsTemplate, contains('{limit}g or less'));
      expect(promptKetoRulesTemplate, contains('{limit}g or less'));
      expect(promptVerdictDefinitionsTemplate, isNot(contains('6g')));
      expect(promptKetoRulesTemplate, isNot(contains('6g')));
    });

    test('promptKetoRulesFor states the given net-carb threshold', () {
      // Act
      final rules = promptKetoRulesFor(12);

      // Assert
      expect(rules, contains('Net carbs of 12g or less per dish'));
      expect(rules, isNot(contains(netCarbLimitPlaceholder)));
    });

    test('promptVerdictDefinitionsFor states the given threshold in the '
        'green definition only', () {
      // Act
      final lines = promptVerdictDefinitionsFor(4).split('\n');

      // Assert: still one line per verdict, which the legend relies on.
      expect(lines, hasLength(3));
      expect(lines[0], contains('net carbohydrates 4g or less'));
      expect(lines[1], isNot(contains('4g')));
      expect(lines[2], isNot(contains('4g')));
    });

    test('at the default limit both texts read exactly as the fixed-6g '
        'prompt did, so the default chat-cache key is unchanged', () {
      // Act
      final definitions = promptVerdictDefinitionsFor(defaultNetCarbLimitGrams);
      final rules = promptKetoRulesFor(defaultNetCarbLimitGrams);

      // Assert
      expect(
        definitions,
        startsWith(
          'orderAsIs — net carbohydrates 6g or less, a healthy '
          'fat-and-protein base,',
        ),
      );
      expect(
        rules,
        startsWith(
          'Net carbs of 6g or less per dish make it green (orderAsIs).\n',
        ),
      );
    });
  });

  group('net carb limit', () {
    test('clampNetCarbLimitGrams keeps an in-range value', () {
      // Assert
      expect(clampNetCarbLimitGrams(2), equals(2));
      expect(clampNetCarbLimitGrams(9), equals(9));
      expect(clampNetCarbLimitGrams(25), equals(25));
    });

    test('clampNetCarbLimitGrams pulls an out-of-range value to the '
        'nearest bound', () {
      // Assert
      expect(clampNetCarbLimitGrams(1), equals(minNetCarbLimitGrams));
      expect(clampNetCarbLimitGrams(-40), equals(minNetCarbLimitGrams));
      expect(clampNetCarbLimitGrams(26), equals(maxNetCarbLimitGrams));
      expect(clampNetCarbLimitGrams(1000), equals(maxNetCarbLimitGrams));
    });
  });

  group('why strings', () {
    test('redWhyEn and redWhyHe carry the {base} placeholder', () {
      // Assert
      expect(redWhyEn, contains('{base}'));
      expect(redWhyHe, contains('{base}'));
    });
  });

  group('carbModifiersEn', () {
    test('every trigger maps to a non-empty sentence', () {
      // Arrange, Act, Assert
      for (final entry in carbModifiersEn.entries) {
        expect(
          entry.value,
          isNotEmpty,
          reason: 'carbModifiersEn["${entry.key}"] must not be empty',
        );
      }
    });

    test('every trigger key is lower-case and trimmed', () {
      // Arrange, Act, Assert
      for (final key in carbModifiersEn.keys) {
        expect(
          key,
          equals(key.toLowerCase().trim()),
          reason: 'carbModifiersEn key "$key" must be lower-case & trimmed',
        );
      }
    });
  });

  group('carbModifiersHe', () {
    test('every trigger maps to a non-empty sentence', () {
      // Arrange, Act, Assert
      for (final entry in carbModifiersHe.entries) {
        expect(
          entry.value,
          isNotEmpty,
          reason: 'carbModifiersHe["${entry.key}"] must not be empty',
        );
      }
    });

    test('#12 audit: maple and balsamic glaze have a Hebrew counterpart', () {
      // Assert: these two English carbModifiersEn triggers had no Hebrew
      // equivalent at all before the #12 audit.
      expect(carbModifiersHe, contains('מייפל'));
      expect(carbModifiersHe, contains('זיגוג בלסמי'));
    });

    test('#12 audit: ראפ ("wrap") is a carb modifier (yellow), matching '
        'its English counterpart wrap, not a non-keto base (red)', () {
      // Assert: D-V3 treats bread that merely carries a dish (a bun, a
      // pita, a tortilla, a wrap) as removable and yellow, never red.
      expect(carbModifiersHe, contains('ראפ'));
      expect(nonKetoBasesHe, isNot(contains('ראפ')));
    });
  });

  group('nonKetoBasesEn', () {
    test('carries the battered-fish phrases D-V2 alone would miss', () {
      // Assert: "fish and chips" names no breading word, so without these it
      // returned YELLOW "replace the chips" and left the batter.
      expect(nonKetoBasesEn, contains('fish and chips'));
      expect(nonKetoBasesEn, contains('fish chips'));
    });

    test('does not carry a bare brioche trigger', () {
      // Assert: as a red base it overrode D-V3 and turned every burger on a
      // brioche bun red and hidden.
      expect(nonKetoBasesEn, isNot(contains('brioche')));
    });

    test('has no duplicate triggers', () {
      // Arrange
      final unique = nonKetoBasesEn.toSet();
      // Assert
      expect(unique, hasLength(nonKetoBasesEn.length));
    });

    test('every trigger is non-empty and lower-case', () {
      // Arrange, Act, Assert
      for (final trigger in nonKetoBasesEn) {
        expect(trigger, isNotEmpty);
        expect(
          trigger,
          equals(trigger.toLowerCase()),
          reason: 'nonKetoBasesEn trigger "$trigger" must be lower-case',
        );
      }
    });
  });

  group('nonKetoBasesHe', () {
    test('has no duplicate triggers', () {
      // Arrange
      final unique = nonKetoBasesHe.toSet();
      // Assert
      expect(unique, hasLength(nonKetoBasesHe.length));
    });

    test('does not contain a bare penne transliteration', () {
      // Assert: פנה is an ordinary Hebrew word ("turned"); see the doc
      // comment on nonKetoBasesHe for why it is deliberately absent.
      expect(nonKetoBasesHe, isNot(contains('פנה')));
    });

    test('#12 audit: every English trigger that had no Hebrew counterpart '
        'now has one', () {
      // Assert: found by enumerating nonKetoBasesEn against
      // nonKetoBasesHe during the #12 audit — each of these had no
      // Hebrew equivalent at all (`fish and chips`/`fish chips`,
      // `pancake(s)`, `waffle(s)`, `katsu`, `milanese`, `macaroni`,
      // `mac and cheese`, `polenta`, `grits`, `empanada`, `gyoza`,
      // `bao`, `arancini`, `croquette`, `pie`, `burrito`, `quesadilla`,
      // `taco shell`), the exact silent-vocabulary-gap failure mode
      // CLAUDE.md warns about.
      expect(nonKetoBasesHe, contains("פיש אנד צ'יפס"));
      expect(nonKetoBasesHe, contains("דג וצ'יפס"));
      expect(nonKetoBasesHe, contains('פנקייק'));
      expect(nonKetoBasesHe, contains('פנקייקים'));
      expect(nonKetoBasesHe, contains('וופל'));
      expect(nonKetoBasesHe, contains('וופלים'));
      expect(nonKetoBasesHe, contains('קטסו'));
      expect(nonKetoBasesHe, contains('מילנז'));
      expect(nonKetoBasesHe, contains('מקרוני'));
      expect(nonKetoBasesHe, contains("מק אנד צ'יז"));
      expect(nonKetoBasesHe, contains('פולנטה'));
      expect(nonKetoBasesHe, contains('גריטס'));
      expect(nonKetoBasesHe, contains('אמפנדה'));
      expect(nonKetoBasesHe, contains('גיוזה'));
      expect(nonKetoBasesHe, contains('באו'));
      expect(nonKetoBasesHe, contains("ארנצ'יני"));
      expect(nonKetoBasesHe, contains('קרוקט'));
      expect(nonKetoBasesHe, contains('פאי'));
      expect(nonKetoBasesHe, contains('בוריטו'));
      expect(nonKetoBasesHe, contains('קסדיה'));
      expect(nonKetoBasesHe, contains('קליפת טאקו'));
    });
  });

  group('nonKetoBaseLabelsEn', () {
    test('every label key is an actual nonKetoBasesEn trigger', () {
      // Arrange, Act, Assert
      for (final key in nonKetoBaseLabelsEn.keys) {
        expect(
          nonKetoBasesEn,
          contains(key),
          reason: 'nonKetoBaseLabelsEn["$key"] has no matching trigger',
        );
      }
    });
  });

  group('nonKetoBaseLabelsHe', () {
    test('every label key is an actual nonKetoBasesHe trigger', () {
      // Arrange, Act, Assert
      for (final key in nonKetoBaseLabelsHe.keys) {
        expect(
          nonKetoBasesHe,
          contains(key),
          reason: 'nonKetoBaseLabelsHe["$key"] has no matching trigger',
        );
      }
    });

    test('does not label לחמניות (a carb modifier, never a red base)', () {
      // Assert
      expect(nonKetoBaseLabelsHe, isNot(contains('לחמניות')));
    });
  });

  group('ketoQualifierGuardsEn', () {
    test('every guarded key is a real trigger', () {
      // Arrange
      final allTriggers = <String>{...carbModifiersEn.keys, ...nonKetoBasesEn};
      // Act, Assert
      for (final key in ketoQualifierGuardsEn.keys) {
        expect(
          allTriggers,
          contains(key),
          reason: 'ketoQualifierGuardsEn["$key"] has no matching trigger',
        );
      }
    });

    test('guards corn only after, by fed (baby corn is a genuine trap)', () {
      // Act
      final guard = ketoQualifierGuardsEn['corn'];
      // Assert: "corn-fed chicken" (issue #273) names the feed; nothing
      // before `corn` ever rescues it.
      expect(guard, isNotNull);
      expect(guard!.before, isEmpty);
      expect(guard.after, equals(['fed']));
    });

    test('every name-wide substitute key is a guarded trigger', () {
      // Arrange
      final en = <String>{...carbModifiersEn.keys, ...nonKetoBasesEn};
      final he = <String>{...carbModifiersHe.keys, ...nonKetoBasesHe};
      // Assert (issue #273)
      for (final key in ketoSubstituteNameWordsEn.keys) {
        expect(en, contains(key), reason: key);
      }
      for (final key in ketoSubstituteNameWordsHe.keys) {
        expect(he, contains(key), reason: key);
      }
    });

    test('no regular English plural is an entry of its own', () {
      // Assert (issue #274): every base already matches its s/es plural.
      for (final base in nonKetoBasesEn) {
        for (final suffix in ['s', 'es']) {
          expect(
            nonKetoBasesEn,
            isNot(contains('$base$suffix')),
            reason: '$base$suffix',
          );
        }
      }
    });

    test('spaghetti is guarded only after, by squash', () {
      // Act
      final guard = ketoQualifierGuardsEn['spaghetti'];
      // Assert
      expect(guard, isNotNull);
      expect(guard!.before, isEmpty);
      expect(guard.after, contains('squash'));
    });
  });

  group('ketoQualifierGuardsHe', () {
    test('every guarded key is a real trigger', () {
      // Arrange
      final allTriggers = <String>{...carbModifiersHe.keys, ...nonKetoBasesHe};
      // Act, Assert
      for (final key in ketoQualifierGuardsHe.keys) {
        expect(
          allTriggers,
          contains(key),
          reason: 'ketoQualifierGuardsHe["$key"] has no matching trigger',
        );
      }
    });

    test("every guard but צ'יפס is bidirectional (before equals after), "
        'and only בצק adds removal words before it', () {
      // Act, Assert
      for (final entry in ketoQualifierGuardsHe.entries) {
        if (entry.key == "צ'יפס") continue;
        final before = entry.key == 'בצק'
            ? entry.value.before
                  .where((word) => !optionRemovalWordsHe.contains(word))
                  .toList()
            : entry.value.before;
        expect(
          before,
          equals(entry.value.after),
          reason: 'ketoQualifierGuardsHe["${entry.key}"] must be symmetric',
        );
      }
    });

    test("צ'יפס is rescued by a cheese only before it (issue #273)", () {
      // Act
      final guard = ketoQualifierGuardsHe["צ'יפס"]!;
      // Assert: "צ'יפס פרמזן כמהין" is truffle-parmesan fries; the
      // vegetables and קטו still rescue from either side.
      expect(guard.before, containsAll(<String>['פרמזן', 'גבינה']));
      expect(guard.after, isNot(contains('פרמזן')));
      expect(guard.after, isNot(contains('גבינה')));
      expect(guard.after, containsAll(<String>['קישואים', 'קטו']));
    });

    test('בצק is rescued by a removal word before it, never after it', () {
      // Act
      final guard = ketoQualifierGuardsHe['בצק'];
      // Assert: "קיש ללא בצק" is crustless; "בצק ללא גלוטן" is still dough.
      expect(guard, isNotNull);
      expect(guard!.before, containsAll(optionRemovalWordsHe));
      for (final word in optionRemovalWordsHe) {
        expect(guard.after, isNot(contains(word)), reason: word);
      }
    });
  });

  group('triggerSuppresses', () {
    test('every English suppressor key is a real carbModifiersEn trigger', () {
      // Arrange, Act, Assert
      for (final key in triggerSuppresses.keys) {
        final isEnglish = carbModifiersEn.containsKey(key);
        final isHebrew = carbModifiersHe.containsKey(key);
        expect(
          isEnglish || isHebrew,
          isTrue,
          reason: 'triggerSuppresses["$key"] has no matching trigger',
        );
      }
    });

    test('every victim is a real carbModifiers trigger, in the same '
        'language as its suppressor', () {
      // Arrange, Act, Assert
      for (final entry in triggerSuppresses.entries) {
        final suppressorIsEnglish = carbModifiersEn.containsKey(entry.key);
        final victims =
            carbModifiersHe.containsKey(entry.key) && !suppressorIsEnglish
            ? carbModifiersHe
            : carbModifiersEn;
        for (final victim in entry.value) {
          expect(
            victims,
            contains(victim),
            reason:
                'triggerSuppresses["${entry.key}"] names unknown victim '
                '"$victim"',
          );
        }
      }
    });

    test('sweet potato and sweet potatoes both suppress bare potato', () {
      // Assert
      expect(
        triggerSuppresses['sweet potato'],
        containsAll(['potato', 'potatoes']),
      );
      expect(
        triggerSuppresses['sweet potatoes'],
        containsAll(['potato', 'potatoes']),
      );
    });

    test('דבש תמרים suppresses bare דבש', () {
      // Assert
      expect(triggerSuppresses['דבש תמרים'], equals(['דבש']));
    });
  });

  group('dietary rule toggles (issue #56)', () {
    /// A Hebrew letter, to tell which language a sentence is in.
    final hebrewLetter = RegExp('[א-ת]');

    test('the three prompt fragments are distinct, one-line and English', () {
      // Arrange
      const fragments = [
        seedOilFreePromptFragment,
        dairyFreePromptFragment,
        carnivoreOnlyPromptFragment,
      ];

      // Assert
      expect(fragments.toSet(), hasLength(3));
      for (final fragment in fragments) {
        expect(fragment.trim(), isNotEmpty);
        expect(fragment, isNot(contains('\n')));
        expect(hebrewLetter.hasMatch(fragment), isFalse);
      }
    });

    test('each fragment names its rule and the verdicts it asks for', () {
      // Assert
      expect(seedOilFreePromptFragment, startsWith('Strict seed-oil free:'));
      expect(dairyFreePromptFragment, startsWith('Dairy-free keto:'));
      expect(carnivoreOnlyPromptFragment, startsWith('Carnivore only:'));
      for (final fragment in [
        seedOilFreePromptFragment,
        dairyFreePromptFragment,
        carnivoreOnlyPromptFragment,
      ]) {
        expect(fragment, contains('modifiable'));
        expect(fragment, contains('nonKeto'));
      }
    });

    test('every waiter sentence is non-empty, within the modification '
        'limit, and in its own language', () {
      // Arrange
      const english = [
        seedOilFreeModificationEn,
        dairyFreeModificationEn,
        carnivoreOnlyModificationEn,
        dietaryRuleWhyEn,
      ];
      const hebrew = [
        seedOilFreeModificationHe,
        dairyFreeModificationHe,
        carnivoreOnlyModificationHe,
        dietaryRuleWhyHe,
      ];

      // Assert
      for (final sentence in [...english, ...hebrew]) {
        expect(sentence.trim(), isNotEmpty);
        expect(sentence.length, lessThanOrEqualTo(maxModificationLength));
      }
      for (final sentence in english) {
        expect(hebrewLetter.hasMatch(sentence), isFalse, reason: sentence);
      }
      for (final sentence in hebrew) {
        expect(hebrewLetter.hasMatch(sentence), isTrue, reason: sentence);
      }
    });

    test('every trigger list is non-empty, trimmed and free of '
        'duplicates', () {
      // Arrange
      const lists = {
        'seedOilTriggersEn': seedOilTriggersEn,
        'seedOilTriggersHe': seedOilTriggersHe,
        'dairyTriggersEn': dairyTriggersEn,
        'dairyTriggersHe': dairyTriggersHe,
        'plantTriggersEn': plantTriggersEn,
        'plantTriggersHe': plantTriggersHe,
      };

      // Assert
      for (final MapEntry(key: name, value: triggers) in lists.entries) {
        expect(triggers, isNotEmpty, reason: name);
        expect(triggers.toSet(), hasLength(triggers.length), reason: name);
        for (final trigger in triggers) {
          expect(trigger, isNotEmpty, reason: name);
          expect(trigger, equals(trigger.trim()), reason: name);
        }
      }
    });

    test('the English trigger lists are lower-case and hold no Hebrew', () {
      // Assert
      for (final trigger in [
        ...seedOilTriggersEn,
        ...dairyTriggersEn,
        ...plantTriggersEn,
      ]) {
        expect(trigger, equals(trigger.toLowerCase()));
        expect(hebrewLetter.hasMatch(trigger), isFalse, reason: trigger);
      }
    });

    test('the Hebrew trigger lists are all Hebrew', () {
      // Assert
      for (final trigger in [
        ...seedOilTriggersHe,
        ...dairyTriggersHe,
        ...plantTriggersHe,
      ]) {
        expect(hebrewLetter.hasMatch(trigger), isTrue, reason: trigger);
      }
    });

    test('every dairy guard key is itself a dairy trigger', () {
      // Assert
      expect(dairyTriggersEn, containsAll(dairyGuardsEn.keys));
      expect(dairyTriggersHe, containsAll(dairyGuardsHe.keys));
    });
  });

  group('carb-only and option vocabularies (issues #191, #192)', () {
    test('every carbOnlyEligibleTriggers entry is a carb-modifier key', () {
      // Assert
      for (final key in carbOnlyEligibleTriggers) {
        expect(
          carbModifiersEn.containsKey(key) || carbModifiersHe.containsKey(key),
          isTrue,
          reason: '"$key" is not a carbModifiers key',
        );
      }
    });

    test('every carbOnlyBaseLabels key is an eligible trigger', () {
      // Assert
      for (final key in carbOnlyBaseLabels.keys) {
        expect(carbOnlyEligibleTriggers, contains(key));
      }
    });

    test('qualifier, removal and filling lists are unique, trimmed and '
        'non-empty', () {
      // Arrange
      final lists = <String, List<String>>{
        'carbOnlyQualifiersEn': carbOnlyQualifiersEn,
        'carbOnlyQualifiersHe': carbOnlyQualifiersHe,
        'optionRemovalWordsEn': optionRemovalWordsEn,
        'optionRemovalWordsHe': optionRemovalWordsHe,
        'fillingProteinTriggersEn': fillingProteinTriggersEn,
        'fillingProteinTriggersHe': fillingProteinTriggersHe,
      };
      // Assert
      for (final MapEntry(key: name, value: words) in lists.entries) {
        expect(words, isNotEmpty, reason: name);
        expect(words.toSet(), hasLength(words.length), reason: name);
        for (final word in words) {
          expect(word, equals(word.toLowerCase().trim()), reason: name);
          expect(word, isNotEmpty, reason: name);
        }
      }
    });

    test('the option-base sentences carry the {base} placeholder', () {
      // Assert
      expect(optionBaseModificationEn, contains('{base}'));
      expect(optionBaseModificationHe, contains('{base}'));
    });
  });

  group('dish kinds (D21)', () {
    test('the drink keys stay keys of carbModifiers', () {
      for (final key in yellowDrinkTriggersEn) {
        expect(carbModifiersEn, contains(key), reason: key);
      }
      for (final key in yellowDrinkTriggersHe) {
        expect(carbModifiersHe, contains(key), reason: key);
      }
    });

    test('the dough bases stay inside nonKetoBases, once each, and בצק '
        'comes after בצק עלים so the longer trigger keeps its label', () {
      for (final base in doughBasesEn) {
        expect(nonKetoBasesEn.where((b) => b == base), hasLength(1));
      }
      for (final base in doughBasesHe) {
        expect(nonKetoBasesHe.where((b) => b == base), hasLength(1));
      }
      expect(
        nonKetoBasesHe.indexOf('בצק עלים'),
        lessThan(nonKetoBasesHe.indexOf('בצק')),
      );
    });

    test('the Hebrew extras headings name dips, as the English ones do', () {
      expect(extraCategoryWordsEn, containsAll(<String>['dips', 'dip']));
      expect(extraCategoryWordsHe, containsAll(<String>['דיפים', 'דיפ']));
    });

    test('the drink bases stay inside nonKetoBases, once each', () {
      for (final base in nonKetoDrinkBasesEn) {
        expect(nonKetoBasesEn.where((b) => b == base), hasLength(1));
      }
      for (final base in nonKetoDrinkBasesHe) {
        expect(nonKetoBasesHe.where((b) => b == base), hasLength(1));
      }
    });

    test('every kind list is non-empty, lower-case, trimmed and '
        'duplicate-free', () {
      final lists = <String, List<String>>{
        'drinkCategoryWordsEn': drinkCategoryWordsEn,
        'drinkCategoryWordsHe': drinkCategoryWordsHe,
        'extraCategoryWordsEn': extraCategoryWordsEn,
        'extraCategoryWordsHe': extraCategoryWordsHe,
        'foodCategoryWordsEn': foodCategoryWordsEn,
        'foodCategoryWordsHe': foodCategoryWordsHe,
        'noticeCategoryWordsEn': noticeCategoryWordsEn,
        'noticeCategoryWordsHe': noticeCategoryWordsHe,
        'plainDrinkWordsEn': plainDrinkWordsEn,
        'plainDrinkWordsHe': plainDrinkWordsHe,
        'drinkNameGuardWordsEn': drinkNameGuardWordsEn,
        'drinkNameGuardWordsHe': drinkNameGuardWordsHe,
      };
      for (final entry in lists.entries) {
        expect(entry.value, isNotEmpty, reason: entry.key);
        expect(
          entry.value.toSet(),
          hasLength(entry.value.length),
          reason: entry.key,
        );
        for (final word in entry.value) {
          expect(word, isNotEmpty, reason: entry.key);
          expect(
            word,
            word.toLowerCase().trim(),
            reason: '${entry.key} "$word"',
          );
        }
      }
    });

    test('sides are never extras: תוספות is not an extras heading', () {
      expect(extraCategoryWordsHe, isNot(contains('תוספות')));
      expect(extraCategoryWordsEn, isNot(contains('sides')));
      expect(foodCategoryWordsHe, contains('תוספות'));
    });

    test('the automatic quick score is on by default, within the fetch '
        'bound', () {
      expect(venueAutoEstimateLimit, greaterThan(0));
      expect(
        venueEstimateConcurrency,
        lessThanOrEqualTo(venueAutoEstimateLimit),
      );
    });
  });

  group('Keton templates (#523)', () {
    const facts = <String>[
      'in_bread',
      'fixed_carb_side',
      'carb_choice',
      'carb_base_or_topping',
      'sweet_sauce_separable',
      'adjustable_drink',
      'missing_info',
    ];
    const flags = <String>[
      'check_binder',
      'check_coating',
      'check_sugar_or_starch',
    ];
    const codes = <String>[
      'G1', 'G2', 'G3', //
      'Y1', 'Y2', 'Y3', 'Y4', 'Y5', 'Y6', //
      'R1', 'R2', 'R3', 'R4', 'R5', 'R6', //
      'unsure',
    ];
    final hebrew = RegExp('[֐-׿]');
    final tables = <String, (Map<String, String>, Map<String, String>)>{
      'waiter lines': (ketonWaiterLinesEn, ketonWaiterLinesHe),
      'hidden-carb questions': (
        ketonHiddenCarbQuestionsEn,
        ketonHiddenCarbQuestionsHe,
      ),
      'hidden-carb sources': (
        ketonHiddenCarbSourcesEn,
        ketonHiddenCarbSourcesHe,
      ),
      'why': (ketonWhyEn, ketonWhyHe),
    };

    test('the fact keys are the seven facts with a line, in script '
        'order', () {
      expect(ketonWaiterLinesEn.keys.toList(), facts);
      expect(ketonWaiterLinesHe.keys.toList(), facts);
    });

    test('the flag keys are the three check flags, in order', () {
      expect(ketonHiddenCarbQuestionsEn.keys.toList(), flags);
      expect(ketonHiddenCarbQuestionsHe.keys.toList(), flags);
      expect(ketonHiddenCarbSourcesEn.keys.toList(), flags);
      expect(ketonHiddenCarbSourcesHe.keys.toList(), flags);
    });

    test('the why keys are the rule codes and unsure', () {
      expect(ketonUnsureKey, 'unsure');
      expect(ketonWhyEn.keys.toList(), codes);
      expect(ketonWhyHe.keys.toList(), codes);
    });

    test('every key has both languages and none is blank', () {
      for (final MapEntry(key: name, value: (en, he)) in tables.entries) {
        expect(en.keys.toList(), he.keys.toList(), reason: name);
        for (final key in en.keys) {
          expect(en[key]!.trim(), isNotEmpty, reason: '$name $key');
          expect(he[key]!.trim(), isNotEmpty, reason: '$name $key');
          expect(en[key], isNot(contains(hebrew)), reason: '$name $key');
          expect(he[key], contains(hebrew), reason: '$name $key');
        }
      }
      expect(ketonFallbackQuestionEn.trim(), isNotEmpty);
      expect(ketonFallbackQuestionEn, isNot(contains(hebrew)));
      expect(ketonFallbackQuestionHe, contains(hebrew));
    });

    test('the choose-options line has the placeholder once in each '
        'language (#525)', () {
      for (final line in <String>[ketonChooseOptionsEn, ketonChooseOptionsHe]) {
        expect(line.split(ketonChooseOptionsPlaceholder), hasLength(2));
        expect(line.length, lessThanOrEqualTo(maxModificationLength));
      }
      expect(ketonChooseOptionsEn, isNot(contains(hebrew)));
      expect(ketonChooseOptionsHe, contains(hebrew));
    });

    test('every template and the longest script fit the 300-unit caps', () {
      for (final MapEntry(key: name, value: (en, he)) in tables.entries) {
        for (final text in <String>[...en.values, ...he.values]) {
          expect(text.length, lessThanOrEqualTo(maxWhyLength), reason: name);
        }
      }
      for (final lines in <Map<String, String>>[
        ketonWaiterLinesEn,
        ketonWaiterLinesHe,
      ]) {
        expect(
          lines.values.join('\n').length,
          lessThanOrEqualTo(maxModificationLength),
        );
      }
    });
  });
}
