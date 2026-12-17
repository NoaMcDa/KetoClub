import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/utils/geo.dart';

void main() {
  group('distanceKm', () {
    test('is about 54 km from Tel Aviv to Jerusalem', () {
      // Arrange: Tel Aviv City Hall and Jerusalem's Old City (Jaffa Gate).
      const telAvivLat = 32.0809;
      const telAvivLon = 34.7806;
      const jerusalemLat = 31.7767;
      const jerusalemLon = 35.2345;

      // Act
      final km = distanceKm(telAvivLat, telAvivLon, jerusalemLat, jerusalemLon);

      // Assert
      expect(km, closeTo(54, 1));
    });

    test('is zero between a point and itself', () {
      // Act
      final km = distanceKm(32.08, 34.78, 32.08, 34.78);

      // Assert
      expect(km, equals(0));
    });

    test('is symmetric', () {
      // Act
      final there = distanceKm(32.08, 34.78, 31.77, 35.23);
      final back = distanceKm(31.77, 35.23, 32.08, 34.78);

      // Assert
      expect(there, closeTo(back, 1e-9));
    });

    test('is about 111 km for one degree of latitude', () {
      // Act
      final km = distanceKm(0, 0, 1, 0);

      // Assert
      expect(km, closeTo(111.2, 0.1));
    });
  });

  group('walkingMinutes', () {
    test('is 12 minutes for one kilometre at 5 km/h', () {
      // Act & Assert
      expect(walkingMinutes(1), equals(12));
    });

    test('rounds a short walk up to one minute, never zero', () {
      // Act & Assert
      expect(walkingMinutes(0.01), equals(1));
    });

    test('is zero for no distance or a negative one', () {
      // Act & Assert
      expect(walkingMinutes(0), equals(0));
      expect(walkingMinutes(-3), equals(0));
    });
  });

  group('formatDistance', () {
    /// Each row: kilometres in, then the expected unit and value in en.
    final table = <(double, DistanceUnit, String)>[
      (0.05, DistanceUnit.metres, '50'),
      (0.35, DistanceUnit.metres, '350'),
      (0.354, DistanceUnit.metres, '350'),
      (0.0004, DistanceUnit.metres, '10'),
      (0.9996, DistanceUnit.kilometres, '1.0'),
      (1.0, DistanceUnit.kilometres, '1.0'),
      (1.25, DistanceUnit.kilometres, '1.3'),
      (12.4, DistanceUnit.kilometres, '12.4'),
      (1234.5, DistanceUnit.kilometres, '1,234.5'),
      (-3, DistanceUnit.metres, '10'),
      (double.nan, DistanceUnit.metres, '10'),
    ];

    for (final (km, unit, value) in table) {
      test('reads $km km as $value ($unit)', () {
        // Act
        final label = formatDistance(km, locale: 'en');

        // Assert
        expect(label.unit, unit);
        expect(label.value, value);
      });
    }

    test('uses the locale decimal separator', () {
      // Act
      final label = formatDistance(12.4, locale: 'de');

      // Assert
      expect(label.value, '12,4');
    });
  });
}
