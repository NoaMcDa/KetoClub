import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:ketoclub/models/history_item.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/services/storage/history_journal.dart';

import '../../fakes/fake_history_journal.dart';

const _ref = VenueRef(source: MenuSource.website, platformId: 'https://g.test');

HistoryItem _note(String text, {String key = 'd1'}) => HistoryItem(
  ref: _ref,
  kind: HistoryKind.note,
  key: key,
  changedAt: DateTime.utc(2026, 12, 24),
  note: text,
);

Future<Box<String>> _openTestBox() => Hive.openBox<String>('history_journal');

void _contract(String name, HistoryJournal Function() build) {
  group('$name honours HistoryJournal', () {
    late HistoryJournal journal;
    setUp(() => journal = build());

    test('while the sync is off it takes nothing', () async {
      await journal.add([_note('One')]);
      await journal.remember(const HistoryLink(account: 'a'));

      expect(await journal.link(), isNull);
      expect(await journal.pending(), isEmpty);
    });

    test('open starts empty, with no copy known', () async {
      await journal.open();

      expect(await journal.link(), const HistoryLink());
      expect(await journal.pending(), isEmpty);
    });

    test('keeps the latest change to each thing, and tells', () async {
      await journal.open();
      var told = 0;
      final listening = journal.additions.listen((_) => told++);

      await journal.add([_note('One'), _note('Other', key: 'd2')]);
      await journal.add([_note('Two')]);
      await pumpEventQueue();

      final pending = await journal.pending();
      expect(
        pending.values.map((item) => item.note),
        unorderedEquals(<String>['Two', 'Other']),
      );
      expect(told, 2);
      await listening.cancel();
    });

    test('one that does not fit is left out', () async {
      await journal.open();
      await journal.add([_note('x' * 1001)]);

      expect(await journal.pending(), isEmpty);
    });

    test('sent keeps what changed again meanwhile', () async {
      await journal.open();
      await journal.add([_note('One'), _note('Other', key: 'd2')]);
      final batch = (await journal.pending()).values.toList();
      await journal.add([_note('Two')]);

      await journal.sent(batch);

      expect((await journal.pending()).values.single.note, 'Two');
    });

    test('remembers the link, and close forgets everything', () async {
      const link = HistoryLink(account: 'a', copyId: 'c');
      await journal.open();
      await journal.add([_note('One')]);
      await journal.remember(link);
      expect(await journal.link(), link);
      expect((await journal.link()).hashCode, link.hashCode);

      await journal.close();

      expect(await journal.link(), isNull);
      expect(await journal.pending(), isEmpty);
    });
  });
}

void main() {
  late Directory tempDir;

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('history_journal_test_');
    Hive.init(tempDir.path);
  });

  tearDown(Hive.deleteFromDisk);

  _contract(
    'HiveHistoryJournal',
    () => HiveHistoryJournal(openBox: _openTestBox),
  );
  _contract('FakeHistoryJournal', FakeHistoryJournal.new);

  group('HiveHistoryJournal', () {
    test('a box that does not open reads as switched off', () async {
      final journal = HiveHistoryJournal(
        openBox: () async => throw HiveError('broken'),
      );

      await journal.open();
      await journal.add([_note('One')]);

      expect(await journal.link(), isNull);
      expect(await journal.pending(), isEmpty);
    });

    test('a corrupt record is left out', () async {
      final journal = HiveHistoryJournal(openBox: _openTestBox);
      await journal.open();
      await journal.add([_note('One')]);
      final box = await _openTestBox();
      await box.put('item/broken', 'not json{');
      expect(await journal.pending(), hasLength(1));

      await box.put('link', '[]');
      expect(await journal.link(), isNull);
    });
  });
}
