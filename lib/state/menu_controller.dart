import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:ketoclub/models/analysis.dart';
import 'package:ketoclub/models/diet_profile.dart';
import 'package:ketoclub/models/dish_facts.dart';
import 'package:ketoclub/models/failures.dart';
import 'package:ketoclub/models/menu.dart';
import 'package:ketoclub/models/menu_facts_failure.dart';
import 'package:ketoclub/models/place.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/services/classifier/classifier_router.dart';
import 'package:ketoclub/services/classifier/menu_classifier.dart';
import 'package:ketoclub/services/community/menu_store_client.dart';
import 'package:ketoclub/services/facts/menu_facts_service.dart';
import 'package:ketoclub/services/menu/menu_repository.dart';
import 'package:ketoclub/services/menu/platform_menu_adapter.dart';
import 'package:ketoclub/services/storage/menu_cache.dart';
import 'package:ketoclub/services/storage/notes_store.dart';
import 'package:ketoclub/services/storage/settings_store.dart';
import 'package:ketoclub/services/storage/visit_history_store.dart';
import 'package:ketoclub/state/diet_preferences_controller.dart';
import 'package:ketoclub/state/name_place_controller.dart';
import 'package:ketoclub/utils/constants.dart';
import 'package:ketoclub/utils/diet_menu.dart';
import 'package:ketoclub/utils/dish_kind.dart';
import 'package:ketoclub/utils/menu_name.dart';
import 'package:ketoclub/utils/text_normaliser.dart';
import 'package:ketoclub/utils/venue_route.dart';
import 'package:ketoclub/utils/verdict_counts.dart';

/// Which step of loading a menu [MenuController] is in (issue #65), so the
/// menu screen can say what it is waiting for rather than show a bare
/// spinner.
///
/// The two classifying values come from the engines themselves, never
/// from a guess in the controller: the controller enters [classifying]
/// when it calls the classifier, and moves to [classifyingRules] only when
/// the rule engine announces itself through
/// [ClassificationOptions.onEngineStarted]. A request to KetoClub's server
/// stays [classifying], and a fallback after it failed reads as
/// [classifyingRules] — the controller never restates the router's rules
/// to predict which engine will run.
///
/// A wait is over the moment its answer is on screen (issue #626): the
/// classifying values end when the analysis arrives, not when it has been
/// stored, so the "Applying the rules…" strip never stands beside the
/// verdicts it was waiting for. [settling] covers what is left.
enum LoadPhase {
  /// Nothing is loading: no call is in flight, or the last one finished.
  idle,

  /// The menu itself is being fetched (or read from cache).
  fetching,

  /// The classifier has been called, but the rule engine has not
  /// announced itself: KetoClub's server may be answering.
  classifying,

  /// The on-device rule engine is running — because it was the only one
  /// allowed, or because the request to KetoClub's server just failed and
  /// it is the fallback.
  classifyingRules,

  /// The answer is in and on screen: the analysis, or why there is none.
  /// What is left is the controller's own bookkeeping, storing the
  /// analysis and recording the visit, which is nothing to wait for, so no
  /// loader is shown for it (issue #626). Still a load in flight: a
  /// refresh or a retry is refused until it ends.
  settling;

  /// Whether this is one of the two classifying phases.
  bool get isClassifying => this == classifying || this == classifyingRules;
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
/// consent, with the net-carb limit and dietary constraints at their
/// defaults since those settings were removed — and reuses the analysis
/// cached beside the menu only when that analysis answered the same
/// question: see [open] for the full rule. The comparison is
/// [ClassificationOptions.matches] against the [MenuAnalysed.options] every
/// classifier records, so an analysis an older build cached under another
/// limit or a dietary toggle is made again. This controller owns the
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
  /// filter and analysis consent from a [SettingsStore] on every
  /// [open], and reads and writes the open venue's personal dish notes
  /// through a [NotesStore] (issue #52).
  ///
  /// The four services are positional and private. Private, because a widget
  /// reaches a service only through a controller's own API (architecture.md
  /// §5) and public fields would hand it a way around this class; positional,
  /// because a private field cannot be a named initializing formal in Dart and
  /// the alternative was suppressing a lint on every field. The types are
  /// distinct, so a misordered call does not compile.
  ///
  /// The optional [VisitHistoryStore] defaults to [NoVisitHistoryStore],
  /// which remembers nothing; the app passes the device's own (issue #307).
  ///
  /// The optional [MenuStoreClient] defaults to [NoMenuStoreClient], which
  /// sends nothing; the app passes the backend's (issue #312, D24).
  ///
  /// The optional [MenuFactsService] and [DietPreferencesController] are
  /// what judges a menu by other preferences than keto (D64). Without the
  /// second the choice is keto alone and the first is never asked.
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
    this._notes, [
    this._history = const NoVisitHistoryStore(),
    this._menuStore = const NoMenuStoreClient(),
    this._facts = const NoMenuFactsService(),
    this._preferences,
  ]) {
    _preferences?.addListener(_onPreferencesChanged);
  }

  final MenuRepository _repository;
  final MenuClassifier _classifier;
  final SettingsStore _settings;
  final NotesStore _notes;

  /// The menus opened on this device (issue #307): [open] reads the
  /// venue's entry for [historyName] and [historyCity], and records every
  /// successful open in it (issue #312).
  final VisitHistoryStore _history;

  /// Contributes a fetched menu to the shared menu store (issue #312,
  /// D24); see [open] for when.
  final MenuStoreClient _menuStore;

  /// Reads what each dish holds, for [judgedByPreferences].
  final MenuFactsService _facts;

  /// The person's preferences, or null where only keto is judged.
  final DietPreferencesController? _preferences;

  /// The facts of [menu], or null until they are read. Kept so that a
  /// changed choice is judged again with no request.
  MenuFacts? _menuFacts;

  DietMenuReport? _dietReport;

  MenuFactsFailureReason? _factsFailure;

  /// Whether the last answer for [menu] was sought by the preferences.
  bool _answeredByPreferences = false;

  /// The name the visit history holds for the open venue; see
  /// [historyName].
  String? _historyName;

  /// The city the visit history holds for the open venue; see
  /// [historyCity].
  String? _historyCity;

  /// The restaurant the user picked for the open menu; see [place].
  RestaurantPlace? _place;

  /// Whether the user shared the open menu at [_place]; see [placeShared].
  bool _placeShared = false;

  /// The upload [open] last started, or an already-complete future when
  /// none has been; see [lastUpload].
  Future<void> _lastUpload = Future<void>.value();

  @override
  void dispose() {
    _disposed = true;
    // Retires whatever load is in flight: its results land on nothing.
    _generation++;
    _preferences?.removeListener(_onPreferencesChanged);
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

  LoadPhase _phase = LoadPhase.idle;
  Menu? _menu;

  /// The preferences the menu is judged by; never empty.
  Set<DietProfile> get dietProfiles =>
      _preferences?.profiles ?? AppSettings.defaultDietProfiles;

  /// Whether the verdicts are the phone's own, worked out from the dishes'
  /// facts (D64): any choice but keto alone, which is answered as it
  /// always was. A menu judged so shows no keto verdict and no keto score.
  bool get judgedByPreferences => needsDishFacts(dietProfiles);

  /// Why [menu] has no verdicts under [dietProfiles], or null.
  MenuFactsFailureReason? get factsFailure =>
      judgedByPreferences && _analysis == null ? _factsFailure : null;

  /// What to show beside the verdict of the dish [dishId], or null for a
  /// verdict that is not by the preferences.
  DietDishReport? dietReportFor(String dishId) {
    final report = _dietReport;
    return report != null && identical(report.analysis, _analysis)
        ? report.byDish[dishId]
        : null;
  }

  /// How many of the judged food dishes suit [dietProfiles] as they are,
  /// in percent, or null when none was judged.
  int? get fitPercent {
    final counts = _counts;
    return counts.total == 0
        ? null
        : (counts.green * 100 / counts.total).round();
  }

  /// The job KetoClub's server started to judge the open menu's dishes
  /// past its per-request limit (architecture.md D38), as the answer shown
  /// named it: by the classifier ([ClassificationOptions.onDishesJobQueued])
  /// or with the fetch ([MenuFetched.dishesJob]). Null when none was
  /// named, and again once [adoptImprovement] put its verdicts in place.
  /// The menu screen hands it to the watcher that follows it.
  String? get dishesJob => _dishesJob;
  String? _dishesJob;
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

  /// The restaurant the user picked for the open menu with [namePlace]
  /// (issue #651), as the visit history remembers it; null when none was
  /// picked, and before [open] has read the history.
  RestaurantPlace? get place => _place;

  /// Whether the user shared the open menu with everyone at [place]
  /// (issue #651); false without a [place].
  bool get placeShared => _place != null && _placeShared;

  /// Whether the open menu can be named after its restaurant (issue #651):
  /// a menu is loaded, it came from a scan, a paste or a website
  /// ([isStorableSource]), and this build has a menu store, which is the
  /// map the step puts it on.
  ///
  /// Never for a menu the map opened by its restaurant's place
  /// ([isPlaceRef], issue #722): that restaurant is on the map already,
  /// named and placed, so there is nothing to ask.
  bool get canNamePlace {
    final ref = _ref;
    return _menu != null &&
        ref != null &&
        isStorableSource(ref.source) &&
        !isPlaceRef(ref) &&
        _menuStore.isConfigured;
  }

  /// Whether the open menu could be shared once named (issue #651): it can
  /// be named ([canNamePlace]) and is in a language an engine answers
  /// (D40); a menu in any other language is never stored.
  bool get canSharePlace {
    final menu = _menu;
    return canNamePlace &&
        menu != null &&
        unservedLanguageFailure(menu) == null;
  }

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

  /// Whether the server's second pass over the open menu's dishes past
  /// its limit is being followed (architecture.md D38; issues #578, #605):
  /// a Keton analysis is shown, and the screen said through
  /// [followSecondPass] that the job judging the rest is still running.
  ///
  /// While true, a verdict Keton did not give yet ([isStillChecking]) is
  /// drawn as not final, is in no verdict count and not in the keto score,
  /// and is listed under no verdict filter; [stillCheckingCount] says how
  /// many food dishes that leaves out.
  bool get checkingRest => _checkingRest && engine is ModelEngine;
  bool _checkingRest = false;

  /// Tells this controller whether the job judging the open menu's dishes
  /// past the server's limit is still being followed ([checkingRest]),
  /// as the menu screen's watcher of that job knows it. Listeners are told
  /// only when this changes.
  void followSecondPass({required bool following}) {
    if (_checkingRest == following) return;
    _checkingRest = following;
    notifyListeners();
  }

  /// Whether [verdict] is still being checked (issues #578, #605): while
  /// [checkingRest], a verdict with no confidence is the quick one the
  /// rules gave a dish past the server's limit, which Keton's may replace.
  bool isStillChecking(AnalysedDish? verdict) =>
      verdict != null && verdict.confidence == null && checkingRest;

  /// How many food dishes are still being checked ([isStillChecking]) and
  /// so left out of the verdict counts and the keto score until Keton's
  /// verdicts arrive (issue #605); 0 when [checkingRest] is false.
  int get stillCheckingCount => _counts.stillChecking;

  /// A rough "how keto-friendly is this menu" score out of 10, or null
  /// when [analysis] is not a [MenuAnalysed] — see `utils/keto_score.dart`
  /// for the formula and the judgement calls behind it, and
  /// [VerdictCounts] for which dishes feed it (food only, D21; a dish
  /// still being checked is left out, #605). Never render a fallback
  /// number in its place; a null here means "not computable", not zero.
  double? get ketoScoreOutOfTen => _counts.score;

  /// How many *food* dishes in [analysis] were classified
  /// [DishVerdict.orderAsIs] (green); 0 when there is no [MenuAnalysed]
  /// result. A drink or an extra (D21, `dishKindOf`) is still listed under
  /// its verdict but never counted here; a notice line is neither counted
  /// nor listed (issue #445, [restaurantNotices]); a dish still being
  /// checked is counted in [stillCheckingCount] instead (issue #605).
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
  /// ([VerdictCounts.of], D21), leaving out the verdicts still being
  /// checked while [checkingRest] (issue #605). Computed once per (menu,
  /// analysis, [checkingRest]) rather than per getter: the kind of every
  /// dish is a regex pass over the whole menu, and a build reads four of
  /// these getters.
  VerdictCounts get _counts {
    final currentMenu = _menu;
    final currentAnalysis = _analysis;
    if (currentMenu == null || currentAnalysis is! MenuAnalysed) {
      return VerdictCounts.zero;
    }
    final checking = checkingRest;
    final memo = _countsMemo;
    if (memo != null &&
        identical(memo.menu, currentMenu) &&
        identical(memo.analysis, currentAnalysis) &&
        memo.checking == checking) {
      return memo.counts;
    }
    final counts = VerdictCounts.of(
      currentMenu,
      currentAnalysis,
      leaveOutUnconfirmed: checking,
    );
    _countsMemo = (
      menu: currentMenu,
      analysis: currentAnalysis,
      checking: checking,
      counts: counts,
    );
    return counts;
  }

  ({Menu menu, MenuAnalysed analysis, bool checking, VerdictCounts counts})?
  _countsMemo;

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

  /// Whether the verdict tiles count [dish] (D21): the rule
  /// [VerdictCounts.of] applies, a dish of unknown kind counting as food.
  bool _isCounted(Dish dish) =>
      (_kinds[dish.id] ?? DishKind.food).countsTowardScore;

  /// Whether [dish] is of a kind the verdict tiles and the keto score
  /// count (D21): food, as opposed to a drink or an extra. The menu
  /// screen's "Showing" line counts dishes by the same rule, so its number
  /// and the tiles count the same thing (issue #605, QA F7).
  bool countsTowardTiles(Dish dish) => _isCounted(dish);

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
    // [listedDishCount]'s rule over the memoised kinds: a screen reads this
    // on every notification, the menu's name included (issue #609).
    return currentMenu.allDishes.where((dish) => !_isNotice(dish)).length;
  }

  /// The names of [menu]'s first dishes, notice lines left out
  /// ([firstDishNamesOf]): what a pasted or scanned menu no one named is
  /// called, as the Recent list calls it (issue #609). Empty before a menu
  /// is loaded.
  List<String> get firstDishNames {
    final currentMenu = _menu;
    if (currentMenu == null) return const <String>[];
    return firstDishNamesOf(currentMenu, kinds: _kinds);
  }

  /// Which engine produced [analysis], or null before a [MenuAnalysed]
  /// result exists.
  AnalysisEngine? get engine {
    final currentAnalysis = _analysis;
    return currentAnalysis is MenuAnalysed ? currentAnalysis.engine : null;
  }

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
  ///
  /// **Under a verdict filter, only what the tiles count (issue #585).**
  /// The tiles count food only ([VerdictCounts.of], D21), so a verdict
  /// filter keeps only the dishes whose kind counts, by the same rule
  /// ([DishKindCounting.countsTowardScore]): the "Skip: 6" tile lists six
  /// cards. A drink or an extra of that verdict is in [uncountedRows]
  /// instead. [MenuFilter.all] keeps every dish, as before.
  ///
  /// **A dish still being checked is under no verdict filter (issue
  /// #605).** While [checkingRest], a verdict Keton did not give yet is in
  /// no tile ([isStillChecking]), so a verdict filter lists it neither
  /// here nor in [uncountedRows]; [MenuFilter.all] lists it, marked.
  List<DishRow> get visibleRows => _rows(uncounted: false);

  /// The drinks and extras of the active verdict filter (issue #585): the
  /// dishes [visibleRows] leaves out because the tiles do not count them
  /// (D21), in the same order and under the same [query] and
  /// [pageFilter]. Empty under [MenuFilter.all], where [visibleRows] holds
  /// them, and when there is no [MenuAnalysed] result.
  List<DishRow> get uncountedRows {
    if (_filter == MenuFilter.all || analysis is! MenuAnalysed) {
      return const <DishRow>[];
    }
    return _rows(uncounted: true);
  }

  /// [visibleRows] (when [uncounted] is false) or [uncountedRows] (when it
  /// is true, only ever under a verdict filter); see their docs.
  List<DishRow> _rows({required bool uncounted}) {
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
          if (_filter != MenuFilter.all &&
              (_isCounted(dish) == uncounted || isStillChecking(verdict))) {
            continue;
          }
          if (!_matchesQuery(dish, normalisedQuery)) continue;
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
  ///
  /// [unheadedCategory] is left out (issue #622): the dishes before a
  /// pasted or scanned menu's first heading sit under no section, so no
  /// chip names one.
  List<String> get visibleCategories {
    final unheaded = unheadedCategory;
    final seen = <String>{};
    final ordered = <String>[];
    for (final row in visibleRows) {
      if (row.category == unheaded) continue;
      if (seen.add(row.category)) ordered.add(row.category);
    }
    return ordered;
  }

  /// The name of the category a pasted or scanned menu files the dishes
  /// before its first heading under ([pastedCategoryId],
  /// [scannedCategoryId]), or null when [menu] has none: every platform
  /// and website menu, and a paste that opens with a heading.
  ///
  /// That name is a placeholder ("Pasted menu", "תפריט סרוק") which only
  /// repeats the source label under the menu's name, so the menu screen
  /// draws no heading over those dishes and no chip for them (issue
  /// #622). The category still counts in [categoryCount]: the sections
  /// after it are headed.
  String? get unheadedCategory {
    final currentMenu = _menu;
    if (currentMenu == null) return null;
    if (currentMenu.venueRef.source != MenuSource.scan) return null;
    for (final category in currentMenu.categories) {
      if (category.id == pastedCategoryId || category.id == scannedCategoryId) {
        return category.name;
      }
    }
    return null;
  }

  /// How many categories the menu's dishes sit in, whatever the filter or
  /// search leaves visible; 0 before a menu is loaded. A category holding
  /// only notices is not counted (issue #445). A menu of one category
  /// shows neither a chip row nor a heading (issue #593).
  int get categoryCount {
    final menu = _menu;
    if (menu == null) return 0;
    return <String>{for (final row in _allRows(menu)) row.category}.length;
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
  /// name the menu does not contain (a classifier can name a dish by what
  /// it read) still gets a row, a bare one built from the name alone: an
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
  ///   ([AnalysisEngine.countsAsAnalysis]: a Keton result). A rules result
  ///   is never reused: re-running the heuristic is free, and whatever
  ///   kept KetoClub's server from answering last time (no consent,
  ///   offline, a timeout) may have passed, so a fresh open deserves a
  ///   fresh try. A Keton result is reused whether or not the user still
  ///   consents to analysis (issue #641): it is already on this device, so
  ///   showing it sends nothing, and consent withholds only new requests;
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
  ///
  /// **A menu in a language no engine answers yet (D40)** — today English,
  /// [unservedLanguageFailure] — never reuses a cached analysis or one that
  /// came with the fetch: it goes to the classifier, whose router answers
  /// it with that failure and runs no engine, so no verdict, score or
  /// waiter line is shown. Nor is it uploaded.
  ///
  /// [filter] is reset on every call (issues #55, #625): to the filter
  /// last chosen on this menu when [ref] is the venue last opened
  /// ([AppSettings.lastVenue] with [AppSettings.lastFilter]), and to the
  /// user's stored default for any other menu, which then becomes the last
  /// venue with no last filter. [pageFilter] is reset to null, and [query]
  /// to empty when [ref] is not the menu this controller had open.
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
  /// and only when the user consents to analysis and the store is
  /// configured, the menu is uploaded in the background when it is news to
  /// the store from this device: the venue was never opened here before, or
  /// an analysis that counts ([AnalysisEngine.countsAsAnalysis]: a Keton
  /// one) was made in this open, or the cached analysis that counts
  /// is newer than the previous visit (a
  /// background fetch or a scan saved it since). A rules analysis is never
  /// news after the first visit, since it is never reused and would upload
  /// on every open: a menu only the rules judged uploads once, on its first
  /// visit, without an analysis. An analysis rides along only when it
  /// counts (a Keton one). [lastUpload] completes when that upload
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
    // Another menu starts with no search text (issue #625); a retry of
    // the same one keeps what the user typed.
    if (ref != _ref) _query = '';
    _ref = ref;
    _phase = LoadPhase.fetching;
    _pageFilter = null;
    _dishesJob = null;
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
    // The last filter belongs to the menu it was chosen on (issues #55,
    // #625): it is restored when that menu is opened again, and any other
    // menu opens under the default.
    _filter = appSettings.lastVenue == ref
        ? appSettings.lastFilter ?? appSettings.filter
        : appSettings.filter;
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
    // The place the user picked for this menu (issue #651) lives in its
    // visit, never on the menu, so the ref stays the content's (D23).
    _place = previous?.place;
    _placeShared = previous?.placeShared ?? false;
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
        :final dishesJob,
        :final storedName,
      ):
        _menu = fetchedMenu;
        _menuFacts = null;
        _isFromCache = fromCache;
        _staleReason = staleReason;
        _fetchFailure = null;
        _fetchStatusCode = null;
        _fetchPdfFailure = null;
        // The analysis that came with the fetch may have left dishes past
        // the server's limit to a background job (D38).
        _dishesJob = dishesJob;
        // A successful open is remembered so the Explore screen can offer
        // to resume it (issue #55); a failed one is not.
        // Onto the latest stored settings, not the ones read before the
        // fetch, so a change made during a slow load survives (#287).
        // The last filter goes with the venue it was chosen on (#625).
        await _settings.update(
          (latest) => latest.copyWith(
            lastVenue: ref,
            lastFilter: latest.lastVenue == ref ? latest.lastFilter : null,
          ),
        );

        final options = _optionsFrom(appSettings);
        // An analysis that came with the fetch is this open's answer,
        // whatever engine made it: a server-side rules(reason) is shown at
        // once with its reason and Retry, never classified a second time
        // (issue #483, D25). Only without one is the cache consulted.
        final classified = await _judge(
          ref,
          fetchedMenu,
          options,
          arrived: fetchedAnalysis,
        );
        if (!_isCurrent(generation)) return;
        await _recordVisit(
          ref,
          fetchedMenu,
          hint: openHint,
          previous: previous,
          storedName: storedName,
          classified: classified,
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
  /// [previous] is the entry read before the fetch, [storedName] the
  /// restaurant's name in KetoClub's store when the menu was read from it
  /// ([MenuFetched.storedName]), [classified] whether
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
    required String? storedName,
    required bool classified,
    required bool analysedByFetch,
    required int generation,
  }) async {
    final analysis = _analysis;
    // The history's score is keto's: verdicts by other preferences leave
    // the last one it recorded alone (D64).
    final counts = analysis is MenuAnalysed && analysis.engine is! FactsEngine
        ? VerdictCounts.of(menu, analysis)
        : null;
    // The store's name for a map restaurant's menu names it only when
    // nothing else does (issue #738): opened from a shared link on a device
    // that never opened it, no hint and no visit name it; a name the user
    // gave it outranks the store's.
    final name =
        menu.venueName ??
        hint?.name ??
        (previous?.name == null && !_renamed ? storedName : null);
    final city = hint?.city;
    await _history.recordVisit(
      ref,
      name: name,
      city: city,
      dishCount: listedDishCount(menu),
      score: counts?.score,
      greenCount: counts?.green,
      yellowCount: counts?.yellow,
      redCount: counts?.red,
    );
    // The store never lets a null erase a recorded value, so what it now
    // holds is what was written, else what it held before.
    _historyName = name ?? previous?.name;
    _historyCity = city ?? previous?.city;

    // A Wolt, 10bis, Tabit or Ontopo menu never goes to the shared store
    // (D39, #603), nor one in a language no engine answers yet (D40), nor
    // one the user has not put on the map at a place (#651).
    if (!_menuStore.isConfigured || !isStorableSource(ref.source)) return;
    if (unservedLanguageFailure(menu) != null) return;
    final place = _place;
    if (place == null || !_placeShared || !place.canGoOnMap) return;
    final consentGiven = (await _settings.read()).estimationConsentGiven;
    if (!consentGiven || !_isCurrent(generation)) return;
    // Only an analysis that counts (a Keton one) is news: a rules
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
    if (!fresh && !newer) return;
    _startUpload(_placeUpload(ref, menu, place, counted));
  }

  /// The upload of [menu] at [place], the restaurant the user picked
  /// (issue #651), named after it, with [analysis] (null when none that
  /// counts was made).
  static MenuUpload _placeUpload(
    VenueRef ref,
    Menu menu,
    RestaurantPlace place,
    MenuAnalysed? analysis,
  ) => MenuUpload(
    ref: ref,
    venueName: place.name,
    city: place.city,
    menu: menu,
    analysis: analysis,
    place: place,
  );

  /// Sends [upload] to the shared menu store in the background;
  /// [lastUpload] tracks it.
  void _startUpload(MenuUpload upload) {
    final pending = _menuStore.upload(upload).then((_) {});
    _lastUpload = pending;
    unawaited(pending);
  }

  /// The open menu's analysis when it counts (a Keton one), else null:
  /// the only analysis that ever travels with an upload.
  MenuAnalysed? get _countedAnalysis {
    final analysis = _analysis;
    return analysis is MenuAnalysed && analysis.engine.countsAsAnalysis
        ? analysis
        : null;
  }

  /// Names the open menu after the restaurant [place] the user picked
  /// (issue #651) and, when [share], puts it on KetoClub's map.
  ///
  /// The place, and whether it is shared, are kept in the menu's visit
  /// ([VisitHistoryStore.setPlace]), which names the visit after the
  /// place; [historyName], [historyCity], [place] and [placeShared] follow
  /// and listeners are told. The menu's reference is untouched (D23).
  ///
  /// It is shared only when [share] is ticked, this build has a menu
  /// store, the place lies on the map ([RestaurantPlace.canGoOnMap]), the
  /// menu is in a language an engine answers (D40) and the user's analysis
  /// consent is on (D24, D42); otherwise the answer is a
  /// [PlaceNamedOnDevice] naming the first of those that failed. A shared
  /// menu is uploaded at once, keyed by the place, with the analysis only
  /// when it counts, and the answer is the store's: [PlaceNamedAndShared]
  /// or [PlaceShareFailed]. From then on [open] sends it again whenever
  /// it has a newer analysis that counts. A menu the store took is kept
  /// on the device under the place too, so its pin says at once how it
  /// suits the user (issue #810). Never throws.
  Future<PlaceNamingOutcome> namePlace(
    RestaurantPlace place, {
    required bool share,
  }) async {
    final ref = _ref;
    final menu = _menu;
    if (ref == null || menu == null) {
      return const PlaceNamedOnDevice(PlaceKeptReason.notShared);
    }
    final consentGiven = (await _settings.read()).estimationConsentGiven;
    final kept = !share
        ? PlaceKeptReason.notShared
        : !_menuStore.isConfigured || !isStorableSource(ref.source)
        ? PlaceKeptReason.noStore
        : unservedLanguageFailure(menu) != null
        ? PlaceKeptReason.languageNotServed
        : !place.canGoOnMap
        ? PlaceKeptReason.outsideMap
        : !consentGiven
        ? PlaceKeptReason.consentOff
        : null;
    await _history.setPlace(ref, place, shared: kept == null);
    // Superseded or disposed meanwhile: the history holds the place, and
    // the upload below still goes; only this screen's state is not moved.
    if (ref == _ref && !_disposed) {
      _place = place;
      _placeShared = kept == null;
      _historyName = place.name;
      _historyCity = place.city ?? _historyCity;
      _renamed = true;
      notifyListeners();
    }
    if (kept != null) return PlaceNamedOnDevice(kept);

    final analysis = _countedAnalysis;
    final pending = _menuStore.upload(_placeUpload(ref, menu, place, analysis));
    _lastUpload = pending.then((_) {});
    final result = await pending;
    // Only now is the menu on the map this very one: a menu waiting for
    // review is not (D62).
    if (result is MenuStored) await _keepAsPlaced(menu, place, analysis);
    return switch (result) {
      MenuStored(:final created) => PlaceNamedAndShared(created: created),
      MenuQueuedForReview() => const PlaceSentForReview(),
      // D62: with nobody signed in nothing was sent; the name is kept.
      MenuStoreFailed(reason: MenuStoreFailureReason.signedOut) =>
        const PlaceNamedOnDevice(PlaceKeptReason.signedOut),
      MenuStoreFailed(:final reason) => PlaceShareFailed(reason),
    };
  }

  /// Keeps [menu], which the map now shows at [place], as opening it from
  /// its pin would (issue #810): under the place's own reference, with its
  /// [analysis], pinned when the one it replaces was.
  Future<void> _keepAsPlaced(
    Menu menu,
    RestaurantPlace place,
    MenuAnalysed? analysis,
  ) async {
    final ref = VenueRef(
      source: menu.venueRef.source,
      platformId: place.storeKey,
    );
    final kept = (await _repository.savedMenus()).where(
      (entry) => entry.ref == ref,
    );
    await _repository.restore(
      CachedMenu(
        menu: Menu(
          venueRef: ref,
          currency: menu.currency,
          fetchedAt: menu.fetchedAt,
          categories: menu.categories,
          venueName: place.name,
        ),
        analysis: analysis,
      ),
      pinned: kept.any((entry) => entry.pinned),
    );
  }

  /// Whether the open menu is a scanned one, whose name and city the user
  /// may set with [renameVisit] (issue #315); a venue from a platform
  /// carries its own.
  bool get canRename => _ref?.source == MenuSource.scan;

  /// Names the open scanned menu [name] in [city] (issue #315): both are
  /// trimmed and an empty one becomes null, which clears it.
  ///
  /// Writes the visit history, updates [historyName] and [historyCity],
  /// and tells listeners. A no-op before [open].
  ///
  /// The name and city are this device's own label for the menu: nothing
  /// is uploaded (issue #651). What the map shows is the restaurant the
  /// user picked with [namePlace], under that place's own name.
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
  }

  /// The venue the open menu belongs to: the one last passed to [open],
  /// or the improved scan's once [adoptImprovement] has replaced it; null
  /// before [open].
  VenueRef? get ref => _ref;

  /// Puts a background job's better answer in place (issue #568, D36, D38):
  /// [menu] and its [analysis], which arrived after the first answer was
  /// already on screen.
  ///
  /// **The same menu (D38).** When [menu] is the open menu's own reference
  /// (the job judged the dishes past the server's limit), only [analysis]
  /// is taken, and only when every verdict in it names a dish of the menu
  /// on screen: it is saved beside that menu, the visit's counts are
  /// recorded again, and it is shown. The menu itself is not replaced.
  ///
  /// **A scan's better reading (issue #568).** Otherwise both must be
  /// scans: the open one, and [menu], the server's better reading of the
  /// same pages.
  ///
  /// The better reading has other dishes, so another reference (a scan is
  /// addressed by its content fingerprint, D23). It takes the first
  /// reading's place everywhere, so the Recent tab lists the scan once:
  /// the menu and its analysis are stored under the new reference, the
  /// visit history records it under the name and city the first one had
  /// (the user's own, when they renamed it), and only then are the first
  /// reading's cache and history entries removed. The last venue moves
  /// with it when it was this scan. Nothing is uploaded: the server
  /// already holds what it read.
  ///
  /// Then [menu] and [analysis] are shown in place of the first reading,
  /// with the same filter, and listeners are told once. Any load still in
  /// flight is superseded. Returns whether the menu was replaced: false
  /// when nothing is open, when [menu] is another menu and the two are not
  /// both scans, or when [analysis] names a dish the open menu does not
  /// have. Never throws.
  Future<bool> adoptImprovement(Menu menu, MenuAnalysed analysis) async {
    final oldRef = _ref;
    final current = _menu;
    final newRef = menu.venueRef;
    if (oldRef == null || current == null) return false;
    // No verdicts for a menu in a language no engine answers yet (D40).
    if (unservedLanguageFailure(menu) != null) return false;
    if (newRef == oldRef) {
      return await _adoptVerdicts(oldRef, current, analysis);
    }
    if (oldRef.source != MenuSource.scan || newRef.source != MenuSource.scan) {
      return false;
    }
    final generation = ++_generation;
    final previous = await _history.read(oldRef);
    final name = _historyName ?? previous?.name ?? menu.venueName;
    final city = _historyCity ?? previous?.city;
    await _repository.store(menu);
    await _repository.saveAnalysis(newRef, analysis);
    final counts = VerdictCounts.of(menu, analysis);
    await _history.recordVisit(
      newRef,
      name: name,
      city: city,
      dishCount: listedDishCount(menu),
      score: counts.score,
      greenCount: counts.green,
      yellowCount: counts.yellow,
      redCount: counts.red,
    );
    // The restaurant the user picked goes with the menu (issue #651).
    final place = _place ?? previous?.place;
    if (place != null) {
      await _history.setPlace(
        newRef,
        place,
        shared: _place != null ? _placeShared : previous?.placeShared ?? false,
      );
      // Naming a place renames the visit; the name it had stays.
      await _history.rename(newRef, name: name, city: city);
    }
    if (newRef != oldRef) {
      // Written before the first reading is forgotten, so an interruption
      // leaves the scan listed twice rather than not at all.
      await _history.remove(oldRef);
      await _repository.remove(oldRef);
    }
    await _settings.update(
      (latest) => latest.lastVenue == oldRef
          ? latest.copyWith(lastVenue: newRef)
          : latest,
    );
    final notes = await _notes.readAll(newRef);
    // Disposed, or a later load started meanwhile: the stores already hold
    // the better reading, and the screen is no longer this one's to change.
    if (!_isCurrent(generation)) return false;
    _ref = newRef;
    _openRef = newRef;
    _menu = menu;
    _menuFacts = null;
    _analysis = analysis;
    _isFromCache = false;
    _staleReason = null;
    _historyName = name;
    _historyCity = city;
    _dishNotes = notes;
    _pageFilter = null;
    if (judgedByPreferences) {
      // The analysis that came is keto's; it is kept for keto, and the
      // better reading's dishes are judged by the choice (D64).
      final options = _optionsFrom(await _settings.read());
      if (!_isCurrent(generation)) return false;
      await _judge(newRef, menu, options);
      if (!_isCurrent(generation)) return false;
    }
    // This replacement superseded whatever was loading; it ends the phase.
    _phase = LoadPhase.idle;
    notifyListeners();
    return true;
  }

  /// [adoptImprovement] for the open menu itself (D38): [judged] shown
  /// for [menu], open at [ref], when every verdict names one of its
  /// dishes; saved beside it and recorded in the visit history first.
  ///
  /// Merged dish by dish, by id (issue #578): a dish Keton had already
  /// judged on screen keeps that verdict, and every other dish takes the
  /// one [judged] gives its own id. So the dishes before the server's
  /// limit never change under the user, whatever order or content the
  /// job's answer has.
  Future<bool> _adoptVerdicts(
    VenueRef ref,
    Menu menu,
    MenuAnalysed judged,
  ) async {
    final ids = <String>{for (final dish in menu.allDishes) dish.id};
    if (!judged.dishes.every((dish) => ids.contains(dish.dishId))) {
      return false;
    }
    if (judgedByPreferences) {
      // Keto's verdicts, for the day keto is chosen again: what is on
      // screen is judged by the preferences and does not change (D64).
      final kept = (await _repository.cached(ref))?.analysis;
      await _repository.saveAnalysis(
        ref,
        _keptKetonVerdicts(menu, kept, judged),
      );
      _dishesJob = null;
      return true;
    }
    final analysis = _keptKetonVerdicts(menu, _analysis, judged);
    final generation = ++_generation;
    await _repository.saveAnalysis(ref, analysis);
    final previous = await _history.read(ref);
    final counts = VerdictCounts.of(menu, analysis);
    await _history.recordVisit(
      ref,
      name: _historyName ?? previous?.name ?? menu.venueName,
      city: _historyCity ?? previous?.city,
      dishCount: listedDishCount(menu),
      score: counts.score,
      greenCount: counts.green,
      yellowCount: counts.yellow,
      redCount: counts.red,
    );
    if (!_isCurrent(generation)) return false;
    _analysis = analysis;
    _dishesJob = null;
    _phase = LoadPhase.idle;
    notifyListeners();
    return true;
  }

  /// [judged] with the verdict [shown] gave each dish Keton had judged (a
  /// verdict with a confidence) in place of [judged]'s own, every verdict
  /// in [menu]'s order and on its own dish id (issue #578). [judged]
  /// itself when [shown] is not a Keton analysis or holds no Keton verdict.
  static MenuAnalysed _keptKetonVerdicts(
    Menu menu,
    MenuAnalysis? shown,
    MenuAnalysed judged,
  ) {
    if (shown is! MenuAnalysed || shown.engine is! ModelEngine) return judged;
    final kept = <String, AnalysedDish>{
      for (final dish in shown.dishes)
        if (dish.confidence != null) dish.dishId: dish,
    };
    if (kept.isEmpty) return judged;
    final fresh = <String, AnalysedDish>{
      for (final dish in judged.dishes) dish.dishId: dish,
    };
    return MenuAnalysed(
      dishes: <AnalysedDish>[
        for (final dish in menu.allDishes) ?(kept[dish.id] ?? fresh[dish.id]),
      ],
      unclassified: judged.unclassified,
      engine: judged.engine,
      analysedAt: judged.analysedAt,
      options: judged.options,
      schemaVersion: judged.schemaVersion,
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
        _menuFacts = null;
        _isFromCache = fromCache;
        _staleReason = staleReason;
        _fetchFailure = null;
        _fetchStatusCode = null;
        _fetchPdfFailure = null;
        final options = _optionsFrom(await _settings.read());
        if (!_isCurrent(generation)) return;
        if (unchanged &&
            !judgedByPreferences &&
            previousAnalysis is MenuAnalysed &&
            previousAnalysis.engine is! FactsEngine &&
            options.matches(previousAnalysis.options)) {
          // The dish text did not change, and neither did the options
          // that decide what a verdict means (issue #57): keep the
          // analysis already on hand — only fetchedAt (read from _menu)
          // moves forward — and spend no classifier call
          // (architecture.md §6.4).
          _analysis = previousAnalysis;
        } else {
          // An analysis that came with the fetch under these options
          // (KetoClub's backend, D25; issue #331) is already cached by the
          // repository: classifying again would spend a second call.
          await _judge(
            currentRef,
            fetchedMenu,
            options,
            arrived: fetchedAnalysis,
            reuse: false,
          );
        }
      case MenuFetchFailed(:final reason):
        // Nothing fresh, and nothing stale either: keep exactly what was
        // already shown, and say why a refresh could not improve on it.
        _staleReason = reason;
        _isFromCache = true;
        // The choice may have changed while the request ran.
        if (previousMenu != null &&
            _answeredByPreferences != judgedByPreferences) {
          final options = _optionsFrom(await _settings.read());
          if (!_isCurrent(generation)) return;
          await _judge(currentRef, previousMenu, options);
        }
    }

    if (!_isCurrent(generation)) return;
    _phase = LoadPhase.idle;
    notifyListeners();
  }

  /// Answers for [menu], already assigned to [menu] by the caller, by what
  /// the person chose: keto alone through [_classify], anything else
  /// through [_readFacts] (D64). Returns whether keto's classifier ran.
  ///
  /// Keto's [arrived] analysis is used when it can be, and with [reuse] the
  /// cached one after it. A choice that changes while an answer is on its
  /// way is answered next, so what is shown is never the other kind.
  Future<bool> _judge(
    VenueRef ref,
    Menu menu,
    ClassificationOptions options, {
    MenuAnalysed? arrived,
    bool reuse = true,
  }) async {
    final generation = _generation;
    var classified = false;
    do {
      _answeredByPreferences = judgedByPreferences;
      classified = false;
      if (_answeredByPreferences) {
        await _readFacts(menu);
        continue;
      }
      var reusable = _arrivedReusable(arrived, menu, options);
      if (reusable == null && reuse) {
        final cached = await _repository.cached(ref);
        if (!_isCurrent(generation)) return false;
        reusable = _reusableAnalysis(cached, menu, options);
      }
      if (reusable != null) {
        _analysis = reusable;
        _settle();
      } else {
        await _classify(ref, menu, options);
        classified = true;
      }
    } while (_isCurrent(generation) &&
        _answeredByPreferences != judgedByPreferences);
    return classified;
  }

  /// Reads what [menu]'s dishes hold and judges them by [dietProfiles]
  /// (D64), or sets [factsFailure]: the menu then has no verdicts, and
  /// never keto's under another preference's name.
  ///
  /// Clears [analysis] first and moves [phase] as [_classify] does.
  Future<void> _readFacts(Menu menu) async {
    final generation = _generation;
    _analysis = null;
    _factsFailure = null;
    _phase = LoadPhase.classifying;
    notifyListeners();
    final consentGiven = (await _settings.read()).estimationConsentGiven;
    if (!_isCurrent(generation)) return;
    final result = await _facts.factsOf(menu, consentGiven: consentGiven);
    if (!_isCurrent(generation)) return;
    switch (result) {
      case MenuFactsRead(:final facts):
        _menuFacts = facts;
        _judgeFacts(menu, facts);
      case MenuFactsFailed(:final reason):
        _factsFailure = reason;
    }
    _settle();
  }

  void _judgeFacts(Menu menu, MenuFacts facts) {
    final report = judgeByPreferences(menu, facts, dietProfiles);
    _dietReport = report;
    _analysis = report.analysis;
  }

  /// Judges the open menu again under a choice that just changed: from the
  /// facts already read when there are any, with no request.
  void _onPreferencesChanged() {
    final menu = _menu;
    final ref = _ref;
    if (_disposed || menu == null || ref == null) return;
    final facts = _menuFacts;
    if (judgedByPreferences && facts != null) {
      _judgeFacts(menu, facts);
      notifyListeners();
      return;
    }
    // A load on its way reads the choice when it gets there ([_judge]).
    if (_phase == LoadPhase.fetching || _phase.isClassifying) return;
    unawaited(_answerAgain(ref, menu, reuse: true));
  }

  Future<void> _answerAgain(
    VenueRef ref,
    Menu menu, {
    required bool reuse,
  }) async {
    final generation = ++_generation;
    // Loading from the first synchronous moment, like open(); the
    // listeners hear about it once the answer is sought, through the same
    // path open() and refresh() use, so [phase] names the engine while the
    // retry runs (issue #65).
    _phase = LoadPhase.classifying;
    final options = _optionsFrom(await _settings.read());
    if (!_isCurrent(generation)) return;
    await _judge(ref, menu, options, reuse: reuse);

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
  /// nothing at all. Once the engine answers, [phase] leaves the
  /// classifying values and listeners are told ([_settle], issue #626),
  /// before the result is stored: the progress row goes as the answer
  /// arrives.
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
      // The wait is over (issue #626): the answer shows now, not once it
      // has been stored.
      _settle();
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

  /// Ends the wait a loader stands for (issue #626): [analysis] is
  /// settled, so [phase] moves to [LoadPhase.settling] and listeners are
  /// told at once. The screen then shows the answer with no loader beside
  /// it, while the caller stores it and records the visit; the caller ends
  /// the load.
  void _settle() {
    _phase = LoadPhase.settling;
    notifyListeners();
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
    await _answerAgain(currentRef, currentMenu, reuse: false);
  }

  /// The [ClassificationOptions] [settings] ask for: consent, with the
  /// rest at its defaults ([ClassificationOptions.fromSettings]).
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
      // The server is judging the dishes past its limit (D38): the screen
      // follows the job once this load is done.
      onDishesJobQueued: (jobId) {
        if (_isCurrent(generation)) _dishesJob = jobId;
      },
    );
  }

  /// [analysis], the one that arrived with the fetch of [menu], when
  /// [_reusableAnalysis] would reuse it had it been cached — except that
  /// its engine does not matter: a rules result the server stamped with
  /// its reason is an answer too, and classifying again would ask the
  /// server a second time for the same menu (issue #483). Else null.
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
    // Verdicts an older build kept for a menu in a language no engine
    // answers yet are never shown (D40).
    if (unservedLanguageFailure(fetched) != null) return null;
    final analysis = cached.analysis;
    if (analysis is! MenuAnalysed) return null;
    if (!anyEngine && !analysis.engine.countsAsAnalysis) return null;
    // Consent is not asked here (issue #641): a stored analysis is shown
    // without sending anything, and withdrawn consent withholds only new
    // requests.
    if (TextNormaliser.menuFingerprint(cached.menu) !=
        TextNormaliser.menuFingerprint(fetched)) {
      return null;
    }
    if (!options.matches(analysis.options)) return null;
    // Issue #213: a cached result from a previous schema version may have
    // stale green verdicts that the new parser would demote. Re-analyse
    // rather than show a potentially wrong green.
    if (analysis.schemaVersion != MenuAnalysed.currentSchemaVersion) {
      return null;
    }
    return analysis;
  }

  /// Changes [filter], persists it as [AppSettings.lastFilter] (issue
  /// #55) so the next [open] of this menu restores it (another menu opens
  /// unfiltered, issue #625), and notifies listeners. Does not refetch or
  /// reclassify.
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
