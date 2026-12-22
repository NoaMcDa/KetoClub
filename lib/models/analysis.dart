import 'package:flutter/foundation.dart';
import 'package:ketoclub/models/failures.dart';
import 'package:ketoclub/models/menu.dart';

/// Element-wise list equality, used by every `==` in this file.
///
/// Not shared with other model files: each keeps its own copy so it stays
/// self-contained (architecture.md §18.2).
bool _listEquals<T>(List<T> a, List<T> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

/// [_listEquals] for lists that may be absent.
bool _nullableListEquals<T>(List<T>? a, List<T>? b) {
  if (a == null || b == null) return a == b;
  return _listEquals(a, b);
}

/// [json] as a list of strings, or null when it is not a list or any entry
/// is not a string (a Keton `facts` or `flags` value, issue #514).
List<String>? _tryStringList(Object? json) {
  if (json is! List<Object?>) return null;
  final strings = <String>[];
  for (final entry in json) {
    if (entry is! String) return null;
    strings.add(entry);
  }
  return List<String>.unmodifiable(strings);
}

/// [json] as a map of non-empty strings by non-empty key, or null when it
/// is not one or is empty (an `AnalysedDish.whyByLanguage`, issue #601):
/// read tolerantly, like the Keton fields, so a malformed map never costs
/// the dish.
Map<String, String>? _tryReasonMap(Object? json) {
  if (json is! Map<Object?, Object?> || json.isEmpty) return null;
  final reasons = <String, String>{};
  for (final MapEntry(:key, :value) in json.entries) {
    if (key is! String || key.isEmpty) return null;
    if (value is! String || value.isEmpty) return null;
    reasons[key] = value;
  }
  return Map<String, String>.unmodifiable(reasons);
}

/// Whether [a] and [b] hold the same entries, either may be absent.
bool _nullableMapEquals(Map<String, String>? a, Map<String, String>? b) {
  if (a == null || b == null) return a == b;
  if (a.length != b.length) return false;
  for (final MapEntry(:key, :value) in a.entries) {
    if (b[key] != value) return false;
  }
  return true;
}

/// The reason whose `name` equals [wire], or null when none does.
///
/// Matches by string, never by ordinal, so reordering
/// [MenuAnalysisFailureReason] cannot silently re-map cached data. Lives
/// here, not in `failures.dart`, because that file declares no members
/// beyond the enum values themselves.
MenuAnalysisFailureReason? _tryParseFailureReason(String wire) {
  for (final reason in MenuAnalysisFailureReason.values) {
    if (reason.name == wire) return reason;
  }
  return null;
}

/// The numbered instructions of a waiter script, an
/// [AnalysedDish.modification] (architecture.md §6.3): split on `\n`, each
/// trimmed, blank ones dropped.
///
/// Either engine joins its lines with `\n`, so this is the one place a
/// script becomes lines: the waiter-script widget numbers them and
/// [AnalysedDish.hiddenCarbsBeyondScript] compares against them (issue
/// #584). A script with no newline yields one line, and a non-blank
/// script never yields none.
List<String> waiterScriptLines(String script) => script
    .split('\n')
    .map((line) => line.trim())
    .where((line) => line.isNotEmpty)
    .toList();

/// How certain the classifier is that a dish hides a non-keto ingredient.
///
/// Two levels only, matched to the wire values by name. The third state,
/// "none", is represented by an empty [AnalysedDish.hiddenCarbs] list.
enum HiddenCarbCertainty {
  /// A hidden ingredient is suspected (e.g. a house dressing may contain
  /// sugar), but cannot be confirmed without asking.
  suspected,

  /// A hidden ingredient is almost certainly present (e.g. teriyaki glaze
  /// almost always contains honey or mirin).
  likely;

  /// The certainty whose [name] equals [wire], or null when none does.
  static HiddenCarbCertainty? tryParse(String wire) {
    for (final c in HiddenCarbCertainty.values) {
      if (c.name == wire) return c;
    }
    return null;
  }
}

/// One hidden-carb flag on a dish: a suspected or confirmed non-keto
/// ingredient the dish name does not reveal, with a waiter question to
/// surface it (architecture.md §6.2, issue #213).
///
/// Immutable value type; round-trips through [toJson]/[tryFrom].
@immutable
final class HiddenCarb {
  /// Creates a flag for [source], with [certainty] and a [waiterQuestion]
  /// in the menu's language (architecture.md §12).
  const new({
    required this.source,
    required this.certainty,
    required this.waiterQuestion,
  });

  /// Reads a flag written by [toJson].
  ///
  /// Returns null for any shape mismatch and never throws: a missing or
  /// blank [source]/[waiterQuestion] or an unknown [certainty] produces
  /// null.
  static HiddenCarb? tryFrom(Map<String, Object?> json) {
    final rawSource = json['source'];
    final rawCertainty = json['certainty'];
    final rawQuestion = json['waiterQuestion'];
    if (rawSource is! String || rawSource.trim().isEmpty) return null;
    if (rawCertainty is! String) return null;
    final certainty = HiddenCarbCertainty.tryParse(rawCertainty);
    if (certainty == null) return null;
    if (rawQuestion is! String || rawQuestion.trim().isEmpty) return null;
    return HiddenCarb(
      source: rawSource,
      certainty: certainty,
      waiterQuestion: rawQuestion,
    );
  }

  /// A short description of the suspected ingredient (e.g. "house
  /// dressing", "teriyaki glaze"). Never empty.
  final String source;

  /// How confident the classifier is.
  final HiddenCarbCertainty certainty;

  /// A waiter-facing question in the menu's own language (architecture.md
  /// §12): e.g. "Is the dressing sugar-free?" Never empty.
  final String waiterQuestion;

  /// Writes a form [tryFrom] can read back.
  Map<String, Object?> toJson() => <String, Object?>{
    'source': source,
    'certainty': certainty.name,
    'waiterQuestion': waiterQuestion,
  };

  @override
  bool operator ==(Object other) =>
      other is HiddenCarb &&
      other.source == source &&
      other.certainty == certainty &&
      other.waiterQuestion == waiterQuestion;

  @override
  int get hashCode => Object.hash(source, certainty, waiterQuestion);

  @override
  String toString() => 'HiddenCarb($source, $certainty)';
}

/// How the classifier judged one dish (architecture.md §6.2).
enum DishVerdict {
  /// Keto-safe as printed; order with no changes.
  orderAsIs,

  /// Keto-safe once a component is swapped; see
  /// [AnalysedDish.modification].
  modifiable,

  /// Fundamentally high-carb; not worth ordering even with changes.
  nonKeto;

  /// The verdict whose [name] equals [wire], or null when none does.
  ///
  /// Matches by string, never by ordinal, so reordering this enum
  /// cannot silently re-map cached data.
  static DishVerdict? tryParse(String wire) {
    for (final verdict in DishVerdict.values) {
      if (verdict.name == wire) return verdict;
    }
    return null;
  }
}

/// Which verdicts a filtered menu view keeps (architecture.md §6.2, §6.6).
///
/// Issue #29 turns the menu screen's three verdict counters into the
/// filter itself: tapping one narrows to that single verdict, and tapping
/// the active one returns to [all]. [yellowOnly] and [redOnly] exist for
/// that — added rather than replacing anything, so a value already
/// persisted through `AppSettings` before this change (most users'
/// [greenAndYellow] default included) keeps decoding to the same filter
/// it always did; see the class's own `tryParse` doc for why decoding by
/// name rather than ordinal already made this safe. [greenAndYellow]
/// itself is unreachable from either screen's control now — no artboard
/// tile represents "green and yellow together" — but stays a real,
/// correctly-handled value rather than one this file quietly abandons.
enum MenuFilter {
  /// Only [DishVerdict.orderAsIs] dishes.
  greenOnly,

  /// [DishVerdict.orderAsIs] and [DishVerdict.modifiable] dishes. See the
  /// enum doc: no longer offered by either filter control, but still a
  /// valid, correctly-handled value.
  greenAndYellow,

  /// Every dish, including [DishVerdict.nonKeto]. The state every verdict
  /// counter tile returns to when tapped a second time.
  all,

  /// Only [DishVerdict.modifiable] dishes — the menu screen's "With
  /// changes" tile.
  yellowOnly,

  /// Only [DishVerdict.nonKeto] dishes — the menu screen's "Skip" tile.
  redOnly;

  /// The filter whose [name] equals [wire], or null when none does.
  ///
  /// Matches by string, never by ordinal, so reordering this enum
  /// cannot silently re-map cached data.
  static MenuFilter? tryParse(String wire) {
    for (final filter in MenuFilter.values) {
      if (filter.name == wire) return filter;
    }
    return null;
  }
}

/// One dish as either engine judged it (architecture.md §6.2).
@immutable
final class AnalysedDish {
  /// Creates a verdict for the dish named [name]. [modification] must be
  /// non-null exactly when [verdict] is [DishVerdict.modifiable].
  const new({
    required this.dishId,
    required this.name,
    required this.verdict,
    required this.why,
    this.whyByLanguage,
    this.modification,
    this.hiddenCarbs = const <HiddenCarb>[],
    this.ruleCode,
    this.facts,
    this.flags,
    this.confidence,
    this.unsure,
  });

  /// Reads a verdict written by [toJson].
  ///
  /// Returns null for any shape mismatch — including a
  /// [DishVerdict.modifiable] verdict with no [modification], or a
  /// non-modifiable verdict that carries one — and never throws. An
  /// absent or null `hiddenCarbs` reads as empty (a dish cached before
  /// issue #213 has none); a malformed entry in the list is dropped
  /// silently. A key this class does not know is ignored.
  ///
  /// The five Keton fields (issue #514) are read tolerantly: each is null
  /// when absent, and a malformed value (an empty `ruleCode`, a list with
  /// a non-string entry, a `confidence` that is not a finite number from 0
  /// to 1, an `unsure` that is not a bool) also reads as null while the
  /// dish is kept. So is [whyByLanguage] (issue #601): absent, empty, or
  /// holding a key or a value that is not a non-empty string, it reads as
  /// null.
  static AnalysedDish? tryFrom(Map<String, Object?> json) {
    final dishId = json['dishId'];
    final name = json['name'];
    final rawVerdict = json['verdict'];
    final why = json['why'];
    final rawModification = json['modification'];
    if (dishId is! String || dishId.isEmpty) return null;
    if (name is! String || name.isEmpty) return null;
    if (rawVerdict is! String) return null;
    final verdict = DishVerdict.tryParse(rawVerdict);
    if (verdict == null) return null;
    if (why is! String || why.isEmpty) return null;
    if (rawModification != null && rawModification is! String) return null;
    final modification = rawModification is String ? rawModification : null;
    final isModifiable = verdict == DishVerdict.modifiable;
    if (isModifiable && (modification == null || modification.isEmpty)) {
      return null;
    }
    if (!isModifiable && modification != null) return null;
    final rawHiddenCarbs = json['hiddenCarbs'];
    final hiddenCarbs = <HiddenCarb>[];
    if (rawHiddenCarbs is List<Object?>) {
      for (final rawEntry in rawHiddenCarbs) {
        if (rawEntry is Map<String, Object?>) {
          final entry = HiddenCarb.tryFrom(rawEntry);
          if (entry != null) hiddenCarbs.add(entry);
        }
      }
    }
    final rawRuleCode = json['ruleCode'];
    final rawConfidence = json['confidence'];
    final rawUnsure = json['unsure'];
    return AnalysedDish(
      dishId: dishId,
      name: name,
      verdict: verdict,
      why: why,
      whyByLanguage: _tryReasonMap(json['whyByLanguage']),
      modification: modification,
      hiddenCarbs: hiddenCarbs,
      ruleCode: rawRuleCode is String && rawRuleCode.isNotEmpty
          ? rawRuleCode
          : null,
      facts: _tryStringList(json['facts']),
      flags: _tryStringList(json['flags']),
      confidence:
          rawConfidence is num &&
              rawConfidence.isFinite &&
              rawConfidence >= 0 &&
              rawConfidence <= 1
          ? rawConfidence.toDouble()
          : null,
      unsure: rawUnsure is bool ? rawUnsure : null,
    );
  }

  /// Links back to the dish this verdict is about ([Dish.id] in the
  /// [Menu] it was analysed from).
  final String dishId;

  /// The dish name, exactly as printed on the menu.
  final String name;

  /// Whether the dish can be ordered as-is, modified, or skipped.
  final DishVerdict verdict;

  /// A short explanation of the verdict, in the menu's language (the
  /// dish's, by `ClassificationRules.isHebrewDish`). Never empty.
  ///
  /// What a user reads is [whyIn] the app's language (issue #601); this is
  /// the copy an older app build reads, and the one shown when
  /// [whyByLanguage] is absent.
  final String why;

  /// The same reason in each interface language, keyed by language code
  /// (`reasonLanguages`: "en", "he"; issue #601, architecture.md D41), or
  /// null for a verdict an engine wrote before it existed. Never empty
  /// when set, and no entry is empty. Callers must not mutate the map
  /// passed to the constructor.
  ///
  /// Both engines write every language for every dish, so the reason line
  /// follows the app's language, and changing it while a menu is open
  /// needs no new analysis. The waiter script ([modification]) has no
  /// such map: it is read aloud in the restaurant, in the menu's language
  /// (§12).
  final Map<String, String>? whyByLanguage;

  /// The reason for a user whose interface is in [languageCode] (issue
  /// #601): [whyByLanguage]'s entry for it, or [why] when there is none,
  /// as for an analysis cached before #601.
  String whyIn(String languageCode) => whyByLanguage?[languageCode] ?? why;

  /// The waiter script: what to ask to remove and swap.
  ///
  /// Non-null exactly when [verdict] is [DishVerdict.modifiable].
  final String? modification;

  /// Hidden-carb flags (issue #213, architecture.md §6.2): ingredients
  /// the dish name does not reveal, each with a waiter question. Empty
  /// when the engine found none, or when this is a rules-engine result.
  final List<HiddenCarb> hiddenCarbs;

  /// The code of the rule Keton's verdict came from (issue #514), or null
  /// for any other engine. Never empty.
  final String? ruleCode;

  /// The names of the facts Keton read in the dish (issue #514), or null
  /// for any other engine. Callers must not mutate the list passed to the
  /// constructor.
  final List<String>? facts;

  /// The names of the flags Keton raised on the dish (issue #514), or null
  /// for any other engine. Callers must not mutate the list passed to the
  /// constructor.
  final List<String>? flags;

  /// Keton's confidence in the verdict, from 0 to 1 (issue #514), or null
  /// for any other engine.
  final double? confidence;

  /// True when Keton demoted a green it was not sure of to yellow (issue
  /// #514), or null for any other engine. The app shows no mark for it.
  final bool? unsure;

  /// [hiddenCarbs] less every flag whose waiter question is already a line
  /// of [modification] (issue #584), in order: what the dish card and the
  /// Waiter Card list under "Possible hidden carbs".
  ///
  /// When no other line applies, Keton's composer makes a yellow's first
  /// hidden-carb question its whole script, so listing that flag again
  /// showed the same sentence twice. Display only: [hiddenCarbs] keeps
  /// every flag, since the keto score counts them (`VerdictCounts`).
  List<HiddenCarb> get hiddenCarbsBeyondScript {
    final script = modification;
    if (script == null || hiddenCarbs.isEmpty) return hiddenCarbs;
    final asked = waiterScriptLines(script).toSet();
    return <HiddenCarb>[
      for (final flag in hiddenCarbs)
        if (!asked.contains(flag.waiterQuestion.trim())) flag,
    ];
  }

  /// Writes a form [tryFrom] can read back.
  ///
  /// Every key is always written except [whyByLanguage] (issue #601),
  /// written only when set, right after `why`, and the five Keton fields,
  /// written only when set, after `hiddenCarbs`, in a fixed order (issue
  /// #514). So a dish without them writes exactly the bytes it did before
  /// they existed, and the goldens and caches keep their shape.
  Map<String, Object?> toJson() => <String, Object?>{
    'dishId': dishId,
    'name': name,
    'verdict': verdict.name,
    'why': why,
    if (whyByLanguage != null) 'whyByLanguage': whyByLanguage,
    'modification': modification,
    'hiddenCarbs': hiddenCarbs.map((h) => h.toJson()).toList(),
    if (ruleCode != null) 'ruleCode': ruleCode,
    if (facts != null) 'facts': facts,
    if (flags != null) 'flags': flags,
    if (confidence != null) 'confidence': confidence,
    if (unsure != null) 'unsure': unsure,
  };

  @override
  bool operator ==(Object other) =>
      other is AnalysedDish &&
      other.dishId == dishId &&
      other.name == name &&
      other.verdict == verdict &&
      other.why == why &&
      _nullableMapEquals(other.whyByLanguage, whyByLanguage) &&
      other.modification == modification &&
      _listEquals(other.hiddenCarbs, hiddenCarbs) &&
      other.ruleCode == ruleCode &&
      _nullableListEquals(other.facts, facts) &&
      _nullableListEquals(other.flags, flags) &&
      other.confidence == confidence &&
      other.unsure == unsure;

  @override
  int get hashCode => Object.hash(
    dishId,
    name,
    verdict,
    why,
    whyByLanguage == null
        ? null
        : Object.hashAllUnordered(
            whyByLanguage!.entries.map((e) => Object.hash(e.key, e.value)),
          ),
    modification,
    Object.hashAll(hiddenCarbs),
    ruleCode,
    facts == null ? null : Object.hashAll(facts!),
    flags == null ? null : Object.hashAll(flags!),
    confidence,
    unsure,
  );

  @override
  String toString() => 'AnalysedDish($dishId: $verdict)';
}

/// One menu row as the UI shows it: the dish, its category, and its
/// verdict if any.
@immutable
final class DishRow {
  /// Creates a row for [dish] in [category], with [analysis] once the
  /// menu has been analysed.
  const new({required this.dish, required this.category, this.analysis});

  /// The dish as read from the menu.
  final Dish dish;

  /// The name of the category [dish] appears under.
  final String category;

  /// The dish's verdict, or null when the menu has not been analysed.
  final AnalysedDish? analysis;

  @override
  bool operator ==(Object other) =>
      other is DishRow &&
      other.dish == dish &&
      other.category == category &&
      other.analysis == analysis;

  @override
  int get hashCode => Object.hash(dish, category, analysis);

  @override
  String toString() => 'DishRow(${dish.id} in $category)';
}

/// Which engine produced a [MenuAnalysis] (architecture.md §6.2, §7).
///
/// Not constructed directly; use [RulesEngine] or [ModelEngine].
@immutable
sealed class AnalysisEngine {
  /// Subclasses only.
  const new();

  /// Whether a result from this engine counts as an analysis (issue #518):
  /// reused from the cache, uploaded to the shared menu store and stored by
  /// the server. True for a Keton result. A rules result never counts
  /// (D24, D25): re-running the heuristic is free, and whatever kept Keton
  /// away may have passed.
  bool get countsAsAnalysis => switch (this) {
    RulesEngine() => false,
    ModelEngine() => true,
    FactsEngine() => false,
  };
}

/// Tags a result as produced by the rule engine (on the device or on the
/// server), and why KetoClub's server did not answer with Keton.
@immutable
final class RulesEngine extends AnalysisEngine {
  /// Creates a tag naming the [reason] the rules answered.
  const new({required this.reason});

  /// Why the rules answered instead of Keton.
  final MenuAnalysisFailureReason reason;

  /// Writes a form [_engineFrom] can read back.
  Map<String, Object?> toJson() => <String, Object?>{
    'kind': 'rules',
    'reason': reason.name,
  };

  @override
  bool operator ==(Object other) =>
      other is RulesEngine && other.reason == reason;

  @override
  int get hashCode => Object.hash(runtimeType, reason);

  @override
  String toString() => 'RulesEngine($reason)';
}

/// Tags a result as produced by KetoClub's own trained dish classifier,
/// Keton, served from the backend (issue #514).
///
/// On the wire: `{"kind": "model", "model": "keton", "version": "0.4"}`.
@immutable
final class ModelEngine extends AnalysisEngine {
  /// Creates a tag naming the classifier [model] and its bundle [version].
  const new({required this.model, required this.version});

  /// The classifier's name, as the server reported it ("keton"). Never
  /// empty.
  final String model;

  /// The served bundle's version, as the server reported it ("0.4").
  /// Never empty.
  final String version;

  /// The name the screen shows for this classifier (issue #528): [model]
  /// with its first letter in upper case, so "keton" reads "Keton". Taken
  /// from the stamp, never hard-coded.
  String get displayName =>
      model.substring(0, 1).toUpperCase() + model.substring(1);

  /// Writes a form [_engineFrom] can read back.
  Map<String, Object?> toJson() => <String, Object?>{
    'kind': 'model',
    'model': model,
    'version': version,
  };

  @override
  bool operator ==(Object other) =>
      other is ModelEngine && other.model == model && other.version == version;

  @override
  int get hashCode => Object.hash(runtimeType, model, version);

  @override
  String toString() => 'ModelEngine($model $version)';
}

/// Tags verdicts worked out on the phone from a menu's facts, under the
/// preferences the person chose (D64).
///
/// It never counts as an analysis: the verdicts hold for one choice only,
/// and working them out again is free, so they are not cached, uploaded or
/// kept with a visit. The facts are what is kept.
@immutable
final class FactsEngine extends AnalysisEngine {
  /// Creates a tag naming the [model] that read the facts.
  const new({required this.model});

  /// The id of the extractor that read the menu.
  final String model;

  /// The form the other engines write. [MenuAnalysed.tryFrom] does not read
  /// it back: such an analysis is never stored.
  Map<String, Object?> toJson() => <String, Object?>{
    'kind': 'facts',
    'model': model,
  };

  @override
  bool operator ==(Object other) =>
      other is FactsEngine && other.model == model;

  @override
  int get hashCode => Object.hash(runtimeType, model);

  @override
  String toString() => 'FactsEngine($model)';
}

/// Reads an [AnalysisEngine] written by [RulesEngine.toJson] or
/// [ModelEngine.toJson], using the `kind` discriminator.
///
/// Returns null for any shape mismatch, including a `kind` this build does
/// not produce, and never throws.
AnalysisEngine? _engineFrom(Map<String, Object?> json) {
  final kind = json['kind'];
  if (kind is! String) return null;
  if (kind == 'rules') {
    final rawReason = json['reason'];
    if (rawReason is! String) return null;
    final reason = _tryParseFailureReason(rawReason);
    if (reason == null) return null;
    return RulesEngine(reason: reason);
  }
  if (kind == 'model') {
    final model = json['model'];
    final version = json['version'];
    if (model is! String || model.isEmpty) return null;
    if (version is! String || version.isEmpty) return null;
    return ModelEngine(model: model, version: version);
  }
  return null;
}

/// The classification options a [MenuAnalysed] was produced with, recorded
/// beside it in the cache (issue #57).
///
/// Only the options that change what a verdict *means* are recorded: the
/// net-carb limit, and the constraints of the dietary toggles (issue #56
/// fills [dietaryConstraints]). A cached analysis
/// whose snapshot differs from the options the user holds now answered a
/// different question, so `MenuController` re-analyses rather than reusing
/// it. Consent is deliberately absent: it decides which engine runs, and
/// the engine is already recorded in [MenuAnalysed.engine].
///
/// This is the models-layer mirror of the service layer's
/// `ClassificationOptions`, which `models/` may not import
/// (architecture.md §5); `ClassificationOptions.snapshot` builds one.
@immutable
final class AnalysisOptionsSnapshot {
  /// Creates a snapshot of a [netCarbLimitGrams] limit and
  /// [dietaryConstraints].
  const new({
    required this.netCarbLimitGrams,
    this.dietaryConstraints = const <String>[],
  });

  /// Reads a snapshot written by [toJson].
  ///
  /// Returns null for any shape mismatch and never throws. An absent
  /// `dietaryConstraints` reads as none, so a snapshot written before
  /// issue #56 fills that list still decodes.
  static AnalysisOptionsSnapshot? tryFrom(Map<String, Object?> json) {
    final rawLimit = json['netCarbLimitGrams'];
    if (rawLimit is! int) return null;
    final rawConstraints = json['dietaryConstraints'];
    final constraints = <String>[];
    if (rawConstraints != null) {
      if (rawConstraints is! List<Object?>) return null;
      for (final constraint in rawConstraints) {
        if (constraint is! String) return null;
        constraints.add(constraint);
      }
    }
    return AnalysisOptionsSnapshot(
      netCarbLimitGrams: rawLimit,
      dietaryConstraints: constraints,
    );
  }

  /// The net-carb limit in grams above which no dish was green.
  final int netCarbLimitGrams;

  /// The dietary constraints the analysis was asked under, in order.
  /// Callers must not mutate the list passed to the constructor.
  final List<String> dietaryConstraints;

  /// Writes a form [tryFrom] can read back.
  Map<String, Object?> toJson() => <String, Object?>{
    'netCarbLimitGrams': netCarbLimitGrams,
    'dietaryConstraints': dietaryConstraints,
  };

  @override
  bool operator ==(Object other) =>
      other is AnalysisOptionsSnapshot &&
      other.netCarbLimitGrams == netCarbLimitGrams &&
      _listEquals(other.dietaryConstraints, dietaryConstraints);

  @override
  int get hashCode =>
      Object.hash(netCarbLimitGrams, Object.hashAll(dietaryConstraints));

  @override
  String toString() =>
      'AnalysisOptionsSnapshot(limit: ${netCarbLimitGrams}g, '
      'constraints: $dietaryConstraints)';
}

/// The result of running a [Menu] through the classifier
/// (architecture.md §6.2, §7).
///
/// Not constructed directly; use [MenuAnalysed] or [MenuAnalysisFailed].
@immutable
sealed class MenuAnalysis {
  /// Subclasses only.
  const new();
}

/// A completed analysis: a verdict for each dish the engine could
/// place.
@immutable
final class MenuAnalysed extends MenuAnalysis {
  /// Creates a result for [dishes], noting [unclassified] names and
  /// which [engine] produced it at [analysedAt], with the [options] it was
  /// produced under when those are known, at [schemaVersion].
  const new({
    required this.dishes,
    required this.unclassified,
    required this.engine,
    required this.analysedAt,
    this.options,
    this.schemaVersion = 0,
  });

  /// The schema version of every analysis this build can reuse (issue
  /// #213): `MenuController` rejects a cached or arrived result whose
  /// [schemaVersion] differs, so upgrading the schema forces a fresh
  /// analysis rather than reusing a stale one. The backend's
  /// `ANALYSIS_SCHEMA_VERSION` is the same number (the golden vocabulary
  /// pins it, D25).
  static const int currentSchemaVersion = 1;

  /// Reads a result written by [toJson].
  ///
  /// Returns null for any shape mismatch, including a malformed dish
  /// verdict, engine tag or [options] snapshot, and never throws. An
  /// absent or null `options` reads as a null [options] rather than
  /// invalidating the record: every analysis cached before issue #57
  /// has none, and each of those was made under the defaults. An absent
  /// or null `schemaVersion` reads as 0 — the version before issue #213.
  static MenuAnalysed? tryFrom(Map<String, Object?> json) {
    final rawDishes = json['dishes'];
    final rawUnclassified = json['unclassified'];
    final rawEngine = json['engine'];
    final rawAnalysedAt = json['analysedAt'];
    if (rawDishes is! List<Object?>) return null;
    final dishes = <AnalysedDish>[];
    for (final rawDish in rawDishes) {
      if (rawDish is! Map<String, Object?>) return null;
      final dish = AnalysedDish.tryFrom(rawDish);
      if (dish == null) return null;
      dishes.add(dish);
    }
    if (rawUnclassified is! List<Object?>) return null;
    final unclassified = <String>[];
    for (final name in rawUnclassified) {
      if (name is! String) return null;
      unclassified.add(name);
    }
    if (rawEngine is! Map<String, Object?>) return null;
    final engine = _engineFrom(rawEngine);
    if (engine == null) return null;
    if (rawAnalysedAt is! String) return null;
    final analysedAt = DateTime.tryParse(rawAnalysedAt);
    if (analysedAt == null) return null;
    final rawOptions = json['options'];
    AnalysisOptionsSnapshot? options;
    if (rawOptions != null) {
      if (rawOptions is! Map<String, Object?>) return null;
      options = AnalysisOptionsSnapshot.tryFrom(rawOptions);
      if (options == null) return null;
    }
    final rawSchemaVersion = json['schemaVersion'];
    final schemaVersion = rawSchemaVersion is int ? rawSchemaVersion : 0;
    return MenuAnalysed(
      dishes: dishes,
      unclassified: unclassified,
      engine: engine,
      analysedAt: analysedAt,
      options: options,
      schemaVersion: schemaVersion,
    );
  }

  /// A verdict for every dish the engine could place.
  ///
  /// Can be empty when [unclassified] is not: the engine saw dishes but
  /// could place none (architecture.md §9.4). Callers must not mutate
  /// the list passed to the constructor.
  final List<AnalysedDish> dishes;

  /// Dish names seen on the menu but not placed by the engine.
  ///
  /// Shown to the user, never dropped. Callers must not mutate the list
  /// passed to the constructor.
  final List<String> unclassified;

  /// Which engine produced this result.
  final AnalysisEngine engine;

  /// When this analysis was produced.
  final DateTime analysedAt;

  /// The options this analysis was produced under (issue #57), or null
  /// when they were not recorded: an analysis cached before issue #57,
  /// which was necessarily made under the defaults, or one built by hand
  /// (a test's scripted result). Every `MenuClassifier` records the
  /// options it was given here; `MenuController` compares them with the
  /// user's current ones before reusing a cached analysis.
  final AnalysisOptionsSnapshot? options;

  /// The schema version this result was produced under (issue #213).
  ///
  /// Absent in cached entries produced before issue #213 — [tryFrom]
  /// reads those as 0. `MenuController._reusableAnalysis` rejects a
  /// cached result whose version is not [currentSchemaVersion], so stale
  /// greens cannot survive a schema upgrade.
  ///
  /// The Keton engine stamp and the five optional Keton dish fields (issue
  /// #514) did not bump it, for two reasons. A bump makes
  /// `MenuController._reusableAnalysis` reject every cached analysis, and
  /// a cached scan is then re-analysed (architecture.md D22). And none
  /// was needed: the fields are optional
  /// and written only when set, so every analysis written before them
  /// reads and writes back exactly as it did.
  final int schemaVersion;

  /// A copy of this result with [engine] replaced.
  ///
  /// Used by the router to re-stamp the fallback reason after the fact.
  MenuAnalysed copyWithEngine(AnalysisEngine engine) => MenuAnalysed(
    dishes: dishes,
    unclassified: unclassified,
    engine: engine,
    analysedAt: analysedAt,
    options: options,
    schemaVersion: schemaVersion,
  );

  /// Writes a form [tryFrom] can read back. [schemaVersion] is always
  /// emitted — safer than omitting 0, which would prevent a future
  /// `tryFrom` from knowing whether the field was absent or zero.
  Map<String, Object?> toJson() => <String, Object?>{
    'dishes': dishes.map((dish) => dish.toJson()).toList(),
    'unclassified': unclassified,
    'engine': switch (engine) {
      final RulesEngine rules => rules.toJson(),
      final ModelEngine model => model.toJson(),
      final FactsEngine facts => facts.toJson(),
    },
    'analysedAt': analysedAt.toUtc().toIso8601String(),
    'options': options?.toJson(),
    'schemaVersion': schemaVersion,
  };

  @override
  bool operator ==(Object other) =>
      other is MenuAnalysed &&
      _listEquals(other.dishes, dishes) &&
      _listEquals(other.unclassified, unclassified) &&
      other.engine == engine &&
      other.analysedAt == analysedAt &&
      other.options == options &&
      other.schemaVersion == schemaVersion;

  @override
  int get hashCode => Object.hash(
    Object.hashAll(dishes),
    Object.hashAll(unclassified),
    engine,
    analysedAt,
    options,
    schemaVersion,
  );

  @override
  String toString() =>
      'MenuAnalysed(${dishes.length} dishes, '
      '${unclassified.length} unclassified)';
}

/// An analysis that could not be produced at all.
@immutable
final class MenuAnalysisFailed extends MenuAnalysis {
  /// Creates a failure for [reason], with an optional [detail].
  const new({required this.reason, this.detail});

  /// Why the analysis could not be produced.
  final MenuAnalysisFailureReason reason;

  /// A short, safe elaboration shown to the user.
  ///
  /// Never an upstream response body, never an API key.
  final String? detail;

  /// Writes this failure as JSON.
  Map<String, Object?> toJson() => <String, Object?>{
    'reason': reason.name,
    'detail': detail,
  };

  @override
  bool operator ==(Object other) =>
      other is MenuAnalysisFailed &&
      other.reason == reason &&
      other.detail == detail;

  @override
  int get hashCode => Object.hash(reason, detail);

  @override
  String toString() => 'MenuAnalysisFailed($reason)';
}
