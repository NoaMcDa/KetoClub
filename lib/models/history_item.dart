import 'package:flutter/foundation.dart';
import 'package:ketoclub/models/venue.dart';

/// What a [HistoryItem] is about. The list of opened menus and the dietary
/// preferences are no kind, on purpose: they never leave the device
/// (architecture.md D104).
enum HistoryKind {
  /// A restaurant the person liked.
  like,

  /// A dish that worked for them, or did not.
  dish,

  /// Their usual order at a restaurant.
  usual,

  /// A note they wrote on a dish.
  note,
}

/// One thing a person kept, as it travels between their devices
/// (architecture.md D104, issue #658): a like, a marked dish, a usual order
/// or a note. The backend's `app/history/items.py` reads the same shape.
///
/// It is named by its [ref], [kind] and [key]. The newest [changedAt] of the
/// same item wins. A [removed] one says the person took it away, so that it
/// goes from their other devices too.
@immutable
final class HistoryItem {
  /// Creates an item the person keeps.
  const new({
    required this.ref,
    required this.kind,
    required this.changedAt,
    this.key = '',
    this.placeName,
    this.city,
    this.name,
    this.category,
    this.worked,
    this.note,
    this.waiterLine,
  }) : removed = false;

  /// Creates the mark that the person removed an item.
  const new removal({
    required this.ref,
    required this.kind,
    required this.changedAt,
    this.key = '',
  }) : removed = true,
       placeName = null,
       city = null,
       name = null,
       category = null,
       worked = null,
       note = null,
       waiterLine = null;

  /// Reads an item written by [toJson]; null for any other shape, a source
  /// or a kind of a newer build included. Never throws.
  static HistoryItem? tryFrom(Object? json) {
    if (json is! Map<String, Object?>) return null;
    final rawSource = json['source'];
    final id = json['platformId'];
    final rawKind = json['kind'];
    final key = json['key'] ?? '';
    final rawAt = json['changedAt'];
    if (rawSource is! String || id is! String || id.isEmpty) return null;
    if (rawKind is! String || key is! String || rawAt is! String) return null;
    final source = MenuSource.tryParse(rawSource);
    final kind = HistoryKind.values.asNameMap()[rawKind];
    final at = DateTime.tryParse(rawAt)?.toUtc();
    if (source == null || kind == null || at == null) return null;
    final ref = VenueRef(source: source, platformId: id);
    final value = json['value'];
    if (value == null) {
      return HistoryItem.removal(ref: ref, kind: kind, changedAt: at, key: key);
    }
    if (value is! Map<String, Object?>) return null;
    final placeName = json['placeName'];
    final city = json['city'];
    final name = value['name'];
    final category = value['category'];
    final worked = value['worked'];
    final note = value['note'];
    final line = value['waiterLine'];
    if (placeName is! String? || city is! String?) return null;
    if (name is! String? || category is! String?) return null;
    if (worked is! bool? || note is! String? || line is! String?) return null;
    return HistoryItem(
      ref: ref,
      kind: kind,
      changedAt: at,
      key: key,
      placeName: placeName,
      city: city,
      name: name,
      category: category,
      worked: worked,
      note: note,
      waiterLine: line,
    );
  }

  /// Which menu it belongs to.
  final VenueRef ref;

  /// What it is.
  final HistoryKind kind;

  /// Which of the menu's items of this kind it is: a marked dish's identity,
  /// or the id of the dish a note is on. Empty for a like and a usual order.
  final String key;

  /// When the person last changed it.
  final DateTime changedAt;

  /// Whether the person removed it.
  final bool removed;

  /// The restaurant's name, when one was known.
  final String? placeName;

  /// The restaurant's city, when one was known.
  final String? city;

  /// The dish's name, as printed.
  final String? name;

  /// The heading the dish is printed under.
  final String? category;

  /// Whether the dish worked.
  final bool? worked;

  /// What the person wrote for themselves.
  final String? note;

  /// What the person said to the waiter.
  final String? waiterLine;

  /// What names the item: two with the same one are the same thing.
  String get id => '${ref.cacheKey}\n${kind.name}\n$key';

  /// Whether the backend's limits take it. One that is too long stays on the
  /// device, whole, rather than being cut or blocking the others.
  bool get fits =>
      ref.platformId.length <= 2048 &&
      key.length <= 700 &&
      <String?>[placeName, city, name, category].every(_shortName) &&
      <String?>[note, waiterLine].every((text) => (text?.length ?? 0) <= 1000);

  static bool _shortName(String? text) => (text?.length ?? 0) <= 300;

  /// Writes a form [tryFrom] and the backend read back. A null field is left
  /// out.
  Map<String, Object?> toJson() => <String, Object?>{
    'source': ref.source.name,
    'platformId': ref.platformId,
    'kind': kind.name,
    'key': key,
    'changedAt': changedAt.toUtc().toIso8601String(),
    'placeName': ?placeName,
    'city': ?city,
    if (!removed)
      'value': <String, Object?>{
        'name': ?name,
        'category': ?category,
        'worked': ?worked,
        'note': ?note,
        'waiterLine': ?waiterLine,
      },
  };

  @override
  bool operator ==(Object other) =>
      other is HistoryItem &&
      other.ref == ref &&
      other.kind == kind &&
      other.key == key &&
      other.changedAt == changedAt &&
      other.removed == removed &&
      other.placeName == placeName &&
      other.city == city &&
      other.name == name &&
      other.category == category &&
      other.worked == worked &&
      other.note == note &&
      other.waiterLine == waiterLine;

  @override
  int get hashCode => Object.hash(
    ref,
    kind,
    key,
    changedAt,
    removed,
    placeName,
    city,
    name,
    category,
    worked,
    note,
    waiterLine,
  );

  @override
  String toString() => 'HistoryItem(${kind.name}, removed: $removed)';
}

/// What the backend keeps of a person's history, as the history route answers
/// it.
@immutable
final class HistoryCopy {
  /// Creates an answer.
  const new({
    required this.account,
    required this.copyId,
    required this.stopped,
    required this.items,
  });

  /// Reads the route's JSON body, or null when [json] is not that shape. An
  /// item this build cannot read is left out.
  static HistoryCopy? tryFrom(Object? json) {
    if (json is! Map<String, Object?>) return null;
    final account = json['account'];
    final copyId = json['copy_id'];
    final stopped = json['stopped'];
    final items = json['items'];
    if (account is! String || copyId is! String?) return null;
    if (stopped is! bool || items is! List<Object?>) return null;
    return HistoryCopy(
      account: account,
      copyId: copyId,
      stopped: stopped,
      items: <HistoryItem>[...items.map(HistoryItem.tryFrom).nonNulls],
    );
  }

  /// A one-way mark of the account, so that a device can tell its account
  /// from another's. Not the Firebase uid.
  final String account;

  /// Which copy this is, or null when none is kept. Another id than the one
  /// a device knew means that its copy is gone.
  final String? copyId;

  /// Whether the person deleted the copy, on this device or another.
  final bool stopped;

  /// Everything kept, removals included.
  final List<HistoryItem> items;
}
