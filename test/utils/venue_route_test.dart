import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/utils/venue_route.dart';

void main() {
  group('venueRoutePath', () {
    test('names the source and the encoded platform id', () {
      // Arrange
      const ref = VenueRef(
        source: MenuSource.website,
        platformId: 'https://example.com/menu',
      );

      // Act
      final path = venueRoutePath(ref);

      // Assert
      expect(path, '/venue/website/https%3A%2F%2Fexample.com%2Fmenu');
    });
  });

  group('unnamedVenueName (#695)', () {
    test('turns a Wolt slug into words, never the raw slug', () {
      expect(
        unnamedVenueName(
          const VenueRef(
            source: MenuSource.wolt,
            platformId: 'bon-bon-hertzliya',
          ),
        ),
        'Bon Bon Hertzliya',
      );
    });

    test('skips empty words and keeps digits', () {
      expect(
        unnamedVenueName(
          const VenueRef(source: MenuSource.wolt, platformId: 'cafe--2-'),
        ),
        'Cafe 2',
      );
    });

    test('keeps a slug of hyphens only as it is', () {
      expect(
        unnamedVenueName(
          const VenueRef(source: MenuSource.wolt, platformId: '--'),
        ),
        '--',
      );
    });

    test('leaves a 10bis id unchanged', () {
      expect(
        unnamedVenueName(
          const VenueRef(source: MenuSource.tenbis, platformId: '12345'),
        ),
        '12345',
      );
    });
  });

  group('VenueOpenHint', () {
    test('equal fields are equal, with equal hash codes', () {
      const a = VenueOpenHint(name: 'Vitrina', city: 'Tel Aviv');
      const b = VenueOpenHint(name: 'Vitrina', city: 'Tel Aviv');

      expect(a, b);
      expect(a.hashCode, b.hashCode);
    });

    test('a different name or city is unequal', () {
      const a = VenueOpenHint(name: 'Vitrina', city: 'Tel Aviv');

      expect(a, isNot(const VenueOpenHint(name: 'Other', city: 'Tel Aviv')));
      expect(a, isNot(const VenueOpenHint(name: 'Vitrina')));
    });

    test('defaults both fields to null', () {
      const hint = VenueOpenHint();

      expect(hint.name, isNull);
      expect(hint.city, isNull);
    });

    test('toString names both fields', () {
      expect(
        const VenueOpenHint(name: 'Vitrina', city: 'Tel Aviv').toString(),
        'VenueOpenHint(name: Vitrina, city: Tel Aviv)',
      );
    });
  });
}
