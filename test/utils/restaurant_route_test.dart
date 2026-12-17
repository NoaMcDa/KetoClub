import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/utils/restaurant_route.dart';

void main() {
  group('restaurant route (issue #661)', () {
    for (final ref in <VenueRef>[
      const VenueRef(source: MenuSource.scan, platformId: 'abc123'),
      const VenueRef(
        source: MenuSource.website,
        platformId: 'https://example.com/menu?x=1',
      ),
      const VenueRef(source: MenuSource.scan, platformId: 'מסעדה 100%'),
    ]) {
      test('round-trips ${ref.cacheKey}', () {
        // Act
        final path = restaurantRoutePath(ref);

        // Assert
        expect(path, startsWith(restaurantRoutePrefix));
        expect(
          path.substring(restaurantRoutePrefix.length),
          isNot(contains('?')),
        );
        expect(restaurantRefFromPath(path), ref);
      });
    }

    test('reads an unescaped id with slashes as it is', () {
      // Act
      final ref = restaurantRefFromPath('/restaurant/website/a/b/');

      // Assert
      expect(
        ref,
        const VenueRef(source: MenuSource.website, platformId: 'a/b'),
      );
    });

    for (final path in <String>[
      '/venue/scan/abc',
      '/restaurant/',
      '/restaurant/scan',
      '/restaurant/scan/',
      '/restaurant//abc',
      '/restaurant/nowhere/abc',
      '/restaurant/scan/100%',
      '/restaurant/scan/%E0%A4%A',
    ]) {
      test('answers null for $path', () {
        // Act and assert
        expect(restaurantRefFromPath(path), isNull);
      });
    }
  });
}
