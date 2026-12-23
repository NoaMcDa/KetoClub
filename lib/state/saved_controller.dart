import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:ketoclub/models/analysis.dart';
import 'package:ketoclub/models/diet_profile.dart';
import 'package:ketoclub/models/menu_fit.dart';
import 'package:ketoclub/models/place.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/services/classifier/classifier_router.dart';
import 'package:ketoclub/services/facts/menu_facts_service.dart';
import 'package:ketoclub/services/menu/menu_repository.dart';
import 'package:ketoclub/services/storage/menu_cache.dart';
import 'package:ketoclub/services/storage/settings_store.dart';
import 'package:ketoclub/services/storage/visit_history_store.dart';
import 'package:ketoclub/state/diet_preferences_controller.dart';
import 'package:ketoclub/state/kept_menu_fit.dart';
import 'package:ketoclub/utils/diet_menu.dart';
import 'package:ketoclub/utils/keto_score.dart';
import 'package:ketoclub/utils/menu_name.dart';

/// One row of the Recent list (issue #313): a menu opened on this device
/// ([visit], from the [VisitHistoryStore]) joined with its cached copy
/// ([cached], from the [MenuRepository]) when one is still on the device.
///
/// The visit decides whether the row exists and where it sits; the cache
/// only says how fresh it is. Every number the row shows prefers the
/// cached copy, which is the menu as it is now, and falls back to the
/// snapshot the visit took when the menu was last opened.
@immutable
final class RecentEntry {
  /// Creates a row for [visit], with [cached] when its menu is still
  /// cached on this device.
  const new({required this.visit, this.cached, this.fit, this.ketoFit});

  /// The menu's entry in the visit history: which menu, under what name,
  /// when it was opened and the numbers it last had.
  final VisitEntry visit;

  /// The menu's cached copy, or null when none is on this device any more.
  final CachedMenuEntry? cached;

  /// How the cached menu's dishes suit the chosen preferences (D64), from
  /// the facts kept on this device; null for keto alone, and when the
  /// device holds no facts or no menu to judge.
  final FitCounts? fit;

  /// The cached menu's counts for keto alone, where the facts kept on this
  /// device answer it (D82): what [score] and the counts beside it are
  /// then read from. Null everywhere else.
  final FitCounts? ketoFit;

  /// Which menu, on which platform, this row is for.
  VenueRef get ref => visit.ref;

  /// The venue name to show: the one the visit recorded, else the cached
  /// menu's own, else null — the screen then falls back to the platform.
  String? get venueName => visit.name ?? cached?.venueName;

  /// The venue's city as the visit recorded it, or null when unknown.
  String? get city => visit.city;

  /// Whether a copy of the menu is still cached on this device.
  bool get isCached => cached != null;

  /// Whether the cached copy is kept past the cache window; always false
  /// when nothing is cached.
  bool get isPinned => cached?.pinned ?? false;

  /// Whether this is a scanned or pasted menu whose only copy has gone
  /// from the device: no platform can serve it again, so it cannot open. A
  /// restaurant's on the map ([isPlaceRef]) is served again by the shared
  /// menu store.
  bool get isGone =>
      !isCached && ref.source == MenuSource.scan && !isPlaceRef(ref);

  /// Whether the cached menu is written in a language no engine answers
  /// yet ([unservedMenuLanguages], D40): an English menu, which gets no
  /// verdicts, so the row says why instead of showing numbers (issue
  /// #610). False when nothing is cached, which leaves no language to read.
  bool get inUnservedLanguage {
    final current = cached;
    return current != null && unservedMenuLanguages.contains(current.language);
  }

  /// The keto score out of 10: [ketoFit]'s, else the cached analysis's when
  /// it has one, else the visit's snapshot; null when none
  /// has a score, and for a menu [inUnservedLanguage], whose verdicts no
  /// screen shows (issue #610), even one an older build recorded.
  double? get score {
    if (inUnservedLanguage) return null;
    if (ketoFit case final FitCounts judged) return ketoScoreOf(judged);
    return cached?.score ?? visit.score;
  }

  /// How many dishes were placed green, from the same source as [score];
  /// null when that source has no count.
  int? get greenCount => _fromScoreSource(
    fromFacts: ketoFit?.suitable,
    fromCache: cached?.greenCount,
    fromVisit: visit.greenCount,
  );

  /// How many dishes were placed yellow, from the same source as [score];
  /// null when that source has no count.
  int? get yellowCount => _fromScoreSource(
    fromFacts: ketoFit?.withChange,
    fromCache: cached?.yellowCount,
    fromVisit: visit.yellowCount,
  );

  /// How many dishes were placed red, from the same source as [score];
  /// null when that source has no count, as a visit recorded before issue
  /// #591 has not.
  int? get redCount => _fromScoreSource(
    fromFacts: ketoFit?.notSuitable,
    fromCache: cached?.redCount,
    fromVisit: visit.redCount,
  );

  /// [fromFacts] with a [ketoFit], [fromCache] when the cached analysis has
  /// a score, else [fromVisit]: the count [score] comes with; null for a
  /// menu [inUnservedLanguage].
  int? _fromScoreSource({
    required int? fromFacts,
    required int? fromCache,
    required int? fromVisit,
  }) {
    if (inUnservedLanguage) return null;
    if (ketoFit != null) return fromFacts;
    return cached?.score != null ? fromCache : fromVisit;
  }

  /// The cached copy's first dish names (issue #591), the title of a menu
  /// no platform names; empty when nothing is cached.
  List<String> get firstDishNames => cached?.firstDishNames ?? const <String>[];

  /// Whether a scanned or pasted menu was photographed or pasted, as its
  /// cached copy shows it (issue #609); [ScanOrigin.unknown] when nothing
  /// is cached.
  ScanOrigin get scanOrigin => cached?.scanOrigin ?? ScanOrigin.unknown;

  /// How many dishes the menu has: the cached copy's count, else the
  /// visit's snapshot; null when neither knows.
  int? get dishCount => cached?.dishCount ?? visit.dishCount;

  /// How many of [dishCount] are food (D21), the number the menu screen's
  /// "Showing" line and tiles count (issue #641): the cached copy's, read
  /// off the menu; null when nothing is cached, since the visit records
  /// only the listed count.
  int? get foodCount => cached?.foodCount;

  /// The engine behind the cached analysis, or null when nothing cached
  /// carries a completed one, for a menu [inUnservedLanguage], and where
  /// the numbers are [ketoFit]'s. The visit snapshot records no engine.
  AnalysisEngine? get engine =>
      inUnservedLanguage || ketoFit != null ? null : cached?.engine;

  /// This row with its cached copy's pin replaced by [pinned]; unchanged
  /// when nothing is cached.
  RecentEntry withPinned({required bool pinned}) {
    final current = cached;
    if (current == null) return this;
    return RecentEntry(
      visit: visit,
      cached: current.withPinned(pinned: pinned),
      fit: fit,
      ketoFit: ketoFit,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is RecentEntry &&
      other.visit == visit &&
      other.cached == cached &&
      other.fit == fit &&
      other.ketoFit == ketoFit;

  @override
  int get hashCode => Object.hash(visit, cached, fit, ketoFit);

  @override
  String toString() => 'RecentEntry(${ref.cacheKey}, cached: $isCached)';
}

/// One removal from the Recent list that [SavedController.restore] can
/// still undo (issue #640): the row as it was, and, held in memory only,
/// the cached menu the removal deleted.
///
/// Handed out by [SavedController.remove] and compared by identity, so an
/// undo or a [SavedController.forget] for one removal never settles a
/// later removal of the same menu.
final class RecentRemoval {
  new _(this.entry);

  /// The row that was removed, as the list showed it.
  final RecentEntry entry;

  /// The cached menu and analysis the removal deleted; null when nothing
  /// was cached, before the delete has read it, and once [_settled].
  CachedMenu? _copy;

  /// Whether this removal was undone or forgotten: it can be undone once,
  /// and not after its undo is no longer offered.
  bool _settled = false;

  /// Whether this removal was forgotten, so a copy the delete reads late
  /// is not kept.
  bool _forgotten = false;

  /// Whether the removed menu was [AppSettings.lastVenue], which the
  /// removal cleared (R5 T3), so the undo writes it back.
  bool _wasLastVenue = false;
}

/// Screen state for the Recent tab (architecture.md §6.6; issues #48,
/// #313).
///
/// Lists every menu in the [VisitHistoryStore], most recently opened
/// first, each joined with its cached copy from the [MenuRepository] when
/// there still is one. A cached menu with no visit is not listed: the
/// history, not the cache, is what the user opened.
///
/// **Removal is written at once (issue #640).** [remove] takes the row out
/// of [entries] and deletes its visit and its cached copy straight away,
/// so a page reloaded or closed a moment later does not bring the menu
/// back, and Settings counts what is left. What was deleted is held in
/// memory in the [RecentRemoval] that [remove] returns: [restore], the
/// undo, writes the visit, the cached menu and its Keep pin back as they
/// were, and [forget] drops the held copy once the undo is no longer
/// offered. A scanned or pasted menu, which no platform can serve again,
/// can therefore be put back for exactly as long as the undo is on screen.
///
/// Removals and undos reach storage one after another, in the order they
/// were asked for ([written]), so an undo pressed while its delete is
/// still being written runs after it.
///
/// Never throws — [MenuRepository] and [VisitHistoryStore] already return
/// values instead of throwing, or promise not to (architecture.md §18.1).
final class SavedController extends ChangeNotifier {
  /// Creates a controller that lists the menus in [_history] beside their
  /// cached copies in [_repository]. The optional [VisitHistoryStore]
  /// defaults to [NoVisitHistoryStore], which remembers nothing, so the
  /// list is then always empty (issue #307). With [_settings], removing
  /// the menu that is [AppSettings.lastVenue] clears it too (R5 T3), as
  /// Settings' "Clear saved menus" does, so Explore's "Continue with…" row
  /// does not bring a removed menu back; an undo writes it back.
  ///
  /// With the person's preferences and the facts service, a menu is counted
  /// for any choice but keto alone from the facts the device keeps (D64):
  /// the list never asks for new ones, so it sends nothing.
  new(
    this._repository, [
    this._history = const NoVisitHistoryStore(),
    this._settings,
    this._facts = const NoMenuFactsService(),
    this._preferences,
  ]);

  final MenuRepository _repository;

  /// The menus opened on this device (issue #307): what [entries] lists.
  final VisitHistoryStore _history;

  /// Where [AppSettings.lastVenue] is kept; null to leave it alone.
  final SettingsStore? _settings;

  /// Where the facts of a menu kept on this device are read (D64).
  final MenuFactsService _facts;

  /// The person's dietary preferences; null means keto alone.
  final DietPreferencesController? _preferences;

  bool _isLoading = false;
  List<RecentEntry> _entries = const <RecentEntry>[];

  /// The removals and undos asked for so far, as one chain of writes: each
  /// starts when the one before it has reached storage (issue #640).
  Future<void> _writes = Future<void>.value();

  /// Whether [dispose] has run (issue #287).
  bool _disposed = false;

  /// Stops notifying (issue #287). Nothing is left to write: a removal is
  /// deleted when it is made (issue #640).
  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  /// Notifies listeners unless this controller is disposed: a load or a
  /// write that resumes after the Recent route closed reaches no one.
  @override
  void notifyListeners() {
    if (_disposed) return;
    super.notifyListeners();
  }

  /// Whether [load] is currently reading the history and the cache.
  bool get isLoading => _isLoading;

  /// Completes once every [remove] and [restore] asked for so far has
  /// reached storage (issue #640).
  Future<void> get written => _writes;

  /// Runs [write] after every write asked for before it, and returns the
  /// future that completes when it has run.
  Future<void> _enqueue(Future<void> Function() write) =>
      _writes = _writes.then((_) => write());

  /// Every listed menu, a [remove]d one left out, most recently opened
  /// ([VisitEntry.lastOpenedAt]) first.
  List<RecentEntry> get entries => List.unmodifiable(_entries);

  /// Reads the visit history and the cache, and joins them by [VenueRef]:
  /// one [RecentEntry] per visit, most recently opened first.
  ///
  /// With [showLoading] false the list stays on screen while it is re-read,
  /// for a refresh after a menu was opened over it (#288). A removal still
  /// being written is waited for first, so the row it took out is not read
  /// back (issue #640).
  Future<void> load({bool showLoading = true}) async {
    if (showLoading) {
      _isLoading = true;
      notifyListeners();
    }

    await _writes;
    await _read();
  }

  /// Reads both stores into [entries] and tells listeners.
  Future<void> _read() async {
    final visits = await _history.entries();
    final saved = await _repository.savedMenus();
    final cachedByKey = <String, CachedMenuEntry>{
      for (final entry in saved) entry.ref.cacheKey: entry,
    };
    final profiles = _preferences?.profiles ?? AppSettings.defaultDietProfiles;
    final fits = await _fitsOf(saved, profiles);
    final ketoAlone = !needsDishFacts(profiles);
    _entries = _sorted([
      for (final visit in visits)
        RecentEntry(
          visit: visit,
          cached: cachedByKey[visit.ref.cacheKey],
          fit: ketoAlone ? null : fits[visit.ref.cacheKey],
          ketoFit: ketoAlone ? fits[visit.ref.cacheKey] : null,
        ),
    ]);

    _isLoading = false;
    notifyListeners();
  }

  /// The counts of [saved] under [profiles], by cache key, for those whose
  /// facts the device keeps; none for keto alone, unless facts answer it
  /// too (D82).
  Future<Map<String, FitCounts>> _fitsOf(
    List<CachedMenuEntry> saved,
    Set<DietProfile> profiles,
  ) async {
    final fits = <String, FitCounts>{};
    if (!needsDishFacts(profiles) && !_facts.answersKeto) return fits;
    for (final entry in saved) {
      final fit = await keptMenuFit(_repository, _facts, entry.ref);
      if (fit != null) fits[entry.ref.cacheKey] = fit.countsFor(profiles);
    }
    return fits;
  }

  /// Removes the menu [ref] from the Recent list (issue #640): its row
  /// leaves [entries] at once, and its visit and cached copy are deleted
  /// straight away ([written] completes when they are). Returns the
  /// removal, for [restore] to undo and [forget] to let go of — see the
  /// class doc. Returns null, and changes nothing, when [ref] is not
  /// currently listed. Never throws.
  RecentRemoval? remove(VenueRef ref) {
    final index = _entries.indexWhere((entry) => entry.ref == ref);
    if (index == -1) return null;
    final removal = RecentRemoval._(_entries[index]);
    _entries = List<RecentEntry>.of(_entries)..removeAt(index);
    notifyListeners();
    unawaited(_enqueue(() => _delete(removal)));
    return removal;
  }

  /// Undoes [removal] (issue #640): its row is back in [entries] at once,
  /// in most-recently-opened-first order, and its visit, its cached menu
  /// and its Keep pin are written back as they were. Completes when they
  /// are.
  ///
  /// Does nothing for a removal already undone or [forget]ten. A menu
  /// opened again since it was removed keeps that newer visit and menu,
  /// and nothing is written over them. After [dispose] the stores are
  /// still written; only listeners are not told. Never throws.
  Future<void> restore(RecentRemoval removal) {
    if (removal._settled) return Future<void>.value();
    removal._settled = true;
    final ref = removal.entry.ref;
    if (!_entries.any((entry) => entry.ref == ref)) {
      _entries = _sorted([..._entries, removal.entry]);
      notifyListeners();
    }
    return _enqueue(() => _putBack(removal));
  }

  /// Lets go of [removal] once its undo is no longer offered (issue #640):
  /// the cached menu it held in memory is dropped, and a later [restore]
  /// of it does nothing. The removal itself was written when it was made.
  /// Does nothing for a removal already undone, whose copy [restore] is
  /// still to write back.
  void forget(RecentRemoval removal) {
    if (removal._settled) return;
    removal
      .._settled = true
      .._forgotten = true
      .._copy = null;
  }

  /// Keeps or stops keeping [ref]'s cached menu past the cache window
  /// ([MenuRepository.pin]). The row flips at once, then the repository
  /// is told; does nothing when [ref] is not currently listed or has no
  /// cached copy to keep. Never throws.
  Future<void> setPinned(VenueRef ref, {required bool pinned}) async {
    final index = _entries.indexWhere((entry) => entry.ref == ref);
    if (index == -1 || !_entries[index].isCached) return;
    _entries = List<RecentEntry>.of(_entries)
      ..[index] = _entries[index].withPinned(pinned: pinned);
    notifyListeners();
    await _repository.pin(ref, pinned: pinned);
  }

  /// Names the scanned menu [ref] [name] in [city] (issue #315): both are
  /// trimmed and an empty one becomes null, which clears it. The history
  /// is written first, then the row in [entries] is rebuilt with the new
  /// values; the row's place in the list does not move. A row that is not
  /// currently listed is still renamed in the history. Never throws.
  Future<void> rename(
    VenueRef ref, {
    required String? name,
    required String? city,
  }) async {
    final cleanName = _blankToNull(name);
    final cleanCity = _blankToNull(city);
    await _history.rename(ref, name: cleanName, city: cleanCity);
    final index = _entries.indexWhere((entry) => entry.ref == ref);
    if (index == -1) return;
    final current = _entries[index];
    _entries = List<RecentEntry>.of(_entries)
      ..[index] = RecentEntry(
        visit: _renamed(current.visit, name: cleanName, city: cleanCity),
        cached: current.cached,
        fit: current.fit,
      );
    notifyListeners();
  }

  /// [visit] with its name and city replaced, as the store now holds it.
  static VisitEntry _renamed(
    VisitEntry visit, {
    required String? name,
    required String? city,
  }) => VisitEntry(
    ref: visit.ref,
    name: name,
    city: city,
    firstOpenedAt: visit.firstOpenedAt,
    lastOpenedAt: visit.lastOpenedAt,
    openCount: visit.openCount,
    dishCount: visit.dishCount,
    score: visit.score,
    greenCount: visit.greenCount,
    yellowCount: visit.yellowCount,
    redCount: visit.redCount,
  );

  /// [value] trimmed, or null when nothing is left of it.
  static String? _blankToNull(String? value) {
    final trimmed = value?.trim();
    return trimmed == null || trimmed.isEmpty ? null : trimmed;
  }

  /// Deletes [removal]'s visit and cached copy, keeping the cached menu in
  /// [removal] for an undo unless it was [forget]ten meanwhile. The visit
  /// goes first: it is what the Recent list and Settings' count read.
  Future<void> _delete(RecentRemoval removal) async {
    final entry = removal.entry;
    await _history.remove(entry.ref);
    await _settings?.update((latest) {
      if (latest.lastVenue != entry.ref) return latest;
      removal._wasLastVenue = true;
      return latest.copyWith(lastVenue: null);
    });
    final copy = entry.isCached ? await _repository.cached(entry.ref) : null;
    if (!removal._forgotten) removal._copy = copy;
    await _repository.remove(entry.ref);
  }

  /// Writes [removal]'s visit, cached menu and Keep pin back, unless its
  /// menu was opened again since: then the stores hold a newer visit, which
  /// stays, and the list is read again to show it.
  Future<void> _putBack(RecentRemoval removal) async {
    final entry = removal.entry;
    final copy = removal._copy;
    removal._copy = null;
    if (await _history.read(entry.ref) != null) {
      await _read();
      return;
    }
    await _history.restore(entry.visit);
    if (removal._wasLastVenue) {
      // Only into an empty slot: a menu opened since is the last one now.
      await _settings?.update(
        (latest) => latest.lastVenue == null
            ? latest.copyWith(lastVenue: entry.ref)
            : latest,
      );
    }
    if (copy != null) {
      await _repository.restore(copy, pinned: entry.isPinned);
    }
  }

  /// [source] sorted by [VisitEntry.lastOpenedAt], most recent first.
  List<RecentEntry> _sorted(List<RecentEntry> source) =>
      List<RecentEntry>.of(source)
        ..sort((a, b) => b.visit.lastOpenedAt.compareTo(a.visit.lastOpenedAt));
}
