import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/models/moderation.dart';
import 'package:ketoclub/models/venue.dart';

/// A queue item as the backend's queue route writes it.
Map<String, Object?> _itemJson() => <String, Object?>{
  'id': 'report_abc',
  'kind': 'restaurantReport',
  'status': 'pending',
  'restaurant': <String, Object?>{
    'source': 'scan',
    'platform_id': 'place/osm:node/42',
    'restaurant_id': 'place_osm-node-42',
  },
  'content': <String, Object?>{'name': 'Hamosad', 'address': '', 'city': null},
  'author': null,
  'from_account': false,
  'reports': 3,
  'report_reasons': <String, Object?>{'spam': 2, 'closed': 1},
  'created_at': '2026-12-14T09:00:00Z',
  'queued_at': '2026-12-14T09:00:00Z',
  'due_at': '2026-12-16T09:00:00Z',
  'overdue': true,
  'reviewed_at': null,
};

void main() {
  group('ModerationItem.tryFrom', () {
    test('reads an item as the backend writes it', () {
      final item = ModerationItem.tryFrom(_itemJson())!;

      expect(item.id, 'report_abc');
      expect(item.isRestaurantReport, isTrue);
      expect(item.status, ContributionStatus.pending);
      expect(
        item.restaurant,
        const VenueRef(
          source: MenuSource.scan,
          platformId: 'place/osm:node/42',
        ),
      );
      expect(item.text('name'), 'Hamosad');
      expect(item.text('address'), isNull, reason: 'blank is no text');
      expect(item.text('city'), isNull);
      expect(item.author, isNull);
      expect(item.fromAccount, isFalse);
      expect(item.reports, 3);
      expect(item.reportReasons, <String, int>{'spam': 2, 'closed': 1});
      expect(item.queuedAt, DateTime.utc(2026, 12, 14, 9));
      expect(item.dueAt, DateTime.utc(2026, 12, 16, 9));
      expect(item.overdue, isTrue);
      expect(item.flagged, isFalse, reason: 'absent from an older backend');
    });

    test('reads a reported item still on show (D63)', () {
      final item = ModerationItem.tryFrom(<String, Object?>{
        ..._itemJson(),
        'kind': 'waiterLine',
        'status': 'approved',
        'flagged': true,
      })!;

      expect(item.status, ContributionStatus.approved);
      expect(item.flagged, isTrue);
      expect(item, isNot(ModerationItem.tryFrom(_itemJson())));
    });

    test('keeps a kind this build does not know, and no restaurant', () {
      final item = ModerationItem.tryFrom(<String, Object?>{
        ..._itemJson(),
        'kind': 'somethingNew',
        'restaurant': null,
        'author': 'Noa',
        'from_account': true,
      })!;

      expect(item.kind, 'somethingNew');
      expect(item.isRestaurantReport, isFalse);
      expect(item.restaurant, isNull);
      expect(item.author, 'Noa');
    });

    test('a restaurant of an unknown source reads as none', () {
      final item = ModerationItem.tryFrom(<String, Object?>{
        ..._itemJson(),
        'restaurant': <String, Object?>{'source': 'tabit2', 'platform_id': 'x'},
      })!;

      expect(item.restaurant, isNull);
    });

    for (final (field, value) in <(String, Object?)>[
      ('id', null),
      ('id', ''),
      ('status', 'archived'),
      ('content', 'text'),
      ('author', 7),
      ('from_account', 'no'),
      ('reports', '3'),
      ('report_reasons', <String, Object?>{'spam': 'two'}),
      ('queued_at', 'yesterday'),
      ('due_at', null),
      ('overdue', null),
    ]) {
      test('is null when $field is $value', () {
        expect(
          ModerationItem.tryFrom(<String, Object?>{
            ..._itemJson(),
            field: value,
          }),
          isNull,
        );
      });
    }

    test('is null for anything but an object', () {
      expect(ModerationItem.tryFrom(<Object?>[]), isNull);
      expect(ModerationItem.tryFrom(null), isNull);
    });

    test('equal items compare equal', () {
      expect(
        ModerationItem.tryFrom(_itemJson()),
        ModerationItem.tryFrom(_itemJson()),
      );
      expect(
        ModerationItem.tryFrom(_itemJson()).hashCode,
        ModerationItem.tryFrom(_itemJson()).hashCode,
      );
    });
  });

  group('ModerationQueue.tryFrom', () {
    test('reads the queue and skips an item that does not read', () {
      final queue = ModerationQueue.tryFrom(<String, Object?>{
        'items': <Object?>[
          _itemJson(),
          <String, Object?>{'id': 'broken'},
          <String, Object?>{..._itemJson(), 'id': 'b', 'overdue': false},
        ],
        'more': true,
        'review_hours': 48,
      })!;

      expect(queue.items.map((item) => item.id), <String>['report_abc', 'b']);
      expect(queue.more, isTrue);
      expect(queue.reviewHours, 48);
      expect(queue.overdueCount, 1);
    });

    test('is null when a field is missing', () {
      expect(
        ModerationQueue.tryFrom(<String, Object?>{
          'items': <Object?>[],
          'more': false,
        }),
        isNull,
      );
      expect(ModerationQueue.tryFrom('queue'), isNull);
    });
  });

  group('ModerationLogEntry.tryFrom', () {
    Map<String, Object?> entry() => <String, Object?>{
      'contribution_id': 'abc',
      'kind': 'waiterLine',
      'action': 'edited',
      'from_status': 'approved',
      'to_status': 'approved',
      'at': '2026-12-15T10:00:00Z',
      'note': 'typo',
      'changed': <Object?>['text'],
    };

    test('reads an entry', () {
      final read = ModerationLogEntry.tryFrom(entry())!;

      expect(read.contributionId, 'abc');
      expect(read.action, 'edited');
      expect(read.fromStatus, 'approved');
      expect(read.toStatus, 'approved');
      expect(read.at, DateTime.utc(2026, 12, 15, 10));
      expect(read.note, 'typo');
      expect(read.changed, <String>['text']);
    });

    test('a submission has no status before it and no note', () {
      final read = ModerationLogEntry.tryFrom(<String, Object?>{
        ...entry(),
        'action': 'submitted',
        'from_status': null,
        'note': null,
        'changed': <Object?>[],
      })!;

      expect(read.fromStatus, isNull);
      expect(read.note, isNull);
      expect(read.changed, isEmpty);
    });

    for (final field in <String>['contribution_id', 'to_status', 'at']) {
      test('is null without $field', () {
        expect(
          ModerationLogEntry.tryFrom(<String, Object?>{
            ...entry(),
            field: null,
          }),
          isNull,
        );
      });
    }

    test('is null for a note or status of the wrong type', () {
      expect(
        ModerationLogEntry.tryFrom(<String, Object?>{...entry(), 'note': 1}),
        isNull,
      );
      expect(
        ModerationLogEntry.tryFrom(<String, Object?>{
          ...entry(),
          'from_status': 1,
        }),
        isNull,
      );
      expect(ModerationLogEntry.tryFrom(7), isNull);
    });
  });

  test('ContributionStatus.tryParse reads by name, never by ordinal', () {
    expect(ContributionStatus.tryParse('removed'), ContributionStatus.removed);
    expect(ContributionStatus.tryParse(1), isNull);
  });
}
