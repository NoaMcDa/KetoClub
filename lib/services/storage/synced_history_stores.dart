/// My places and the notes in a build that can sync them (architecture.md
/// D104, issue #658): each store as it is, with every change the person makes
/// written to the [HistoryJournal] first.
///
/// Nothing here sends anything. While the sync is off the journal takes
/// nothing, and both stores behave exactly as the ones they wrap.
library;

import 'package:ketoclub/models/diet_profile.dart';
import 'package:ketoclub/models/history_item.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/services/platform/clock.dart';
import 'package:ketoclub/services/storage/history_journal.dart';
import 'package:ketoclub/services/storage/my_places_store.dart';
import 'package:ketoclub/services/storage/notes_store.dart';

/// Everything [memory] keeps, as items.
List<HistoryItem> historyItemsOf(PlaceMemory memory) => <HistoryItem>[
  if (memory.likedAt case final likedAt?)
    HistoryItem(
      ref: memory.ref,
      kind: HistoryKind.like,
      changedAt: likedAt.toUtc(),
      placeName: memory.name,
      city: memory.city,
    ),
  for (final dish in memory.dishes)
    HistoryItem(
      ref: memory.ref,
      kind: HistoryKind.dish,
      key: dish.key,
      changedAt: dish.markedAt.toUtc(),
      placeName: memory.name,
      city: memory.city,
      name: dish.name,
      category: dish.category,
      worked: dish.worked,
      note: dish.note,
      waiterLine: dish.waiterLine,
    ),
  if (memory.usual case final usual?)
    HistoryItem(
      ref: memory.ref,
      kind: HistoryKind.usual,
      changedAt: usual.savedAt.toUtc(),
      placeName: memory.name,
      city: memory.city,
      name: usual.dishName,
      category: usual.category,
      waiterLine: usual.waiterLine,
    ),
];

/// Whether two items about the same thing say the same. The restaurant's name
/// is left out: it is kept beside every item, and learning it is no change.
bool _says(HistoryItem a, HistoryItem b) =>
    a.changedAt == b.changedAt &&
    a.name == b.name &&
    a.category == b.category &&
    a.worked == b.worked &&
    a.note == b.note &&
    a.waiterLine == b.waiterLine;

/// What the person changed between [before] and [after], at [now].
List<HistoryItem> historyChanges(
  PlaceMemory before,
  PlaceMemory after,
  DateTime now,
) {
  final was = <String, HistoryItem>{
    for (final item in historyItemsOf(before)) item.id: item,
  };
  final changes = <HistoryItem>[];
  for (final item in historyItemsOf(after)) {
    final earlier = was.remove(item.id);
    if (earlier == null || !_says(earlier, item)) changes.add(item);
  }
  return <HistoryItem>[
    ...changes,
    for (final gone in was.values)
      HistoryItem.removal(
        ref: gone.ref,
        kind: gone.kind,
        key: gone.key,
        changedAt: now.toUtc(),
      ),
  ];
}

/// The preferences this device kept beside the very thing [item] says, which
/// does not carry them; null when it says something new.
Set<DietProfile>? _preferencesOf(PlaceMemory memory, HistoryItem item) {
  if (item.kind == HistoryKind.usual) {
    final usual = memory.usual;
    return usual != null &&
            usual.dishName == item.name &&
            usual.waiterLine == item.waiterLine
        ? usual.preferences
        : null;
  }
  for (final dish in memory.dishes) {
    if (dish.key == item.key && dish.waiterLine == item.waiterLine) {
      return dish.preferences;
    }
  }
  return null;
}

/// [memory] with [item], which another device changed, laid over it. An item
/// that lacks what its kind needs changes nothing.
PlaceMemory withHistoryItem(PlaceMemory memory, HistoryItem item) {
  final name = item.name;
  final category = item.category ?? '';
  final worked = item.worked;
  return switch (item.kind) {
    HistoryKind.like => memory.withLiked(
      item.removed ? null : item.changedAt,
      name: item.placeName,
      city: item.city,
    ),
    HistoryKind.dish when item.removed => memory.withoutDish(item.key),
    HistoryKind.dish when name != null && name.isNotEmpty && worked != null =>
      memory.withDish(
        DishMemory(
          name: name,
          category: category,
          worked: worked,
          markedAt: item.changedAt,
          note: item.note,
          waiterLine: item.waiterLine,
          preferences: _preferencesOf(memory, item),
        ),
        name: item.placeName,
        city: item.city,
      ),
    HistoryKind.usual when item.removed => memory.withUsual(null),
    HistoryKind.usual when name != null && name.isNotEmpty => memory.withUsual(
      UsualOrder(
        dishName: name,
        category: category,
        savedAt: item.changedAt,
        waiterLine: item.waiterLine,
        preferences: _preferencesOf(memory, item),
      ),
    ),
    HistoryKind.dish || HistoryKind.usual || HistoryKind.note => memory,
  };
}

/// Runs one thing after another, so that what another device changed is never
/// written between a read and the write that follows it.
final class _OneByOne {
  Future<void> _last = Future<void>.value();

  Future<T> run<T>(Future<T> Function() action) {
    final next = _last.then((_) => action());
    _last = next.then<void>((_) {}, onError: (Object _) {});
    return next;
  }
}

/// A [MyPlacesStore] whose changes are written to a [HistoryJournal].
final class SyncedMyPlacesStore implements MyPlacesStore {
  /// Creates the store over [_inner], stamping removals with [_clock].
  new(this._inner, this._journal, this._clock);

  final MyPlacesStore _inner;
  final HistoryJournal _journal;
  final Clock _clock;
  final _OneByOne _turn = _OneByOne();

  @override
  Future<PlaceMemory?> read(VenueRef ref) => _inner.read(ref);

  @override
  Future<List<PlaceMemory>> entries() => _inner.entries();

  @override
  Future<void> write(PlaceMemory memory) => update(memory.ref, (_) => memory);

  @override
  Future<void> update(
    VenueRef ref,
    PlaceMemory Function(PlaceMemory memory) change,
  ) => _turn.run(() async {
    final before = await _inner.read(ref) ?? PlaceMemory(ref: ref);
    final after = change(before);
    await _journal.add(historyChanges(before, after, _clock.now()));
    await _inner.write(after);
  });

  /// Empties this device only. It is no removal: the copy in the account and
  /// the other devices stay, which is why Settings switches the sync off
  /// before it clears.
  @override
  Future<void> clear() => _turn.run(_inner.clear);

  /// Puts [items], all of [ref] and changed on another device, in the store,
  /// except where this device has a change of its own still to send. Whether
  /// anything changed.
  Future<bool> takeIn(VenueRef ref, List<HistoryItem> items) =>
      _turn.run(() async {
        final pending = await _journal.pending();
        final before = await _inner.read(ref) ?? PlaceMemory(ref: ref);
        // A marked dish may drop the usual order, so the usual comes later.
        final ordered = <HistoryItem>[
          ...items.where((item) => item.kind == HistoryKind.dish),
          ...items.where((item) => item.kind != HistoryKind.dish),
        ];
        var after = before;
        for (final item in ordered) {
          if (!pending.containsKey(item.id)) {
            after = withHistoryItem(after, item);
          }
        }
        if (after == before) return false;
        await _inner.write(after);
        return true;
      });
}

/// A [NotesStore] whose changes are written to a [HistoryJournal].
final class SyncedNotesStore implements NotesStore {
  /// Creates the store over [_inner], stamping changes with [_clock].
  new(this._inner, this._journal, this._clock);

  final NotesStore _inner;
  final HistoryJournal _journal;
  final Clock _clock;
  final _OneByOne _turn = _OneByOne();

  @override
  Future<String?> read(VenueRef ref, String dishId) => _inner.read(ref, dishId);

  @override
  Future<Map<String, String>> readAll(VenueRef ref) => _inner.readAll(ref);

  @override
  Future<Map<VenueRef, Map<String, String>>> entries() => _inner.entries();

  @override
  Future<void> write(VenueRef ref, String dishId, String note) => _turn.run(
    () async {
      await _journal.add(<HistoryItem>[_item(ref, dishId, note, _clock.now())]);
      await _inner.write(ref, dishId, note);
    },
  );

  @override
  Future<void> delete(VenueRef ref, String dishId) => _turn.run(() async {
    if (await _inner.read(ref, dishId) != null) {
      await _journal.add(<HistoryItem>[
        HistoryItem.removal(
          ref: ref,
          kind: HistoryKind.note,
          key: dishId,
          changedAt: _clock.now().toUtc(),
        ),
      ]);
    }
    await _inner.delete(ref, dishId);
  });

  static HistoryItem _item(
    VenueRef ref,
    String dishId,
    String note,
    DateTime at,
  ) => HistoryItem(
    ref: ref,
    kind: HistoryKind.note,
    key: dishId,
    changedAt: at.toUtc(),
    note: note,
  );

  /// Every note, as items. The device never kept when a note was written, so
  /// each is dated as old as can be: a note the account already has for the
  /// same dish wins.
  Future<List<HistoryItem>> historyItems() async => <HistoryItem>[
    for (final MapEntry(key: ref, value: notes)
        in (await _inner.entries()).entries)
      for (final MapEntry(key: dishId, value: note) in notes.entries)
        _item(ref, dishId, note, DateTime.utc(1970)),
  ];

  /// Puts the note [item], changed on another device, in the store, unless
  /// this device has a change of its own still to send. Whether anything
  /// changed.
  Future<bool> takeIn(HistoryItem item) => _turn.run(() async {
    if ((await _journal.pending()).containsKey(item.id)) return false;
    final before = await _inner.read(item.ref, item.key);
    final note = item.note;
    if (item.removed || note == null) {
      if (before == null) return false;
      await _inner.delete(item.ref, item.key);
      return true;
    }
    if (before == note) return false;
    await _inner.write(item.ref, item.key, note);
    return true;
  });
}
