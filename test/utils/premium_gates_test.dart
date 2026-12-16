import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/utils/map_filters.dart';
import 'package:ketoclub/utils/premium_gates.dart';

/// A build that sells Premium, for a person without it.
const PremiumAccess _free = PremiumAccess(sellsPremium: true, premium: false);

/// A build that sells Premium, for a person with it.
const PremiumAccess _premium = PremiumAccess(sellsPremium: true, premium: true);

/// Every access in which nothing is gated: no Premium sold (every build
/// until the owner turns it on), or Premium active.
const List<PremiumAccess> _neverLimited = <PremiumAccess>[
  PremiumAccess.unlimited,
  PremiumAccess(sellsPremium: false, premium: true),
  _premium,
];

void main() {
  group('PremiumFeature (issue #664)', () {
    test('is exactly the three features the owner named', () {
      // Pinned, so a new gate is a deliberate change: scans and the
      // community are never Premium (#649) and have no member here.
      expect(PremiumFeature.values, <PremiumFeature>[
        PremiumFeature.syncedHistory,
        PremiumFeature.offlineUse,
        PremiumFeature.advancedFilters,
      ]);
    });

    test('the advanced map filters are as-is and the source; score and '
        'distance stay free', () {
      expect(premiumMapFilters, <MapFilterKind>{
        MapFilterKind.orderAsIs,
        MapFilterKind.source,
      });
      expect(PremiumGates.isPremiumFilter(MapFilterKind.minScore), isFalse);
      expect(PremiumGates.isPremiumFilter(MapFilterKind.radius), isFalse);
      expect(PremiumGates.isPremiumFilter(MapFilterKind.orderAsIs), isTrue);
      expect(PremiumGates.isPremiumFilter(MapFilterKind.source), isTrue);
    });
  });

  group('PremiumAccess', () {
    test('is limited only when Premium is sold and not active', () {
      expect(_free.limited, isTrue);
      for (final access in _neverLimited) {
        expect(access.limited, isFalse, reason: '$access');
      }
    });

    test('is equal by value', () {
      expect(const PremiumAccess(sellsPremium: true, premium: false), _free);
      expect(_free.hashCode, _free.hashCode);
      expect(_free, isNot(_premium));
      expect(_free.toString(), contains('sells: true'));
    });
  });

  group('PremiumGates.locksMapFilters', () {
    const none = MapFilters.none;

    test('locks turning on an advanced filter on the free plan', () {
      expect(
        PremiumGates.locksMapFilters(
          _free,
          from: none,
          to: none.copyWith(orderAsIsOnly: true),
        ),
        isTrue,
      );
      expect(
        PremiumGates.locksMapFilters(
          _free,
          from: none,
          to: none.copyWith(source: MenuSource.website),
        ),
        isTrue,
      );
    });

    test('locks changing an advanced filter already on (a lapsed plan)', () {
      const from = MapFilters(source: MenuSource.scan);

      expect(
        PremiumGates.locksMapFilters(
          _free,
          from: from,
          to: from.copyWith(source: MenuSource.website),
        ),
        isTrue,
      );
    });

    test('never locks turning an advanced filter off', () {
      const from = MapFilters(orderAsIsOnly: true, source: MenuSource.scan);

      expect(
        PremiumGates.locksMapFilters(
          _free,
          from: from,
          to: from.copyWith(orderAsIsOnly: false).withoutSource(),
        ),
        isFalse,
      );
      expect(
        PremiumGates.locksMapFilters(_free, from: from, to: none),
        isFalse,
      );
    });

    test('never locks a free filter, nor one already on and unchanged', () {
      const from = MapFilters(source: MenuSource.scan);

      expect(
        PremiumGates.locksMapFilters(
          _free,
          from: from,
          to: from.copyWith(minScore: 7, radiusKm: 2),
        ),
        isFalse,
      );
    });

    test('locks nothing when nothing is sold or Premium is active', () {
      const to = MapFilters(orderAsIsOnly: true, source: MenuSource.website);

      for (final access in _neverLimited) {
        expect(
          PremiumGates.locksMapFilters(access, from: none, to: to),
          isFalse,
          reason: '$access',
        );
      }
    });
  });

  group('PremiumGates.locksKeepingMenu', () {
    test('locks starting to keep a menu on the free plan', () {
      expect(PremiumGates.locksKeepingMenu(_free, kept: false), isTrue);
    });

    test('never locks letting a kept menu go', () {
      expect(PremiumGates.locksKeepingMenu(_free, kept: true), isFalse);
    });

    test('locks nothing when nothing is sold or Premium is active', () {
      for (final access in _neverLimited) {
        expect(
          PremiumGates.locksKeepingMenu(access, kept: false),
          isFalse,
          reason: '$access',
        );
      }
    });
  });

  group('PremiumGates.locksSync', () {
    test('locks sync on the free plan only', () {
      expect(PremiumGates.locksSync(_free), isTrue);
      for (final access in _neverLimited) {
        expect(PremiumGates.locksSync(access), isFalse, reason: '$access');
      }
    });
  });
}
