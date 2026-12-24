import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/services/storage/my_places_store.dart';
import 'package:ketoclub/services/storage/visit_history_store.dart';

/// One liked restaurant on the My places tab (issue #655): what the
/// person keeps about it ([memory]) joined with its visit ([visit]) when
/// one is still in the history.
@immutable
final class LikedPlace {
  /// Creates a row for [memory], with [visit] when there is one.
  const new({required this.memory, this.visit});

  /// What the person keeps about this restaurant.
  final PlaceMemory memory;

  /// Its entry in the visit history, or null when it was removed.
  final VisitEntry? visit;

  /// Which menu this is.
  VenueRef get ref => memory.ref;

  /// The name to show: the visit's (a rename lands there), else the one
  /// kept when it was liked; null when neither knows one.
  String? get name => visit?.name ?? memory.name;

  /// The city, from the same sources as [name].
  String? get city => visit?.city ?? memory.city;

  /// How many times the menu was opened here, or null when unknown.
  int? get visits => visit?.openCount;

  /// The keto score the menu last had, or null.
  double? get score => visit?.score;

  @override
  bool operator ==(Object other) =>
      other is LikedPlace && other.memory == memory && other.visit == visit;

  @override
  int get hashCode => Object.hash(memory, visit);
}

/// One dish on the My places tab (issue #655): the dish, and the
/// restaurant it is remembered at.
@immutable
final class RememberedDish {
  /// Creates a row for [dish] at [place].
  const new({required this.place, required this.dish, this.placeName});

  /// The menu the dish is on.
  final VenueRef place;

  /// The restaurant's name, as [LikedPlace.name] reads it; null when none
  /// is known.
  final String? placeName;

  /// What the dish did for the person.
  final DishMemory dish;

  @override
  bool operator ==(Object other) =>
      other is RememberedDish &&
      other.place == place &&
      other.placeName == placeName &&
      other.dish == dish;

  @override
  int get hashCode => Object.hash(place, placeName, dish);
}

/// Screen state for the My places tab's own lists (issue #655): the
/// restaurants the person liked, the dishes that worked for them and the
/// dishes that did not. The Recent list beside them is `SavedController`'s.
///
/// Reads a [MyPlacesStore] and the [VisitHistoryStore]; writes nothing.
/// Never throws.
final class MyPlacesController extends ChangeNotifier {
  /// Creates a controller over [_store] and [_history]. [_syncedChanges]
  /// tells it that another device's changes reached the store (architecture.md
  /// D104).
  new(
    this._store, [
    this._history = const NoVisitHistoryStore(),
    this._syncedChanges,
  ]) {
    _syncedChanges?.addListener(_reload);
  }

  final Listenable? _syncedChanges;

  final MyPlacesStore _store;
  final VisitHistoryStore _history;

  bool _isLoading = false;
  bool _loaded = false;
  bool _disposed = false;
  List<LikedPlace> _liked = const <LikedPlace>[];
  List<RememberedDish> _worked = const <RememberedDish>[];
  List<RememberedDish> _didNotWork = const <RememberedDish>[];

  @override
  void dispose() {
    _syncedChanges?.removeListener(_reload);
    _disposed = true;
    super.dispose();
  }

  /// Notifies listeners unless this controller is disposed.
  @override
  void notifyListeners() {
    if (_disposed) return;
    super.notifyListeners();
  }

  /// Whether [load] is reading.
  bool get isLoading => _isLoading;

  /// Whether a [load] has completed.
  bool get loaded => _loaded;

  /// The restaurants the person liked, most recently liked first.
  List<LikedPlace> get liked => List.unmodifiable(_liked);

  /// The dishes that worked, most recently marked first.
  List<RememberedDish> get worked => List.unmodifiable(_worked);

  /// The dishes that did not work, most recently marked first.
  List<RememberedDish> get didNotWork => List.unmodifiable(_didNotWork);

  /// Whether nothing is kept: no like and no dish.
  bool get isEmpty => _liked.isEmpty && _worked.isEmpty && _didNotWork.isEmpty;

  /// Reads again what is on screen; before the first [load] there is nothing.
  void _reload() {
    if (_loaded) unawaited(load(showLoading: false));
  }

  /// Reads the store and the history. With [showLoading] false the lists
  /// stay on screen while they are read again.
  Future<void> load({bool showLoading = true}) async {
    if (showLoading) {
      _isLoading = true;
      notifyListeners();
    }
    final memories = await _store.entries();
    final visits = <String, VisitEntry>{
      for (final visit in await _history.entries()) visit.ref.cacheKey: visit,
    };
    final liked = <LikedPlace>[];
    final worked = <RememberedDish>[];
    final didNotWork = <RememberedDish>[];
    for (final memory in memories) {
      final place = LikedPlace(
        memory: memory,
        visit: visits[memory.ref.cacheKey],
      );
      if (memory.liked) liked.add(place);
      for (final dish in memory.dishes) {
        final row = RememberedDish(
          place: memory.ref,
          placeName: place.name,
          dish: dish,
        );
        (dish.worked ? worked : didNotWork).add(row);
      }
    }
    liked.sort((a, b) => b.memory.likedAt!.compareTo(a.memory.likedAt!));
    int newestFirst(RememberedDish a, RememberedDish b) =>
        b.dish.markedAt.compareTo(a.dish.markedAt);
    worked.sort(newestFirst);
    didNotWork.sort(newestFirst);
    _liked = liked;
    _worked = worked;
    _didNotWork = didNotWork;
    _isLoading = false;
    _loaded = true;
    notifyListeners();
  }
}
