import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/models/diet_profile.dart';
import 'package:ketoclub/models/history_item.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/services/storage/my_places_store.dart';
import 'package:ketoclub/services/storage/synced_history_stores.dart';

import '../../fakes/fake_clock.dart';
import '../../fakes/fake_history_journal.dart';
import '../../fakes/fake_my_places_store.dart';
import '../../fakes/fake_notes_store.dart';
import 'my_places_store_contract.dart';
import 'notes_store_contract.dart';

const _ref = VenueRef(source: MenuSource.website, platformId: 'https://g.test');
final _now = DateTime.utc(2026, 12, 24, 12);
final _earlier = DateTime.utc(2026, 12);

DishMemory _dish({bool worked = true, String? note}) => DishMemory(
  name: 'Entrecote',
  category: 'Grill',
  worked: worked,
  markedAt: _earlier,
  note: note,
);

UsualOrder get _usual =>
    UsualOrder(dishName: 'Entrecote', category: 'Grill', savedAt: _earlier);

void main() {
  runMyPlacesStoreContract(
    'SyncedMyPlacesStore',
    () => SyncedMyPlacesStore(
      FakeMyPlacesStore(),
      FakeHistoryJournal(),
      FakeClock(_now),
    ),
  );
  runNotesStoreContract(
    'SyncedNotesStore',
    () => SyncedNotesStore(
      FakeNotesStore(),
      FakeHistoryJournal(),
      FakeClock(_now),
    ),
  );

  test('every kind survives the way to another device', () {
    final memory = const PlaceMemory(ref: _ref)
        .withLiked(_earlier, name: 'Grill', city: 'Haifa')
        .withDish(_dish(note: 'Good.'))
        .withUsual(_usual);

    var other = const PlaceMemory(ref: _ref);
    for (final item in historyItemsOf(memory)) {
      other = withHistoryItem(other, HistoryItem.tryFrom(item.toJson())!);
    }

    expect(other, memory);
  });

  test('preferences are not sent, and stay beside the line they were on', () {
    final memory = const PlaceMemory(ref: _ref)
        .withDish(
          DishMemory(
            name: 'Entrecote',
            category: 'Grill',
            worked: true,
            markedAt: _earlier,
            waiterLine: 'No fries.',
            preferences: const {DietProfile.vegan},
          ),
        )
        .withUsual(
          UsualOrder(
            dishName: 'Entrecote',
            category: 'Grill',
            savedAt: _earlier,
            waiterLine: 'No fries.',
            preferences: const {DietProfile.vegan},
          ),
        );

    var same = memory;
    for (final item in historyItemsOf(memory)) {
      expect('${item.toJson()}', isNot(contains('vegan')));
      same = withHistoryItem(same, item);
    }
    expect(same, memory);

    // Another device wrote another line: nobody here knows what for.
    final other = withHistoryItem(
      memory,
      HistoryItem(
        ref: _ref,
        kind: HistoryKind.dish,
        key: memory.dishes.single.key,
        changedAt: _now,
        name: 'Entrecote',
        category: 'Grill',
        worked: true,
        waiterLine: 'Rice, please.',
      ),
    );
    expect(other.dishes.single.preferences, isNull);
  });

  test('an item that lacks what its kind needs changes nothing', () {
    const memory = PlaceMemory(ref: _ref);
    for (final kind in [
      HistoryKind.dish,
      HistoryKind.usual,
      HistoryKind.note,
    ]) {
      final item = HistoryItem(ref: _ref, kind: kind, changedAt: _now);
      expect(withHistoryItem(memory, item), memory);
    }
  });

  group('SyncedMyPlacesStore', () {
    late FakeMyPlacesStore inner;
    late FakeHistoryJournal journal;
    late SyncedMyPlacesStore store;

    setUp(() async {
      inner = FakeMyPlacesStore();
      journal = FakeHistoryJournal();
      store = SyncedMyPlacesStore(inner, journal, FakeClock(_now));
      await journal.open();
    });

    test('writes only what the person changed', () async {
      inner.seed(const PlaceMemory(ref: _ref).withDish(_dish()));

      await store.update(_ref, (memory) => memory.withLiked(_now));

      final pending = await journal.pending();
      expect(pending.values.single.kind, HistoryKind.like);
      expect(pending.values.single.changedAt, _now);
    });

    test('learning the name of the restaurant is no change', () async {
      inner.seed(const PlaceMemory(ref: _ref).withLiked(_earlier));

      await store.update(
        _ref,
        (memory) => memory.withLiked(_earlier, name: 'Grill'),
      );

      expect(await journal.pending(), isEmpty);
      expect((await store.read(_ref))!.name, 'Grill');
    });

    test('taking away writes removals, dated now', () async {
      inner.seed(
        const PlaceMemory(ref: _ref).withLiked(_earlier).withDish(_dish()),
      );

      await store.write(const PlaceMemory(ref: _ref));

      final pending = (await journal.pending()).values.toList();
      expect(pending, hasLength(2));
      expect(pending.every((item) => item.removed), isTrue);
      expect(pending.every((item) => item.changedAt == _now), isTrue);
    });

    test('clear is no removal', () async {
      inner.seed(const PlaceMemory(ref: _ref).withLiked(_earlier));

      await store.clear();

      expect(await journal.pending(), isEmpty);
      expect(await store.entries(), isEmpty);
    });

    test('takeIn puts a change in and sends nothing back', () async {
      final item = HistoryItem(
        ref: _ref,
        kind: HistoryKind.like,
        changedAt: _now,
        placeName: 'Grill',
      );

      expect(await store.takeIn(_ref, [item]), isTrue);
      expect(await store.takeIn(_ref, [item]), isFalse);

      expect((await store.read(_ref))!.liked, isTrue);
      expect(await journal.pending(), isEmpty);
    });

    test('takeIn leaves alone what is still to send', () async {
      await store.update(_ref, (memory) => memory.withLiked(_now));

      final changed = await store.takeIn(_ref, [
        HistoryItem.removal(
          ref: _ref,
          kind: HistoryKind.like,
          changedAt: _earlier,
        ),
      ]);

      expect(changed, isFalse);
      expect((await store.read(_ref))!.liked, isTrue);
    });

    test('takeIn removes what another device removed', () async {
      inner.seed(
        const PlaceMemory(ref: _ref)
            .withLiked(_earlier)
            .withDish(_dish())
            .withUsual(_usual),
      );
      final all = historyItemsOf((await store.read(_ref))!);

      await store.takeIn(_ref, [
        for (final item in all)
          HistoryItem.removal(
            ref: _ref,
            kind: item.kind,
            key: item.key,
            changedAt: _now,
          ),
      ]);

      expect(await store.read(_ref), isNull);
    });
  });

  group('SyncedNotesStore', () {
    late FakeNotesStore inner;
    late FakeHistoryJournal journal;
    late SyncedNotesStore store;

    setUp(() async {
      inner = FakeNotesStore();
      journal = FakeHistoryJournal();
      store = SyncedNotesStore(inner, journal, FakeClock(_now));
      await journal.open();
    });

    test('a note and its deletion are both changes', () async {
      await store.write(_ref, 'd1', 'Good.');
      expect((await journal.pending()).values.single.note, 'Good.');

      await store.delete(_ref, 'd1');
      expect((await journal.pending()).values.single.removed, isTrue);
    });

    test('deleting no note is no change', () async {
      await store.delete(_ref, 'd1');

      expect(await journal.pending(), isEmpty);
    });

    test('takeIn adds, replaces and removes', () async {
      HistoryItem note(String? text) => text == null
          ? HistoryItem.removal(
              ref: _ref,
              kind: HistoryKind.note,
              key: 'd1',
              changedAt: _now,
            )
          : HistoryItem(
              ref: _ref,
              kind: HistoryKind.note,
              key: 'd1',
              changedAt: _now,
              note: text,
            );

      expect(await store.takeIn(note(null)), isFalse);
      expect(await store.takeIn(note('One')), isTrue);
      expect(await store.takeIn(note('One')), isFalse);
      expect(await store.takeIn(note('Two')), isTrue);
      expect(await store.read(_ref, 'd1'), 'Two');
      expect(await store.takeIn(note(null)), isTrue);
      expect(await store.read(_ref, 'd1'), isNull);
      expect(await journal.pending(), isEmpty);
    });

    test('takeIn leaves alone a note still to send', () async {
      await store.write(_ref, 'd1', 'Mine');

      expect(
        await store.takeIn(
          HistoryItem(
            ref: _ref,
            kind: HistoryKind.note,
            key: 'd1',
            changedAt: _earlier,
            note: 'Theirs',
          ),
        ),
        isFalse,
      );
      expect(await store.read(_ref, 'd1'), 'Mine');
    });

    test('a note from before the sync is dated as old as can be', () async {
      await inner.write(_ref, 'd1', 'Old');

      final [item] = await store.historyItems();

      expect(item.changedAt, DateTime.utc(1970));
      expect(item.note, 'Old');
    });
  });
}
