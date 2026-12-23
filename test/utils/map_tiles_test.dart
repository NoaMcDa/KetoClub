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

  group('MapTileSource.fromServer (D63)', () {
    const template = 'https://tiles.example.org/{z}/{x}/{y}.png';

    test("accepts the backend's source, trimmed", () {
      // Act
      final source = MapTileSource.fromServer(
        urlTemplate: ' $template ',
        attribution: ' © Example ',
        userAgentPackageName: 'club.keto.test',
      );

      // Assert
      expect(source, isNotNull);
      expect(source!.urlTemplate, template);
      expect(source.attribution, '© Example');
      expect(source.userAgentPackageName, 'club.keto.test');
    });

    test('accepts a subdomain placeholder', () {
      expect(
        MapTileSource.isUsableServedTemplate(
          'https://{s}.tiles.example.org/{z}/{x}/{y}@2x.png',
        ),
        isTrue,
      );
    });

    for (final bad in <String>[
      '',
      'http://tiles.example.org/{z}/{x}/{y}.png',
      'https://tiles.example.org/{z}/{x}.png',
      'https://tiles.example.org/{x}/{y}.png',
      'https://tiles.example.org/{z}/{y}.png',
      'https:///{z}/{x}/{y}.png',
      'https://user@evil.example/{z}/{x}/{y}.png',
      'https://tiles.example.org/{z}/{x}/{y} .png',
      'javascript:alert(1)//{z}{x}{y}',
      'https://t.example/${'a' * MapTileSource.maxServedTemplateLength}{z}{x}{y}',
    ]) {
      test(
        'refuses the template ${bad.length > 60 ? bad.substring(0, 60) : bad}',
        () {
          expect(MapTileSource.isUsableServedTemplate(bad), isFalse);
          expect(
            MapTileSource.fromServer(urlTemplate: bad, attribution: '© x'),
            isNull,
          );
        },
      );
    }

    test('refuses a source with no credit, or too long a one', () {
      expect(
        MapTileSource.fromServer(urlTemplate: template, attribution: '  '),
        isNull,
      );
      expect(
        MapTileSource.fromServer(
          urlTemplate: template,
          attribution: 'x' * (MapTileSource.maxServedAttributionLength + 1),
        ),
        isNull,
      );
    });
  });
}
