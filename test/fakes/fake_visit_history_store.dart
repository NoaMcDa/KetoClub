import 'package:ketoclub/models/place.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/services/platform/clock.dart';
import 'package:ketoclub/services/storage/visit_history_store.dart';

/// One [FakeVisitHistoryStore.recordVisit] call's arguments.
typedef RecordedVisit = ({
  VenueRef ref,
  String? name,
  String? city,
  int? dishCount,
  double? score,
  int? greenCount,
  int? yellowCount,
  int? redCount,
});

/// A [VisitHistoryStore] backed by an in-memory map keyed by
/// [VenueRef.cacheKey], stamping visits with an injected [Clock] (a
/// `FakeClock` in every test).
final class FakeVisitHistoryStore implements VisitHistoryStore {
  /// Creates an empty history stamped by [clock].
  new(this.clock);

  /// The only source of "now" for [recordVisit].
  final Clock clock;

  final Map<String, VisitEntry> _entries = <String, VisitEntry>{};

  /// Every [recordVisit] call, in call order, with its arguments.
  final List<RecordedVisit> recordCalls = <RecordedVisit>[];

  /// Every [rename] call, in call order, with its arguments.
  final List<({VenueRef ref, String? name, String? city})> renameCalls =
      <({VenueRef ref, String? name, String? city})>[];

  /// Every [setPlace] call, in call order, with its arguments.
  final List<({VenueRef ref, RestaurantPlace place, bool shared})> placeCalls =
      <({VenueRef ref, RestaurantPlace place, bool shared})>[];

  /// Every ref passed to [remove], in call order.
  final List<VenueRef> removedRefs = <VenueRef>[];

  /// Every entry passed to [restore], in call order.
  final List<VisitEntry> restoredEntries = <VisitEntry>[];

  /// How many times [clear] has been called.
  int clearCallCount = 0;

  /// Puts [entry] in the history as if it had been recorded, replacing any
  /// entry for the same ref. Records no call.
  void seed(VisitEntry entry) => _entries[entry.ref.cacheKey] = entry;

  @override
  Future<VisitEntry?> read(VenueRef ref) async => _entries[ref.cacheKey];

  @override
  Future<List<VisitEntry>> entries() async =>
      List<VisitEntry>.of(_entries.values);

  @override
  Future<void> recordVisit(
    VenueRef ref, {
    String? name,
    String? city,
    int? dishCount,
    double? score,
    int? greenCount,
    int? yellowCount,
    int? redCount,
  }) async {
    recordCalls.add((
      ref: ref,
      name: name,
      city: city,
      dishCount: dishCount,
      score: score,
      greenCount: greenCount,
      yellowCount: yellowCount,
      redCount: redCount,
    ));
    final now = clock.now();
    final existing = _entries[ref.cacheKey];
    _entries[ref.cacheKey] = VisitEntry(
      ref: ref,
      name: name ?? existing?.name,
      city: city ?? existing?.city,
      firstOpenedAt: existing?.firstOpenedAt ?? now,
      lastOpenedAt: now,
      // The real stores' rule: within the window, the same visit (#591).
      openCount: openCountAfter(existing, now),
      dishCount: dishCount ?? existing?.dishCount,
      score: score ?? existing?.score,
      greenCount: greenCount ?? existing?.greenCount,
      yellowCount: yellowCount ?? existing?.yellowCount,
      redCount: redCount ?? existing?.redCount,
      place: existing?.place,
      placeShared: existing?.placeShared ?? false,
    );
  }

  @override
  Future<void> rename(
    VenueRef ref, {
    required String? name,
    required String? city,
  }) async {
    renameCalls.add((ref: ref, name: name, city: city));
    final existing = _entries[ref.cacheKey];
    if (existing == null) return;
    _entries[ref.cacheKey] = VisitEntry(
      ref: existing.ref,
      name: name,
      city: city,
      firstOpenedAt: existing.firstOpenedAt,
      lastOpenedAt: existing.lastOpenedAt,
      openCount: existing.openCount,
      dishCount: existing.dishCount,
      score: existing.score,
      greenCount: existing.greenCount,
      yellowCount: existing.yellowCount,
      redCount: existing.redCount,
      place: existing.place,
      placeShared: existing.placeShared,
    );
  }

  @override
  Future<void> setPlace(
    VenueRef ref,
    RestaurantPlace place, {
    required bool shared,
  }) async {
    placeCalls.add((ref: ref, place: place, shared: shared));
    final existing = _entries[ref.cacheKey];
    if (existing == null) return;
    _entries[ref.cacheKey] = visitPlaced(existing, place, shared: shared);
  }

  @override
  Future<void> remove(VenueRef ref) async {
    removedRefs.add(ref);
    _entries.remove(ref.cacheKey);
  }

  @override
  Future<void> restore(VisitEntry entry) async {
    restoredEntries.add(entry);
    _entries[entry.ref.cacheKey] = entry;
  }

  @override
  Future<void> clear() async {
    clearCallCount++;
    _entries.clear();
  }
}
