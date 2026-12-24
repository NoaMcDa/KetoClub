import 'package:flutter/foundation.dart';
import 'package:ketoclub/models/analysis.dart';
import 'package:ketoclub/models/diet_profile.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/services/platform/clock.dart';
import 'package:ketoclub/services/storage/my_places_store.dart';

/// What the person said about one dish in the feedback sheet (issue #655):
/// whether it worked, the line they said to the waiter, a note for
/// themselves, and whether to keep it as their usual order here.
typedef DishFeedback = ({
  bool worked,
  String? waiterLine,
  String? note,
  bool asUsual,
});

/// The menu screen's memory of one restaurant (issue #655): whether the
/// person liked it, what each dish did for them, and their usual order.
///
/// Everything is read from and written to a [MyPlacesStore] on the device. A
/// change shows at once; the writes reach the store one after another, in the
/// order they were asked for ([written]).
///
/// Never throws: the store promises not to.
final class PlaceMemoryController extends ChangeNotifier {
  /// Creates a controller over [_store], stamping marks with [_clock].
  /// [_syncedChanges] tells it that another device's changes reached the
  /// store (architecture.md D104).
  new(this._store, this._clock, {this._syncedChanges}) {
    _syncedChanges?.addListener(_reload);
  }

  final Listenable? _syncedChanges;

  final MyPlacesStore _store;
  final Clock _clock;

  VenueRef? _ref;
  PlaceMemory? _memory;
  bool _disposed = false;

  /// The chain of writes asked for so far.
  Future<void> _writes = Future<void>.value();

  @override
  void dispose() {
    _syncedChanges?.removeListener(_reload);
    _disposed = true;
    super.dispose();
  }

  /// Notifies listeners unless this controller is disposed: a read that
  /// resumes after the menu closed reaches no one.
  @override
  void notifyListeners() {
    if (_disposed) return;
    super.notifyListeners();
  }

  /// Completes once every change asked for so far has reached the store.
  Future<void> get written => _writes;

  /// The menu this controller remembers, once [load] has run.
  VenueRef? get ref => _ref;

  /// Whether the person liked this restaurant.
  bool get liked => _memory?.liked ?? false;

  /// The person's usual order here, or null.
  UsualOrder? get usual => _memory?.usual;

  /// The dish most recently marked as having worked here, or null.
  DishMemory? get lastWorked => _memory?.lastWorked;

  /// What [row]'s dish did for the person here, or null when they have
  /// not said ([dishMemoryKey]: its category and name, normalised).
  DishMemory? outcomeFor(DishRow row) =>
      _memory?.dish(dishMemoryKey(row.category, row.dish.name));

  /// Whether [row]'s dish is the person's usual order here.
  bool isUsual(DishRow row) =>
      usual?.dishKey == dishMemoryKey(row.category, row.dish.name);

  /// Reads what is kept for [ref]. Never throws.
  Future<void> load(VenueRef ref) async {
    _ref = ref;
    final memory = await _store.read(ref);
    if (_ref != ref) return;
    _memory = memory;
    notifyListeners();
  }

  /// Reads the open menu's memory again, after the writes asked for so far.
  Future<void> _reload() async {
    await _writes;
    final ref = _ref;
    if (ref != null && !_disposed) await load(ref);
  }

  /// Shows what [change] makes of the memory at once, and queues the same
  /// change to what the store holds by then.
  Future<void> _apply(
    VenueRef ref,
    PlaceMemory Function(PlaceMemory memory) change,
  ) {
    _memory = change(_memory ?? PlaceMemory(ref: ref));
    notifyListeners();
    return _writes = _writes.then((_) => _store.update(ref, change));
  }

  /// Likes this restaurant, or stops liking it when it is liked. [name]
  /// and [city] are kept beside it, so My places can name it after its
  /// visit has been removed from Recent. Does nothing before [load].
  Future<void> toggleLiked({String? name, String? city}) async {
    final ref = _ref;
    if (ref == null) return;
    final likedAt = liked ? null : _clock.now();
    await _apply(
      ref,
      (memory) => memory.withLiked(likedAt, name: name, city: city),
    );
  }

  /// Keeps [feedback] for [row]'s dish, in place of anything said about
  /// it before. With `asUsual` set and a dish that worked, it
  /// becomes the usual order here; unticking it on the usual dish drops
  /// the usual order. [preferences] are the ones the line was written under.
  /// Does nothing before [load].
  Future<void> saveFeedback(
    DishRow row,
    DishFeedback feedback, {
    Set<DietProfile>? preferences,
    String? name,
    String? city,
  }) async {
    final ref = _ref;
    if (ref == null) return;
    final now = _clock.now();
    final dish = DishMemory(
      name: row.dish.name,
      category: row.category,
      worked: feedback.worked,
      markedAt: now,
      note: _blankToNull(feedback.note),
      waiterLine: _blankToNull(feedback.waiterLine),
      preferences: preferences,
    );
    await _apply(ref, (memory) {
      final next = memory.withDish(dish, name: name, city: city);
      if (feedback.worked && feedback.asUsual) {
        return next.withUsual(
          UsualOrder(
            dishName: dish.name,
            category: dish.category,
            savedAt: now,
            waiterLine: dish.waiterLine,
            preferences: preferences,
          ),
        );
      }
      return next.usual?.dishKey == dish.key ? next.withUsual(null) : next;
    });
  }

  /// Forgets what was said about [row]'s dish, and the usual order when it
  /// is that dish. Does nothing before [load].
  Future<void> clearFeedback(DishRow row) async {
    final ref = _ref;
    if (ref == null) return;
    final key = dishMemoryKey(row.category, row.dish.name);
    await _apply(ref, (memory) => memory.withoutDish(key));
  }

  /// [value] trimmed, or null when nothing is left of it.
  static String? _blankToNull(String? value) {
    final trimmed = value?.trim();
    return trimmed == null || trimmed.isEmpty ? null : trimmed;
  }
}
