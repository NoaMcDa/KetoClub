/// Builds the golden parity corpus (architecture.md D25; issue #320): the
/// JSON files under `backend/tests/fixtures/golden/` that prove a Python
/// port of the menu logic byte-equal to the Dart source of truth.
///
/// [buildGoldens] runs the real Dart code — the normaliser, the rule
/// engine, the heuristic classifier, the pasted-menu reader, the platform
/// mappers, the website locator, dish kinds, the keto score and a menu's
/// language (D40) — over the
/// inputs in `golden_corpus.dart`,
/// the vocabulary in `constants.dart` and the fixtures in
/// `test/fixtures/`, and returns one JSON document per file.
/// `test/golden/golden_drift_test.dart` compares them with the committed
/// files, or rewrites those with `--dart-define=UPDATE_GOLDEN=true`.
///
/// It runs under `flutter test`, not `dart run`: `classification_rules.dart`
/// imports `package:flutter/foundation.dart`, which needs `dart:ui`. It
/// reads fixtures relative to the working directory, which `flutter test`
/// sets to the package root.
library;

import 'dart:convert';
import 'dart:io';

import 'package:ketoclub/models/analysis.dart';
import 'package:ketoclub/models/menu.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/services/classifier/heuristic_menu_classifier.dart';
import 'package:ketoclub/services/classifier/menu_classifier.dart';
import 'package:ketoclub/services/menu/platform_menu_adapter.dart';
import 'package:ketoclub/services/menu/tenbis/tenbis_menu_mapper.dart';
import 'package:ketoclub/services/menu/text/text_menu_source.dart';
import 'package:ketoclub/services/menu/website/json_ld_menu_mapper.dart';
import 'package:ketoclub/services/menu/website/website_html.dart';
import 'package:ketoclub/services/menu/website/website_menu_locator.dart';
import 'package:ketoclub/services/menu/wolt/wolt_menu_mapper.dart';
import 'package:ketoclub/services/platform/clock.dart';
import 'package:ketoclub/utils/classification_rules.dart';
import 'package:ketoclub/utils/constants.dart';
import 'package:ketoclub/utils/dish_kind.dart';
import 'package:ketoclub/utils/hebrew_order.dart';
import 'package:ketoclub/utils/keto_score.dart';
import 'package:ketoclub/utils/menu_language.dart';
import 'package:ketoclub/utils/platform_hosts.dart';
import 'package:ketoclub/utils/text_normaliser.dart';
import 'package:ketoclub/utils/verdict_counts.dart';

import 'golden_corpus.dart';

/// Where the golden files live, relative to the repository root.
const String goldenDirectory = 'backend/tests/fixtures/golden';

/// Every file [buildGoldens] writes, in a fixed order.
const List<String> goldenFileNames = <String>[
  'vocabulary.json',
  'normaliser.json',
  'fingerprint.json',
  'rules.json',
  'heuristic.json',
  'text_menu.json',
  'website.json',
  'wolt_menu.json',
  'tenbis_menu.json',
  'dish_kind.json',
  'score.json',
  'menu_language.json',
];

/// [document] in the corpus's canonical form: two-space indentation, every
/// object's keys sorted (by UTF-16 code unit, Dart's `String.compareTo`),
/// list order kept, and a trailing newline.
String encodeGolden(Object? document) =>
    '${const JsonEncoder.withIndent('  ').convert(_sorted(document))}\n';

Object? _sorted(Object? value) {
  if (value is Map) {
    final keys = value.keys.cast<String>().toList()..sort();
    return <String, Object?>{for (final key in keys) key: _sorted(value[key])};
  }
  if (value is List) return <Object?>[for (final item in value) _sorted(item)];
  return value;
}

/// Every golden document, by file name (see [goldenFileNames]), computed by
/// running the real Dart code. Async only because the heuristic classifier
/// answers with a `Future`; nothing here performs I/O beyond reading
/// `test/fixtures/`.
Future<Map<String, Object?>> buildGoldens() async {
  final inputs = _Inputs.load();
  return <String, Object?>{
    'vocabulary.json': _vocabulary(),
    'normaliser.json': _normaliser(),
    'fingerprint.json': _fingerprints(inputs),
    'rules.json': _rules(),
    'heuristic.json': await _heuristic(inputs),
    'text_menu.json': _textMenu(),
    'website.json': _website(),
    'wolt_menu.json': _woltMenus(inputs),
    'tenbis_menu.json': _tenBisMenus(inputs),
    'dish_kind.json': _dishKinds(inputs),
    'score.json': await _scores(inputs),
    'menu_language.json': _menuLanguages(inputs),
  };
}

// ---------------------------------------------------------------------------
// Shared inputs and serialisation
// ---------------------------------------------------------------------------

/// A [Clock] that always answers [goldenNow].
final class _GoldenClock implements Clock {
  const new();

  @override
  DateTime now() => goldenNow;
}

/// Reads [path], relative to the repository root, as UTF-8 text.
String _read(String path) => File(path).readAsStringSync();

/// Reads and decodes the JSON object at [path].
Map<String, Object?> _readJson(String path) =>
    jsonDecode(_read(path)) as Map<String, Object?>;

/// The checked-in fixtures, read and mapped once.
final class _Inputs {
  new({
    required this.woltRaw,
    required this.tenBisRaw,
    required this.wolt,
    required this.tenBis,
  });

  factory load() {
    final woltRaw = _readJson('test/fixtures/wolt_inventa_menu.json');
    final tenBisRaw = _readJson('test/fixtures/tenbis_inventa_menu.json');
    return _Inputs(
      woltRaw: woltRaw,
      tenBisRaw: tenBisRaw,
      wolt: _mapped(
        WoltMenuMapper.toMenu(
          woltRaw,
          ref: goldenWoltRef,
          fetchedAt: goldenNow,
        ),
      )!,
      tenBis: _mapped(
        TenBisMenuMapper.toMenu(
          tenBisRaw,
          ref: goldenTenBisRef,
          fetchedAt: goldenNow,
        ),
      )!,
    );
  }

  final Map<String, Object?> woltRaw;
  final Map<String, Object?> tenBisRaw;
  final Menu wolt;
  final Menu tenBis;

  /// Every menu the classifier-facing goldens run over, by name.
  Map<String, Menu> get menus => <String, Menu>{
    'wolt_inventa': wolt,
    'tenbis_inventa': tenBis,
    ...goldenHandBuiltMenus,
  };
}

Menu? _mapped(MenuFetchResult result) => switch (result) {
  MenuFetched(:final menu) => menu,
  MenuFetchFailed() => null,
};

/// The four option sets the classifier-facing goldens run under.
final Map<String, ClassificationOptions> _optionSets =
    <String, ClassificationOptions>{
      'defaults': const ClassificationOptions(),
      'seedOilFree_dairyFree': ClassificationOptions(
        dietaryConstraints: ClassificationOptions.dietaryConstraintsFor(
          seedOilFree: true,
          dairyFree: true,
          carnivoreOnly: false,
        ),
      ),
      'carnivoreOnly_limit10': ClassificationOptions(
        netCarbLimitGrams: 10,
        dietaryConstraints: ClassificationOptions.dietaryConstraintsFor(
          seedOilFree: false,
          dairyFree: false,
          carnivoreOnly: true,
        ),
      ),
      'allRules_limit2': ClassificationOptions(
        netCarbLimitGrams: 2,
        dietaryConstraints: ClassificationOptions.dietaryConstraintsFor(
          seedOilFree: true,
          dairyFree: true,
          carnivoreOnly: true,
        ),
      ),
    };

/// A [GuardWords] record as `{before, after}`.
Map<String, Object?> _guard(GuardWords guard) => <String, Object?>{
  'before': guard.before,
  'after': guard.after,
};

/// A guard table as `{trigger: {before, after}}`.
Map<String, Object?> _guards(Map<String, GuardWords> table) =>
    <String, Object?>{
      for (final entry in table.entries) entry.key: _guard(entry.value),
    };

/// An ordered map as `[[key, value], ...]`, so the order survives the
/// canonical key sort.
List<Object?> _pairs(Map<String, String> map) => <Object?>[
  for (final entry in map.entries) <Object?>[entry.key, entry.value],
];

/// A [RuleMatch] with every field, plus the verdict colour it implies.
Map<String, Object?> _match(RuleMatch match) => <String, Object?>{
  'kind': match.isNonKeto
      ? 'red'
      : (match.instructions.isEmpty ? 'green' : 'yellow'),
  'isNonKeto': match.isNonKeto,
  'baseLabel': match.baseLabel,
  'instructions': match.instructions,
};

/// A [VerdictCounts] with its derived score.
Map<String, Object?> _counts(VerdictCounts counts) => <String, Object?>{
  'green': counts.green,
  'yellow': counts.yellow,
  'hiddenCarbYellow': counts.hiddenCarbYellow,
  'red': counts.red,
  'score': counts.score,
};

/// The 8-hex-digit form a scan's `VenueRef` carries.
String _hex(int fingerprint) => fingerprint.toRadixString(16).padLeft(8, '0');

/// [items] with duplicates removed, first occurrence kept.
List<String> _unique(Iterable<String> items) => <String>{...items}.toList();

// ---------------------------------------------------------------------------
// vocabulary.json
// ---------------------------------------------------------------------------

/// The trigger every Hebrew pattern example is built for.
const String _exampleHe = 'פסטה';

Map<String, Object?> _vocabulary() {
  return <String, Object?>{
    'carbModifiersEn': _pairs(carbModifiersEn),
    'carbModifiersHe': _pairs(carbModifiersHe),
    'carbModifierCounterpartsEn': carbModifierCounterpartsEn,
    'carbModifierCounterpartsHe': carbModifierCounterpartsHe,
    'nonKetoDrinkBasesEn': nonKetoDrinkBasesEn,
    'nonKetoDrinkBasesHe': nonKetoDrinkBasesHe,
    'doughBasesEn': doughBasesEn,
    'doughBasesHe': doughBasesHe,
    'choiceBasesEn': choiceBasesEn,
    'choiceBasesHe': choiceBasesHe,
    'choiceGroupWordsEn': choiceGroupWordsEn,
    'choiceGroupWordsHe': choiceGroupWordsHe,
    'nonKetoBasesEn': nonKetoBasesEn,
    'nonKetoBasesHe': nonKetoBasesHe,
    'nonKetoBaseLabelsEn': nonKetoBaseLabelsEn,
    'nonKetoBaseLabelsHe': nonKetoBaseLabelsHe,
    'carbOnlyBaseLabels': carbOnlyBaseLabels,
    'carbOnlyEligibleTriggers': carbOnlyEligibleTriggers.toList(),
    'carbOnlyBreadTriggers': carbOnlyBreadTriggers.toList(),
    'carbOnlyQualifiersEn': carbOnlyQualifiersEn,
    'carbOnlyQualifiersHe': carbOnlyQualifiersHe,
    'carbOnlyToppingsEn': carbOnlyToppingsEn,
    'carbOnlyToppingsHe': carbOnlyToppingsHe,
    'fillingProteinTriggersEn': fillingProteinTriggersEn,
    'fillingProteinTriggersHe': fillingProteinTriggersHe,
    'seedOilTriggersEn': seedOilTriggersEn,
    'seedOilTriggersHe': seedOilTriggersHe,
    'dairyTriggersEn': dairyTriggersEn,
    'dairyTriggersHe': dairyTriggersHe,
    'plantTriggersEn': plantTriggersEn,
    'plantTriggersHe': plantTriggersHe,
    'triggerSuppresses': triggerSuppresses,
    'ketoQualifierGuardsEn': _guards(ketoQualifierGuardsEn),
    'ketoQualifierGuardsHe': _guards(ketoQualifierGuardsHe),
    'ketoSubstituteNameWordsEn': ketoSubstituteNameWordsEn,
    'ketoSubstituteNameWordsHe': ketoSubstituteNameWordsHe,
    'dairyGuardsEn': _guards(dairyGuardsEn),
    'dairyGuardsHe': _guards(dairyGuardsHe),
    'optionRemovalWordsEn': optionRemovalWordsEn,
    'optionRemovalWordsHe': optionRemovalWordsHe,
    'optionAddOnGroupWordsEn': optionAddOnGroupWordsEn,
    'optionAddOnGroupWordsHe': optionAddOnGroupWordsHe,
    'noPrefixHebrewTriggers': _noPrefixHebrewTriggers(),
    'hebrewTriggerPatternExample': <String, Object?>{
      'trigger': _exampleHe,
      'withPrefix': hebrewTriggerPattern(_exampleHe).pattern,
      'withoutPrefix': hebrewTriggerPattern(
        _exampleHe,
        allowPrefix: false,
      ).pattern,
      'withInflection': hebrewTriggerPattern(
        _exampleHe,
        allowInflection: true,
      ).pattern,
    },
    'latinTriggerPatternExample': <String, Object?>{
      'trigger': 'sweet potato',
      'pattern': latinTriggerPattern('sweet potato').pattern,
      'withPlural': latinTriggerPattern(
        'sweet potato',
        allowPlural: true,
      ).pattern,
      'caseSensitive': latinTriggerPattern('x').isCaseSensitive,
      'unicode': latinTriggerPattern('x').isUnicode,
    },
    'dishKinds': <String, Object?>{
      'drinkCategoryWordsEn': drinkCategoryWordsEn,
      'drinkCategoryWordsHe': drinkCategoryWordsHe,
      'extraCategoryWordsEn': extraCategoryWordsEn,
      'extraCategoryWordsHe': extraCategoryWordsHe,
      'foodCategoryWordsEn': foodCategoryWordsEn,
      'foodCategoryWordsHe': foodCategoryWordsHe,
      'noticeCategoryWordsEn': noticeCategoryWordsEn,
      'noticeCategoryWordsHe': noticeCategoryWordsHe,
      'noticeLineWordsEn': noticeLineWordsEn,
      'noticeLineWordsHe': noticeLineWordsHe,
      'yellowDrinkTriggersEn': yellowDrinkTriggersEn,
      'yellowDrinkTriggersHe': yellowDrinkTriggersHe,
      'plainDrinkWordsEn': plainDrinkWordsEn,
      'plainDrinkWordsHe': plainDrinkWordsHe,
      'drinkNameTriggersEn': drinkNameTriggersEn,
      'drinkNameTriggersHe': drinkNameTriggersHe,
      'drinkNameGuardWordsEn': drinkNameGuardWordsEn,
      'drinkNameGuardWordsHe': drinkNameGuardWordsHe,
      'extraNameWordsEn': extraNameWordsEn,
      'extraNameWordsHe': extraNameWordsHe,
      'drinkHeadingBasesEn': drinkHeadingBasesEn,
      'drinkHeadingBasesHe': drinkHeadingBasesHe,
      'drinkHeadingGuardWordsEn': drinkHeadingGuardWordsEn,
      'drinkHeadingGuardWordsHe': drinkHeadingGuardWordsHe,
      // Read from `utils/dish_kind.dart`, where they are private: which
      // vocabularies match Hebrew with the permissive prefix.
      'hebrewPrefixAllowed': <String, Object?>{
        'drinkCategories': false,
        'extraCategories': false,
        'foodCategories': true,
        'notice': false,
        'noticeLines': false,
        'drinkNames': true,
        'drinkNameGuards': true,
        'extraNames': false,
        'plainDrinkNames': true,
        'drinkHeadings': false,
        'drinkHeadingGuards': true,
      },
    },
    // The languages every reason is written in (issue #601, D41): the keys
    // of `whyByLanguage`, built by both engines on both sides.
    'reasonLanguages': reasonLanguages,
    'templates': <String, Object?>{
      'greenWhyEn': greenWhyEn,
      'greenWhyHe': greenWhyHe,
      'yellowWhyEn': yellowWhyEn,
      'yellowWhyHe': yellowWhyHe,
      'redWhyEn': redWhyEn,
      'redWhyHe': redWhyHe,
      'dietaryRuleWhyEn': dietaryRuleWhyEn,
      'dietaryRuleWhyHe': dietaryRuleWhyHe,
      'seedOilFreeModificationEn': seedOilFreeModificationEn,
      'seedOilFreeModificationHe': seedOilFreeModificationHe,
      'dairyFreeModificationEn': dairyFreeModificationEn,
      'dairyFreeModificationHe': dairyFreeModificationHe,
      'carnivoreOnlyModificationEn': carnivoreOnlyModificationEn,
      'carnivoreOnlyModificationHe': carnivoreOnlyModificationHe,
      'optionBaseModificationEn': optionBaseModificationEn,
      'optionBaseModificationHe': optionBaseModificationHe,
    },
    // Keton's templates (issue #523). The ordered tables are pairs, so the
    // sorted keys of the golden file cannot reorder a script; the copy the
    // owner has not approved sits apart under `draft`.
    'keton': <String, Object?>{
      'waiterLinesEn': _pairs(ketonWaiterLinesEn),
      'waiterLinesHe': _pairs(ketonWaiterLinesHe),
      'hiddenCarbQuestionsEn': _pairs(ketonHiddenCarbQuestionsEn),
      'hiddenCarbQuestionsHe': _pairs(ketonHiddenCarbQuestionsHe),
      'fallbackQuestionEn': ketonFallbackQuestionEn,
      'fallbackQuestionHe': ketonFallbackQuestionHe,
      'draft': <String, Object?>{
        'unsureKey': ketonUnsureKey,
        'whyEn': _pairs(ketonWhyEn),
        'whyHe': _pairs(ketonWhyHe),
        'hiddenCarbSourcesEn': _pairs(ketonHiddenCarbSourcesEn),
        'hiddenCarbSourcesHe': _pairs(ketonHiddenCarbSourcesHe),
        'namedWhyEn': _pairs(ketonNamedWhyEn),
        'namedWhyHe': _pairs(ketonNamedWhyHe),
        // Issue #525: the line naming a mandatory choice's keto values.
        'chooseOptionsPlaceholder': ketonChooseOptionsPlaceholder,
        'chooseOptionsEn': ketonChooseOptionsEn,
        'chooseOptionsHe': ketonChooseOptionsHe,
      },
    },
    // The dietary toggles' constraints (issue #56), which the rule engine
    // looks for in a request's options.
    'dietary': <String, Object?>{
      'seedOilFreeConstraint': seedOilFreeConstraint,
      'dairyFreeConstraint': dairyFreeConstraint,
      'carnivoreOnlyConstraint': carnivoreOnlyConstraint,
    },
    'caps': <String, Object?>{
      'maxAnalysedDishes': maxAnalysedDishes,
      'maxWhyLength': maxWhyLength,
      'maxModificationLength': maxModificationLength,
      'defaultNetCarbLimitGrams': defaultNetCarbLimitGrams,
      'minNetCarbLimitGrams': minNetCarbLimitGrams,
      'maxNetCarbLimitGrams': maxNetCarbLimitGrams,
      'analysisSchemaVersion': MenuAnalysed.currentSchemaVersion,
      'maxScanPages': maxScanPages,
      'maxScanPageBytes': maxScanPageBytes,
    },
    'scanned': <String, Object?>{
      'scannedCategoryId': scannedCategoryId,
      'scannedCategoryNameEn': scannedCategoryNameEn,
      'scannedCategoryNameHe': scannedCategoryNameHe,
      'scannedDishIdPrefix': scannedDishIdPrefix,
      'scannedMenuCurrency': scannedMenuCurrency,
    },
    'pasted': <String, Object?>{
      'pastedHeaderMaxWords': pastedHeaderMaxWords,
      'pastedPriceSuffix': <String, Object?>{
        'pattern': pastedPriceSuffix.pattern,
        'caseSensitive': pastedPriceSuffix.isCaseSensitive,
        'unicode': pastedPriceSuffix.isUnicode,
      },
      // A price in a line's middle, before the dish's description (R5).
      'pastedInlinePrice': <String, Object?>{
        'pattern': pastedInlinePrice.pattern,
        'caseSensitive': pastedInlinePrice.isCaseSensitive,
        'unicode': pastedInlinePrice.isUnicode,
      },
      // The names a whole line heads a section with (issue #612), for the
      // paste reader and the scan structurers.
      'sectionNamesEn': sectionNamesEn,
      'sectionNamesHe': sectionNamesHe,
      'menuTitleWords': menuTitleWords,
      // A plural name that heads a section only before one of its dishes,
      // and the marks a heading is wrapped in (issue #621).
      'sectionNamesByDishHe': sectionNamesByDishHe,
      'headingWrapMarks': headingWrapMarks,
      'headingWrapSingleMarks': headingWrapSingleMarks,
      'headingWrapMinRun': headingWrapMinRun,
      // The words a line about how a dish is served starts with (#629).
      'servingLineWords': servingLineWords,
    },
    'website': <String, Object?>{
      'websiteCategoryNameEn': websiteCategoryNameEn,
      'websiteCategoryNameHe': websiteCategoryNameHe,
      'menuWords': WebsiteMenuLocator.menuWords,
      // A link's language marks (#716).
      'languageCodes': WebsiteMenuLocator.languageCodes,
      'languageNames': _pairs(WebsiteMenuLocator.languageNames),
      'languageParameters': WebsiteMenuLocator.languageParameters,
      'imageExtensions': WebsiteMenuLocator.imageExtensions,
      // The documents a link may name that are never a menu (#717).
      'nonMenuDocumentWords': WebsiteMenuLocator.nonMenuDocumentWords,
      'minPricedLines': WebsiteMenuLocator.minPricedLines,
      'dishNameMaxWords': WebsiteMenuLocator.dishNameMaxWords,
      'dishDescriptionMaxChars': WebsiteMenuLocator.dishDescriptionMaxChars,
      'ratingMax': WebsiteMenuLocator.ratingMax,
      'jsOnlyTextChars': WebsiteHtml.jsOnlyTextChars,
      'jsOnlyNoscriptTextChars': WebsiteHtml.jsOnlyNoscriptTextChars,
      // The platforms the website reader never fetches (#603).
      'platformHosts': platformHosts,
    },
    'ketoScoreWeights': <String, Object?>{
      // Private to `utils/keto_score.dart`; read back from the formula.
      'yellow':
          ketoScore(
            greenCount: 0,
            hiddenCarbYellowCount: 0,
            otherYellowCount: 1,
            redCount: 0,
          )! /
          10,
      'hiddenCarbYellow':
          ketoScore(
            greenCount: 0,
            hiddenCarbYellowCount: 1,
            otherYellowCount: 0,
            redCount: 0,
          )! /
          10,
    },
  };
}

/// The Hebrew triggers compiled with no permissive prefix, found by
/// behaviour rather than copied from `classification_rules.dart`, where
/// the set is private: a trigger whose ה-prefixed form no longer yields its
/// own sentence (a carb modifier) or a red (a base).
List<String> _noPrefixHebrewTriggers() {
  String inContext(String text) => hebrewContext.replaceAll('{t}', text);
  final found = <String>[];
  for (final entry in carbModifiersHe.entries) {
    final prefixed = ClassificationRules.match(inContext('ה${entry.key}'));
    if (!prefixed.instructions.contains(entry.value)) found.add(entry.key);
  }
  for (final trigger in nonKetoBasesHe) {
    if (!ClassificationRules.match(inContext('ה$trigger')).isNonKeto) {
      found.add(trigger);
    }
  }
  return found;
}

// ---------------------------------------------------------------------------
// normaliser.json
// ---------------------------------------------------------------------------

/// Every vocabulary word the rule engine and dish kinds compile.
List<String> _allVocabularyWords() => <String>[
  ...carbModifiersEn.keys,
  ...carbModifiersEn.values,
  ...carbModifiersHe.keys,
  ...carbModifiersHe.values,
  ...nonKetoBasesEn,
  ...nonKetoBasesHe,
  ...nonKetoBaseLabelsEn.values,
  ...nonKetoBaseLabelsHe.values,
  ...carbOnlyQualifiersEn,
  ...carbOnlyQualifiersHe,
  ...fillingProteinTriggersEn,
  ...fillingProteinTriggersHe,
  ...seedOilTriggersEn,
  ...seedOilTriggersHe,
  ...dairyTriggersEn,
  ...dairyTriggersHe,
  ...plantTriggersEn,
  ...plantTriggersHe,
  for (final guard in <GuardWords>[
    ...ketoQualifierGuardsEn.values,
    ...ketoQualifierGuardsHe.values,
    ...dairyGuardsEn.values,
    ...dairyGuardsHe.values,
  ]) ...<String>[...guard.before, ...guard.after],
  ...optionRemovalWordsEn,
  ...optionRemovalWordsHe,
  ...drinkCategoryWordsEn,
  ...drinkCategoryWordsHe,
  ...extraCategoryWordsEn,
  ...extraCategoryWordsHe,
  ...foodCategoryWordsEn,
  ...foodCategoryWordsHe,
  ...noticeCategoryWordsEn,
  ...noticeCategoryWordsHe,
  ...noticeLineWordsEn,
  ...noticeLineWordsHe,
  ...sectionNamesEn,
  ...sectionNamesHe,
  ...menuTitleWords,
  ...sectionNamesByDishHe.keys,
  ...sectionNamesByDishHe.values,
  ...plainDrinkWordsEn,
  ...plainDrinkWordsHe,
  ...drinkNameGuardWordsEn,
  ...drinkNameGuardWordsHe,
];

List<Object?> _normaliser() {
  final inputs = _unique(<String>[
    ...normaliserEdgeCases,
    for (final mark in normaliserQuoteMarks) 'א$markב',
    // Every Latin-1 Supplement character alone: the fold table, NBSP,
    // the symbols that are neither letters nor numbers.
    for (var code = 0xA0; code <= 0xFF; code++) String.fromCharCode(code),
    ..._allVocabularyWords(),
  ]);
  return <Object?>[
    for (final text in inputs)
      <String, Object?>{
        'in': text,
        'normalised': TextNormaliser.normalise(text),
        'containsHebrew': TextNormaliser.containsHebrew(text),
        'isRemovalOptionValue': TextNormaliser.isRemovalOptionValue(text),
      },
  ];
}

// ---------------------------------------------------------------------------
// fingerprint.json
// ---------------------------------------------------------------------------

List<Object?> _fingerprints(_Inputs inputs) {
  final menus = <String, Menu>{
    'wolt_inventa': inputs.wolt,
    'tenbis_inventa': inputs.tenBis,
    for (final (index, text) in <String>[
      'Grilled salmon\nCaesar salad\nPasta carbonara',
      'ראשונות:\nחומוס 32 ₪\nמרק היום\n\nעיקריות:\nסטייק 120',
      'Steak 89\nwith fries 12 ₪\nSalmon 75 NIS',
    ].indexed)
      'pasted_${index + 1}': TextMenuSource.parse(text, now: goldenNow)!,
    ...goldenScannedMenus,
    ...goldenHandBuiltMenus,
  };
  return <Object?>[
    for (final MapEntry(key: name, value: menu) in menus.entries)
      <String, Object?>{
        'name': name,
        'menu': menu.toJson(),
        'searchTexts': <String>[
          for (final dish in menu.allDishes)
            TextNormaliser.dishSearchText(dish),
        ],
        'hex': _hex(TextNormaliser.menuFingerprint(menu)),
      },
  ];
}

// ---------------------------------------------------------------------------
// rules.json
// ---------------------------------------------------------------------------

Map<String, Object?> _rules() {
  String en(String text) => englishContext.replaceAll('{t}', text);
  String he(String text) => hebrewContext.replaceAll('{t}', text);

  final texts = <String>[
    ...ruleTexts,
    for (final trigger in carbModifiersEn.keys) ...<String>[
      trigger,
      en(trigger),
      en(trigger.toUpperCase()),
    ],
    for (final trigger in nonKetoBasesEn) ...<String>[trigger, en(trigger)],
    for (final trigger in <String>[
      ...carbModifiersHe.keys,
      ...nonKetoBasesHe,
    ]) ...<String>[
      trigger,
      he(trigger),
      he('ה$trigger'),
      he('וב$trigger'),
      he('ושה$trigger'),
      he('$triggerי'),
    ],
    for (final MapEntry(key: trigger, value: guard)
        in ketoQualifierGuardsEn.entries) ...<String>[
      for (final word in guard.before) ...<String>[
        en('$word $trigger'),
        en('$word extra $trigger'),
        en('$word $guardFillerEn $trigger'),
      ],
      for (final word in guard.after) ...<String>[
        en('$trigger $word'),
        en('$trigger extra $word'),
        en('$trigger $guardFillerEn $word'),
      ],
    ],
    for (final MapEntry(key: trigger, value: guard)
        in ketoQualifierGuardsHe.entries) ...<String>[
      for (final word in guard.before) ...<String>[
        he('$word $trigger'),
        he('$trigger $word'),
        he('$trigger עם $word'),
        he('$word $guardFillerHe $trigger'),
      ],
    ],
    for (final MapEntry(key: trigger, value: victims)
        in triggerSuppresses.entries) ...<String>[
      trigger,
      for (final victim in victims) '$trigger, $victim',
    ],
  ];

  final mentions = _unique(<String>[
    ...mentionTexts,
    ...seedOilTriggersEn,
    ...dairyTriggersEn,
    ...plantTriggersEn,
    for (final trigger in <String>[
      ...seedOilTriggersHe,
      ...dairyTriggersHe,
      ...plantTriggersHe,
    ]) ...<String>[trigger, 'ה$trigger', '$triggerי'],
    for (final MapEntry(key: trigger, value: guard)
        in <MapEntry<String, GuardWords>>[
          ...dairyGuardsEn.entries,
          ...dairyGuardsHe.entries,
        ]) ...<String>[
      for (final word in guard.before) ...<String>[
        '$word $trigger',
        '$word big fat $trigger',
      ],
      for (final word in guard.after) '$trigger $word',
    ],
  ]);

  final carbOnly = _unique(<String>[
    ...carbOnlyNames,
    for (final trigger in carbOnlyEligibleTriggers) trigger,
    for (final trigger in carbOnlyEligibleTriggers) 'plain $trigger',
    for (final trigger in carbOnlyEligibleTriggers) '$trigger רגילה',
  ]);

  final dishes = <Dish>[
    ...ruleDishes,
    for (final name in carbOnlyNames) ruleDish(name),
  ];

  return <String, Object?>{
    'texts': <Object?>[
      for (final text in _unique(texts))
        <String, Object?>{
          'text': text,
          'match': _match(ClassificationRules.match(text)),
        },
    ],
    'dishes': <Object?>[
      for (final dish in dishes)
        <String, Object?>{
          'dish': dish.toJson(),
          'match': _match(ClassificationRules.matchDish(dish)),
          'carbOnlyBase': ClassificationRules.carbOnlyBase(dish.name),
          'doughChoiceBase': ClassificationRules.doughChoiceBase(dish),
          'describesFilling': ClassificationRules.describesFilling(dish),
          'coreText': TextNormaliser.dishCoreText(dish),
          'rulesText': TextNormaliser.dishRulesText(dish),
          'optionRulesText': TextNormaliser.dishOptionRulesText(dish),
          'searchText': TextNormaliser.dishSearchText(dish),
        },
    ],
    'mentions': <Object?>[
      for (final text in mentions)
        <String, Object?>{
          'text': text,
          'seedOil': ClassificationRules.mentionsSeedOil(text),
          'dairy': ClassificationRules.mentionsDairy(text),
          'plant': ClassificationRules.mentionsPlant(text),
        },
    ],
    'carbOnly': <Object?>[
      for (final name in carbOnly)
        <String, Object?>{
          'name': name,
          'base': ClassificationRules.carbOnlyBase(name),
        },
    ],
  };
}

// ---------------------------------------------------------------------------
// heuristic.json
// ---------------------------------------------------------------------------

Future<List<Object?>> _heuristic(_Inputs inputs) async {
  const classifier = HeuristicMenuClassifier(clock: _GoldenClock());
  final entries = <Object?>[];
  for (final MapEntry(key: menuName, value: menu) in inputs.menus.entries) {
    for (final MapEntry(key: optionsName, value: options)
        in _optionSets.entries) {
      final analysis =
          await classifier.classify(menu, options: options) as MenuAnalysed;
      entries.add(<String, Object?>{
        'name': '$menuName/$optionsName',
        'menu': menu.toJson(),
        'options': options.snapshot.toJson(),
        'analysis': analysis.toJson(),
      });
    }
  }
  return entries;
}

// ---------------------------------------------------------------------------
// text_menu.json
// ---------------------------------------------------------------------------

List<Object?> _textMenu() {
  final cases = <(String, String)>[
    for (final text in pastedTexts) (text, 'Pasted menu'),
    ('Steak 89', 'תפריט שהודבק'),
    ('Steak\nSalmon', websiteCategoryNameHe),
    (
      <String>[
        for (var i = 0; i < maxAnalysedDishes + 3; i++) 'Dish number $i x',
      ].join('\n'),
      'Pasted menu',
    ),
  ];
  return <Object?>[
    for (final (text, uncategorisedName) in cases)
      <String, Object?>{
        'text': text,
        'uncategorisedName': uncategorisedName,
        'menu': TextMenuSource.parse(
          text,
          now: goldenNow,
          uncategorisedName: uncategorisedName,
        )?.toJson(),
      },
  ];
}

// ---------------------------------------------------------------------------
// website.json
// ---------------------------------------------------------------------------

/// A [MenuLocation] as `{kind, ...}`.
Map<String, Object?> _location(MenuLocation location) => switch (location) {
  JsonLdMenuFound(:final categories) => <String, Object?>{
    'kind': 'jsonLd',
    'categories': <Object?>[
      for (final category in categories) category.toJson(),
    ],
  },
  final MenuLinkFound link => <String, Object?>{
    'kind': 'link',
    'uri': link.uri.toString(),
    'isPdf': link.isPdf,
    'ownTextFirst': link.ownTextFirst,
  },
  NoMenuLink() => <String, Object?>{'kind': 'none'},
};

final RegExp _hebrewLetter = RegExp('[א-ת]');

List<Object?> _website() {
  final cases = <WebsiteCase>[
    for (final MapEntry(key: name, value: base) in websiteFixtureBases.entries)
      (name: name, html: _read('test/fixtures/website/$name'), baseUrl: base),
    ...websiteInlineCases,
  ];
  return <Object?>[for (final page in cases) _websiteEntry(page)];
}

Map<String, Object?> _websiteEntry(WebsiteCase page) {
  final base = Uri.parse(page.baseUrl);
  final blocks = WebsiteHtml.jsonLdBlocks(page.html);
  final menuText = WebsiteMenuLocator.menuText(page.html);
  final textMenu = menuText == null
      ? null
      : TextMenuSource.parse(
          menuText,
          now: goldenNow,
          uncategorisedName: _hebrewLetter.hasMatch(menuText)
              ? websiteCategoryNameHe
              : websiteCategoryNameEn,
        );
  final jsonLdCategories = JsonLdMenuMapper.categoriesFrom(blocks);
  final read = jsonLdCategories ?? textMenu?.categories;
  final links = WebsiteHtml.links(page.html, base);
  final languages = WebsiteMenuLocator.linkLanguages(links);
  return <String, Object?>{
    'name': page.name,
    'html': page.html,
    'baseUrl': page.baseUrl,
    'located': _location(WebsiteMenuLocator.locate(page.html, base)),
    'jsonLdBlocks': blocks,
    'jsonLdCategories': jsonLdCategories == null
        ? null
        : <Object?>[for (final c in jsonLdCategories) c.toJson()],
    'jsonLdMenuUrl': JsonLdMenuMapper.menuUrlFrom(blocks, base)?.toString(),
    'links': <Object?>[
      for (final (index, link) in links.indexed)
        <String, Object?>{
          'uri': link.uri.toString(),
          'text': link.text,
          'hreflang': link.hreflang,
          'language': languages[index],
        },
    ],
    'pageLanguage': WebsiteMenuLocator.pageLanguage(page.html),
    'lines': WebsiteHtml.lines(page.html),
    'menuText': menuText,
    'textMenu': textMenu?.toJson(),
    'isJavaScriptOnly': WebsiteHtml.isJavaScriptOnly(page.html),
    'reservesAi': WebsiteHtml.reservesAi(page.html),
    'anyCharacterReversed': read
        ?.expand((category) => category.dishes)
        .any(
          (dish) =>
              looksCharacterReversed(dish.name) ||
              looksCharacterReversed(dish.description),
        ),
  };
}

// ---------------------------------------------------------------------------
// wolt_menu.json, tenbis_menu.json
// ---------------------------------------------------------------------------

List<Object?> _woltMenus(_Inputs inputs) {
  final payloads = <String, Map<String, Object?>>{
    'wolt_inventa_menu.json': inputs.woltRaw,
    'wolt_malformed_menu.json': _readJson(
      'test/fixtures/wolt_malformed_menu.json',
    ),
    ...woltSyntheticPayloads(),
  };
  return <Object?>[
    for (final MapEntry(key: name, value: raw) in payloads.entries)
      <String, Object?>{
        'name': name,
        'ref': goldenWoltRef.toJson(),
        'fetchedAt': goldenNow.toIso8601String(),
        'raw': raw,
        'menu': _mapped(
          WoltMenuMapper.toMenu(raw, ref: goldenWoltRef, fetchedAt: goldenNow),
        )?.toJson(),
        'shop': WoltMenuMapper.isShopAssortment(raw),
      },
  ];
}

List<Object?> _tenBisMenus(_Inputs inputs) {
  final payloads = <String, Map<String, Object?>>{
    'tenbis_inventa_menu.json': inputs.tenBisRaw,
    'tenbis_malformed_menu.json': _readJson(
      'test/fixtures/tenbis_malformed_menu.json',
    ),
    ...tenBisSyntheticPayloads(),
  };
  return <Object?>[
    for (final MapEntry(key: name, value: raw) in payloads.entries)
      <String, Object?>{
        'name': name,
        'ref': goldenTenBisRef.toJson(),
        'fetchedAt': goldenNow.toIso8601String(),
        'raw': raw,
        'menu': _mapped(
          TenBisMenuMapper.toMenu(
            raw,
            ref: goldenTenBisRef,
            fetchedAt: goldenNow,
          ),
        )?.toJson(),
        'notFound': TenBisMenuMapper.isNotFound(raw),
      },
  ];
}

// ---------------------------------------------------------------------------
// dish_kind.json
// ---------------------------------------------------------------------------

/// A menu of [names] under one [heading], each dish priced [price].
Menu _kindMenu(String id, String heading, List<String> names, double price) =>
    Menu(
      venueRef: VenueRef(source: MenuSource.scan, platformId: id),
      currency: 'ILS',
      fetchedAt: goldenNow,
      categories: <MenuCategory>[
        MenuCategory(
          id: id,
          name: heading,
          dishes: <Dish>[
            for (final (index, name) in names.indexed)
              Dish(
                id: '$id-${index + 1}',
                name: name,
                description: 'served with a glass of wine and a cola',
                price: price,
                options: const <DishOption>[],
              ),
          ],
        ),
      ],
    );

Map<String, Object?> _dishKinds(_Inputs inputs) {
  final menus = <String, Menu>{
    ...inputs.menus,
    'names_under_mains': _kindMenu('mains', 'Mains', dishKindNames, 40),
    'names_under_drinks': _kindMenu('drinks', 'שתייה', dishKindNames, 40),
    'names_under_mixed': _kindMenu('mixed', 'קפה ומאפה', dishKindNames, 40),
    'notices_free': _kindMenu('free', 'Mains', dishKindNoticeNames, 0),
    'notices_priced': _kindMenu('priced', 'Mains', dishKindNoticeNames, 40),
    // Issue #613: a line about the whole menu outranks a drinks heading.
    'notices_under_drinks': _kindMenu(
      'drinks0',
      'שתייה',
      dishKindNoticeNames,
      0,
    ),
    'empty_name': _kindMenu('empty', 'Mains', const <String>[''], 0),
  };
  return <String, Object?>{
    'headings': <Object?>[
      for (final heading in dishKindHeadings)
        <String, Object?>{
          'heading': heading,
          'kind': categoryKindOf(heading).name,
        },
    ],
    'menus': <Object?>[
      for (final MapEntry(key: name, value: menu) in menus.entries)
        <String, Object?>{
          'name': name,
          'menu': menu.toJson(),
          'kinds': <String, Object?>{
            for (final MapEntry(key: id, value: kind) in dishKindsOf(
              menu,
            ).entries)
              id: kind.name,
          },
        },
    ],
  };
}

// ---------------------------------------------------------------------------
// score.json
// ---------------------------------------------------------------------------

Future<Map<String, Object?>> _scores(_Inputs inputs) async {
  final formula = <Object?>[
    for (var green = 0; green <= 4; green++)
      for (var yellow = 0; yellow <= 3; yellow++)
        for (var hidden = 0; hidden <= yellow; hidden++)
          for (var red = 0; red <= 4; red++)
            <String, Object?>{
              'green': green,
              'yellow': yellow,
              'hiddenCarbYellow': hidden,
              'red': red,
              'score': ketoScore(
                greenCount: green,
                hiddenCarbYellowCount: hidden,
                otherYellowCount: yellow - hidden,
                redCount: red,
              ),
            },
    for (final (green, yellow, hidden, red) in <(int, int, int, int)>[
      (1, 0, 0, 7),
      (1, 1, 1, 6),
      (3, 3, 1, 11),
      (17, 9, 4, 13),
      (56, 0, 0, 0),
      (0, 0, 0, 56),
      (1, 0, 0, 999),
    ])
      <String, Object?>{
        'green': green,
        'yellow': yellow,
        'hiddenCarbYellow': hidden,
        'red': red,
        'score': ketoScore(
          greenCount: green,
          hiddenCarbYellowCount: hidden,
          otherYellowCount: yellow - hidden,
          redCount: red,
        ),
      },
  ];

  const classifier = HeuristicMenuClassifier(clock: _GoldenClock());
  final analysed = <(String, Menu, MenuAnalysed)>[
    for (final MapEntry(key: name, value: menu) in inputs.menus.entries)
      ('$name/rules', menu, await classifier.classify(menu) as MenuAnalysed),
  ];
  for (final (:name, :menu, :analysis) in goldenHandAnalyses()) {
    analysed.add((name, menu, analysis));
  }
  // An analysis over a menu it does not match: dish ids the menu lacks
  // count as food.
  analysed.add((
    'english_analysis_over_hebrew_menu',
    goldenHebrewMenu,
    analysed.firstWhere((entry) => entry.$1 == 'english/rules').$3,
  ));

  return <String, Object?>{
    'formula': formula,
    'menus': <Object?>[
      for (final (name, menu, analysis) in analysed)
        <String, Object?>{
          'name': name,
          'menu': menu.toJson(),
          'analysis': analysis.toJson(),
          'counts': _counts(VerdictCounts.of(menu, analysis)),
        },
    ],
  };
}

// ---------------------------------------------------------------------------
// menu_language.json
// ---------------------------------------------------------------------------

/// `menuLanguageOf` (D40, issue #579) over every classifier-facing menu, the
/// scanned menus and the language menus built around the threshold, with
/// the tally behind each answer and the threshold itself.
Map<String, Object?> _menuLanguages(_Inputs inputs) {
  final menus = <String, Menu>{
    ...inputs.menus,
    ...goldenScannedMenus,
    ...goldenLanguageMenus,
  };
  return <String, Object?>{
    'englishShareThreshold': englishShareThreshold,
    'hebrewPartShare': hebrewPartShare,
    'hebrewPartMinDishes': hebrewPartMinDishes,
    'menus': <Object?>[
      for (final MapEntry(key: name, value: menu) in menus.entries)
        _languageEntry(name, menu),
    ],
  };
}

Map<String, Object?> _languageEntry(String name, Menu menu) {
  final tally = menuScriptTally(menu);
  return <String, Object?>{
    'name': name,
    'menu': menu.toJson(),
    'hebrew': tally.hebrew,
    'latin': tally.latin,
    'otherScript': tally.otherScript,
    'foodOnly': tally.foodOnly,
    'language': menuLanguageOf(menu).name,
    // #725: the dishes a bilingual menu sets aside from the engines.
    'withheld': servedPartOf(menu).withheld,
  };
}
