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

  group('appLinkFor (issue #623)', () {
    const wolt = VenueRef(source: MenuSource.wolt, platformId: 'hamosad');

    test("is the app's own address for the venue, with no city in it", () {
      // Act
      final link = appLinkFor(
        wolt,
        Uri.parse('https://ketoclub.example/venue/wolt/hamosad?x=1#top'),
      );

      // Assert
      expect(link, 'https://ketoclub.example/venue/wolt/hamosad');
      expect(link, isNot(contains('tel-aviv')));
    });

    test('keeps the port, and builds the path from the reference', () {
      expect(
        appLinkFor(
          const VenueRef(source: MenuSource.tenbis, platformId: '38716'),
          Uri.parse('http://localhost:8092/'),
        ),
        'http://localhost:8092/venue/tenbis/38716',
      );
    });

    test('is null where the app has no web address: a phone build', () {
      expect(appLinkFor(wolt, Uri.parse('file:///data/app/')), isNull);
      expect(appLinkFor(wolt, Uri()), isNull);
    });

    test("is the app's own address for a scanned menu the map opened by "
        "its restaurant's place, which any device reads from the store "
        '(issue #738)', () {
      // Act
      final link = appLinkFor(
        const VenueRef(
          source: MenuSource.scan,
          platformId: 'place/osm:node/42',
        ),
        Uri.parse('https://ketoclub.example/map'),
      );

      // Assert: the address `venueRefFromPath` reads back (#737).
      expect(
        link,
        'https://ketoclub.example/venue/scan/place%2Fosm%3Anode%2F42',
      );
    });

    test('is null for a pasted or scanned menu, which only the device '
        'that keeps it can open', () {
      expect(
        appLinkFor(
          const VenueRef(source: MenuSource.scan, platformId: 'ab12'),
          Uri.parse('https://ketoclub.example/'),
        ),
        isNull,
      );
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

    test('a different opener is unequal (issue #623)', () {
      expect(
        const VenueOpenHint(opener: VenueOpener.scan),
        isNot(const VenueOpenHint()),
      );
      expect(
        const VenueOpenHint(opener: VenueOpener.scan).hashCode,
        const VenueOpenHint(opener: VenueOpener.scan).hashCode,
      );
    });

    test('defaults every field to null, and the opener to Explore', () {
      const hint = VenueOpenHint();

      expect(hint.name, isNull);
      expect(hint.city, isNull);
      expect(hint.link, isNull);
      expect(hint.opener, VenueOpener.explore);
    });

    test('toString names every field', () {
      expect(
        const VenueOpenHint(
          name: 'Vitrina',
          city: 'Tel Aviv',
          link: 'wolt.com/x',
          opener: VenueOpener.scan,
        ).toString(),
        'VenueOpenHint(name: Vitrina, city: Tel Aviv, link: wolt.com/x, '
        'opener: scan)',
      );
    });
  });
}
