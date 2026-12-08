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

  group('VenueOpenHint', () {
    test('equal fields are equal, with equal hash codes', () {
      const a = VenueOpenHint(name: 'Vitrina', city: 'Tel Aviv');
      const b = VenueOpenHint(name: 'Vitrina', city: 'Tel Aviv');

      expect(a, b);
      expect(a.hashCode, b.hashCode);
    });

    test('a different name, city or link is unequal', () {
      const a = VenueOpenHint(name: 'Vitrina', city: 'Tel Aviv');

      expect(a, isNot(const VenueOpenHint(name: 'Other', city: 'Tel Aviv')));
      expect(a, isNot(const VenueOpenHint(name: 'Vitrina')));
      expect(
        a,
        isNot(
          const VenueOpenHint(
            name: 'Vitrina',
            city: 'Tel Aviv',
            link: 'https://wolt.com/he/isr/tel-aviv/restaurant/vitrina',
          ),
        ),
      );
    });

    test('defaults every field to null', () {
      const hint = VenueOpenHint();

      expect(hint.name, isNull);
      expect(hint.city, isNull);
      expect(hint.link, isNull);
    });

    test('toString names every field', () {
      expect(
        const VenueOpenHint(
          name: 'Vitrina',
          city: 'Tel Aviv',
          link: 'wolt.com/x',
        ).toString(),
        'VenueOpenHint(name: Vitrina, city: Tel Aviv, link: wolt.com/x)',
      );
    });
  });
}
