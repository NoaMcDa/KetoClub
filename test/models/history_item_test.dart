import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/models/history_item.dart';
import 'package:ketoclub/models/venue.dart';

const _ref = VenueRef(source: MenuSource.website, platformId: 'https://g.test');
final _at = DateTime.utc(2026, 12, 24, 9, 30);

HistoryItem _dish({String? note, DateTime? at}) => HistoryItem(
  ref: _ref,
  kind: HistoryKind.dish,
  key: 'grill\nentrecote',
  changedAt: at ?? _at,
  placeName: 'Grill',
  city: 'Haifa',
  name: 'Entrecote',
  category: 'Grill',
  worked: true,
  note: note,
  waiterLine: 'No fries, please.',
);

void main() {
  group('HistoryItem', () {
    test('reads back what it wrote', () {
      final item = _dish(note: 'Good.');
      final read = HistoryItem.tryFrom(item.toJson());

      expect(read, item);
      expect(read.hashCode, item.hashCode);
    });

    test('a removal reads back, and holds no name, note or line', () {
      final removal = HistoryItem.removal(
        ref: _ref,
        kind: HistoryKind.dish,
        key: 'k',
        changedAt: _at,
      );

      expect(removal.toJson(), <String, Object?>{
        'source': 'website',
        'platformId': 'https://g.test',
        'kind': 'dish',
        'key': 'k',
        'changedAt': '2026-12-24T09:30:00.000Z',
      });
      expect(HistoryItem.tryFrom(removal.toJson()), removal);
      expect(removal.removed, isTrue);
    });

    test('says neither the dish nor the note when it is printed', () {
      final text = '${_dish(note: 'private')}';

      expect(text, isNot(contains('private')));
      expect(text, isNot(contains('Entrecote')));
    });

    test('any other shape is null, never a throw', () {
      final good = _dish().toJson();
      for (final broken in <Object?>[
        null,
        'text',
        <Object?>[],
        <String, Object?>{},
        {...good, 'source': 'elsewhere'},
        {...good, 'platformId': ''},
        {...good, 'kind': 'mood'},
        {...good, 'key': 3},
        {...good, 'changedAt': 'yesterday'},
        {...good, 'city': 3},
        {...good, 'value': 'yes'},
        {
          ...good,
          'value': <String, Object?>{'name': 3},
        },
        {
          ...good,
          'value': <String, Object?>{'worked': 'yes'},
        },
      ]) {
        expect(HistoryItem.tryFrom(broken), isNull, reason: '$broken');
      }
    });

    test('fits only what the backend takes', () {
      expect(_dish(note: 'x' * 1000).fits, isTrue);
      expect(_dish(note: 'x' * 1001).fits, isFalse);
    });
  });

  group('HistoryCopy', () {
    test('leaves out an item this build cannot read', () {
      final copy = HistoryCopy.tryFrom(<String, Object?>{
        'account': 'a',
        'copy_id': 'c',
        'stopped': false,
        'items': <Object?>[
          _dish().toJson(),
          <String, Object?>{..._dish().toJson(), 'kind': 'mood'},
        ],
      });

      expect(copy!.items, <HistoryItem>[_dish()]);
      expect(copy.copyId, 'c');
    });

    test('any other shape is null', () {
      for (final broken in <Object?>[
        null,
        <String, Object?>{},
        <String, Object?>{
          'account': 'a',
          'copy_id': null,
          'stopped': 'no',
          'items': <Object?>[],
        },
      ]) {
        expect(HistoryCopy.tryFrom(broken), isNull);
      }
    });
  });
}
