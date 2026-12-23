import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/utils/mercator.dart';

void main() {
  group('mercator', () {
    test('the Equator is the middle and the map ends near 85 degrees', () {
      // Act and assert
      expect(mercatorY(0), closeTo(0, 1e-9));
      expect(mercatorY(85.0511287798), closeTo(0.5, 1e-9));
      expect(mercatorY(-85.0511287798), closeTo(-0.5, 1e-9));
    });

    test('a latitude comes back from its place on the map', () {
      // Act and assert
      for (final latitude in <double>[-60, 0, 29.5, 32.08, 33.3]) {
        expect(mercatorLatitude(mercatorY(latitude)), closeTo(latitude, 1e-9));
      }
    });

    test('a distance doubles with each zoom', () {
      // Act
      final wide = mercatorDistance(32, 34, 32, 35, zoom: 10);
      final close = mercatorDistance(32, 34, 32, 35, zoom: 11);

      // Assert: one degree is a 360th of 256 * 2^10 pixels.
      expect(wide, closeTo(256 * 1024 / 360, 1e-6));
      expect(close, closeTo(wide * 2, 1e-6));
    });

    test('a step north is longer than the same step east, at this '
        'latitude', () {
      // Act and assert
      expect(
        mercatorDistance(32, 34, 33, 34, zoom: 10),
        greaterThan(mercatorDistance(32, 34, 32, 35, zoom: 10)),
      );
    });
  });
}
