import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/models/failures.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/services/menu/menu_repository.dart';
import 'package:ketoclub/services/menu/platform_menu_adapter.dart';
import 'package:ketoclub/services/menu/unread_platform_adapter.dart';

import '../../fakes/fake_clock.dart';
import '../../fakes/fake_menu_cache.dart';
import 'platform_menu_adapter_contract.dart';

const VenueRef _wolt = VenueRef(source: MenuSource.wolt, platformId: 'ember');
const VenueRef _tenbis = VenueRef(
  source: MenuSource.tenbis,
  platformId: '19156',
);
const VenueRef _website = VenueRef(
  source: MenuSource.website,
  platformId: 'https://ember.co.il/',
);

void main() {
  runPlatformMenuAdapterContract(
    'UnreadPlatformAdapter (Wolt)',
    () => const UnreadPlatformAdapter(MenuSource.wolt),
    refItHandles: _wolt,
    refItRejects: _tenbis,
  );

  runPlatformMenuAdapterContract(
    'UnreadPlatformAdapter (10bis)',
    () => const UnreadPlatformAdapter(MenuSource.tenbis),
    refItHandles: _tenbis,
    refItRejects: _website,
  );

  group('UnreadPlatformAdapter (D61)', () {
    for (final ref in [_wolt, _tenbis]) {
      test('answers platformNotRead for a ${ref.source.name} venue, on any '
          'device', () async {
        // Arrange
        final adapter = UnreadPlatformAdapter(ref.source);

        // Act
        final result = await adapter.fetch(ref);

        // Assert
        expect(
          result,
          const MenuFetchFailed(reason: MenuFetchFailureReason.platformNotRead),
        );
      });
    }

    test('names its platform as its source', () {
      // Assert
      expect(
        const UnreadPlatformAdapter(MenuSource.wolt).source,
        MenuSource.wolt,
      );
      expect(
        const UnreadPlatformAdapter(MenuSource.tenbis).source,
        MenuSource.tenbis,
      );
    });

    test('behind the repository, a link with nothing cached opens the '
        'not-read page', () async {
      // Arrange: the repository di.dart builds, over an empty cache.
      final repository = CachedMenuRepository(
        adapters: const <PlatformMenuAdapter>[
          UnreadPlatformAdapter(MenuSource.wolt),
          UnreadPlatformAdapter(MenuSource.tenbis),
        ],
        cache: FakeMenuCache(),
        clock: FakeClock(DateTime.utc(2026, 12, 16)),
      );

      // Act
      final wolt = await repository.load(_wolt);
      final tenbis = await repository.load(_tenbis);

      // Assert
      for (final result in [wolt, tenbis]) {
        expect(
          result,
          const MenuFetchFailed(reason: MenuFetchFailureReason.platformNotRead),
        );
      }
    });
  });
}
