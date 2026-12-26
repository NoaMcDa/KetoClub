/// The heuristic (rules) classifier's vocabulary matcher
/// (`vocabulary_spec.md`; architecture.md §6.2).
///
/// [ClassificationRules.match] is the entire fallback engine: no HTTP,
/// on-device, in milliseconds. It runs the bilingual vocabulary in
/// `constants.dart` over one dish's text and returns what it found.
library;

import 'package:flutter/foundation.dart';
import 'package:ketoclub/models/menu.dart';
import 'package:ketoclub/utils/constants.dart';
import 'package:ketoclub/utils/text_normaliser.dart';

/// A compiled non-keto-base trigger: its dictionary key (for guard and
/// label lookups) and the pattern that finds it in normalised text.
typedef _CompiledBase = ({String key, RegExp pattern});

/// A compiled carb-modifier trigger: its dictionary key (for guard and
/// suppression lookups), its pattern, and its waiter sentence.
typedef _CompiledModifier = ({String key, RegExp pattern, String sentence});

/// One surviving (unguarded) carb-modifier occurrence, in match order.
/// `end` is exclusive, so `start`..`end` is the matched span — which the
/// carb-only-dish rule blanks out to see what else a dish name says.
/// `hebrew` says which table the trigger came from, so its sentence can
/// be swapped for the counterpart's when the dish is in the other
/// language (issue #279).
typedef _Occurrence = ({
  int start,
  int end,
  String key,
  String sentence,
  bool hebrew,
});

/// Hebrew letters, including final forms — they are ordinary codepoints
/// inside this range, not appended ones (`vocabulary_spec.md` "regex
/// shape").
const String _heLetters = 'א-ת';

/// Grammatical prefix particles (ב/ה/ו/כ/ל/מ/ש) that may sit directly
/// before a Hebrew trigger with no space, e.g. `הפסטה`, `בפסטה`.
const String _hePrefixes = 'בהוכלמש';

/// The entries where the permissive prefix lookbehind is unsafe: folded
/// `חלה` also spells "began" (a common verb form), and `שמרים` with a מ
/// prefix is `משמרים` ("preservatives", as in "ללא חומרים משמרים"), and
/// `הפוך` collides with "to flip/reverse" (e.g. `להפוך`), and `חלבה`
/// with a מ prefix is `מחלבה` ("dairy", issue #273), so all of them are
/// compiled with no permissive prefix — see [hebrewTriggerPattern]'s
/// `allowPrefix`. `חלבה`'s two commonest particles (`וחלבה`, `בחלבה`)
/// are entries of their own, also prefix-free; `החלבה` deliberately is
/// not, so the golden exporter's ה-prefix probe still finds `חלבה`
/// prefix-free. `חלה`'s construct, plural and geresh forms are
/// prefix-free like it (issue #694): with a particle, `מחלת`, `מחלות` and
/// `החלת` are "disease of", "diseases" and "applying". Applied to both
/// [_compileBasesHe] and [_compileCarbHe].
const Set<String> _noPrefixHebrewTriggers = <String>{
  'חלה',
  'חלת',
  'חלות',
  "חלה'ס",
  'שמרים',
  'הפוך',
  'חלבה',
  'וחלבה',
  'בחלבה',
  // Issue #926: the particle is a part of the trigger.
  'בתפוזים',
  'ברימונים',
  'במיסו',
  'בסויה',
  'ותפוחים',
};

/// Builds a Hebrew trigger pattern for one already-normalised trigger.
///
/// Public so `utils/dish_kind.dart` (D21) matches category headings and
/// dish names with the same boundary rule as the classifier; there is one
/// Hebrew word-boundary in this codebase. Permissive on the left when
/// [allowPrefix] is true (ב/ה/ו/כ/ל/מ/ש are grammatical particles, so
/// `הפסטה` and `בפסטה` must match), strict on the right always (a suffix
/// means a different word, so folded `לחמ` must not match inside
/// `לחמנייה`).
///
/// [allowInflection] appends an optional Hebrew plural/construct suffix.
/// It is safe only on consonant-final stems and is not turned on by any
/// entry in `constants.dart` today, because every inflected form that
/// vocabulary needs is already its own explicit dictionary key; the
/// parameter exists so a future trigger can opt in without changing this
/// function's shape.
///
/// **Dart's `\b` is ASCII-only** — `RegExp(r'\bפסטה\b')` matches nothing
/// at all, with or without `unicode: true`, because a Hebrew letter is a
/// non-word character to the regex engine, so no `\b` boundary ever
/// exists beside one. This function's lookaround, built on the Hebrew
/// letter range directly, is the fix.
RegExp hebrewTriggerPattern(
  String normalisedTrigger, {
  bool allowInflection = false,
  bool allowPrefix = true,
}) {
  final prefix = allowPrefix ? '[$_hePrefixes]{0,2}' : '';
  final inflection = allowInflection ? '(?:ימ|ות|יות|י|ית)?' : '';
  return RegExp(
    '(?<![$_heLetters])$prefix'
    '${RegExp.escape(normalisedTrigger)}$inflection'
    '(?![$_heLetters])',
  );
}

/// Builds a Latin trigger pattern with a plain, case-insensitive word
/// boundary, for one already-normalised trigger. Never loosened to a
/// substring match: `toasted almonds` and `Sacramento tomato salad` would
/// turn red if it were. Public for the same reason as
/// [hebrewTriggerPattern].
///
/// [allowPlural] accepts a regular English plural, an `s` or `es` right
/// after the trigger and before the boundary, so `dumpling` also finds
/// "dumplings" and `blintz` "blintzes" (issue #274). Only the keto
/// engine's non-keto bases turn it on; every other caller keeps the
/// exact word.
RegExp latinTriggerPattern(
  String normalisedTrigger, {
  bool allowPlural = false,
}) => RegExp(
  '\\b${RegExp.escape(normalisedTrigger)}${allowPlural ? '(?:e?s)?' : ''}'
  r'\b',
  caseSensitive: false,
);

/// Compiles [nonKetoBasesEn], normalising each key at compile time so a
/// human-readable, correctly-spelled `constants.dart` still matches
/// normalised dish text. Each base also matches its regular `s`/`es`
/// plural (issue #274) under its own key, so the singular's guard and
/// label apply to "dumplings" and "zucchini noodles" alike.
List<_CompiledBase> _compileBasesEn() => nonKetoBasesEn
    .map(
      (key) => (
        key: key,
        pattern: latinTriggerPattern(
          TextNormaliser.normalise(key),
          allowPlural: true,
        ),
      ),
    )
    .toList(growable: false);

/// Compiles [nonKetoBasesHe], same rule as [_compileBasesEn].
List<_CompiledBase> _compileBasesHe() => nonKetoBasesHe
    .map(
      (key) => (
        key: key,
        pattern: hebrewTriggerPattern(
          TextNormaliser.normalise(key),
          allowPrefix: !_noPrefixHebrewTriggers.contains(key),
        ),
      ),
    )
    .toList(growable: false);

/// Compiles [carbModifiersEn], same rule as [_compileBasesEn].
List<_CompiledModifier> _compileCarbEn() => carbModifiersEn.entries
    .map(
      (entry) => (
        key: entry.key,
        pattern: latinTriggerPattern(TextNormaliser.normalise(entry.key)),
        sentence: entry.value,
      ),
    )
    .toList(growable: false);

/// Compiles [carbModifiersHe], same rule as [_compileBasesHe]: entries
/// in [_noPrefixHebrewTriggers] disable the permissive prefix.
List<_CompiledModifier> _compileCarbHe() => carbModifiersHe.entries
    .map(
      (entry) => (
        key: entry.key,
        pattern: hebrewTriggerPattern(
          TextNormaliser.normalise(entry.key),
          allowPrefix: !_noPrefixHebrewTriggers.contains(entry.key),
        ),
        sentence: entry.value,
      ),
    )
    .toList(growable: false);

/// Compiles a dietary-rule trigger list (issue #56) in English, same
/// rule as [_compileBasesEn]. Reuses [_CompiledBase]: a dietary trigger
/// is, like a base, a key plus a pattern, with no sentence of its own —
/// the rule's one sentence is chosen by the dish's language instead.
List<_CompiledBase> _compileDietaryEn(List<String> triggers) => triggers
    .map(
      (key) => (
        key: key,
        pattern: latinTriggerPattern(TextNormaliser.normalise(key)),
      ),
    )
    .toList(growable: false);

/// Compiles a dietary-rule trigger list (issue #56) in Hebrew, through
/// [hebrewTriggerPattern]'s unicode lookaround — never `\b`.
List<_CompiledBase> _compileDietaryHe(List<String> triggers) => triggers
    .map(
      (key) => (
        key: key,
        pattern: hebrewTriggerPattern(TextNormaliser.normalise(key)),
      ),
    )
    .toList(growable: false);

/// Compiled once, on first use of this library (Dart top-level `final`
/// fields initialise lazily).
final List<_CompiledBase> _baseEn = _compileBasesEn();

/// See [_baseEn].
final List<_CompiledBase> _baseHe = _compileBasesHe();

/// See [_baseEn]; the dough words alone ([doughBasesEn]), for telling a
/// choice-of-dough option group from any other.
final List<_CompiledBase> _doughEn = _compileDietaryEn(doughBasesEn);

/// See [_doughEn].
final List<_CompiledBase> _doughHe = _compileDietaryHe(doughBasesHe);

/// See [_baseEn]; the other bases a choice-of-base option group can name
/// (issue #473), with the regular English plural like every base.
final List<_CompiledBase> _choiceBaseEn = choiceBasesEn
    .map(
      (key) => (
        key: key,
        pattern: latinTriggerPattern(
          TextNormaliser.normalise(key),
          allowPlural: true,
        ),
      ),
    )
    .toList(growable: false);

/// See [_choiceBaseEn].
final List<_CompiledBase> _choiceBaseHe = _compileDietaryHe(choiceBasesHe);

/// See [_baseEn]; the choice words that make a group named after a
/// [choiceBasesEn] word a choice of base (issue #473).
final List<_CompiledBase> _choiceWords = <_CompiledBase>[
  ..._compileDietaryEn(choiceGroupWordsEn),
  ..._compileDietaryHe(choiceGroupWordsHe),
];

/// See [_baseEn].
final List<_CompiledModifier> _carbEn = _compileCarbEn();

/// See [_baseEn].
final List<_CompiledModifier> _carbHe = _compileCarbHe();

/// See [_baseEn]; the seed-oil rule's triggers (issue #56).
final List<_CompiledBase> _seedOilEn = _compileDietaryEn(seedOilTriggersEn);

/// See [_seedOilEn].
final List<_CompiledBase> _seedOilHe = _compileDietaryHe(seedOilTriggersHe);

/// See [_baseEn]; the dairy-free rule's triggers (issue #56).
final List<_CompiledBase> _dairyEn = _compileDietaryEn(dairyTriggersEn);

/// See [_dairyEn].
final List<_CompiledBase> _dairyHe = _compileDietaryHe(dairyTriggersHe);

/// See [_baseEn]; the carnivore rule's plant triggers (issue #56).
final List<_CompiledBase> _plantEn = _compileDietaryEn(plantTriggersEn);

/// See [_plantEn].
final List<_CompiledBase> _plantHe = _compileDietaryHe(plantTriggersHe);

/// See [_baseEn]; the filling words the carb-only rule defers to (issue
/// #191).
final List<_CompiledBase> _fillingProteinEn = _compileDietaryEn(
  fillingProteinTriggersEn,
);

/// See [_fillingProteinEn].
final List<_CompiledBase> _fillingProteinHe = _compileDietaryHe(
  fillingProteinTriggersHe,
);

/// See [_baseEn]; the food no other list names ([knownFoodWordsEn], D91).
final List<_CompiledBase> _knownFoodEn = _compileDietaryEn(knownFoodWordsEn);

/// See [_knownFoodEn].
final List<_CompiledBase> _knownFoodHe = _compileDietaryHe(knownFoodWordsHe);

/// Every carb-only qualifier word, both languages, normalised once
/// (issue #191) — the set [ClassificationRules.carbOnlyBase] tests a dish
/// name's leftover words against. The toppings ([carbOnlyToppingsEn],
/// [carbOnlyToppingsHe]) qualify too (issue #273).
final Set<String> _carbOnlyQualifiers = <String>{
  for (final word in carbOnlyQualifiersEn) TextNormaliser.normalise(word),
  for (final word in carbOnlyQualifiersHe) TextNormaliser.normalise(word),
  for (final word in carbOnlyToppingsEn) TextNormaliser.normalise(word),
  for (final word in carbOnlyToppingsHe) TextNormaliser.normalise(word),
};

/// See [_baseEn]; the toppings [ClassificationRules.describesFilling]
/// blanks out before it looks for a filling (issue #273), English then
/// Hebrew, in list order.
final List<_CompiledBase> _toppings = <_CompiledBase>[
  ..._compileDietaryEn(carbOnlyToppingsEn),
  ..._compileDietaryHe(carbOnlyToppingsHe),
];

/// No dietary rule but dairy has guards; the seed-oil and plant tables
/// scan against this empty map.
const Map<String, GuardWords> _noGuards = <String, GuardWords>{};

/// The words in [windowWords], padded with spaces, joined into a single
/// string — matched against each of [phrases] (already normalised) with
/// space-padding of its own, so a multi-word guard phrase (`low carb`)
/// only matches when it is literally adjacent within the window, while a
/// single-word guard (`keto`) matches either window slot.
bool _windowContainsAnyPhrase(List<String> windowWords, List<String> phrases) {
  if (windowWords.isEmpty || phrases.isEmpty) return false;
  final windowText = ' ${windowWords.join(' ')} ';
  for (final phrase in phrases) {
    if (windowText.contains(' ${TextNormaliser.normalise(phrase)} ')) {
      return true;
    }
  }
  return false;
}

/// True when a rescuing word from [guard] sits within two words of the
/// match spanning [start]-[end] in [haystack] (D-V1): `guard.before` in
/// the up-to-two words immediately preceding it, `guard.after` in the
/// up-to-two words immediately following it.
bool _isGuarded(String haystack, int start, int end, GuardWords? guard) {
  if (guard == null) return false;
  if (guard.before.isNotEmpty) {
    final beforeText = haystack.substring(0, start).trimRight();
    if (beforeText.isNotEmpty) {
      final words = beforeText.split(' ');
      final window = words.length <= 2
          ? words
          : words.sublist(words.length - 2);
      if (_windowContainsAnyPhrase(window, guard.before)) return true;
    }
  }
  if (guard.after.isNotEmpty) {
    final afterText = haystack.substring(end).trimLeft();
    if (afterText.isNotEmpty) {
      final words = afterText.split(' ');
      final window = words.length <= 2 ? words : words.sublist(0, 2);
      if (_windowContainsAnyPhrase(window, guard.after)) return true;
    }
  }
  return false;
}

/// True when the normalised dish [name] contains, as whole words, one of
/// the keto-substitute phrases [ketoSubstituteNameWordsEn] or
/// [ketoSubstituteNameWordsHe] list for [key] (issue #273): the guard
/// that reaches past the two-word window, across the whole name.
bool _isNameGuarded(String name, String key) {
  final phrases =
      ketoSubstituteNameWordsEn[key] ?? ketoSubstituteNameWordsHe[key];
  if (phrases == null || name.isEmpty) return false;
  return _windowContainsAnyPhrase(<String>[name], phrases);
}

/// Whether the match of [key] spanning [start]-[end] in [haystack] is
/// cancelled: by its two-word-window guard in [guards] (D-V1), or by a
/// keto substitute named anywhere in the dish [name] (issue #273).
bool _isCancelled(
  String haystack,
  String name,
  int start,
  int end,
  String key,
  Map<String, GuardWords> guards,
) => _isGuarded(haystack, start, end, guards[key]) || _isNameGuarded(name, key);

/// The earliest-occurring, unguarded non-keto-base match in [haystack]
/// across both language tables, or null when none survives. [name] is
/// the normalised dish name the name-wide substitute guard reads.
///
/// "Earliest-occurring" (smallest match-start offset) is this file's own
/// tie-break for when more than one base matches one dish — the spec
/// does not name one, since [RuleMatch.baseLabel] holds a single label.
({int start, String label})? _firstUnguardedBaseMatch(
  String haystack, {
  required String name,
}) {
  ({int start, String label})? best;
  void scan(
    List<_CompiledBase> table,
    Map<String, GuardWords> guards,
    Map<String, String> labels,
  ) {
    for (final entry in table) {
      for (final match in entry.pattern.allMatches(haystack)) {
        if (_isCancelled(
          haystack,
          name,
          match.start,
          match.end,
          entry.key,
          guards,
        )) {
          continue;
        }
        final current = best;
        if (current == null || match.start < current.start) {
          best = (start: match.start, label: labels[entry.key] ?? entry.key);
        }
      }
    }
  }

  scan(_baseEn, ketoQualifierGuardsEn, nonKetoBaseLabelsEn);
  scan(_baseHe, ketoQualifierGuardsHe, nonKetoBaseLabelsHe);
  return best;
}

/// The label of the first dough word ([doughBasesEn], [doughBasesHe])
/// that survives its guards in [haystack], English table first, or null
/// when [haystack] names no dough or only a rescued one ("בצק כרובית").
String? _unguardedDoughLabel(String haystack) {
  String? scan(
    List<_CompiledBase> table,
    Map<String, GuardWords> guards,
    Map<String, String> labels,
  ) {
    for (final entry in table) {
      for (final match in entry.pattern.allMatches(haystack)) {
        if (!_isGuarded(haystack, match.start, match.end, guards[entry.key])) {
          return labels[entry.key] ?? entry.key;
        }
      }
    }
    return null;
  }

  return scan(_doughEn, ketoQualifierGuardsEn, nonKetoBaseLabelsEn) ??
      scan(_doughHe, ketoQualifierGuardsHe, nonKetoBaseLabelsHe);
}

/// The label of the first [choiceBasesEn]/[choiceBasesHe] word that
/// survives its guards in an option group's normalised [name], English
/// table first, when the name also holds a choice word ("בחרו סוג
/// פסטה", "Choose your pasta"; issue #473); null otherwise.
String? _unguardedChoiceBaseLabel(String name) {
  if (!_choiceWords.any((word) => word.pattern.hasMatch(name))) return null;
  String? scan(
    List<_CompiledBase> table,
    Map<String, GuardWords> guards,
    Map<String, String> labels,
  ) {
    for (final entry in table) {
      for (final match in entry.pattern.allMatches(name)) {
        if (!_isGuarded(name, match.start, match.end, guards[entry.key])) {
          return labels[entry.key] ?? entry.key;
        }
      }
    }
    return null;
  }

  return scan(_choiceBaseEn, ketoQualifierGuardsEn, nonKetoBaseLabelsEn) ??
      scan(_choiceBaseHe, ketoQualifierGuardsHe, nonKetoBaseLabelsHe);
}

/// Whether a dough word in [haystack] is rescued by one of its guards: a
/// cauliflower, almond or keto dough is named there. A pasta or noodle
/// word rescued the same way ("פסטה קישואים", "zucchini noodles") counts
/// too (issue #473).
bool _namesRescuedDough(String haystack) {
  bool scan(List<_CompiledBase> table, Map<String, GuardWords> guards) {
    for (final entry in table) {
      for (final match in entry.pattern.allMatches(haystack)) {
        if (_isGuarded(haystack, match.start, match.end, guards[entry.key])) {
          return true;
        }
      }
    }
    return false;
  }

  return scan(_doughEn, ketoQualifierGuardsEn) ||
      scan(_doughHe, ketoQualifierGuardsHe) ||
      scan(_choiceBaseEn, ketoQualifierGuardsEn) ||
      scan(_choiceBaseHe, ketoQualifierGuardsHe);
}

/// Every choice-of-base option group of [dish], in option order: the
/// label of the dough word its **name** holds unguarded — or, beside a
/// choice word, the pasta or noodle word (issue #473) — and whether one
/// of its non-removal values offers a rescued base. Each value is read
/// after the group's name, so a guard word reaches the name's base word
/// too ("בחרו סוג בצק" with a bare "כרובית" among its values).
Iterable<({String label, bool offersRescued})> _doughChoices(Dish dish) sync* {
  for (final option in dish.options) {
    // An upsell is never what the dish is made of (issue #475).
    if (TextNormaliser.isAddOnOptionGroup(option.name)) continue;
    final name = TextNormaliser.normalise(option.name);
    final label = _unguardedDoughLabel(name) ?? _unguardedChoiceBaseLabel(name);
    if (label == null) continue;
    yield (
      label: label,
      offersRescued: option.values.any(
        (value) =>
            !TextNormaliser.isRemovalOptionValue(value) &&
            _namesRescuedDough('$name ${TextNormaliser.normalise(value)}'),
      ),
    );
  }
}

/// Whether any trigger in [tables] — each paired with its guard map —
/// survives its guards somewhere in [haystack] (issue #56).
bool _anyUnguardedMatch(
  String haystack,
  List<(List<_CompiledBase>, Map<String, GuardWords>)> tables,
) {
  for (final (table, guards) in tables) {
    for (final entry in table) {
      for (final match in entry.pattern.allMatches(haystack)) {
        if (!_isGuarded(haystack, match.start, match.end, guards[entry.key])) {
          return true;
        }
      }
    }
  }
  return false;
}

/// Every unguarded carb-modifier occurrence in [haystack], across both
/// language tables, in match-start order. [name] is the normalised dish
/// name, as for [_firstUnguardedBaseMatch].
List<_Occurrence> _unguardedModifierOccurrences(
  String haystack, {
  required String name,
}) {
  final occurrences = <_Occurrence>[];
  void scan(
    List<_CompiledModifier> table,
    Map<String, GuardWords> guards, {
    required bool hebrew,
  }) {
    for (final entry in table) {
      for (final match in entry.pattern.allMatches(haystack)) {
        if (_isCancelled(
          haystack,
          name,
          match.start,
          match.end,
          entry.key,
          guards,
        )) {
          continue;
        }
        occurrences.add((
          start: match.start,
          end: match.end,
          key: entry.key,
          sentence: entry.sentence,
          hebrew: hebrew,
        ));
      }
    }
  }

  scan(_carbEn, ketoQualifierGuardsEn, hebrew: false);
  scan(_carbHe, ketoQualifierGuardsHe, hebrew: true);
  occurrences.sort((a, b) => a.start.compareTo(b.start));
  return occurrences;
}

/// Applies [triggerSuppresses] to [occurrences] and returns the
/// deduplicated sentence list, in match-start order: the more specific
/// phrase's trigger wins, so `sweet potato` does not also emit the bare
/// `potato` sentence.
///
/// Every sentence is in the dish's language ([hebrew]), whichever table
/// its trigger came from (issue #279): a trigger from the other table
/// gives its counterpart's sentence ([carbModifierCounterpartsEn],
/// [carbModifierCounterpartsHe]), so "המבורגר BBQ" asks in Hebrew.
List<String> _sentencesAfterSuppression(
  List<_Occurrence> occurrences, {
  required bool hebrew,
}) {
  final firedKeys = occurrences.map((occurrence) => occurrence.key).toSet();
  final suppressedKeys = <String>{};
  for (final key in firedKeys) {
    final victims = triggerSuppresses[key];
    if (victims != null) suppressedKeys.addAll(victims);
  }

  final sentences = <String>{};
  for (final occurrence in occurrences) {
    if (suppressedKeys.contains(occurrence.key)) continue;
    sentences.add(_sentenceIn(occurrence, hebrew: hebrew));
  }
  return sentences.toList(growable: false);
}

/// [occurrence]'s waiter sentence in Hebrew when [hebrew], else English:
/// its own sentence when its trigger is in that language's table,
/// otherwise its counterpart's. A trigger with no counterpart keeps its
/// own sentence; a test pins that none is missing.
String _sentenceIn(_Occurrence occurrence, {required bool hebrew}) {
  if (occurrence.hebrew == hebrew) return occurrence.sentence;
  final translated = hebrew
      ? carbModifiersHe[carbModifierCounterpartsEn[occurrence.key]]
      : carbModifiersEn[carbModifierCounterpartsHe[occurrence.key]];
  return translated ?? occurrence.sentence;
}

/// What the rule vocabulary found in one dish's text.
@immutable
final class RuleMatch {
  /// Creates a match result. [baseLabel] must be non-null exactly when
  /// [isNonKeto] is true.
  const new({
    required this.isNonKeto,
    required this.instructions,
    this.baseLabel,
  });

  /// True when a non-keto base matched, which makes the dish red.
  final bool isNonKeto;

  /// Display label of the matched base, for rendering `{base}` in
  /// [redWhyEn]/[redWhyHe]. Non-null iff [isNonKeto]. Always the clean,
  /// unfolded (correctly-spelled) form — this string is read aloud.
  final String? baseLabel;

  /// Deduplicated waiter sentences, in the language of the dish text.
  /// Empty when [isNonKeto] or when nothing matched.
  final List<String> instructions;

  @override
  bool operator ==(Object other) =>
      other is RuleMatch &&
      other.isNonKeto == isNonKeto &&
      other.baseLabel == baseLabel &&
      _listEquals(other.instructions, instructions);

  @override
  int get hashCode =>
      Object.hash(isNonKeto, baseLabel, Object.hashAll(instructions));

  @override
  String toString() => isNonKeto
      ? 'RuleMatch(nonKeto: $baseLabel)'
      : 'RuleMatch(modifiers: $instructions)';
}

/// Element-wise list equality. Not shared with other files in this
/// package: each keeps its own copy so it stays self-contained
/// (architecture.md §18.2).
bool _listEquals<T>(List<T> a, List<T> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

/// Runs the bilingual heuristic vocabulary over one dish's text
/// (`vocabulary_spec.md`; architecture.md §6.2).
abstract final class ClassificationRules {
  /// Runs both the English and Hebrew vocabularies over [rawText]
  /// unconditionally — Israeli menus mix scripts. Never throws.
  ///
  /// Order: keto-substitute guards (D-V1) cancel matches first; then a
  /// surviving non-keto base makes the dish red with no instructions;
  /// then carb-modifier matches (after suppression, §"triggerSuppresses")
  /// make it yellow with their deduplicated sentences. The whole of
  /// [rawText] is read as the dish name for the name-wide substitute
  /// guard (issue #273).
  static RuleMatch match(String rawText) {
    final haystack = TextNormaliser.normalise(rawText);

    final base = _firstUnguardedBaseMatch(haystack, name: haystack);
    if (base != null) {
      return RuleMatch(
        isNonKeto: true,
        baseLabel: base.label,
        instructions: const <String>[],
      );
    }

    final occurrences = _unguardedModifierOccurrences(haystack, name: haystack);
    return RuleMatch(
      isNonKeto: false,
      instructions: _sentencesAfterSuppression(
        occurrences,
        hebrew: TextNormaliser.containsHebrew(haystack),
      ),
    );
  }

  /// Runs the vocabulary over one whole [dish] rather than a flat string
  /// (issues #191, #192), in this order:
  ///
  /// 1. A name that is nothing but a starch or a bread ([carbOnlyBase])
  ///    is red — "פיתה רגילה", "Portion of fries" — unless the description
  ///    or an option names a filling ([describesFilling]): D-V3's "serve
  ///    it without the pita" cannot be followed when the pita is the dish,
  ///    but "לאפה" filled with shawarma is exactly the dish D-V3 means. A
  ///    starch that is not a bread ([carbOnlyBreadTriggers]) is rescued
  ///    only by a protein (issue #276): "Rice" with "basmati rice with
  ///    herbs", or "פירה" with butter and cream, is still the starch.
  /// 2. A non-keto base is matched on [TextNormaliser.dishCoreText] —
  ///    the name and description only. Option text can make a dish
  ///    yellow, never red: an option group named after a red base is
  ///    something the dish can be ordered *as*, not what it is.
  /// 3. The one exception: a choice of dough ([doughChoiceBase]). An
  ///    option group named "בחרו סוג בצק" does not offer dough beside
  ///    something else, it asks which dough the dish is made of, so the
  ///    dish is red — a pizza listed by its toppings alone. "בחרו סוג
  ///    פסטה" is the same for a pasta listed by its sauce (issue #473).
  /// 4. Carb modifiers are matched on [TextNormaliser.dishRulesText],
  ///    which keeps a "choice of side" value and drops removal values
  ///    ("ללא אלף האיים"), so a burger is not told to swap a dressing it
  ///    only ever had the option to leave off.
  ///
  /// Steps 2 and 4, and the option scan, also apply the name-wide
  /// substitute guard (issue #273) with the dish's own name: "Pizza with
  /// cauliflower crust" is not red, and a name with `keto` in it rescues
  /// the description's `rice` too.
  ///
  /// [match] stays for callers with only a string; the heuristic
  /// classifier uses this. Never throws.
  ///
  /// Every instruction is in [isHebrewDish]'s language, whichever table
  /// its trigger came from (issue #279).
  static RuleMatch matchDish(Dish dish) {
    final carbOnly = carbOnlyBase(dish.name);
    if (carbOnly != null &&
        !(carbOnlyBreadTriggers.contains(carbOnly)
            ? describesFilling(dish)
            : _describesProtein(dish))) {
      return RuleMatch(
        isNonKeto: true,
        baseLabel: carbOnly,
        instructions: const <String>[],
      );
    }

    final name = TextNormaliser.normalise(dish.name);
    final base = _firstUnguardedBaseMatch(
      TextNormaliser.dishCoreText(dish),
      name: name,
    );
    if (base != null) {
      return RuleMatch(
        isNonKeto: true,
        baseLabel: base.label,
        instructions: const <String>[],
      );
    }

    final dough = doughChoiceBase(dish);
    if (dough != null) {
      return RuleMatch(
        isNonKeto: true,
        baseLabel: dough,
        instructions: const <String>[],
      );
    }

    final occurrences = _unguardedModifierOccurrences(
      TextNormaliser.dishRulesText(dish),
      name: name,
    );
    final hebrew = isHebrewDish(dish);
    final sentences = _sentencesAfterSuppression(occurrences, hebrew: hebrew);

    // A red base offered only as an option ("Choice of side: pasta or
    // salad") is something to steer around, not a reason to skip the
    // dish: yellow, with the ask to pick the other option, first. A
    // choice of dough that reaches this line offers a rescued one, and is
    // steered around the same way even when the joined option text reads
    // as guarded ("בחרו סוג בצק" + "קלאסי" + "כרובית").
    final optionBase =
        _firstUnguardedBaseMatch(
          TextNormaliser.dishOptionRulesText(dish),
          name: name,
        )?.label ??
        _doughChoices(dish).firstOrNull?.label;
    if (optionBase != null) {
      final template = hebrew
          ? optionBaseModificationHe
          : optionBaseModificationEn;
      return RuleMatch(
        isNonKeto: false,
        instructions: <String>[
          template.replaceAll('{base}', optionBase),
          ...sentences,
        ],
      );
    }

    return RuleMatch(isNonKeto: false, instructions: sentences);
  }

  /// Whether [dish]'s waiter script and `why` are written in Hebrew: the
  /// language of its name and description, or of its options when it has
  /// no name or description text of its own (issue #279). The script is
  /// read aloud in that restaurant, so the dish's text decides it, never
  /// the UI locale (architecture.md §12): "Pasta" with Hebrew option
  /// labels is an English dish.
  static bool isHebrewDish(Dish dish) {
    final core = TextNormaliser.dishCoreText(dish);
    return TextNormaliser.containsHebrew(
      core.isEmpty ? TextNormaliser.dishRulesText(dish) : core,
    );
  }

  /// The dough [dish] is built on, when one of its option groups is a
  /// choice of dough: the group's **name** holds an unguarded dough word
  /// ([doughBasesEn], [doughBasesHe]) — "בחרו סוג בצק - MIX", "בצק -
  /// אישית", "Choose your dough" — or a pasta or noodle word beside a
  /// choice word ([choiceBasesEn], [choiceGroupWordsEn]; issue #473) —
  /// "בחרו סוג פסטה". Null for every other dish.
  ///
  /// This is how a pizzeria's menu on Wolt says "pizza" when the name is
  /// a topping mix and the description lists toppings: fourteen dishes on
  /// one real Domino's menu were green without it. Only the group's name
  /// is read, never its values, so a dough stick offered as an add-on
  /// ("תרצו משהו נוסף?" → "מקלות בצק") stays the yellow that issue #192
  /// gave it.
  ///
  /// A group that offers a rescued dough among its values — "בצק
  /// כרובית", or a bare "כרובית" under "בחרו סוג בצק" — is not a red:
  /// the dish can be ordered keto, and [matchDish] goes on to make it a
  /// yellow that asks for the other option. A dish with several dough
  /// groups (a two-pizza deal) is red as soon as one of them offers no
  /// rescued dough.
  static String? doughChoiceBase(Dish dish) {
    for (final choice in _doughChoices(dish)) {
      if (!choice.offersRescued) return choice.label;
    }
    return null;
  }

  /// Whether [dish]'s description or non-removal option values name a
  /// filling — a protein ([fillingProteinTriggersEn]/`He`), a plant
  /// ([mentionsPlant]) or dairy ([mentionsDairy]) — so a dish named only
  /// by its bread ("לאפה", "Pita") is a filled one and D-V3's yellow
  /// applies, not the carb-only red (issue #191). The name is never
  /// consulted: [carbOnlyBase] already established it names only a carb.
  static bool describesFilling(Dish dish) {
    final text = _fillingText(dish);
    if (text.isEmpty) return false;
    return mentionsPlant(text) ||
        mentionsDairy(text) ||
        _anyUnguardedMatch(text, [
          (_fillingProteinEn, _noGuards),
          (_fillingProteinHe, _noGuards),
        ]);
  }

  /// Whether [dish]'s filling text names a protein — the one filling that
  /// turns a starch named alone into a dish that comes with it (issue
  /// #276): "Rice bowl" with chicken is a D-V3 yellow, "Rice" with herbs
  /// is rice.
  static bool _describesProtein(Dish dish) {
    final text = _fillingText(dish);
    if (text.isEmpty) return false;
    return _anyUnguardedMatch(text, [
      (_fillingProteinEn, _noGuards),
      (_fillingProteinHe, _noGuards),
    ]);
  }

  /// [dish]'s description and non-removal option values outside upsell
  /// groups (issue #475), normalised and joined, with every topping
  /// replaced by a space: a topping named
  /// again ("tossed in truffle oil and parmesan") is not a filling (issue
  /// #273). What [describesFilling] and [_describesProtein] read.
  static String _fillingText(Dish dish) {
    final parts = <String>[TextNormaliser.normalise(dish.description)];
    for (final option in dish.options) {
      if (TextNormaliser.isAddOnOptionGroup(option.name)) continue;
      for (final value in option.values) {
        if (TextNormaliser.isRemovalOptionValue(value)) continue;
        parts.add(TextNormaliser.normalise(value));
      }
    }
    var text = parts.where((part) => part.isNotEmpty).join(' ');
    if (text.isEmpty) return text;
    for (final topping in _toppings) {
      text = text.replaceAll(topping.pattern, ' ');
    }
    return text;
  }

  /// The carb-modifier trigger a dish [name] consists of, when the name
  /// is nothing but unguarded carb-modifier triggers and the portion or
  /// qualifier words in [carbOnlyQualifiersEn]/[carbOnlyQualifiersHe]
  /// (issue #191): "Plain pita", "Sourdough bun", "Large bag of chips",
  /// "מגש צ'יפס", "לחמניה ללא גלוטן". Null for every other name, including
  /// one with no carb trigger at all and one that names anything else
  /// ("Chicken with pita", "שווארמה בפיתה" — those stay D-V3 yellows).
  ///
  /// The label returned is the earliest (at a tie, longest) trigger's own
  /// dictionary key, through [carbOnlyBaseLabels] for the forms that do
  /// not read well alone. Only the **name** is consulted here; [matchDish]
  /// separately asks [describesFilling] whether the description or options
  /// name a filling, in which case the name is a carrier, not the dish.
  static String? carbOnlyBase(String name) {
    final haystack = TextNormaliser.normalise(name);
    if (haystack.isEmpty) return null;
    final occurrences = _unguardedModifierOccurrences(haystack, name: haystack);
    if (occurrences.isEmpty) return null;
    // Only a starch or a bread can be the whole dish; a sauce, a dressing
    // or a root vegetable in the name means this rule does not apply, and
    // neither does a bread-carried dish (burger, sandwich, wrap, toast).
    for (final occurrence in occurrences) {
      if (!carbOnlyEligibleTriggers.contains(occurrence.key)) return null;
    }

    final units = haystack.codeUnits.toList(growable: false);
    const space = 0x20;
    for (final occurrence in occurrences) {
      for (var i = occurrence.start; i < occurrence.end; i++) {
        units[i] = space;
      }
    }
    final remainder = String.fromCharCodes(units)
        .split(' ')
        .where((word) => word.isNotEmpty);
    for (final word in remainder) {
      if (!_isCarbOnlyQualifier(word)) return null;
    }

    // Label: the earliest trigger, and at a tie the longest — "פירה תפוחי
    // אדמה" is labelled by the whole phrase, not the bare "פירה".
    var best = occurrences.first;
    for (final occurrence in occurrences) {
      if (occurrence.start < best.start ||
          (occurrence.start == best.start && occurrence.end > best.end)) {
        best = occurrence;
      }
    }
    return carbOnlyBaseLabels[best.key] ?? best.key;
  }

  /// Whether a leftover [word] of a dish name is a carb-only qualifier,
  /// as written or with a leading ה/ו particle stripped ("הבית", "ורגילה").
  static bool _isCarbOnlyQualifier(String word) {
    if (_carbOnlyQualifiers.contains(word)) return true;
    if (word.length > 1 && (word.startsWith('ה') || word.startsWith('ו'))) {
      return _carbOnlyQualifiers.contains(word.substring(1));
    }
    return false;
  }

  /// Whether the vocabulary knows what [dish] is (D91): its name or
  /// description holds a protein, dairy, plant or other known food word
  /// ([knownFoodWordsEn]), or a carb word that a keto substitute cancelled
  /// ("Keto bread"). When it holds none, finding nothing against the dish
  /// says nothing about it, and it must not be called "order as it is".
  /// Never throws.
  static bool recognises(Dish dish) {
    final text = TextNormaliser.dishCoreText(dish);
    return mentionsPlant(text) ||
        mentionsDairy(text) ||
        _anyUnguardedMatch(text, [
          (_fillingProteinEn, _noGuards),
          (_fillingProteinHe, _noGuards),
          (_knownFoodEn, _noGuards),
          (_knownFoodHe, _noGuards),
          (_baseEn, _noGuards),
          (_baseHe, _noGuards),
        ]) ||
        _carbEn.any((entry) => entry.pattern.hasMatch(text)) ||
        _carbHe.any((entry) => entry.pattern.hasMatch(text));
  }

  /// Whether [rawText] names frying or an industrial seed oil
  /// ([seedOilTriggersEn], [seedOilTriggersHe]) — the "Strict seed-oil
  /// free" rule (issue #56). Both languages, unconditionally, like
  /// [match]. Never throws.
  static bool mentionsSeedOil(String rawText) => _anyUnguardedMatch(
    TextNormaliser.normalise(rawText),
    [(_seedOilEn, _noGuards), (_seedOilHe, _noGuards)],
  );

  /// Whether [rawText] names a dairy ingredient ([dairyTriggersEn],
  /// [dairyTriggersHe]) that no plant word beside it rescues
  /// ([dairyGuardsEn], [dairyGuardsHe]: `coconut cream`, `חלב שקדים`) —
  /// the "Dairy-free keto" rule (issue #56). Never throws.
  static bool mentionsDairy(String rawText) => _anyUnguardedMatch(
    TextNormaliser.normalise(rawText),
    [(_dairyEn, dairyGuardsEn), (_dairyHe, dairyGuardsHe)],
  );

  /// Whether [rawText] names a vegetable, salad, fruit, legume or other
  /// plant ([plantTriggersEn], [plantTriggersHe]) — the "Carnivore only"
  /// rule (issue #56). Never throws.
  static bool mentionsPlant(String rawText) => _anyUnguardedMatch(
    TextNormaliser.normalise(rawText),
    [(_plantEn, _noGuards), (_plantHe, _noGuards)],
  );
}
