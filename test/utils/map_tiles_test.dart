import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/utils/map_tiles.dart';

void main() {
  group('MapTileSource.fromDefines (issue #653)', () {
    test('no defines mean OpenStreetMap with its credit', () {
      // Act
      final source = MapTileSource.fromDefines(url: '', attribution: ' ');

      // Assert
      expect(source.urlTemplate, defaultMapTileUrl);
      expect(source.attribution, defaultMapAttribution);
      expect(source.userAgentPackageName, 'club.keto.app');
    });

    test('a tile address and credit are used as given, trimmed', () {
      // Act
      final source = MapTileSource.fromDefines(
        url: ' https://tiles.example.com/{z}/{x}/{y}.png ',
        attribution: ' © Example ',
      );

      // Assert
      expect(source.urlTemplate, 'https://tiles.example.com/{z}/{x}/{y}.png');
      expect(source.attribution, '© Example');
    });

    test('a tile address with no credit is credited to its host', () {
      // Act
      final source = MapTileSource.fromDefines(
        url: 'https://tiles.example.com/{z}/{x}/{y}.png',
        attribution: '',
      );

      // Assert
      expect(source.attribution, 'tiles.example.com');
    });

    test('compares by its fields', () {
      // Arrange
      final a = MapTileSource.fromDefines(url: '', attribution: '');
      final b = MapTileSource.fromDefines(url: '', attribution: '');
      final c = MapTileSource.fromDefines(url: '', attribution: 'x');

      // Act and assert
      expect(a, b);
      expect(a.hashCode, b.hashCode);
      expect(a, isNot(c));
    });
  });
}
