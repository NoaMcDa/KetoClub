import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:ketoclub/models/analysis.dart';
import 'package:ketoclub/models/failures.dart';
import 'package:ketoclub/models/menu.dart';
import 'package:ketoclub/models/menu_question.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/services/classifier/menu_classifier.dart';
import 'package:ketoclub/services/classifier/menu_question_answerer.dart';
import 'package:ketoclub/services/classifier/menu_question_prompt.dart';
import 'package:ketoclub/services/classifier/menu_response_parser.dart';
import 'package:ketoclub/services/community/menu_store_client.dart';
import 'package:ketoclub/services/menu/menu_repository.dart';
import 'package:ketoclub/services/menu/platform_menu_adapter.dart';
import 'package:ketoclub/services/storage/menu_cache.dart';
import 'package:ketoclub/services/storage/notes_store.dart';
import 'package:ketoclub/services/storage/settings_store.dart';
import 'package:ketoclub/services/storage/visit_history_store.dart';
import 'package:ketoclub/state/carb_budget_controller.dart';
import 'package:ketoclub/utils/constants.dart';
import 'package:ketoclub/utils/dish_kind.dart';
import 'package:ketoclub/utils/text_normaliser.dart';
import 'package:ketoclub/utils/venue_route.dart';
import 'package:ketoclub/utils/verdict_counts.dart';

/// The state of a user-initiated menu question (architecture.md §9.5;
/// issue #214).
///
/// Transitions: idle → loading → answered or failed; dismissed (any
/// terminal state) → idle via [MenuController.dismissQuestion].
enum QuestionState {
  /// No question has been asked, or the last one was dismissed.
  idle,

  /// A question is in flight; the sheet shows a spinner.
  loading,

  /// The model answered; the sheet shows the answer text and dish chips.
  answered,

  /// The model or transport failed; the sheet shows distinct failure copy.
  failed,
}

/// Which step of loading a menu [MenuController] is in (issue #65), so the
/// menu screen can say what it is waiting for rather than show a bare
/// spinner.
///
/// The three classifying values come from the engines themselves, never
/// from a guess in the controller: the controller enters [classifying]
/// when it calls the classifier, and moves to [classifyingLlm] or
/// [classifyingRules] only when an engine announces itself through
/// [ClassificationOptions.onEngineStarted]. A fallback after a failed AI
/// call therefore reads as [classifyingLlm] then [classifyingRules], and
/// the brief connectivity pre-check before the AI is tried stays
/// [classifying] — the controller never restates the router's rules to
/// predict which engine will run.
enum LoadPhase {
  /// Nothing is loading: no call is in flight, or the last one finished.
  idle,

  /// The menu itself is being fetched (or read from cache).
  fetching,

  /// The classifier has been called, but no engine has announced itself
  /// yet.
  classifying,

  /// The AI engine is running.
  classifyingLlm,

  /// The on-device rule engine is running — because it was the only one
  /// allowed, or because the AI call just failed and it is the fallback.
  classifyingRules;

  /// Whether this is one of the three classifying phases.
  bool get isClassifying =>
      this == classifying || this == classifyingLlm || this == classifyingRules;
}

/// Screen state for the classified menu screen (architecture.md §6.6).
///
/// Loads a venue's [Menu] through a [MenuRepository], classifies it
/// through a [MenuClassifier], and holds the two separately: a failed
/// [MenuAnalysis] still leaves [menu] populated, so the user sees what the
/// restaurant serves even when it could not be judged.
///
/// **Options change invalidates the cached analysis (issue #57).** Every
/// [open] builds [ClassificationOptions] from the user's settings —
/// consent, the net-carb limit and the dietary toggles — and reuses the
/// analysis cached beside the menu only when that analysis answered the
/// same question: see [open] for the full rule. The comparison is
/// [ClassificationOptions.matches] against the [MenuAnalysed.options] every
/// classifier records, so issue #56's dietary toggles, which reach
/// [ClassificationOptions.dietaryConstraints] through [_optionsFrom],
/// invalidate exactly as a changed limit does. This controller owns the
/// rule, not the repository: [MenuRepository.load] only decides whether
/// the *menu* is fresh, and only this controller knows the options the
/// user holds now.
///
/// Never throws — both services behind it return sealed results — and does
/// no I/O, JSON parsing, price formatting or regex work of its own
/// (architecture.md §18.1); that is left to the services it wraps and to
/// the widgets above it.
final class MenuController extends ChangeNotifier {
  /// Creates a controller that loads menus through a [MenuRepository],
  /// classifies them through a [MenuClassifier], reads the user's default
  /// filter and AI-estimation consent from a [SettingsStore] on every
  /// [open], and reads and writes the open venue's personal dish notes
  /// through a [NotesStore] (issue #52).
  ///
  /// The five services are positional and private. Private, because a widget
  /// reaches a service only through a controller's own API (architecture.md
  /// §5) and public fields would hand it a way around this class; positional,
  /// because a private field cannot be a named initializing formal in Dart and
  /// the alternative was suppressing a lint on every field. The types are
  /// distinct, so a misordered call does not compile.
  ///
  /// The optional [MenuQuestionAnswerer] defaults to null: callers that never
  /// use the question feature — tests and the scan path — need not construct
  /// one. When null, [isQuestionAvailable] returns false and [askQuestion]
  /// is a no-op.
  ///
  /// The optional [VisitHistoryStore] defaults to [NoVisitHistoryStore],
  /// which remembers nothing; the app passes the device's own (issue #307).
  ///
  /// The optional [MenuStoreClient] defaults to [NoMenuStoreClient], which
  /// sends nothing; the app passes the backend's (issue #312, D24).
  ///
  /// No `Clock` is injected. Every timestamp this controller exposes comes
  /// from the result it was read from — [cachedAt] and [fetchedAt] from
  /// `Menu.fetchedAt`, `analysedAt` from the classifier — so a clock here
  /// would be a dependency nothing reads. Rendering "4 min ago" from
  /// [fetchedAt] is left to whoever displays it, against its own clock.
  new(
    this._repository,
    this._classifier,
    this._settings,
    this._notes,
    this._carbBudget, [
    this._answerer,
    this._history = const NoVisitHistoryStore(),
    this._menuStore = const NoMenuStoreClient(),
  ]) {
    _carbBudget.addListener(_onBudgetChange);
  }

  final MenuRepository _repository;
  final MenuClassifier _classifier;
  final SettingsStore _settings;
  final NotesStore _notes;
  final CarbBudgetController _carbBudget;
  final MenuQuestionAnswerer? _answerer;

  /// The menus opened on this device (issue #307): [open] reads the
  /// venue's entry for [historyName] and [historyCity], and records every
  /// successful open in it (issue #312).
  final VisitHistoryStore _history;

  /// Contributes a fetched menu to the shared menu store (issue #312,
  /// D24); see [open] for when.
  final MenuStoreClient _menuStore;

  /// The name the visit history holds for the open venue; see
  /// [historyName].
  String? _historyName;

  /// The city the visit history holds for the open venue; see
  /// [historyCity].
  String? _historyCity;

  /// The upload [open] last started, or an already-complete future when
  /// none has been; see [lastUpload].
  Future<void> _lastUpload = Future<void>.value();

  @override
  void dispose() {
    _disposed = true;
    // Retires whatever load is in flight: its results land on nothing.
    _generation++;
    _carbBudget.removeListener(_onBudgetChange);
    super.dispose();
  }

  /// Whether [dispose] has run (issue #287). A load still in flight when
  /// the screen goes away finishes into nothing: [notifyListeners] is
  /// skipped, and [open], [refresh] and [reanalyse] stop at their next
  /// step ([_isCurrent]).
  bool _disposed = false;

  /// Bumped by every [open], [refresh] and [reanalyse], and by [dispose]
  /// (issue #287). Each load keeps the value it started with and applies
  /// what it fetched or classified only while that is still the current
  /// one ([_isCurrent]), so a load superseded by a later one, or outlived
  /// by its screen, can neither overwrite the newer result, write the
  /// last venue, record a visit, upload, nor put [phase] back to idle
  /// while the newer one is still running.
  int _generation = 0;

  /// Whether the load that started as [generation] is still the one this
  /// controller shows: no later load has started and it is not disposed.
  bool _isCurrent(int generation) => !_disposed && generation == _generation;

  /// Notifies listeners unless this controller is disposed (issue #287):
  /// an await that resumes after the screen went away, a load or a note
  /// written as it closed, must not reach a dead listener list.
  @override
  void notifyListeners() {
    if (_disposed) return;
    super.notifyListeners();
  }

  /// Whether the user named the open menu with [renameVisit] (issue
  /// #457): from then on [historyName] and [historyCity] are the menu's,
  /// and the opener's [VenueOpenHint] no longer outranks them.
  bool _renamed = false;

  /// Called when the budget changes; re-filters the visible rows by
  /// notifying listeners. Never re-classifies.
  void _onBudgetChange() => notifyListeners();

  LoadPhase _phase = LoadPhase.idle;
  Menu? _menu;
  MenuAnalysis? _analysis;
  MenuFetchFailureReason? _fetchFailure;
  int? _fetchStatusCode;
  MenuAnalysisFailureReason? _fetchPdfFailure;
  bool _isFromCache = false;
  MenuFetchFailureReason? _staleReason;
  MenuFilter _filter = MenuFilter.all;
  String _query = '';
  int? _pageFilter;
  VenueRef? _openRef;
  Map<String, String> _dishNotes = const <String, String>{};

  // Question state (architecture.md §9.5; issue #214). None of these fields
  // is ever persisted, logged, or sent to the cache — see D8.
  QuestionState _questionState = QuestionState.idle;
  MenuQuestionAnswered? _questionAnswer;
  MenuQuestionFailureReason? _questionFailure;

  /// Whether a question is currently in flight.
  bool get isQuestionLoading => _questionState == QuestionState.loading;

  /// The current question state.
  QuestionState get questionState => _questionState;

  /// The last successful answer, or null when [questionState] is not
  /// [QuestionState.answered].
  MenuQuestionAnswered? get questionAnswer => _questionAnswer;

  /// The reason the last question failed, or null when [questionState] is not
  /// [QuestionState.failed].
  MenuQuestionFailureReason? get questionFailure => _questionFailure;

  /// Whether the app-bar action that opens the question sheet is available.
  ///
  /// True only when an analysis whose engine answers questions
  /// ([AnalysisEngine.answersQuestions]: the LLM's, never Keton's or the
  /// rules') succeeded and the question answerer is wired in — mirrors the
  /// condition under which [askQuestion] can do real work. A Keton result
  /// is not offered the action because a question is answered by Gemini,
  /// which never read that menu (issue #531).
  bool get isQuestionAvailable {
    final a = _analysis;
    return _answerer != null && a is MenuAnalysed && a.engine.answersQuestions;
  }

  /// The venue [open] most recently loaded, or null before the first
  /// call — [refresh] has nothing to refetch until then.
  VenueRef? _ref;

  /// Whether [open] or [refresh] is currently loading or classifying a
  /// menu; true exactly when [phase] is not [LoadPhase.idle].
  bool get isLoading => _phase != LoadPhase.idle;

  /// Which step of loading the menu is in progress (issue #65).
  LoadPhase get phase => _phase;

  /// The venue's menu, or null before the first successful fetch, or after
  /// a fetch that failed outright.
  Menu? get menu => _menu;

  /// The result of classifying [menu], or null before it has been
  /// analysed.
  ///
  /// A [MenuAnalysisFailed] here does not clear [menu]: the raw menu is
  /// still shown (architecture.md §6.6).
  MenuAnalysis? get analysis => _analysis;

  /// Why the most recent fetch failed outright, or null when it did not.
  MenuFetchFailureReason? get fetchFailure => _fetchFailure;

  /// The HTTP status code behind [fetchFailure], when there is one.
  int? get fetchStatusCode => _fetchStatusCode;

  /// Why a website's PDF menu could not be read, when [fetchFailure] is
  /// [MenuFetchFailureReason.websitePdfUnread] and the cause is known
  /// (issue #284).
  MenuAnalysisFailureReason? get fetchPdfFailure => _fetchPdfFailure;

  /// Whether [menu] was served from cache instead of freshly fetched.
  bool get isFromCache => _isFromCache;

  /// Why a fresh fetch could not be had, when [isFromCache] is true and a
  /// stale menu was served instead of failing outright.
  MenuFetchFailureReason? get staleReason => _staleReason;

  /// When the displayed [menu] was fetched, when [isFromCache] is true;
  /// null for a freshly fetched menu, since there is nothing stale to
  /// date.
  DateTime? get cachedAt => _isFromCache ? _menu?.fetchedAt : null;

  /// When [menu] was fetched, whether that fetch was fresh or served from
  /// cache; null before any menu is loaded.
  ///
  /// This is the source for the persistent "Wolt · 4 min ago" line: unlike
  /// [cachedAt] — which is null on a fresh fetch, since there is nothing
  /// stale to report — that line is shown for every loaded menu, so it
  /// needs a timestamp regardless of [isFromCache]. There is deliberately
  /// no injected `Clock` on this class (see the constructor doc); "4 min
  /// ago" is computed by whoever renders this value, against its own
  /// clock, from the [Menu.fetchedAt] every menu already carries.
  DateTime? get fetchedAt => _menu?.fetchedAt;

  /// The restaurant name from [menu], when the source platform named it;
  /// null otherwise.
  ///
  /// **Null is the normal case here, not the exception.** Wolt's
  /// consumer-assortment payload does not name the venue (see
  /// `WoltMenuMapper`). A header reading this value falls back to
  /// something else — the pasted venue reference, per [Menu.venueName]'s
  /// own doc comment — never to a placeholder guessed in this class.
  String? get venueName => _menu?.venueName;

  /// The name the visit history remembers for the open venue (issue #307),
  /// for a header to fall back to when [venueName] is null.
  ///
  /// Read at the start of [open], before the menu is fetched, so a header
  /// can show it while the menu loads; refreshed once [open] has recorded
  /// the visit. The opener's [VenueOpenHint] name outranks the stored one
  /// (issue #457) until [renameVisit] replaces both. Null before [open]
  /// and for a venue never named.
  String? get historyName => _historyName;

  /// The city the visit history remembers for the open venue (issue #307),
  /// read and refreshed exactly as [historyName]; null when none is known.
  String? get historyCity => _historyCity;

  /// Whether [open] has been called (issue #457). Until then a screen
  /// names the venue from its opener's hint; from then on [historyName]
  /// and [historyCity] already carry that hint, which outranks the visit
  /// history until the user renames the menu ([renameVisit]).
  bool get isOpened => _ref != null;

  /// Completes when the most recent menu upload [open] started has
  /// finished (issue #312); already complete when none has been started.
  ///
  /// The upload's result is never surfaced — the client logs its own
  /// failures — so this exists for a test to wait on, nothing else.
  Future<void> get lastUpload => _lastUpload;

  /// A rough "how keto-friendly is this menu" score out of 10, or null
  /// when [analysis] is not a [MenuAnalysed] — see `utils/keto_score.dart`
  /// for the formula and the judgement calls behind it, and
  /// [VerdictCounts] for which dishes feed it (food only, D21). Never
  /// render a fallback number in its place; a null here means "not
  /// computable", not zero.
  double? get ketoScoreOutOfTen => _counts.score;

  /// How many *food* dishes in [analysis] were classified
  /// [DishVerdict.orderAsIs] (green); 0 when there is no [MenuAnalysed]
  /// result. A drink or an extra (D21, `dishKindOf`) is still listed under
  /// its verdict but never counted here; a notice line is neither counted
  /// nor listed (issue #445, [restaurantNotices]).
  int get greenCount => _counts.green;

  /// How many food dishes in [analysis] were classified
  /// [DishVerdict.modifiable] (yellow); 0 when there is no [MenuAnalysed]
  /// result. Food only, as [greenCount].
  int get yellowCount => _counts.yellow;

  /// How many [DishVerdict.modifiable] food dishes in [analysis] were
  /// demoted from green because of a hidden-carb flag (issue #213); 0 when
  /// there is no [MenuAnalysed] result. A subset of [yellowCount].
  int get hiddenCarbYellowCount => _counts.hiddenCarbYellow;

  /// How many food dishes in [analysis] were classified
  /// [DishVerdict.nonKeto] (red); 0 when there is no [MenuAnalysed]
  /// result. Food only, as [greenCount].
  int get redCount => _counts.red;

  /// The food-only verdict counts of [analysis] over [menu]
  /// ([VerdictCounts.of], D21), computed once per (menu, analysis) pair
  /// rather than per getter: the kind of every dish is a regex pass over
  /// the whole menu, and a build reads four of these getters.
  VerdictCounts get _counts {
    final currentMenu = _menu;
    final currentAnalysis = _analysis;
    if (currentMenu == null || currentAnalysis is! MenuAnalysed) {
      return VerdictCounts.zero;
    }
    final memo = _countsMemo;
    if (memo != null &&
        identical(memo.menu, currentMenu) &&
        identical(memo.analysis, currentAnalysis)) {
      return memo.counts;
    }
    final counts = VerdictCounts.of(currentMenu, currentAnalysis);
    _countsMemo = (
      menu: currentMenu,
      analysis: currentAnalysis,
      counts: counts,
    );
    return counts;
  }

  ({Menu menu, MenuAnalysed analysis, VerdictCounts counts})? _countsMemo;

  /// The kind of every dish on [menu] ([dishKindsOf], D21), computed once
  /// per menu rather than per getter: it is a regex pass over the whole
  /// menu, and a build reads it through several getters. Computed, never
  /// stored: nothing here reaches `Dish` or the cache.
  Map<String, DishKind> get _kinds {
    final currentMenu = _menu;
    if (currentMenu == null) return const <String, DishKind>{};
    final memo = _kindsMemo;
    if (memo != null && identical(memo.menu, currentMenu)) return memo.kinds;
    final kinds = dishKindsOf(currentMenu);
    _kindsMemo = (menu: currentMenu, kinds: kinds);
    return kinds;
  }

  ({Menu menu, Map<String, DishKind> kinds})? _kindsMemo;

  /// Whether [dish] is a notice to the customer printed as a menu line
  /// ([DishKind.notice]) rather than something to order.
  bool _isNotice(Dish dish) => _kinds[dish.id] == DishKind.notice;

  /// The restaurant's own notices on [menu], in menu order (issue #445):
  /// the lines whose kind is [DishKind.notice], such as an allergen note
  /// under a "שימו לב" heading or a "Dear customers" line.
  ///
  /// Nobody can order one, so none is a row in [visibleRows] or
  /// [unclassifiedRows], none has a category chip in [visibleCategories]
  /// and none is counted. They are kept here so the menu screen can still
  /// offer them in one quiet place: an allergen notice matters to some
  /// diners even though it is not a dish. A line listed under two
  /// categories appears once. Empty before a menu is loaded.
  List<Dish> get restaurantNotices {
    final currentMenu = _menu;
    if (currentMenu == null) return const <Dish>[];
    final seen = <String>{};
    return <Dish>[
      for (final dish in currentMenu.allDishes)
        if (_isNotice(dish) && seen.add(dish.id)) dish,
    ];
  }

  /// How many dish names [analysis] saw on the menu but could not place;
  /// 0 when there is no [MenuAnalysed] result. Same source as
  /// [unclassifiedNames]'s length, exposed as a count for a summary line
  /// that does not need the names themselves.
  int get unclassifiedCount => unclassifiedRows.length;

  /// The number of dishes [menu] lists, across every category; 0 before
  /// a menu is loaded. A notice line is not a dish and is left out (issue
  /// #445), so this is what [visibleRows] holds under [MenuFilter.all]
  /// with no search.
  ///
  /// This counts dishes on the raw menu, not verdicts, so it stays
  /// meaningful even when [analysis] failed. It is not the sum of the
  /// verdict counts: those cover food only (D21), while a drink or an
  /// extra is still a listed dish.
  int get totalDishCount {
    final currentMenu = _menu;
    if (currentMenu == null) return 0;
    return listedDishCount(currentMenu);
  }

  /// The net-carb limit in grams [analysis] was produced under (issue #57),
  /// for the legend's green definition; [defaultNetCarbLimitGrams] when
  /// there is no [MenuAnalysed] result or it recorded no options.
  int get netCarbLimitGrams {
    final currentAnalysis = _analysis;
    if (currentAnalysis is! MenuAnalysed) return defaultNetCarbLimitGrams;
    return currentAnalysis.options?.netCarbLimitGrams ??
        defaultNetCarbLimitGrams;
  }

  /// Which engine produced [analysis], or null before a [MenuAnalysed]
  /// result exists.
  AnalysisEngine? get engine {
    final currentAnalysis = _analysis;
    return currentAnalysis is MenuAnalysed ? currentAnalysis.engine : null;
  }

  /// Whether the carb budget can meaningfully filter the current analysis.
  ///
  /// True only when [analysis] is a [MenuAnalysed] from an engine that
  /// estimates net carbs ([AnalysisEngine.estimatesNetCarbs]: the LLM) —
  /// neither the rule engine nor Keton sets
  /// [AnalysedDish.netCarbsEstimate], so a budget would silently pass
  /// every dish and mislead the user.
  bool get isBudgetAvailable =>
      _analysis is MenuAnalysed && (engine?.estimatesNetCarbs ?? false);

  /// Which verdicts [visibleRows] keeps.
  MenuFilter get filter => _filter;

  /// The user's search text over a dish's name and description (issue
  /// #51). Combines with [filter] in [visibleRows]: both must match for a
  /// dish to show. `''` (the default) matches every dish.
  String get query => _query;

  /// Which scanned page [visibleRows] keeps (issue #300): null keeps every
  /// page, [scanPageUnknown] keeps only dishes whose [Dish.page] is
  /// unknown, and any other value n keeps only dishes printed on page n.
  /// Reset to null on every [open].
  int? get pageFilter => _pageFilter;

  /// The distinct [Dish.page] values on [menu], ascending (issue #300).
  ///
  /// Empty before a menu is loaded, when no dish carries a page, and for
  /// every menu whose source is not [MenuSource.scan] — a platform menu
  /// has no pages, so no page control is ever offered for one.
  List<int> get attributedPages {
    final currentMenu = _menu;
    if (currentMenu == null) return const <int>[];
    if (currentMenu.venueRef.source != MenuSource.scan) {
      return const <int>[];
    }
    final pages = <int>{
      for (final dish in currentMenu.allDishes)
        if (dish.page case final int page) page,
    };
    return pages.toList()..sort();
  }

  /// Whether [attributedPages] is non-empty and at least one dish on
  /// [menu] has no [Dish.page] (issue #300) — when true, a page control
  /// also offers [scanPageUnknown].
  bool get hasUnattributedDishes {
    final currentMenu = _menu;
    if (currentMenu == null || attributedPages.isEmpty) return false;
    return currentMenu.allDishes.any((dish) => dish.page == null);
  }

  /// The dishes to render, honouring [filter] and, once it is non-blank,
  /// [query].
  ///
  /// [MenuFilter.greenOnly] keeps [DishVerdict.orderAsIs] dishes;
  /// [MenuFilter.yellowOnly] keeps [DishVerdict.modifiable] ones;
  /// [MenuFilter.redOnly] keeps [DishVerdict.nonKeto] ones;
  /// [MenuFilter.greenAndYellow] keeps the first two together (see its own
  /// doc: no longer offered by a control, but still honoured); and
  /// [MenuFilter.all] keeps every dish, judged or not. Independently,
  /// [query] — normalised through [TextNormaliser.normalise], so it is
  /// case- and niqqud-insensitive — must appear in the dish's normalised
  /// name or description; a blank [query] applies no such test.
  ///
  /// **Issue #29 replaced the menu screen's separate, always-shown
  /// "collapsed red group" with [MenuFilter.redOnly] as a tile like any
  /// other** — the artboard's three counters draw no distinction between
  /// verdicts here, so this getter no longer carves non-keto dishes out on
  /// its own the way an earlier version did (that version's counterpart
  /// getter, `redRows`, no longer exists). A screen that still wants every
  /// non-keto dish regardless of the active filter can total [redCount]
  /// instead.
  ///
  /// **When there is no successful analysis, every dish is returned with a
  /// null verdict, whatever the filter says** — [query] still applies. A
  /// filter selects verdicts, and with no analysis there are none to select,
  /// so applying it would return an empty list and a failed analysis would
  /// cost the user the menu — which architecture.md §6.6 forbids. Keeping
  /// that rule here rather than in a screen means no screen has to reach
  /// around this controller to rebuild rows for itself.
  ///
  /// **Scanned pages (issue #300).** When [attributedPages] is non-empty,
  /// [pageFilter] applies last, in both cases above, and the rows are
  /// stably sorted by [Dish.page], unknown pages last, so each page's
  /// dishes sit together in their transcribed order. A one-page scan and
  /// every platform menu keep menu order exactly.
  ///
  /// **A notice line is never a row (issue #445)**, analysed or not and
  /// whatever the filter: it is in [restaurantNotices] instead.
  List<DishRow> get visibleRows {
    final currentMenu = _menu;
    if (currentMenu == null) return const <DishRow>[];
    final normalisedQuery = TextNormaliser.normalise(_query);
    final List<DishRow> rows;
    if (analysis is! MenuAnalysed) {
      rows = _allRows(currentMenu)
          .where((row) => _matchesQuery(row.dish, normalisedQuery))
          .toList();
    } else {
      final analysedById = _analysedById();
      // By identity: [unclassifiedRows] holds this menu's own instances,
      // one per name it placed, so a twin of the same name stays listed.
      final unclassified = Set<Dish>.identity()
        ..addAll(unclassifiedRows.map((row) => row.dish));
      rows = <DishRow>[];
      for (final category in currentMenu.categories) {
        for (final dish in category.dishes) {
          if (_isNotice(dish)) continue;
          final verdict = analysedById[dish.id];
          // Listed once, in the unclassified section (issue #286).
          if (verdict == null && unclassified.contains(dish)) continue;
          if (!_matchesFilter(verdict)) continue;
          if (!_matchesQuery(dish, normalisedQuery)) continue;
          if (!_matchesBudget(verdict)) continue;
          rows.add(
            DishRow(dish: dish, category: category.name, analysis: verdict),
          );
        }
      }
    }
    if (attributedPages.isEmpty) return rows;
    return _byPage(rows.where((row) => _matchesPage(row.dish)).toList());
  }

  /// Whether [dish] passes [pageFilter]: every dish when it is null, a
  /// dish with no page when it is [scanPageUnknown], and otherwise a dish
  /// printed on exactly that page. Only consulted when [attributedPages]
  /// is non-empty, so a platform menu ignores any page filter.
  bool _matchesPage(Dish dish) => switch (_pageFilter) {
    null => true,
    scanPageUnknown => dish.page == null,
    final int page => dish.page == page,
  };

  /// [rows] stably sorted by [Dish.page], unknown pages last. `List.sort`
  /// is not guaranteed stable, so the original index breaks ties.
  List<DishRow> _byPage(List<DishRow> rows) {
    final indexed = <(int, DishRow)>[
      for (var i = 0; i < rows.length; i++) (i, rows[i]),
    ];
    int pageOf(DishRow row) => row.dish.page ?? _unknownPageSortKey;
    indexed.sort((a, b) {
      final byPage = pageOf(a.$2).compareTo(pageOf(b.$2));
      return byPage != 0 ? byPage : a.$1.compareTo(b.$1);
    });
    return <DishRow>[for (final (_, row) in indexed) row];
  }

  /// The sort key a dish with no page takes in [_byPage]: after every
  /// real page.
  static const int _unknownPageSortKey = 1 << 30;

  /// The categories that still have at least one row in [visibleRows], in
  /// menu order (issue #51's category jump) — the same order
  /// [visibleRows] itself already walks categories in, so this needs no
  /// filter logic of its own beyond reading that result.
  List<String> get visibleCategories {
    final seen = <String>{};
    final ordered = <String>[];
    for (final row in visibleRows) {
      if (seen.add(row.category)) ordered.add(row.category);
    }
    return ordered;
  }

  /// Every dish in [menu] as an unjudged row, in category order; a notice
  /// line is not a dish and has no row (issue #445).
  List<DishRow> _allRows(Menu menu) => <DishRow>[
    for (final category in menu.categories)
      for (final dish in category.dishes)
        if (!_isNotice(dish)) DishRow(dish: dish, category: category.name),
  ];

  /// Whether [dish]'s name or description contains [normalisedQuery] once
  /// both are run through [TextNormaliser.normalise] — the same
  /// case-fold/niqqud-strip/whitespace-collapse pipeline the heuristic
  /// classifier and the cache fingerprint already share (issue #51). An
  /// empty [normalisedQuery] (the common case: no search typed) matches
  /// every dish, so [visibleRows] does no extra work when [query] is
  /// blank.
  bool _matchesQuery(Dish dish, String normalisedQuery) {
    if (normalisedQuery.isEmpty) return true;
    final haystack =
        '${TextNormaliser.normalise(dish.name)} '
        '${TextNormaliser.normalise(dish.description)}';
    return haystack.contains(normalisedQuery);
  }

  /// Dish names [analysis] saw on the menu but could not place, shown
  /// under their own heading regardless of [filter] (architecture.md
  /// §6.6, constraint 8 — unclassified is rendered, never dropped). A
  /// name that is one of the menu's notice lines is not a dish the
  /// classifier failed to place and is left out (issue #445).
  List<String> get unclassifiedNames => <String>[
    for (final row in unclassifiedRows) row.dish.name,
  ];

  /// [unclassifiedNames] resolved to rows, so the menu screen can draw each
  /// one as a `DishCard` (issue #244) with its description, price and photo.
  ///
  /// Each name is matched, in menu order, to a dish of that name the list
  /// has not already used, so two dishes sharing a name stay two rows. A
  /// name the menu does not contain (the model can name a dish by what it
  /// read) still gets a row, a bare one built from the name alone: an
  /// unclassified dish is never dropped (architecture.md §6.6, constraint
  /// 8). Every row has a null [DishRow.analysis].
  ///
  /// The one exception is a name that resolves to a notice line (issue
  /// #445): it was never a dish to place, so it is skipped here and shown
  /// with [restaurantNotices] instead.
  List<DishRow> get unclassifiedRows {
    final currentMenu = _menu;
    final currentAnalysis = _analysis;
    final names = currentAnalysis is MenuAnalysed
        ? currentAnalysis.unclassified
        : const <String>[];
    if (names.isEmpty) return const <DishRow>[];
    final unused = <DishRow>[
      if (currentMenu != null)
        for (final category in currentMenu.categories)
          for (final dish in category.dishes)
            DishRow(dish: dish, category: category.name),
    ];
    final rows = <DishRow>[];
    for (final name in names) {
      final index = unused.indexWhere((row) => row.dish.name == name);
      if (index >= 0) {
        final row = unused.removeAt(index);
        if (!_isNotice(row.dish)) rows.add(row);
      } else {
        rows.add(
          DishRow(
            dish: Dish(
              id: 'unclassified:${rows.length}:$name',
              name: name,
              description: '',
              price: 0,
              options: const <DishOption>[],
            ),
            category: '',
          ),
        );
      }
    }
    return rows;
  }

  /// The user's personal note for the dish [dishId], on the currently
  /// open venue, or null when none has been written (issue #52). Local
  /// only: see [NotesStore]'s own doc comment for the privacy boundary
  /// this never crosses.
  String? noteFor(String dishId) => _dishNotes[dishId];

  /// Loads [ref]'s menu, then classifies it, notifying listeners after
  /// each step so a caller can render a spinner and then the result.
  ///
  /// A failed fetch leaves [menu] null and sets [fetchFailure] and
  /// [fetchStatusCode]; no classification is attempted. After a successful
  /// fetch, the analysis cached for [ref] is reused — spending no
  /// classifier call — only when all of these hold (issue #57):
  ///
  /// - it is a [MenuAnalysed] that counts as an analysis
  ///   ([AnalysisEngine.countsAsAnalysis]: an LLM or Keton result), and
  ///   the user still consents to AI analysis. A rules result is never
  ///   reused: re-running the heuristic is free, and whatever made the
  ///   model unavailable last time (no consent, offline, a timeout) may
  ///   have passed, so a fresh open deserves a fresh try;
  /// - the cached menu's dish text fingerprints the same as the fetched
  ///   menu's ([TextNormaliser.menuFingerprint]), so it describes these
  ///   dishes; and
  /// - its recorded [MenuAnalysed.options] match the options built from
  ///   the settings now ([ClassificationOptions.matches]). A changed
  ///   net-carb limit therefore re-analyses on the next open even when
  ///   the menu itself is unchanged.
  ///
  /// Otherwise the classifier runs, and a successful [MenuAnalysed] is
  /// persisted through the repository for the next open to reuse.
  /// [filter] is reset from the user's stored default on every call, and
  /// [pageFilter] to null.
  ///
  /// **The visit history (issue #312).** Before fetching, the venue's
  /// history entry is read into [historyName] and [historyCity], and
  /// listeners are told when that changes either, so a header can name the
  /// venue while it loads.
  /// Every successful fetch then records exactly one visit, once the
  /// analysis is settled: the name the menu itself carries, else
  /// [hint]'s; [hint]'s city; the dish count; and, when the analysis
  /// succeeded, the score and the green and yellow counts. A failed fetch
  /// records nothing, and neither does [refresh].
  ///
  /// **The shared menu store (issue #312, D24).** Right after recording,
  /// and only when the user consents to AI analysis and the store is
  /// configured, the menu is uploaded in the background when it is news to
  /// the store from this device: the venue was never opened here before, or
  /// an analysis that counts ([AnalysisEngine.countsAsAnalysis]: an LLM or
  /// Keton one) was made in this open, or the cached analysis that counts
  /// is newer than the previous visit (a
  /// background fetch or a scan saved it since). A rules analysis is never
  /// news after the first visit, since it is never reused and would upload
  /// on every open: a menu only the rules judged uploads once, on its first
  /// visit, without an analysis. An analysis rides along only when it
  /// counts (an LLM or Keton one). [lastUpload] completes when that upload
  /// does;
  /// its result is never shown. **Except** when the analysis arrived with
  /// the fetch ([MenuFetched.analysis], KetoClub's backend answering with
  /// the menu and its analysis, D25): the backend already stored both, so
  /// nothing is uploaded unless an analysis that counts was made on this
  /// device in this open after all (issue #331).
  ///
  /// Never throws.
  Future<void> open(
    VenueRef ref, {
    bool forceRefresh = false,
    VenueOpenHint? hint,
  }) async {
    final generation = ++_generation;
    // A name the user gave this menu here outranks the opener's (#457).
    final openHint = _renamed ? null : hint;
    _ref = ref;
    _phase = LoadPhase.fetching;
    _pageFilter = null;
    // A retry starts from a clean slate (issue #287): the last failure's
    // copy gives way to the loading state at once.
    _fetchFailure = null;
    _fetchStatusCode = null;
    _fetchPdfFailure = null;
    if (openHint != null) {
      _historyName = openHint.name ?? _historyName;
      _historyCity = openHint.city ?? _historyCity;
    }
    notifyListeners();

    _openRef = ref;
    final appSettings = await _settings.read();
    if (!_isCurrent(generation)) return;
    _filter = appSettings.lastFilter ?? appSettings.filter;
    _dishNotes = await _notes.readAll(ref);
    final previous = await _history.read(ref);
    if (!_isCurrent(generation)) return;
    // The opener's hint outranks what the history remembers (#312), and
    // both live here, so a rename (#457) can replace them on screen.
    final knownName = _renamed
        ? _historyName
        : openHint?.name ?? previous?.name;
    final knownCity = _renamed
        ? _historyCity
        : openHint?.city ?? previous?.city;
    if (knownName != _historyName || knownCity != _historyCity) {
      _historyName = knownName;
      _historyCity = knownCity;
      notifyListeners();
    }

    final fetchResult = await _repository.load(ref, forceRefresh: forceRefresh);
    // Superseded or disposed while fetching (issue #287): nothing below
    // runs, so neither the last venue nor a visit is written for it.
    if (!_isCurrent(generation)) return;
    switch (fetchResult) {
      case MenuFetched(
        menu: final fetchedMenu,
        :final fromCache,
        :final staleReason,
        analysis: final fetchedAnalysis,
      ):
        _menu = fetchedMenu;
        _isFromCache = fromCache;
        _staleReason = staleReason;
        _fetchFailure = null;
        _fetchStatusCode = null;
        _fetchPdfFailure = null;
        // A successful open is remembered so the Explore screen can offer
        // to resume it (issue #55); a failed one is not.
        // Onto the latest stored settings, not the ones read before the
        // fetch, so a change made during a slow load survives (#287).
        await _settings.update((latest) => latest.copyWith(lastVenue: ref));

        final options = _optionsFrom(appSettings);
        // An analysis that came with the fetch is this open's answer,
        // whatever engine made it: a server-side rules(reason) is shown at
        // once with its reason and Retry, never asked of Gemini a second
        // time (issue #483, D25). Only without one is the cache consulted.
        final reusable =
            _arrivedReusable(fetchedAnalysis, fetchedMenu, options) ??
            _reusableAnalysis(
              await _repository.cached(ref),
              fetchedMenu,
              options,
            );
        if (!_isCurrent(generation)) return;
        if (reusable != null) {
          _analysis = reusable;
        } else {
          await _classify(ref, fetchedMenu, options);
        }
        if (!_isCurrent(generation)) return;
        await _recordVisit(
          ref,
          fetchedMenu,
          hint: openHint,
          previous: previous,
          classified: reusable == null,
          analysedByFetch: fetchedAnalysis != null,
          generation: generation,
        );
      case MenuFetchFailed(:final reason, :final statusCode, :final pdfFailure):
        _menu = null;
        _analysis = null;
        _isFromCache = false;
        _staleReason = null;
        _fetchFailure = reason;
        _fetchStatusCode = statusCode;
        _fetchPdfFailure = pdfFailure;
    }

    if (!_isCurrent(generation)) return;
    _phase = LoadPhase.idle;
    notifyListeners();
  }

  /// Records [ref]'s visit after [open] fetched [menu] and settled its
  /// analysis, refreshes [historyName] and [historyCity] from what was
  /// recorded, and starts the upload [open] describes when it is due.
  ///
  /// [previous] is the entry read before the fetch, [classified] whether
  /// this open ran the classifier rather than reusing a cached analysis,
  /// [analysedByFetch] whether the fetch itself carried an analysis (D25),
  /// and [generation] the load this visit belongs to.
  ///
  /// The upload asks for the consent stored **now**, read just before it
  /// starts (issue #456): an analysis can take half a minute, and consent
  /// withdrawn in Settings meanwhile means nothing is uploaded.
  Future<void> _recordVisit(
    VenueRef ref,
    Menu menu, {
    required VenueOpenHint? hint,
    required VisitEntry? previous,
    required bool classified,
    required bool analysedByFetch,
    required int generation,
  }) async {
    final analysis = _analysis;
    final counts = analysis is MenuAnalysed
        ? VerdictCounts.of(menu, analysis)
        : null;
    final name = menu.venueName ?? hint?.name;
    final city = hint?.city;
    await _history.recordVisit(
      ref,
      name: name,
      city: city,
      dishCount: listedDishCount(menu),
      score: counts?.score,
      greenCount: counts?.green,
      yellowCount: counts?.yellow,
    );
    // The store never lets a null erase a recorded value, so what it now
    // holds is what was written, else what it held before.
    _historyName = name ?? previous?.name;
    _historyCity = city ?? previous?.city;

    if (!_menuStore.isConfigured) return;
    final consentGiven = (await _settings.read()).estimationConsentGiven;
    if (!consentGiven || !_isCurrent(generation)) return;
    // Only an analysis that counts (an LLM or Keton one) is news: a rules
    // result is never reused, so counting it would upload on every open.
    final counted = analysis is MenuAnalysed && analysis.engine.countsAsAnalysis
        ? analysis
        : null;
    final fresh = counted != null && classified;
    final newer =
        counted != null &&
        previous != null &&
        counted.analysedAt.isAfter(previous.lastOpenedAt);
    // The backend that answered with the menu and its analysis stored
    // both (D24, D25); only an analysis that counts made here since is
    // news.
    if (analysedByFetch && !fresh) return;
    if (previous != null && !fresh && !newer) return;
    _startUpload(ref, menu, counted);
  }

  /// Sends [menu] and [analysis] (null when none that counts was made)
  /// to the shared menu store under [historyName] and [historyCity], in
  /// the background; [lastUpload] tracks it.
  void _startUpload(VenueRef ref, Menu menu, MenuAnalysed? analysis) {
    final upload = MenuUpload(
      ref: ref,
      venueName: _historyName,
      city: _historyCity,
      menu: menu,
      analysis: analysis,
    );
    final pending = _menuStore.upload(upload).then((_) {});
    _lastUpload = pending;
    unawaited(pending);
  }

  /// Whether the open menu is a scanned one, whose name and city the user
  /// may set with [renameVisit] (issue #315); a venue from a platform
  /// carries its own.
  bool get canRename => _ref?.source == MenuSource.scan;

  /// Names the open scanned menu [name] in [city] (issue #315): both are
  /// trimmed and an empty one becomes null, which clears it.
  ///
  /// Writes the visit history, updates [historyName] and [historyCity],
  /// and tells listeners. Then, when the user consents to AI analysis,
  /// the menu store is configured and a menu is loaded, uploads the menu
  /// again under the new name and city ([lastUpload] tracks it), with the
  /// analysis only when it counts (an LLM or Keton one). A no-op before
  /// [open].
  Future<void> renameVisit({
    required String? name,
    required String? city,
  }) async {
    final ref = _ref;
    if (ref == null) return;
    final cleanName = _blankToNull(name);
    final cleanCity = _blankToNull(city);
    await _history.rename(ref, name: cleanName, city: cleanCity);
    _historyName = cleanName;
    _historyCity = cleanCity;
    _renamed = true;
    notifyListeners();

    final menu = _menu;
    if (menu == null || !_menuStore.isConfigured) return;
    final appSettings = await _settings.read();
    if (!appSettings.estimationConsentGiven) return;
    final analysis = _analysis;
    _startUpload(
      ref,
      menu,
      analysis is MenuAnalysed && analysis.engine.countsAsAnalysis
          ? analysis
          : null,
    );
  }

  /// [value] trimmed, or null when nothing is left of it.
  static String? _blankToNull(String? value) {
    final trimmed = value?.trim();
    return trimmed == null || trimmed.isEmpty ? null : trimmed;
  }

  /// Force-refetches the venue last passed to [open], skipping
  /// classification when the refetched menu's dish text is unchanged
  /// (architecture.md §6.4, §10 row 1).
  ///
  /// A no-op when [open] has never been called — there is nothing to
  /// refetch. Compares [TextNormaliser.menuFingerprint] of the menu shown
  /// before this call against the refetched one: equal fingerprints keep
  /// [analysis] exactly as it was (only [menu] — and so [fetchedAt] —
  /// moves forward), spending no classifier call; a changed fingerprint
  /// reclassifies and persists the new result exactly as [open] does. So
  /// does an unchanged fingerprint whose analysis was made under options
  /// other than the user's current ones — a net-carb limit changed since
  /// [open], say (issue #57). Except that a refetch which carried its own
  /// model analysis under the current options ([MenuFetched.analysis],
  /// KetoClub's backend, D25) shows that one instead of classifying again
  /// (issue #331).
  ///
  /// A refetch that fails outright (no adapter succeeded and nothing was
  /// cached to fall back to — the only way [MenuRepository.load] returns
  /// [MenuFetchFailed] once a menu is already showing) leaves [menu] and
  /// [analysis] untouched and surfaces the failure reason through
  /// [staleReason], the same "still shows the last good menu" contract
  /// [MenuRepository.load] itself upholds when a cached menu exists. It
  /// is far more common for that contract to be upheld one layer down:
  /// [MenuRepository.load] itself falls back to a cached menu on a
  /// failed fetch, returning [MenuFetched] with `fromCache: true` rather
  /// than [MenuFetchFailed] — that path is handled by the same branch
  /// [open] uses, below.
  Future<void> refresh() async {
    final currentRef = _ref;
    if (currentRef == null || isLoading) return;
    final generation = ++_generation;
    final previousMenu = _menu;
    final previousAnalysis = _analysis;

    _phase = LoadPhase.fetching;
    notifyListeners();

    final fetchResult = await _repository.load(currentRef, forceRefresh: true);
    if (!_isCurrent(generation)) return;
    switch (fetchResult) {
      case MenuFetched(
        menu: final fetchedMenu,
        :final fromCache,
        :final staleReason,
        analysis: final fetchedAnalysis,
      ):
        final unchanged =
            previousMenu != null &&
            TextNormaliser.menuFingerprint(previousMenu) ==
                TextNormaliser.menuFingerprint(fetchedMenu);
        _menu = fetchedMenu;
        _isFromCache = fromCache;
        _staleReason = staleReason;
        _fetchFailure = null;
        _fetchStatusCode = null;
        _fetchPdfFailure = null;
        final options = _optionsFrom(await _settings.read());
        if (!_isCurrent(generation)) return;
        if (unchanged &&
            previousAnalysis is MenuAnalysed &&
            options.matches(previousAnalysis.options)) {
          // The dish text did not change, and neither did the options
          // that decide what a verdict means (issue #57): keep the
          // analysis already on hand — only fetchedAt (read from _menu)
          // moves forward — and spend no classifier call
          // (architecture.md §6.4).
          _analysis = previousAnalysis;
        } else if (_arrivedReusable(fetchedAnalysis, fetchedMenu, options)
            case final arrived?) {
          // The fetch itself carried a model analysis under these options
          // (KetoClub's backend, D25; issue #331), and the repository has
          // already cached it: classifying again would spend a second call.
          _analysis = arrived;
        } else {
          await _classify(currentRef, fetchedMenu, options);
        }
      case MenuFetchFailed(:final reason):
        // Nothing fresh, and nothing stale either: keep exactly what was
        // already shown, and say why a refresh could not improve on it.
        _staleReason = reason;
        _isFromCache = true;
    }

    if (!_isCurrent(generation)) return;
    _phase = LoadPhase.idle;
    notifyListeners();
  }

  /// Classifies [menu] — already assigned to [menu] by the caller — and
  /// persists a successful result under [ref], moving [phase] through the
  /// classifying values on the way (issue #65).
  ///
  /// Clears [analysis] first and notifies, so the screen shows [menu]
  /// unjudged under a progress row while the engine runs, rather than
  /// the previous analysis — which may describe other dish text — or
  /// nothing at all.
  ///
  /// The classifier never throws by contract, but should anything below
  /// it break that, [phase] is put back to [LoadPhase.idle] on the way
  /// out, so the screen is never left on the progress row forever (issue
  /// #278). On a normal return the caller ends the phase, as before.
  Future<void> _classify(
    VenueRef ref,
    Menu menu,
    ClassificationOptions options,
  ) async {
    _analysis = null;
    _phase = LoadPhase.classifying;
    notifyListeners();

    final generation = _generation;
    var returned = false;
    try {
      final analysis = await _classifier.classify(menu, options: options);
      // Superseded or disposed while the engine ran (issue #287): apply
      // nothing, and leave [phase] to the load that superseded this one.
      if (!_isCurrent(generation)) {
        returned = true;
        return;
      }
      _analysis = analysis;
      if (analysis is MenuAnalysed) {
        await _repository.saveAnalysis(ref, analysis);
      }
      returned = true;
    } finally {
      // Only a throw from below reaches here unreturned (issue #278); a
      // superseded load still never touches the newer load's [phase].
      if (!returned && _isCurrent(generation)) {
        _phase = LoadPhase.idle;
        notifyListeners();
      }
    }
  }

  /// Moves [phase] to the classifying value naming [engine], notifying
  /// only when that changes it.
  ///
  /// Ignored outside the classifying phases, so a listener invoked after
  /// the load it belonged to has finished cannot put the screen back
  /// into a progress state.
  void _onEngineStarted(ClassifyingEngine engine) {
    if (!_phase.isClassifying) return;
    final next = switch (engine) {
      ClassifyingEngine.llm => LoadPhase.classifyingLlm,
      ClassifyingEngine.rules => LoadPhase.classifyingRules,
    };
    if (next == _phase) return;
    _phase = next;
    notifyListeners();
  }

  /// Re-runs classification on the already-loaded [menu], spending no
  /// new fetch (issue #68) — the retry action for an analysis failure
  /// shown above the dish list. Unlike [refresh], this never calls
  /// [MenuRepository.load]: the menu itself was not the problem, so
  /// there is nothing about it worth refetching, and a second Wolt
  /// request would cost a cache-freshness check the user never asked for.
  ///
  /// A no-op when [open] has not yet produced a [menu]. Persists a
  /// successful [MenuAnalysed] through the repository exactly as [open]
  /// does, so the next [open] can reuse it. A no-op while a load is
  /// running ([isLoading], issue #287), as [refresh] is.
  Future<void> reanalyse() async {
    final currentMenu = _menu;
    final currentRef = _ref;
    if (currentMenu == null || currentRef == null || isLoading) return;
    final generation = ++_generation;

    // Loading from the first synchronous moment, like open(); the
    // listeners hear about it once _classify notifies. Classified through
    // the same path open() and refresh() use, so [phase] names the engine
    // while the retry runs (issue #65).
    _phase = LoadPhase.classifying;
    final options = _optionsFrom(await _settings.read());
    if (!_isCurrent(generation)) return;
    await _classify(currentRef, currentMenu, options);

    if (!_isCurrent(generation)) return;
    _phase = LoadPhase.idle;
    notifyListeners();
  }

  /// The [ClassificationOptions] [settings] ask for: consent, the
  /// net-carb limit (issue #57), and the dietary constraints the three
  /// "Your keto rules" toggles switch on (issue #56), in the fixed order
  /// [ClassificationOptions.dietaryConstraintsFor] gives them.
  ClassificationOptions _optionsFrom(AppSettings settings) {
    final generation = _generation;
    return ClassificationOptions.fromSettings(
      settings,
      // The engine that picks up these options reports itself here, so
      // [phase] can name it (issue #65). An observer only: it takes no
      // part in [ClassificationOptions.matches] or equality. Heard only
      // while the load these options were built for is current (#287).
      onEngineStarted: (engine) {
        if (_isCurrent(generation)) _onEngineStarted(engine);
      },
    );
  }

  /// [analysis], the one that arrived with the fetch of [menu], when
  /// [_reusableAnalysis] would reuse it had it been cached — except that
  /// its engine does not matter: a rules result the server stamped with
  /// its reason is an answer too, and classifying again would ask the
  /// model a second time for the same menu (issue #483). Else null.
  static MenuAnalysed? _arrivedReusable(
    MenuAnalysed? analysis,
    Menu menu,
    ClassificationOptions options,
  ) => analysis == null
      ? null
      : _reusableAnalysis(
          CachedMenu(menu: menu, analysis: analysis),
          menu,
          options,
          anyEngine: true,
        );

  /// [cached]'s analysis when [open] may show it for [fetched] under
  /// [options] instead of classifying again, or null when it must
  /// classify. See [open] for the three conditions.
  ///
  /// [anyEngine] lifts the "counts as an analysis" condition, for one
  /// that arrived with this very fetch ([_arrivedReusable]).
  static MenuAnalysed? _reusableAnalysis(
    CachedMenu? cached,
    Menu fetched,
    ClassificationOptions options, {
    bool anyEngine = false,
  }) {
    if (cached == null) return null;
    final analysis = cached.analysis;
    if (analysis is! MenuAnalysed) return null;
    if (!anyEngine && !analysis.engine.countsAsAnalysis) return null;
    if (!options.estimationConsentGiven) return null;
    if (TextNormaliser.menuFingerprint(cached.menu) !=
        TextNormaliser.menuFingerprint(fetched)) {
      return null;
    }
    if (!options.matches(analysis.options)) return null;
    // Issue #213: a cached result from a previous schema version may have
    // stale green verdicts that the new parser would demote. Re-analyse
    // rather than show a potentially wrong green.
    if (analysis.schemaVersion != MenuResponseParser.schemaVersion) {
      return null;
    }
    return analysis;
  }

  /// Sends [question] to the LLM, grounded in the current [analysis].
  ///
  /// Guards: no-ops when [_answerer] is null, when [analysis] is not a
  /// [MenuAnalysed] whose engine answers questions
  /// ([AnalysisEngine.answersQuestions]: not a Keton or rules result; a
  /// question goes to Gemini, so a Keton result sends nothing, issue #531),
  /// when [question] is blank after
  /// trimming, or when a question is already in flight. With the
  /// AI-analysis consent withdrawn since the menu was analysed, nothing is
  /// sent and the ask fails as [MenuAnalysisFailureReason.consentWithheld]
  /// (issue #279). The question is
  /// never persisted, never logged, and never stored in the Hive cache or
  /// [SettingsStore] (architecture.md D8; issue #214).
  ///
  /// Transitions [questionState]: idle/answered/failed → loading → answered
  /// or failed.
  Future<void> askQuestion(String question) async {
    final answerer = _answerer;
    if (answerer == null) return;
    final menu = _menu;
    final analysis = _analysis;
    if (menu == null || analysis is! MenuAnalysed) return;
    if (!analysis.engine.answersQuestions) return;
    if (_questionState == QuestionState.loading) return;
    final trimmed = question.trim();
    if (trimmed.isEmpty) return;
    if (trimmed.length > menuQuestionMaxLength) return;

    _questionState = QuestionState.loading;
    _questionAnswer = null;
    _questionFailure = null;
    notifyListeners();

    // Consent is read at every ask, not taken from when the menu was
    // analysed: withdrawn in Settings since, nothing is sent (issue #279).
    final settings = await _settings.read();
    if (!settings.estimationConsentGiven) {
      _questionState = QuestionState.failed;
      _questionFailure = MenuAnalysisFailureReason.consentWithheld;
      notifyListeners();
      return;
    }

    // The question is in the user prompt only, never logged or persisted.
    final result = await answerer.ask(menu, analysis, trimmed);
    switch (result) {
      case MenuQuestionAnswered():
        _questionState = QuestionState.answered;
        _questionAnswer = result;
        _questionFailure = null;
      case MenuQuestionFailed():
        _questionState = QuestionState.failed;
        _questionAnswer = null;
        _questionFailure = result.reason;
    }
    notifyListeners();
  }

  /// Resets the question sheet to idle, discarding any previous answer or
  /// failure. A no-op when already idle.
  void dismissQuestion() {
    if (_questionState == QuestionState.idle) return;
    _questionState = QuestionState.idle;
    _questionAnswer = null;
    _questionFailure = null;
    notifyListeners();
  }

  /// Changes [filter], persists it as [AppSettings.lastFilter] (issue
  /// #55) so the next [open] restores it, and notifies listeners. Does
  /// not refetch or reclassify.
  Future<void> setFilter(MenuFilter filter) async {
    _filter = filter;
    notifyListeners();
    await _settings.update((latest) => latest.copyWith(lastFilter: filter));
  }

  /// Changes [query] and notifies listeners (issue #51). Does not refetch
  /// or reclassify — matching is done on [menu]'s already-loaded text, not
  /// sent anywhere.
  void setQuery(String query) {
    _query = query;
    notifyListeners();
  }

  /// Changes [pageFilter] to [page] (issue #300): null for every page,
  /// [scanPageUnknown] for dishes whose page is unknown, or a 1-based
  /// page number. Notifies listeners only when the value actually
  /// changes. Not persisted: a page belongs to one scan, so the next
  /// [open] starts from every page again.
  void setPageFilter(int? page) {
    if (page == _pageFilter) return;
    _pageFilter = page;
    notifyListeners();
  }

  /// Saves [note] as the personal note for [dishId] on the open venue
  /// (issue #52), and notifies listeners once it is written.
  ///
  /// A blank [note] (empty once trimmed) clears the note instead of
  /// writing an empty string — the note editor's Save and Clear actions
  /// end up doing the same thing when the field was emptied by hand.
  /// A no-op, including no notify, when [open] has never been called:
  /// there is no venue to attribute the note to.
  Future<void> setNote(String dishId, String note) async {
    final ref = _openRef;
    if (ref == null) return;
    final trimmed = note.trim();
    if (trimmed.isEmpty) {
      await clearNote(dishId);
      return;
    }
    await _notes.write(ref, dishId, trimmed);
    _dishNotes = {..._dishNotes, dishId: trimmed};
    notifyListeners();
  }

  /// Removes the personal note for [dishId] on the open venue, and
  /// notifies listeners once it is removed. A no-op, including no
  /// notify, when [open] has never been called or when [dishId] carries
  /// no note.
  Future<void> clearNote(String dishId) async {
    final ref = _openRef;
    if (ref == null || !_dishNotes.containsKey(dishId)) return;
    await _notes.delete(ref, dishId);
    final updated = Map<String, String>.from(_dishNotes)..remove(dishId);
    _dishNotes = updated;
    notifyListeners();
  }

  /// Every [AnalysedDish] in [analysis], keyed by [AnalysedDish.dishId], or
  /// empty when [analysis] is not a [MenuAnalysed].
  Map<String, AnalysedDish> _analysedById() {
    final currentAnalysis = _analysis;
    if (currentAnalysis is! MenuAnalysed) {
      return const <String, AnalysedDish>{};
    }
    return {for (final dish in currentAnalysis.dishes) dish.dishId: dish};
  }

  /// Whether [verdict] passes the current carb budget, if one is set.
  ///
  /// Null budget → always true (no budget active).
  /// Null verdict → always true (no analysis yet, so never hide).
  /// Null [AnalysedDish.netCarbsEstimate] → always true (estimate-less
  /// dishes are never filtered out: the budget only trims dishes the LLM
  /// estimated, and silently hiding estimate-less dishes would misrepresent
  /// the menu).
  /// Otherwise passes when the estimate is ≤ the budget (inclusive).
  bool _matchesBudget(AnalysedDish? verdict) {
    final budget = _carbBudget.budgetGrams;
    if (budget == null) return true;
    if (verdict == null) return true;
    final estimate = verdict.netCarbsEstimate;
    if (estimate == null) return true;
    return estimate <= budget;
  }

  /// Whether [verdict] belongs in [visibleRows] under the current
  /// [filter]. An exhaustive switch with no `default`: adding a
  /// [MenuFilter] value without updating this function is a compile error
  /// (architecture.md §10).
  bool _matchesFilter(AnalysedDish? verdict) => switch (_filter) {
    MenuFilter.greenOnly => verdict?.verdict == DishVerdict.orderAsIs,
    MenuFilter.greenAndYellow =>
      verdict?.verdict == DishVerdict.orderAsIs ||
          verdict?.verdict == DishVerdict.modifiable,
    MenuFilter.yellowOnly => verdict?.verdict == DishVerdict.modifiable,
    MenuFilter.redOnly => verdict?.verdict == DishVerdict.nonKeto,
    MenuFilter.all => true,
  };
}
