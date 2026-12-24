/// My places (issue #655): the restaurants a person liked on this device,
/// the dishes that worked or did not work for them there, the line they
/// said to the waiter, and one usual order per restaurant.
///
/// **It stays on the device, unless the person switches the sync on.** Like
/// the notes on dishes (D8), this is something the person chose to keep for
/// themselves: nothing in it is sent to the shared menu store or a log. It is
/// read and written only by the controllers behind the My places tab, the
/// menu screen and Settings, and kept in a Hive box on the device
/// (`test/architecture/my_places_local_test` pins that no network code
/// imports this library). In a build that offers the sync, a signed-in person
/// may switch it on, and `HistorySyncController` alone then sends it, to
/// their own account (architecture.md D104, #658).
///
/// **A dish is known by its category and name, normalised**
/// ([dishMemoryKey]): a menu refreshed from its platform gives a dish a
/// new id as often as not, a pasted or scanned menu has no ids that last,
/// and the person remembers a dish by what it is called. The same dish
/// printed under the same heading on the next visit is the same dish.
///
/// One record per menu, keyed like the visit history ([storageKeyFor]), so
/// a scan's fingerprint ref and a platform's venue ref both work and a
/// long website address stays within Hive's key limit.
library;

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:hive/hive.dart';
import 'package:ketoclub/models/diet_profile.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/services/storage/storage_key.dart';
import 'package:ketoclub/utils/dish_identity.dart';

/// The identity a remembered dish keeps across refreshes of its menu
/// (issue #655): its [category] and [name], each normalised, joined by a
/// line break ([dishIdentity], the identity a shared confirmation of the
/// dish is counted under too, #656).
String dishMemoryKey(String category, String name) =>
    dishIdentity(category, name);

/// [value] trimmed, or null when nothing is left of it.
String? _blankToNull(String? value) {
  final trimmed = value?.trim();
  return trimmed == null || trimmed.isEmpty ? null : trimmed;
}

/// The preferences [raw] names. Null when it holds no list, or one with a
/// name this build does not know: what the line was written for is then not
/// known.
Set<DietProfile>? _readPreferences(Object? raw) {
  if (raw is! List<Object?> || raw.isEmpty) return null;
  final read = <DietProfile>{};
  for (final name in raw) {
    final one = name is String ? DietProfile.tryParse(name) : null;
    if (one == null) return null;
    read.add(one);
  }
  return read;
}

int? _hashOf(Set<DietProfile>? preferences) =>
    preferences == null ? null : Object.hashAllUnordered(preferences);

/// The ISO-8601 timestamp [raw] holds, or null when it holds none.
DateTime? _readTime(Object? raw) =>
    raw is String ? DateTime.tryParse(raw) : null;

/// What one dish did for the person at one restaurant: it worked, or it
/// did not, with an optional note and the line they said to the waiter.
@immutable
final class DishMemory {
  /// Creates the memory of the dish [name] under [category].
  const new({
    required this.name,
    required this.category,
    required this.worked,
    required this.markedAt,
    this.note,
    this.waiterLine,
    this.preferences,
  });

  /// Reads a memory written by [toJson]; null for any other shape, never
  /// a throw. An unknown field is ignored.
  static DishMemory? tryFrom(Object? json) {
    if (json is! Map<String, Object?>) return null;
    final name = json['name'];
    final category = json['category'];
    final worked = json['worked'];
    final markedAt = _readTime(json['markedAt']);
    final note = json['note'];
    final line = json['waiterLine'];
    if (name is! String || name.isEmpty) return null;
    if (category is! String || worked is! bool || markedAt == null) {
      return null;
    }
    if (note != null && note is! String) return null;
    if (line != null && line is! String) return null;
    return DishMemory(
      name: name,
      category: category,
      worked: worked,
      markedAt: markedAt,
      note: _blankToNull(note as String?),
      waiterLine: _blankToNull(line as String?),
      preferences: _readPreferences(json['preferences']),
    );
  }

  /// The dish's name, as printed on the menu.
  final String name;

  /// The heading the dish is printed under, as printed; `''` when the
  /// menu has none.
  final String category;

  /// Whether the dish worked for the person (true) or did not (false).
  final bool worked;

  /// When the person last said so.
  final DateTime markedAt;

  /// What the person noted for themselves, such as "The mix had
  /// breadcrumbs."; null when they wrote nothing.
  final String? note;

  /// What the person said to the waiter, in their own words; null when
  /// they wrote nothing.
  final String? waiterLine;

  /// The dietary preferences that were on when the line was written; null
  /// when that is not known. They stay on this device: an account's history
  /// does not carry them.
  final Set<DietProfile>? preferences;

  /// This dish's identity ([dishMemoryKey]).
  String get key => dishMemoryKey(category, name);

  /// Writes a form [tryFrom] reads back. A null field is left out.
  Map<String, Object?> toJson() => <String, Object?>{
    'name': name,
    'category': category,
    'worked': worked,
    'markedAt': markedAt.toUtc().toIso8601String(),
    'note': ?note,
    'waiterLine': ?waiterLine,
    'preferences': ?preferences?.map((one) => one.wire).toList(),
  };

  @override
  bool operator ==(Object other) =>
      other is DishMemory &&
      other.name == name &&
      other.category == category &&
      other.worked == worked &&
      other.markedAt == markedAt &&
      other.note == note &&
      other.waiterLine == waiterLine &&
      setEquals(other.preferences, preferences);

  @override
  int get hashCode => Object.hash(
    name,
    category,
    worked,
    markedAt,
    note,
    waiterLine,
    _hashOf(preferences),
  );

  @override
  String toString() => 'DishMemory($name, worked: $worked)';
}

/// The order the person saved as their usual at one restaurant: which
/// dish, and the line to hand the waiter, shown as a ready waiter card
/// the next time the menu opens.
@immutable
final class UsualOrder {
  /// Creates a usual order of the dish [dishName] under [category].
  const new({
    required this.dishName,
    required this.category,
    required this.savedAt,
    this.waiterLine,
    this.preferences,
  });

  /// Reads an order written by [toJson]; null for any other shape, never
  /// a throw.
  static UsualOrder? tryFrom(Object? json) {
    if (json is! Map<String, Object?>) return null;
    final name = json['dishName'];
    final category = json['category'];
    final savedAt = _readTime(json['savedAt']);
    final line = json['waiterLine'];
    if (name is! String || name.isEmpty) return null;
    if (category is! String || savedAt == null) return null;
    if (line != null && line is! String) return null;
    return UsualOrder(
      dishName: name,
      category: category,
      savedAt: savedAt,
      waiterLine: _blankToNull(line as String?),
      preferences: _readPreferences(json['preferences']),
    );
  }

  /// The dish's name, as printed on the menu.
  final String dishName;

  /// The heading the dish is printed under, as printed.
  final String category;

  /// When the person saved it as their usual.
  final DateTime savedAt;

  /// The line to hand the waiter; null when the person wrote none.
  final String? waiterLine;

  /// The dietary preferences that were on when the line was written; null
  /// when that is not known. They stay on this device: an account's history
  /// does not carry them.
  final Set<DietProfile>? preferences;

  /// The dish's identity ([dishMemoryKey]).
  String get dishKey => dishMemoryKey(category, dishName);

  /// Writes a form [tryFrom] reads back. A null field is left out.
  Map<String, Object?> toJson() => <String, Object?>{
    'dishName': dishName,
    'category': category,
    'savedAt': savedAt.toUtc().toIso8601String(),
    'waiterLine': ?waiterLine,
    'preferences': ?preferences?.map((one) => one.wire).toList(),
  };

  @override
  bool operator ==(Object other) =>
      other is UsualOrder &&
      other.dishName == dishName &&
      other.category == category &&
      other.savedAt == savedAt &&
      other.waiterLine == waiterLine &&
      setEquals(other.preferences, preferences);

  @override
  int get hashCode => Object.hash(
    dishName,
    category,
    savedAt,
    waiterLine,
    _hashOf(preferences),
  );

  @override
  String toString() => 'UsualOrder($dishName)';
}

/// Everything the person keeps about one menu (issue #655): whether they
/// liked the restaurant, the dishes they marked, and their usual order.
///
/// Immutable; each `with…` method answers a changed copy, which a
/// controller hands to [MyPlacesStore.write].
@immutable
final class PlaceMemory {
  /// Creates the memory of the menu [ref].
  const new({
    required this.ref,
    this.name,
    this.city,
    this.likedAt,
    this.usual,
    this.dishes = const <DishMemory>[],
  });

  /// Reads a memory written by [toJson]. Tolerant: an unknown field is
  /// ignored and a malformed dish or usual order is left out. Null when
  /// the ref itself is missing or malformed, or a field has the wrong
  /// type; never a throw.
  static PlaceMemory? tryFrom(Map<String, Object?> json) {
    final rawSource = json['source'];
    final rawId = json['platformId'];
    if (rawSource is! String || rawId is! String || rawId.isEmpty) {
      return null;
    }
    final source = MenuSource.tryParse(rawSource);
    if (source == null) return null;
    final name = json['name'];
    final city = json['city'];
    final rawLiked = json['likedAt'];
    final rawDishes = json['dishes'];
    if (name != null && name is! String) return null;
    if (city != null && city is! String) return null;
    if (rawLiked != null && rawLiked is! String) return null;
    if (rawDishes != null && rawDishes is! List<Object?>) return null;
    return PlaceMemory(
      ref: VenueRef(source: source, platformId: rawId),
      name: name as String?,
      city: city as String?,
      likedAt: _readTime(rawLiked),
      usual: UsualOrder.tryFrom(json['usual']),
      dishes: <DishMemory>[
        ...?(rawDishes as List<Object?>?)?.map(DishMemory.tryFrom).nonNulls,
      ],
    );
  }

  /// Which menu, on which platform, this is.
  final VenueRef ref;

  /// The venue name the menu was shown under when the person last marked
  /// something here; null when none was known.
  final String? name;

  /// The venue's city, when one was known.
  final String? city;

  /// When the person liked the restaurant; null when they do not.
  final DateTime? likedAt;

  /// The person's usual order here, or null when they saved none.
  final UsualOrder? usual;

  /// The dishes the person marked here, one per [DishMemory.key], in the
  /// order they were first marked.
  final List<DishMemory> dishes;

  /// Whether the person liked this restaurant.
  bool get liked => likedAt != null;

  /// Whether nothing is kept here any more, so the record can go.
  bool get isEmpty => !liked && usual == null && dishes.isEmpty;

  /// The memory of the dish whose identity is [key], or null.
  DishMemory? dish(String key) {
    for (final dish in dishes) {
      if (dish.key == key) return dish;
    }
    return null;
  }

  /// The dish most recently marked as having worked, or null when none
  /// has.
  DishMemory? get lastWorked {
    DishMemory? latest;
    for (final dish in dishes) {
      if (!dish.worked) continue;
      if (latest == null || dish.markedAt.isAfter(latest.markedAt)) {
        latest = dish;
      }
    }
    return latest;
  }

  /// A copy with every field as given, replacing this one's.
  PlaceMemory _copy({
    required String? name,
    required String? city,
    required DateTime? likedAt,
    required UsualOrder? usual,
    required List<DishMemory> dishes,
  }) => PlaceMemory(
    ref: ref,
    name: name,
    city: city,
    likedAt: likedAt,
    usual: usual,
    dishes: List<DishMemory>.unmodifiable(dishes),
  );

  /// A copy liked at [at], or not liked when [at] is null. [name] and
  /// [city], when given, replace the ones kept.
  PlaceMemory withLiked(DateTime? at, {String? name, String? city}) => _copy(
    name: name ?? this.name,
    city: city ?? this.city,
    likedAt: at,
    usual: usual,
    dishes: dishes,
  );

  /// A copy with [memory] in place of any dish of the same identity, or
  /// added after the others. Marking the usual dish as not working drops
  /// the usual order. [name] and [city], when given, replace the ones
  /// kept.
  PlaceMemory withDish(DishMemory memory, {String? name, String? city}) {
    final key = memory.key;
    final index = dishes.indexWhere((dish) => dish.key == key);
    final next = List<DishMemory>.of(dishes);
    if (index == -1) {
      next.add(memory);
    } else {
      next[index] = memory;
    }
    final keepUsual = memory.worked || usual?.dishKey != key;
    return _copy(
      name: name ?? this.name,
      city: city ?? this.city,
      likedAt: likedAt,
      usual: keepUsual ? usual : null,
      dishes: next,
    );
  }

  /// A copy without the dish whose identity is [key], and without the
  /// usual order when it is that dish.
  PlaceMemory withoutDish(String key) => _copy(
    name: name,
    city: city,
    likedAt: likedAt,
    usual: usual?.dishKey == key ? null : usual,
    dishes: <DishMemory>[...dishes.where((dish) => dish.key != key)],
  );

  /// A copy whose usual order is [order], or none when it is null.
  PlaceMemory withUsual(UsualOrder? order) => _copy(
    name: name,
    city: city,
    likedAt: likedAt,
    usual: order,
    dishes: dishes,
  );

  /// Writes a form [tryFrom] reads back. A null field is left out.
  Map<String, Object?> toJson() => <String, Object?>{
    'source': ref.source.name,
    'platformId': ref.platformId,
    'name': ?name,
    'city': ?city,
    'likedAt': ?likedAt?.toUtc().toIso8601String(),
    'usual': ?usual?.toJson(),
    'dishes': <Object?>[for (final dish in dishes) dish.toJson()],
  };

  @override
  bool operator ==(Object other) =>
      other is PlaceMemory &&
      other.ref == ref &&
      other.name == name &&
      other.city == city &&
      other.likedAt == likedAt &&
      other.usual == usual &&
      listEquals(other.dishes, dishes);

  @override
  int get hashCode =>
      Object.hash(ref, name, city, likedAt, usual, Object.hashAll(dishes));

  @override
  String toString() =>
      'PlaceMemory(${ref.cacheKey}, liked: $liked, '
      '${dishes.length} dishes)';
}

/// On-device storage for one [PlaceMemory] per menu (issue #655). See
/// this library's doc comment for when it leaves the device.
///
/// Every method never throws: a storage failure reads back as "nothing
/// kept" and a failed write is dropped, so a broken store degrades the
/// My places tab instead of crashing the screen above it.
abstract interface class MyPlacesStore {
  /// The memory kept for [ref], or null when there is none, including on
  /// a storage failure.
  Future<PlaceMemory?> read(VenueRef ref);

  /// Every memory kept, in no particular order. A corrupt record is left
  /// out rather than failing the list; a storage failure reads as empty.
  Future<List<PlaceMemory>> entries();

  /// Stores [memory] in place of any memory for the same ref, or removes
  /// that memory when [memory] keeps nothing ([PlaceMemory.isEmpty]).
  Future<void> write(PlaceMemory memory);

  /// Stores what [change] makes of the memory kept for [ref] now, or of an
  /// empty one when there is none. A change goes through here rather than
  /// through a [read] and a [write], so that it never undoes what another
  /// device's sync wrote in between (architecture.md D104).
  Future<void> update(
    VenueRef ref,
    PlaceMemory Function(PlaceMemory memory) change,
  );

  /// Removes every memory.
  Future<void> clear();
}

/// A [MyPlacesStore] in a Hive box of JSON strings, one per
/// [storageKeyFor] of a menu's ref.
///
/// The box is supplied as a lazily-invoked opener rather than a `Box`,
/// because `di.dart` must not perform plugin I/O while constructing the
/// dependency graph (the same shape as `HiveVisitHistoryStore`). The
/// opener runs on first use; a failed open is forgotten so the next call
/// retries it.
final class HiveMyPlacesStore implements MyPlacesStore {
  /// Creates a store over the box [openBox] returns.
  new({required this.openBox});

  /// Opens (or creates) the backing box, on first use.
  final Future<Box<String>> Function() openBox;

  /// The box, once asked for.
  Future<Box<String>>? _box;

  /// The box, or null when it cannot be opened.
  Future<Box<String>?> _boxOrNull() async {
    final pending = _box ??= openBox();
    try {
      return await pending;
      // A broken box is a miss, never a throw.
      // ignore: avoid_catching_errors
    } on HiveError {
      _box = null;
      return null;
    } on Exception {
      _box = null;
      return null;
    }
  }

  /// Decodes one stored value, or null when it is corrupt.
  static PlaceMemory? _decode(String? raw) {
    if (raw == null) return null;
    final Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } on FormatException {
      return null;
    }
    if (decoded is! Map<String, Object?>) return null;
    return PlaceMemory.tryFrom(decoded);
  }

  @override
  Future<PlaceMemory?> read(VenueRef ref) async {
    final box = await _boxOrNull();
    return box == null ? null : _kept(box, ref);
  }

  /// What [box] keeps of [ref], or null.
  static PlaceMemory? _kept(Box<String> box, VenueRef ref) {
    try {
      return _decode(box.get(storageKeyFor(ref)));
      // A broken box is a miss, never a throw.
      // ignore: avoid_catching_errors
    } on HiveError {
      return null;
    }
  }

  @override
  Future<List<PlaceMemory>> entries() async {
    final box = await _boxOrNull();
    if (box == null) return const <PlaceMemory>[];
    try {
      return <PlaceMemory>[...box.values.map(_decode).nonNulls];
      // A closed or otherwise broken box reads as empty.
      // ignore: avoid_catching_errors
    } on HiveError {
      return const <PlaceMemory>[];
    }
  }

  @override
  Future<void> write(PlaceMemory memory) => update(memory.ref, (_) => memory);

  @override
  Future<void> update(
    VenueRef ref,
    PlaceMemory Function(PlaceMemory memory) change,
  ) async {
    final box = await _boxOrNull();
    if (box == null) return;
    // Nothing waits between the read and the write (Hive answers both from
    // memory), so two changes asked for at once both land.
    final memory = change(_kept(box, ref) ?? PlaceMemory(ref: ref));
    final key = storageKeyFor(memory.ref);
    try {
      if (memory.isEmpty) {
        await box.delete(key);
      } else {
        await box.put(key, jsonEncode(memory.toJson()));
      }
      // Drop the write; a broken box degrades instead of throwing.
      // ignore: avoid_catching_errors
    } on HiveError {
      // Nothing to do: the write above never landed.
    }
  }

  @override
  Future<void> clear() async {
    final box = await _boxOrNull();
    if (box == null) return;
    try {
      await box.clear();
      // An unclearable box just keeps its records.
      // ignore: avoid_catching_errors
    } on HiveError {
      // Nothing to do: the clear above never landed.
    }
  }
}

/// A [MyPlacesStore] that keeps nothing: reads answer null, lists are
/// empty and writes are ignored. The no-I/O default for a dependency set
/// that does not care about My places.
final class NoMyPlacesStore implements MyPlacesStore {
  /// Creates the store that keeps nothing.
  const new();

  @override
  Future<PlaceMemory?> read(VenueRef ref) async => null;

  @override
  Future<List<PlaceMemory>> entries() async => const <PlaceMemory>[];

  @override
  Future<void> write(PlaceMemory memory) async {}

  @override
  Future<void> update(
    VenueRef ref,
    PlaceMemory Function(PlaceMemory memory) change,
  ) async {}

  @override
  Future<void> clear() async {}
}
