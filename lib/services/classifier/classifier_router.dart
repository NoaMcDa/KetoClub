/// The router between KetoClub's backend and the on-device heuristic
/// classification engine (architecture.md §6.2, §10, §11, D32).
library;

import 'package:flutter/foundation.dart';
import 'package:ketoclub/models/analysis.dart';
import 'package:ketoclub/models/failures.dart';
import 'package:ketoclub/models/menu.dart';
import 'package:ketoclub/services/classifier/menu_classifier.dart';
import 'package:ketoclub/services/platform/connectivity.dart';
import 'package:ketoclub/utils/menu_language.dart';

/// The menu languages no engine answers yet (architecture.md D40, issue
/// #579): the app's one record of which engine answers a menu by its
/// language, read by [unservedLanguageFailure].
///
/// Keton 0.4 learned from Hebrew menus, and the owner decided on
/// 2026-12-08 that English menus are not supported for now, so an English
/// menu gets a notice instead of verdicts; so does a menu in any other
/// language, [MenuLanguage.other] (issue #632). [MenuLanguage.he] and
/// [MenuLanguage.unknown] go to the engines as before. This is the seam
/// Keton-en will plug into: once it answers on KetoClub's server, English
/// leaves this set and an English menu takes the backend per request, like
/// any other. The server's `UNSERVED_LANGUAGES` is the same set.
const Set<MenuLanguage> unservedMenuLanguages = <MenuLanguage>{
  MenuLanguage.en,
  MenuLanguage.other,
};

/// The answer for [menu] when it is written in a language no engine
/// answers yet ([unservedMenuLanguages], [menuLanguageOf]): a
/// [MenuAnalysisFailureReason.unsupportedLanguage] failure for an English
/// menu and a [MenuAnalysisFailureReason.otherLanguage] one for a menu in
/// another language (issue #632), which the menu screen shows as its
/// notice with the dishes unjudged. Null when an engine answers [menu]'s
/// language.
///
/// The router asks this before anything else, and the menu screen's
/// controller asks it before showing a cached analysis or one that came
/// with the menu, so no path shows verdicts for such a menu. Pure.
MenuAnalysisFailed? unservedLanguageFailure(Menu menu) {
  final language = menuLanguageOf(menu);
  if (!unservedMenuLanguages.contains(language)) return null;
  return MenuAnalysisFailed(
    reason: language == MenuLanguage.en
        ? MenuAnalysisFailureReason.unsupportedLanguage
        : MenuAnalysisFailureReason.otherLanguage,
  );
}

/// Re-stamps [heuristicResult] with a [RulesEngine] tag naming [reason],
/// the way the router shows "why" it fell back instead of using the
/// backend.
///
/// The heuristic engine never produces [MenuAnalysisFailed] (it places
/// every dish it is given), but this helper still degrades gracefully
/// on one rather than casting: if it ever did, there is no dish list to
/// re-stamp, so the failure is returned exactly as the heuristic gave
/// it, unre-stamped, rather than crashing the router.
MenuAnalysis _toRulesResult(
  MenuAnalysis heuristicResult,
  MenuAnalysisFailureReason reason,
) {
  return switch (heuristicResult) {
    final MenuAnalysed analysed => analysed.copyWithEngine(
      RulesEngine(reason: reason),
    ),
    final MenuAnalysisFailed failed => failed,
  };
}

/// [analysis] with [withheld] added to its unclassified names (#725):
/// the dishes [servedPartOf] set aside from the engine. A failure, or
/// nothing withheld, is [analysis] itself.
MenuAnalysis _withWithheld(MenuAnalysis analysis, List<String> withheld) {
  if (withheld.isEmpty || analysis is! MenuAnalysed) return analysis;
  return MenuAnalysed(
    dishes: analysis.dishes,
    unclassified: <String>[...analysis.unclassified, ...withheld],
    engine: analysis.engine,
    analysedAt: analysis.analysedAt,
    options: analysis.options,
    schemaVersion: analysis.schemaVersion,
  );
}

/// Picks the backend or the heuristic engine per call, and degrades
/// between them on failure (architecture.md §6.2).
///
/// The remote engine is `BackendMenuClassifier`: KetoClub's server, which
/// answers with Keton or its own rule engine (D32).
///
/// Four rules, in order:
///
/// 0. **The menu's language** (D40). A menu in a language no engine answers
///    yet ([unservedLanguageFailure]: today English) is answered
///    [MenuAnalysisFailureReason.unsupportedLanguage] with no engine run
///    and nothing sent, whatever the consent. A menu printed in Hebrew and
///    then in English is Hebrew (#725): the backend gets it whole and
///    withholds its English copies itself, and the rules on the device
///    judge its Hebrew part only ([servedPartOf]), the copies' names added
///    to the unclassified ones.
/// 1. **No consent.** When the user has not allowed analysis in
///    Settings, the heuristic answers, stamped
///    [MenuAnalysisFailureReason.consentWithheld]. Neither
///    [_connectivity] nor [_backend] is consulted: no dish text leaves the
///    device.
/// 2. **The `Connectivity` pre-check (architecture.md §14 D10).** Before
///    ever sending a request to KetoClub's server, [classify] asks
///    [_connectivity] whether the device appears to have a route at all;
///    a `false` reading skips the request entirely, falling straight to
///    the heuristic stamped [MenuAnalysisFailureReason.offline].
///    [Connectivity.isOnline] is a hint, never a verdict, so a `true`
///    reading that turns out wrong is not a bug in this router: the
///    request is still attempted and still fails with its own reason.
/// 3. **The backend.** Every failure except
///    [MenuAnalysisFailureReason.noDishesFound] falls back to the
///    heuristic with the reason carried, so the UI can say why it is
///    showing rule-based results. A build with no backend answers
///    [MenuAnalysisFailureReason.notConfigured] here without I/O. Nothing
///    pre-checks whether the server is up: the call is the probe.
///
/// The router announces nothing through
/// [ClassificationOptions.onEngineStarted] itself: it passes `options`
/// through unchanged and each engine announces itself as it starts, so
/// a listener learns the outcome of the three rules above without any
/// of them being restated outside this class (issue #65).
@immutable
final class RoutingMenuClassifier implements MenuClassifier {
  /// Creates a router that sends the primary engine's requests through
  /// [_backend], falls back to [_heuristic], and consults [_connectivity]
  /// before ever calling [_backend].
  ///
  /// Positional and private, matching every other service constructor
  /// in this layer (see `HeuristicMenuClassifier`, `MenuController`):
  /// Dart has no way to make a named initializing formal private at the
  /// call site, so the choice is positional or a suppressed lint.
  const new(this._backend, this._heuristic, this._connectivity);

  final MenuClassifier _backend;
  final MenuClassifier _heuristic;
  final Connectivity _connectivity;

  @override
  Future<MenuAnalysis> classify(
    Menu menu, {
    ClassificationOptions options = const ClassificationOptions(),
  }) async {
    // Rule 0 (D40): which engine answers a menu starts with its language.
    final unserved = unservedLanguageFailure(menu);
    if (unserved != null) return unserved;

    if (!options.estimationConsentGiven) {
      // Rule 1 (architecture.md §6.2, §11): the user has not allowed dish
      // text to leave the device, so the backend is never asked.
      return await _rules(
        menu,
        options,
        MenuAnalysisFailureReason.consentWithheld,
      );
    }

    final online = await _connectivity.isOnline();
    if (!online) {
      // Rule 2 (architecture.md §6.2, §14 D10): the device plainly has
      // no route, so the request — and the quota it would spend — is
      // skipped entirely, straight to the heuristic.
      return await _rules(menu, options, MenuAnalysisFailureReason.offline);
    }

    final result = await _backend.classify(menu, options: options);
    return switch (result) {
      final MenuAnalysed analysed => analysed,
      final MenuAnalysisFailed failed => await _handleBackendFailure(
        failed,
        menu,
        options,
      ),
    };
  }

  /// The heuristic's analysis of [menu], stamped with [reason]: of its
  /// Hebrew part only when it is printed in Hebrew and then in English,
  /// the English copies' names added to the unclassified ones (#725).
  Future<MenuAnalysis> _rules(
    Menu menu,
    ClassificationOptions options,
    MenuAnalysisFailureReason reason,
  ) async {
    final part = servedPartOf(menu);
    final analysis = await _heuristic.classify(part.menu, options: options);
    return _withWithheld(_toRulesResult(analysis, reason), part.withheld);
  }

  /// Decides what the router shows after [failed] came back from the
  /// backend (architecture.md §6.2, §10).
  ///
  /// An exhaustive switch with no `default`, so a new reason has to be
  /// placed on one side or the other deliberately.
  Future<MenuAnalysis> _handleBackendFailure(
    MenuAnalysisFailed failed,
    Menu menu,
    ClassificationOptions options,
  ) async {
    switch (failed.reason) {
      case MenuAnalysisFailureReason.notConfigured:
      case MenuAnalysisFailureReason.offline:
      case MenuAnalysisFailureReason.timeout:
      case MenuAnalysisFailureReason.rateLimited:
      case MenuAnalysisFailureReason.badResponse:
      case MenuAnalysisFailureReason.unavailable:
      case MenuAnalysisFailureReason.backendUnreachable:
      case MenuAnalysisFailureReason.consentWithheld:
      // A menu too large for the server is classified by the rules on the
      // device, which have no size cap (D35).
      case MenuAnalysisFailureReason.tooLarge:
        // The reason is surfaced on the rules result so the UI can say
        // why it is showing rule-based results (architecture.md §10).
        // §6.2 says a bad response is "not silently papered over"; it is
        // not, because the failure is named on the result, never hidden.
        // `consentWithheld` cannot come from the backend in practice —
        // only rule 1 above produces it — but if it ever did, falling
        // back is what that reason means.
        return await _rules(menu, options, failed.reason);
      case MenuAnalysisFailureReason.noDishesFound:
      // The server read the menu's language as one no engine answers yet
      // (D40); rule 0 normally answers first, so the two disagreed. The
      // rules are no answer for it either.
      case MenuAnalysisFailureReason.unsupportedLanguage:
      case MenuAnalysisFailureReason.otherLanguage:
        // The server reports this when it saw dishes but placed none.
        // §10's table gives it a bare failure message with "try rules"
        // as a *manual* way out, so it is returned as-is rather than
        // auto-falling back; the heuristic is never called for it.
        return failed;
    }
  }
}
