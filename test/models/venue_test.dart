import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/models/venue.dart';

void main() {
  group('MenuSource', () {
    test('tryParse returns the source whose name matches the wire value', () {
      // Arrange
      const wire = 'wolt';

      // Act
      final result = MenuSource.tryParse(wire);

      // Assert
      expect(result, equals(MenuSource.wolt));
    });

    test('tryParse reads the scan source from its wire value', () {
      // Assert: a pasted menu's cache key and route both spell it `scan`.
      expect(MenuSource.tryParse('scan'), MenuSource.scan);
    });

    test('a scan VenueRef round-trips through its JSON form', () {
      // Arrange
      const ref = VenueRef(source: MenuSource.scan, platformId: '0badf00d');

      // Act
      final decoded = VenueRef.tryFrom(ref.toJson());

      // Assert
      expect(decoded, ref);
      expect(ref.cacheKey, 'scan/0badf00d');
    });

    test('tryParse returns null for an unknown string', () {
      // Arrange
      const wire = 'doordash';

      // Act
      final result = MenuSource.tryParse(wire);

      // Assert
      expect(result, isNull);
    });

    test('tryParse returns null for a name differing only in case', () {
      // Arrange
      const wire = 'WOLT';

      // Act
      final result = MenuSource.tryParse(wire);

      // Assert
      expect(result, isNull);
    });
  });

  group('VenueRef', () {
    test('tryFrom returns a VenueRef for a valid map', () {
      // Arrange
      final json = <String, Object?>{'source': 'wolt', 'platformId': 'abc'};

      // Act
      final result = VenueRef.tryFrom(json);

      // Assert
      expect(
        result,
        equals(const VenueRef(source: MenuSource.wolt, platformId: 'abc')),
      );
    });

    test('tryFrom(x.toJson()) round-trips to an equal VenueRef', () {
      // Arrange
      const ref = VenueRef(source: MenuSource.tenbis, platformId: '12345');

      // Act
      final result = VenueRef.tryFrom(ref.toJson());

      // Assert
      expect(result, equals(ref));
    });

    test('tryFrom returns null when source is missing', () {
      // Arrange
      final json = <String, Object?>{'platformId': 'abc'};

      // Act
      final result = VenueRef.tryFrom(json);

      // Assert
      expect(result, isNull);
    });

    test('tryFrom returns null when platformId is missing', () {
      // Arrange
      final json = <String, Object?>{'source': 'wolt'};

      // Act
      final result = VenueRef.tryFrom(json);

      // Assert
      expect(result, isNull);
    });

    test('tryFrom returns null when source is not a String', () {
      // Arrange
      final json = <String, Object?>{'source': 1, 'platformId': 'abc'};

      // Act
      final result = VenueRef.tryFrom(json);

      // Assert
      expect(result, isNull);
    });

    test('tryFrom returns null when platformId is not a String', () {
      // Arrange
      final json = <String, Object?>{'source': 'wolt', 'platformId': 1};

      // Act
      final result = VenueRef.tryFrom(json);

      // Assert
      expect(result, isNull);
    });

    test('tryFrom returns null when source is an unknown platform name', () {
      // Arrange
      final json = <String, Object?>{'source': 'doordash', 'platformId': 'abc'};

      // Act
      final result = VenueRef.tryFrom(json);

      // Assert
      expect(result, isNull);
    });

    test('tryFrom returns null when platformId is empty', () {
      // Arrange
      final json = <String, Object?>{'source': 'wolt', 'platformId': ''};

      // Act
      final result = VenueRef.tryFrom(json);

      // Assert
      expect(result, isNull);
    });

    test('cacheKey combines source name and platformId', () {
      // Arrange
      const ref = VenueRef(source: MenuSource.tabit, platformId: 'site-1');

      // Act
      final result = ref.cacheKey;

      // Assert
      expect(result, equals('tabit/site-1'));
    });

    test('== returns true for two refs with equal fields', () {
      // Arrange: built at run time, so == is exercised rather than const
      // canonicalisation.
      final ids = <String>['v1', 'v1'];
      final a = VenueRef(source: MenuSource.ontopo, platformId: ids[0]);
      final b = VenueRef(source: MenuSource.ontopo, platformId: ids[1]);

      // Act & Assert
      expect(a, equals(b));
      expect(a.hashCode, equals(b.hashCode));
    });

    test('== returns false for refs differing only in platformId', () {
      // Arrange
      const a = VenueRef(source: MenuSource.wolt, platformId: 'v1');
      const b = VenueRef(source: MenuSource.wolt, platformId: 'v2');

      // Act & Assert
      expect(a, isNot(equals(b)));
    });
  });
}
