import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/models/scanned_menu.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/state/scanned_pages_registry.dart';

/// A scan-sourced reference with [id].
VenueRef _ref(String id) => VenueRef(source: MenuSource.scan, platformId: id);

/// A one-page scan whose bytes differ by [seed].
ScannedMenu _scan(int seed) => ScannedMenu(
  pages: <ScannedPage>[
    ScannedPage(
      mimeType: ScannedPage.jpeg,
      bytes: Uint8List.fromList(<int>[seed]),
    ),
  ],
);

void main() {
  group('ScannedPagesRegistry', () {
    test('holds nothing to begin with', () {
      // Assert
      expect(ScannedPagesRegistry().get(_ref('a')), isNull);
    });

    test('returns the pages put for a reference', () {
      // Arrange
      final registry = ScannedPagesRegistry()..put(_ref('a'), _scan(1));

      // Assert
      expect(registry.get(_ref('a')), _scan(1));
      expect(registry.get(_ref('b')), isNull);
    });

    test('a second put for the same reference replaces the first', () {
      // Arrange
      final registry = ScannedPagesRegistry()
        ..put(_ref('a'), _scan(1))
        ..put(_ref('a'), _scan(2));

      // Assert
      expect(registry.get(_ref('a')), _scan(2));
    });

    test('remove forgets the pages, and tolerates an unknown ref', () {
      // Arrange and act
      final registry = ScannedPagesRegistry()
        ..put(_ref('a'), _scan(1))
        ..remove(_ref('a'))
        ..remove(_ref('never-put'));

      // Assert
      expect(registry.get(_ref('a')), isNull);
    });

    test('keeps the too-small pages with the scan, and forgets them with '
        'it (#565)', () {
      // Arrange
      final registry = ScannedPagesRegistry(capacity: 1)
        ..put(_ref('a'), _scan(1), tooSmallPages: const <int>[2]);

      // Assert
      expect(registry.tooSmallPages(_ref('a')), <int>[2]);
      expect(registry.tooSmallPages(_ref('b')), isEmpty);

      // Act: a new put with none replaces them.
      registry.put(_ref('a'), _scan(2));
      expect(registry.tooSmallPages(_ref('a')), isEmpty);

      // Act: removal and eviction forget them.
      registry
        ..put(_ref('a'), _scan(1), tooSmallPages: const <int>[1])
        ..remove(_ref('a'));
      expect(registry.tooSmallPages(_ref('a')), isEmpty);
      registry
        ..put(_ref('a'), _scan(1), tooSmallPages: const <int>[1])
        ..put(_ref('b'), _scan(2));
      expect(registry.tooSmallPages(_ref('a')), isEmpty);
    });

    test("a better reading drops the first reading's too-small and unread "
        'pages, under either reference (#565, #568)', () {
      // Arrange
      final registry = ScannedPagesRegistry()
        ..put(
          _ref('a'),
          _scan(1),
          tooSmallPages: const <int>[1],
          unreadPages: const <int>[2],
        )
        ..put(_ref('c'), _scan(3), tooSmallPages: const <int>[1])
        // Act: the better reading has another reference.
        ..move(_ref('a'), _ref('b'));

      // Assert: the pages moved; the notices did not.
      expect(registry.get(_ref('b')), _scan(1));
      for (final ref in [_ref('a'), _ref('b')]) {
        expect(registry.tooSmallPages(ref), isEmpty);
        expect(registry.unreadPages(ref), isEmpty);
      }

      // Act: a better reading with the same reference.
      registry.move(_ref('c'), _ref('c'));

      // Assert
      expect(registry.get(_ref('c')), _scan(3));
      expect(registry.tooSmallPages(_ref('c')), isEmpty);
    });

    test('keeps the unread pages with the scan, and forgets them with it '
        '(#565)', () {
      // Arrange
      final registry = ScannedPagesRegistry()
        ..put(_ref('a'), _scan(1), unreadPages: const <int>[3]);

      // Assert
      expect(registry.unreadPages(_ref('a')), <int>[3]);
      expect(registry.tooSmallPages(_ref('a')), isEmpty);

      // Act
      registry.remove(_ref('a'));
      expect(registry.unreadPages(_ref('a')), isEmpty);
      registry
        ..put(_ref('a'), _scan(1), unreadPages: const <int>[3])
        ..put(_ref('a'), _scan(1));
      expect(registry.unreadPages(_ref('a')), isEmpty);
    });

    test('evicts the oldest scan beyond its capacity', () {
      // Arrange: a then b, then a again.
      final registry = ScannedPagesRegistry(capacity: 2)
        ..put(_ref('a'), _scan(1))
        ..put(_ref('b'), _scan(2))
        // Re-putting a makes b the oldest.
        ..put(_ref('a'), _scan(3))
        // Act: one more than the capacity.
        ..put(_ref('c'), _scan(4));

      // Assert
      expect(registry.get(_ref('b')), isNull);
      expect(registry.get(_ref('a')), _scan(3));
      expect(registry.get(_ref('c')), _scan(4));
    });
  });
  group('ScannedPagesRegistry improvements (issue #568)', () {
    final since = DateTime.utc(2026, 12, 7, 12);
    PendingImprovement job(String id) =>
        PendingImprovement(id: id, since: since);

    test('keeps, replaces and forgets a pending improvement', () {
      // Arrange
      final registry = ScannedPagesRegistry()
        ..putImprovement(_ref('a'), job('j1'));

      // Assert
      expect(registry.improvementFor(_ref('a')), job('j1'));
      expect(registry.improvementFor(_ref('b')), isNull);

      // Act
      registry.putImprovement(_ref('a'), job('j2'));

      // Assert
      expect(registry.improvementFor(_ref('a')), job('j2'));

      // Act
      registry.removeImprovement(_ref('a'));

      // Assert
      expect(registry.improvementFor(_ref('a')), isNull);
    });

    test('evicts the oldest improvement beyond its capacity', () {
      // Arrange and act
      final registry = ScannedPagesRegistry(capacity: 1)
        ..putImprovement(_ref('a'), job('j1'))
        ..putImprovement(_ref('b'), job('j2'));

      // Assert
      expect(registry.improvementFor(_ref('a')), isNull);
      expect(registry.improvementFor(_ref('b')), job('j2'));
    });

    test('move carries the pages to the new reference', () {
      // Arrange
      final registry = ScannedPagesRegistry()
        ..put(_ref('a'), _scan(1))
        ..putImprovement(_ref('a'), job('j1'));

      expect(registry.get(_ref('b')), isNull);
      // Act
      registry.move(_ref('a'), _ref('b'));

      // Assert
      expect(registry.get(_ref('a')), isNull);
      expect(registry.get(_ref('b')), _scan(1));
      expect(registry.improvementFor(_ref('a')), isNull);
    });

    test('move to the same reference keeps the pages', () {
      // Arrange
      final registry = ScannedPagesRegistry()
        ..put(_ref('a'), _scan(1))
        ..putImprovement(_ref('a'), job('j1'));

      expect(registry.get(_ref('b')), isNull);
      // Act
      registry.move(_ref('a'), _ref('a'));

      // Assert
      expect(registry.get(_ref('a')), _scan(1));
      expect(registry.improvementFor(_ref('a')), isNull);
    });

    test('move with no pages kept puts none', () {
      // Arrange
      final registry = ScannedPagesRegistry();

      expect(registry.get(_ref('b')), isNull);
      // Act
      registry.move(_ref('a'), _ref('b'));

      // Assert
      expect(registry.get(_ref('b')), isNull);
    });

    test('a pending improvement is equal by value', () {
      expect(job('j1'), job('j1'));
      expect(job('j1').hashCode, job('j1').hashCode);
      expect(job('j1'), isNot(job('j2')));
      expect(job('j1').toString(), 'PendingImprovement(j1)');
    });
  });
}
