import 'package:flutter/foundation.dart';
import 'package:ketoclub/models/analysis.dart';
import 'package:ketoclub/models/menu.dart';
import 'package:ketoclub/services/storage/settings_store.dart';
import 'package:ketoclub/utils/constants.dart';

/// Element-wise list equality, used by the equality operator on
/// [ClassificationOptions].
///
/// Not shared with the model files' own copies: this layer keeps its own
/// so it stays self-contained (architecture.md §18.2).
bool _listEquals<T>(List<T> a, List<T> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

/// Which engine a [MenuClassifier] has started running, as announced
/// through [ClassificationOptions.onEngineStarted] (issue #65).
///
/// Deliberately not [AnalysisEngine]: that type describes a finished
/// result (the classifier that answered, the reason rules were used), and
/// at the moment an engine starts neither is known yet. Only the device's
/// rule engine announces itself: what KetoClub's server ran is known only
/// from the stamp on its reply (issue #528).
enum ClassifyingEngine {
  /// The on-device rule engine.
  rules,
}

/// Options steering one [MenuClassifier.classify] call (architecture.md
/// §6.2, §9.1).
///
/// [netCarbLimitGrams] and [dietaryConstraints] change what a verdict
/// means, so they are what [snapshot] records beside a cached analysis and
/// what [matches] compares against (issue #57; issue #56 reuses the same
/// seam for its dietary toggles). [estimationConsentGiven] only picks the
/// engine, which the analysis already records itself. The app now always
/// sends the defaults of the first two
/// ([ClassificationOptions.fromSettings]); an analysis cached
/// under anything else no longer [matches] and is made again.
@immutable
final class ClassificationOptions {
  /// Creates options for one [MenuClassifier.classify] call.
  ///
  /// [netCarbLimitGrams] is taken as given.
  const new({
    this.estimationConsentGiven = false,
    this.dietaryConstraints = const <String>[],
    this.netCarbLimitGrams = defaultNetCarbLimitGrams,
    this.onEngineStarted,
    this.onDishesJobQueued,
  });

  /// The options [settings] ask for: consent alone, with
  /// [onEngineStarted] and [onDishesJobQueued] as given. The net-carb
  /// limit and the dietary constraints stay at their defaults (a 6 g
  /// limit, none), since the Settings that once set them were removed
  /// (owner's decision of
  /// 2026-12-07); the fields remain because the rule engine, its golden
  /// corpus and the backend's wire still carry them.
  ///
  /// The menu screen and the website adapter's PDF read (D19) both build
  /// their options here, so an analysis one of them caches is one the
  /// other's [matches] accepts.
  factory fromSettings(
    AppSettings settings, {
    void Function(ClassifyingEngine engine)? onEngineStarted,
    void Function(String jobId)? onDishesJobQueued,
  }) => ClassificationOptions(
    estimationConsentGiven: settings.estimationConsentGiven,
    onEngineStarted: onEngineStarted,
    onDishesJobQueued: onDishesJobQueued,
  );

  /// Whether the user has allowed a menu's dish text to be sent to
  /// KetoClub's server for analysis (architecture.md §11).
  final bool estimationConsentGiven;

  /// The constraints of the dietary toggles that are on, e.g.
  /// [seedOilFreeConstraint]. Callers must not mutate the list passed to
  /// the constructor.
  ///
  /// Always empty in the app since the Settings toggles (issue #56) were
  /// removed; kept for the rule engine, the golden corpus and the wire.
  /// [dietaryConstraintsFor] fixes the order a list is built in.
  final List<String> dietaryConstraints;

  /// The [dietaryConstraints] the three "Your keto rules" toggles ask for
  /// (issue #56): each switched-on toggle's constraint from
  /// `constants.dart`, always in the order seed-oil free, dairy-free,
  /// carnivore only. All three off yields an empty list.
  static List<String> dietaryConstraintsFor({
    required bool seedOilFree,
    required bool dairyFree,
    required bool carnivoreOnly,
  }) => List<String>.unmodifiable(<String>[
    if (seedOilFree) seedOilFreeConstraint,
    if (dairyFree) dairyFreeConstraint,
    if (carnivoreOnly) carnivoreOnlyConstraint,
  ]);

  /// Whether the "Strict seed-oil free" toggle is among
  /// [dietaryConstraints] (issue #56), for `HeuristicMenuClassifier`'s
  /// seed-oil rule.
  bool get seedOilFree => dietaryConstraints.contains(seedOilFreeConstraint);

  /// Whether the "Dairy-free keto" toggle is among [dietaryConstraints]
  /// (issue #56).
  bool get dairyFree => dietaryConstraints.contains(dairyFreeConstraint);

  /// Whether the "Carnivore only" toggle is among [dietaryConstraints]
  /// (issue #56).
  bool get carnivoreOnly =>
      dietaryConstraints.contains(carnivoreOnlyConstraint);

  /// Called by an engine as it starts work on this call, so a screen can
  /// say the rules are running ("Applying the rules…", issue #65).
  ///
  /// **The rule engine announces itself; nothing else does.**
  /// `HeuristicMenuClassifier` calls this with [ClassifyingEngine.rules]
  /// as the first statement of its own `classify`. The backend classifiers
  /// announce nothing, since only the reply's stamp says which engine
  /// answered (issue #528), and the router announces nothing either: its
  /// choice — consent, the connectivity pre-check, the fallback after a
  /// failed request — shows up here only as the rules starting.
  ///
  /// An observer, not an option: it cannot change what the engines
  /// return, so it takes no part in [operator ==], [hashCode] or
  /// [toString]. Null when nobody is listening.
  final void Function(ClassifyingEngine engine)? onEngineStarted;

  /// Called by the backend classifier when the server's answer named a
  /// background job judging the dishes past its per-request limit
  /// (architecture.md D38), with the job's opaque id, so the menu screen
  /// can follow it and swap the better verdicts in.
  ///
  /// An observer too: no part in [operator ==], [hashCode] or
  /// [toString]. Null when nobody is listening.
  final void Function(String jobId)? onDishesJobQueued;

  /// The net-carb limit in grams (issue #57), always
  /// [defaultNetCarbLimitGrams] in the app since its setting was removed.
  /// The [snapshot] records it; neither the rule engine nor Keton reads
  /// it (D31).
  final int netCarbLimitGrams;

  /// The options that shape a verdict, as the models-layer value a cached
  /// [MenuAnalysed] records (issue #57).
  AnalysisOptionsSnapshot get snapshot => AnalysisOptionsSnapshot(
    netCarbLimitGrams: netCarbLimitGrams,
    dietaryConstraints: dietaryConstraints,
  );

  /// Whether an analysis recorded under [recorded] answered the same
  /// question these options ask, so it may be reused (issue #57).
  ///
  /// A null [recorded] is an analysis cached before issue #57 recorded
  /// options at all; every such analysis was made under the defaults
  /// (a 6 g limit, no dietary constraints), so it is compared as those.
  bool matches(AnalysisOptionsSnapshot? recorded) =>
      (recorded ?? const ClassificationOptions().snapshot) == snapshot;

  @override
  bool operator ==(Object other) =>
      other is ClassificationOptions &&
      other.estimationConsentGiven == estimationConsentGiven &&
      _listEquals(other.dietaryConstraints, dietaryConstraints) &&
      other.netCarbLimitGrams == netCarbLimitGrams;

  @override
  int get hashCode => Object.hash(
    estimationConsentGiven,
    Object.hashAll(dietaryConstraints),
    netCarbLimitGrams,
  );

  @override
  String toString() =>
      'ClassificationOptions(consent: $estimationConsentGiven, '
      'constraints: $dietaryConstraints, limit: ${netCarbLimitGrams}g)';
}

/// Classifies a menu's dishes by keto-compatibility (architecture.md
/// §6.2).
///
/// One implementation per engine (KetoClub's backend, on-device
/// heuristic), plus a router that picks between them per call. Nothing in
/// this interface throws across its boundary.
abstract interface class MenuClassifier {
  /// Classifies every dish in [menu], steered by [options].
  ///
  /// A [MenuAnalysed] result records [options]'s
  /// [ClassificationOptions.snapshot] in [MenuAnalysed.options] (issue
  /// #57), so a cached result can later be checked against the options
  /// the user holds then.
  ///
  /// Never throws: every failure is reported as a [MenuAnalysisFailed]
  /// result rather than an exception. Callers make exactly one call per
  /// menu (architecture.md §6.2, constraint D6); an implementation must
  /// not depend on being called more than once, or exactly once, to
  /// behave correctly.
  Future<MenuAnalysis> classify(
    Menu menu, {
    ClassificationOptions options = const ClassificationOptions(),
  });
}
