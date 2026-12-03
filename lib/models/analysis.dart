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

/// The names of the two reasons removed with a phone's own model key
/// (architecture.md D32). A rules result cached before then may still
/// carry one; it reads as [MenuAnalysisFailureReason.notConfigured], so
/// the entry — a pasted menu's only copy among them — still opens.
const Set<String> _retiredKeyReasons = <String>{
  'apiKeyMissing',
  'apiKeyRejected',
};

/// The reason whose `name` equals [wire], or null when none does.
///
/// Matches by string, never by ordinal, so reordering
/// [MenuAnalysisFailureReason] cannot silently re-map cached data. Lives
/// here, not in `failures.dart`, because that file declares no members
/// beyond the enum values themselves. A retired name
/// ([_retiredKeyReasons]) reads as
/// [MenuAnalysisFailureReason.notConfigured].
MenuAnalysisFailureReason? _tryParseFailureReason(String wire) {
  for (final reason in MenuAnalysisFailureReason.values) {
    if (reason.name == wire) return reason;
  }
  if (_retiredKeyReasons.contains(wire)) {
    return MenuAnalysisFailureReason.notConfigured;
  }
  return null;
}

/// How certain the model is that a dish hides a non-keto ingredient.
///
/// Two levels only — matching the Dart enum names to the JSON enum values
/// keeps the parser trivial (architecture.md §9.4). The third state,
/// "none", is represented by an empty [AnalysedDish.hiddenCarbs] list.
enum HiddenCarbCertainty {
  /// The model suspects a hidden ingredient (e.g. a house dressing may
  /// contain sugar), but it cannot confirm without more information.
  suspected,

  /// The model is confident a hidden ingredient is present (e.g. teriyaki
  /// glaze almost always contains honey or mirin).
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
  /// blank [source]/[waiterQuestion], an unknown [certainty], or an
  /// over-length value all produce null (architecture.md §9.4 rule 7).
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

  /// How confident the model is.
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
    this.modification,
    this.netCarbsEstimate,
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
  /// silently (architecture.md §9.4). A `netCarbsEstimate` that is a
  /// number but not finite, or negative, reads as no estimate, as the
  /// parser stores it (issue #478); one that is not a number at all is a
  /// shape mismatch.
  ///
  /// The five Keton fields (issue #514) are read tolerantly: each is null
  /// when absent, and a malformed value (an empty `ruleCode`, a list with
  /// a non-string entry, a `confidence` that is not a finite number from 0
  /// to 1, an `unsure` that is not a bool) also reads as null while the
  /// dish is kept.
  static AnalysedDish? tryFrom(Map<String, Object?> json) {
    final dishId = json['dishId'];
    final name = json['name'];
    final rawVerdict = json['verdict'];
    final why = json['why'];
    final rawModification = json['modification'];
    final rawNetCarbs = json['netCarbsEstimate'];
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
    if (rawNetCarbs != null && rawNetCarbs is! num) return null;
    final netCarbsEstimate =
        rawNetCarbs is num && rawNetCarbs.isFinite && rawNetCarbs >= 0
        ? rawNetCarbs.toDouble()
        : null;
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
      modification: modification,
      netCarbsEstimate: netCarbsEstimate,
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

  /// A short explanation of the verdict. Never empty.
  final String why;

  /// The waiter script: what to ask to remove and swap.
  ///
  /// Non-null exactly when [verdict] is [DishVerdict.modifiable].
  final String? modification;

  /// A rough net-carb estimate in grams, from the LLM engine only.
  ///
  /// Never rendered to the user as a fact; the rules engine never sets
  /// it.
  final double? netCarbsEstimate;

  /// Hidden-carb flags from the LLM engine (issue #213, architecture.md
  /// §6.2). Empty when the engine found none, or when this is a
  /// rules-engine result. A non-empty list on a green dish means the dish
  /// was demoted to yellow by the parser.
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

  /// Writes a form [tryFrom] can read back.
  ///
  /// Every key is always written except the five Keton fields, which are
  /// written only when set, after `hiddenCarbs`, in a fixed order (issue
  /// #514). So a dish without them writes exactly the bytes it did before
  /// they existed, and the goldens and caches keep their shape.
  Map<String, Object?> toJson() => <String, Object?>{
    'dishId': dishId,
    'name': name,
    'verdict': verdict.name,
    'why': why,
    'modification': modification,
    'netCarbsEstimate': netCarbsEstimate,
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
      other.modification == modification &&
      other.netCarbsEstimate == netCarbsEstimate &&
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
    modification,
    netCarbsEstimate,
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
/// Not constructed directly; use [LlmEngine], [RulesEngine] or
/// [ModelEngine].
@immutable
sealed class AnalysisEngine {
  /// Subclasses only.
  const new();

  /// Whether a result from this engine counts as an analysis (issue #518):
  /// reused from the cache, uploaded to the shared menu store and stored by
  /// the server. True for a Keton result, and for a language-model result
  /// cached before D32 (it still opens). A rules result never counts (D24,
  /// D25): re-running the heuristic is free, and whatever kept the model
  /// away may have passed.
  bool get countsAsAnalysis => switch (this) {
    LlmEngine() => true,
    RulesEngine() => false,
    ModelEngine() => true,
  };

  /// Whether a result from this engine carries
  /// [AnalysedDish.netCarbsEstimate], so a carb budget can filter it
  /// (issue #518). Only a language-model result cached before D32
  /// estimates net carbs; Keton gives no estimate.
  bool get estimatesNetCarbs => switch (this) {
    LlmEngine() => true,
    RulesEngine() => false,
    ModelEngine() => false,
  };
}

/// Tags a result as produced by a language model, before D32 removed the
/// model from KetoClub (architecture.md D32).
///
/// No engine produces it any more; it stays so an analysis cached under
/// it still reads and opens, with the model's own name on its chip and
/// its net-carb estimates. `MenuResponseParser`, kept for the golden
/// corpus, still stamps it.
@immutable
final class LlmEngine extends AnalysisEngine {
  /// Creates a tag naming the [model] that produced the result, as the
  /// server reported it.
  const new({required this.model});

  /// The model id that produced this result, as the server reported it.
  final String model;

  /// Writes a form [_engineFrom] can read back.
  Map<String, Object?> toJson() => <String, Object?>{
    'kind': 'llm',
    'model': model,
  };

  @override
  bool operator ==(Object other) => other is LlmEngine && other.model == model;

  @override
  int get hashCode => Object.hash(runtimeType, model);

  @override
  String toString() => 'LlmEngine($model)';
}

/// Tags a result as produced by the fallback engine: on-device
/// heuristics, and why the LLM was not used.
@immutable
final class RulesEngine extends AnalysisEngine {
  /// Creates a tag naming the [reason] the LLM was not used.
  const new({required this.reason});

  /// Why the router fell back to heuristics instead of the LLM.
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

/// Reads an [AnalysisEngine] written by [LlmEngine.toJson],
/// [RulesEngine.toJson] or [ModelEngine.toJson], using the `kind`
/// discriminator.
///
/// Returns null for any shape mismatch and never throws.
AnalysisEngine? _engineFrom(Map<String, Object?> json) {
  final kind = json['kind'];
  if (kind is! String) return null;
  if (kind == 'llm') {
    final model = json['model'];
    if (model is! String || model.isEmpty) return null;
    return LlmEngine(model: model);
  }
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
/// net-carb limit that decides green, and the dietary constraints the
/// prompt appends (issue #56 fills [dietaryConstraints]). A cached analysis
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

  /// The extra dietary constraints the prompt carried, in order. Callers
  /// must not mutate the list passed to the constructor.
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
  /// cached result whose version does not match the current parser's
  /// schema version constant, so stale greens cannot survive a schema
  /// upgrade.
  ///
  /// The Keton engine stamp and the five optional Keton dish fields (issue
  /// #514) did not bump it, for two reasons. A bump makes
  /// `MenuController._reusableAnalysis` reject every cached analysis, and
  /// a scan re-analysed through the text classifier loses its pages
  /// (architecture.md D22). And none was needed: the fields are optional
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

  /// A copy of this result recording [options] as the options it was
  /// produced under (issue #57).
  ///
  /// For a result built without knowing the options — the response
  /// parser's — so a later open can tell whether the user has since
  /// changed what a verdict means.
  MenuAnalysed copyWithOptions(AnalysisOptionsSnapshot options) => MenuAnalysed(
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
      final LlmEngine llm => llm.toJson(),
      final RulesEngine rules => rules.toJson(),
      final ModelEngine model => model.toJson(),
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
