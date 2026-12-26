import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/services/venue/venue_ref_resolver.dart';

/// One accepted-input case: [input] must resolve to [expected].
class _Accepted {
  const new(this.description, this.input, this.expected);

  final String description;
  final String input;
  final VenueRef expected;
}

/// One rejected-input case: [input] must resolve to null.
class _Rejected {
  const new(this.description, this.input);

  final String description;
  final String input;
}

const _accepted = <_Accepted>[
  _Accepted(
    'a full Wolt venue URL',
    'https://wolt.com/en/isr/tel-aviv/restaurant/vitrina-lilinblum',
    VenueRef(source: MenuSource.wolt, platformId: 'vitrina-lilinblum'),
  ),
  _Accepted(
    'a Wolt venue URL with a different locale segment',
    'https://wolt.com/he/isr/tel-aviv/restaurant/vitrina-lilinblum',
    VenueRef(source: MenuSource.wolt, platformId: 'vitrina-lilinblum'),
  ),
  _Accepted(
    'a Wolt venue URL with a query string',
    'https://wolt.com/en/isr/tel-aviv/restaurant/vitrina-lilinblum?utm=x',
    VenueRef(source: MenuSource.wolt, platformId: 'vitrina-lilinblum'),
  ),
  _Accepted(
    'a Wolt venue URL with a fragment',
    'https://wolt.com/en/isr/tel-aviv/restaurant/vitrina-lilinblum#menu',
    VenueRef(source: MenuSource.wolt, platformId: 'vitrina-lilinblum'),
  ),
  _Accepted(
    'a scheme-less Wolt venue URL',
    'wolt.com/en/isr/tel-aviv/restaurant/vitrina-lilinblum',
    VenueRef(source: MenuSource.wolt, platformId: 'vitrina-lilinblum'),
  ),
  _Accepted(
    'a Wolt venue URL on a subdomain',
    'https://www.wolt.com/en/isr/tel-aviv/restaurant/vitrina-lilinblum',
    VenueRef(source: MenuSource.wolt, platformId: 'vitrina-lilinblum'),
  ),
  _Accepted(
    'a bare Wolt slug',
    'vitrina-lilinblum',
    VenueRef(source: MenuSource.wolt, platformId: 'vitrina-lilinblum'),
  ),
  _Accepted(
    'a bare Wolt slug with surrounding whitespace',
    '  vitrina-lilinblum  ',
    VenueRef(source: MenuSource.wolt, platformId: 'vitrina-lilinblum'),
  ),
  _Accepted(
    'a bare 10bis restaurant id',
    '123456',
    VenueRef(source: MenuSource.tenbis, platformId: '123456'),
  ),
  _Accepted(
    'a 10bis restaurant URL with www and mixed-case segments',
    'https://www.10bis.co.il/Restaurants/Menu/123456',
    VenueRef(source: MenuSource.tenbis, platformId: '123456'),
  ),
  _Accepted(
    'a 10bis restaurant URL with menu/delivery/slug segments after the id',
    'https://10bis.co.il/next/restaurants/menu/delivery/123456/pizza-hut',
    VenueRef(source: MenuSource.tenbis, platformId: '123456'),
  ),
  _Accepted(
    'a scheme-less 10bis restaurant URL',
    '10bis.co.il/Restaurants/123456',
    VenueRef(source: MenuSource.tenbis, platformId: '123456'),
  ),
  _Accepted(
    'a 10bis restaurant URL with a query string',
    'https://www.10bis.co.il/Restaurants/Menu/123456?utm=x',
    VenueRef(source: MenuSource.tenbis, platformId: '123456'),
  ),
  _Accepted(
    'a 10bis restaurant URL with a trailing slash',
    'https://www.10bis.co.il/Restaurants/Menu/123456/',
    VenueRef(source: MenuSource.tenbis, platformId: '123456'),
  ),
  // Issue #181 (D19): any other http(s) URL is a restaurant's own site.
  _Accepted(
    'a restaurant homepage URL, as a website',
    'https://cafe-noir.co.il/',
    VenueRef(source: MenuSource.website, platformId: 'https://cafe-noir.co.il'),
  ),
  _Accepted(
    'a URL on an unrelated host, as a website with its path kept',
    'https://example.com/restaurant/vitrina-lilinblum',
    VenueRef(
      source: MenuSource.website,
      platformId: 'https://example.com/restaurant/vitrina-lilinblum',
    ),
  ),
  _Accepted(
    'a website URL with upper case, a fragment and a query, normalised',
    'HTTPS://Cafe-Noir.CO.IL/Menu/?lang=he#dinner',
    VenueRef(
      source: MenuSource.website,
      platformId: 'https://cafe-noir.co.il/Menu?lang=he',
    ),
  ),
  _Accepted(
    'a scheme-less website URL with a path',
    'cafe-noir.co.il/menu',
    VenueRef(
      source: MenuSource.website,
      platformId: 'https://cafe-noir.co.il/menu',
    ),
  ),
  _Accepted(
    'a plain http website keeps its scheme',
    'http://cafe-noir.co.il/menu',
    VenueRef(
      source: MenuSource.website,
      platformId: 'http://cafe-noir.co.il/menu',
    ),
  ),
  _Accepted(
    'a bare domain, read as https (#283)',
    'www.mycafe.co.il',
    VenueRef(
      source: MenuSource.website,
      platformId: 'https://www.mycafe.co.il',
    ),
  ),
  _Accepted(
    'a bare hyphenated domain (#283)',
    'my-cafe.co.il',
    VenueRef(source: MenuSource.website, platformId: 'https://my-cafe.co.il'),
  ),
  _Accepted(
    'a Wolt /venue/ link (#283)',
    'https://wolt.com/he/isr/tel-aviv/venue/vitrina-lilinblum',
    VenueRef(source: MenuSource.wolt, platformId: 'vitrina-lilinblum'),
  ),
  _Accepted(
    "a lookalike wolt host, which is someone else's website",
    'https://wolt.com.evil.com/en/isr/tel-aviv/restaurant/vitrina-lilinblum',
    VenueRef(
      source: MenuSource.website,
      platformId:
          'https://wolt.com.evil.com/en/isr/tel-aviv/restaurant/'
          'vitrina-lilinblum',
    ),
  ),
  _Accepted(
    "a lookalike 10bis host, which is someone else's website",
    'https://10bis.co.il.evil.com/Restaurants/Menu/123456',
    VenueRef(
      source: MenuSource.website,
      platformId: 'https://10bis.co.il.evil.com/Restaurants/Menu/123456',
    ),
  ),
];

const _rejected = <_Rejected>[
  _Rejected('empty input', ''),
  _Rejected('whitespace-only input', '   '),
  _Rejected('an ftp URL', 'ftp://cafe-noir.co.il/menu.pdf'),
  _Rejected('a URL whose host has no dot', 'http://localhost/menu'),
  _Rejected('a URL carrying user info', 'https://me:pw@cafe-noir.co.il/'),
  _Rejected('a loopback IP address', 'http://127.0.0.1/menu'),
  _Rejected('a private IP address', 'http://192.168.1.1/menu'),
  _Rejected('a scheme-less private IP address', '10.0.0.8/menu'),
  _Rejected('a .local name', 'http://printer.local/menu'),
  // The website fetcher refuses every port but 80 and 443 (#283).
  _Rejected('a non-default port', 'http://cafe-noir.co.il:8080/menu'),
  _Rejected('a mailto link', 'mailto:owner@cafe-noir.co.il'),
  // Issue #169: a bare English word without a hyphen used to resolve as
  // a Wolt slug and be offered "Show the keto menu"; it now reads as
  // unrecognised so the user has to paste a real link or a hyphenated
  // slug.
  _Rejected('a bare English word (no hyphen)', 'pizza'),
  _Rejected('a bare Hebrew-looking word (no hyphen)', 'vitrina'),
  _Rejected('a two-character bare token', 'ab'),
];

void main() {
  group('VenueRefResolver', () {
    for (final case_ in _accepted) {
      test('resolve accepts ${case_.description}', () {
        // Act
        final result = VenueRefResolver.resolve(case_.input);

        // Assert
        expect(result, equals(case_.expected));
      });
    }

    for (final case_ in _rejected) {
      test('resolve rejects ${case_.description}', () {
        // Act
        final result = VenueRefResolver.resolve(case_.input);

        // Assert
        expect(result, isNull);
      });
    }

    test('resolve treats digits-only input as a 10bis id, never a slug', () {
      // Act
      final result = VenueRefResolver.resolve('000123');

      // Assert
      expect(
        result,
        equals(const VenueRef(source: MenuSource.tenbis, platformId: '000123')),
      );
    });
  });

  group('VenueRefResolver.platformUrl (issue #53)', () {
    test('returns the Wolt venue page for a Wolt ref', () {
      // Arrange
      const ref = VenueRef(
        source: MenuSource.wolt,
        platformId: 'vitrina-lilinblum',
      );

      // Act
      final url = VenueRefResolver.platformUrl(ref);

      // Assert
      expect(
        url,
        equals(
          Uri.parse(
            'https://wolt.com/en/isr/tel-aviv/restaurant/vitrina-lilinblum',
          ),
        ),
      );
    });

    test('returns the 10bis venue page for a 10bis ref', () {
      // Arrange
      const ref = VenueRef(source: MenuSource.tenbis, platformId: '123456');

      // Act
      final url = VenueRefResolver.platformUrl(ref);

      // Assert
      expect(
        url,
        equals(
          Uri.parse(
            'https://www.10bis.co.il/next/restaurants/menu/delivery/123456',
          ),
        ),
      );
    });

    test("returns a website ref's own URL, which round-trips", () {
      // Arrange
      final ref = VenueRefResolver.resolve(
        'https://cafe-noir.co.il/%D7%AA%D7%A4%D7%A8%D7%99%D7%98?x=1',
      );

      // Act
      final url = VenueRefResolver.platformUrl(ref!);

      // Assert
      expect(ref.source, MenuSource.website);
      expect(url.toString(), ref.platformId);
      expect(VenueRefResolver.resolve(url.toString()), equals(ref));
    });

    test('returns null for a website menu the map opened by its place, '
        'which is no page (issue #722)', () {
      // Arrange
      const ref = VenueRef(
        source: MenuSource.website,
        platformId: 'place/overture:0b5e1c',
      );

      // Act
      final url = VenueRefResolver.platformUrl(ref);

      // Assert
      expect(url, isNull);
    });

    test('returns null for Tabit, Ontopo and a scan, which have no known '
        'URL form', () {
      for (final source in [
        MenuSource.tabit,
        MenuSource.ontopo,
        MenuSource.scan,
      ]) {
        // Act
        final url = VenueRefResolver.platformUrl(
          VenueRef(source: source, platformId: 'anything'),
        );

        // Assert
        expect(url, isNull);
      }
    });

    test('round-trips through resolve for a Wolt ref: platformUrl then '
        'resolve gives back an equal ref', () {
      // Arrange
      const ref = VenueRef(
        source: MenuSource.wolt,
        platformId: 'vitrina-lilinblum',
      );

      // Act
      final url = VenueRefResolver.platformUrl(ref);
      final roundTripped = VenueRefResolver.resolve(url!.toString());

      // Assert
      expect(roundTripped, equals(ref));
    });

    test('round-trips through resolve for a 10bis ref: platformUrl then '
        'resolve gives back an equal ref', () {
      // Arrange
      const ref = VenueRef(source: MenuSource.tenbis, platformId: '123456');

      // Act
      final url = VenueRefResolver.platformUrl(ref);
      final roundTripped = VenueRefResolver.resolve(url!.toString());

      // Assert
      expect(roundTripped, equals(ref));
    });
  });

  group('VenueRefResolver.websiteHost (D19)', () {
    test('is the host of a website ref', () {
      const ref = VenueRef(
        source: MenuSource.website,
        platformId: 'https://cafe-noir.co.il/menu',
      );
      expect(VenueRefResolver.websiteHost(ref), 'cafe-noir.co.il');
    });

    test('is null for any other source, or an id with no host', () {
      expect(
        VenueRefResolver.websiteHost(
          const VenueRef(source: MenuSource.wolt, platformId: 'a-b'),
        ),
        isNull,
      );
      expect(
        VenueRefResolver.websiteHost(
          const VenueRef(source: MenuSource.website, platformId: 'nothing'),
        ),
        isNull,
      );
    });
  });

  group('VenueRefResolver.nameFromLink (issue #606)', () {
    test("reads a Wolt slug's words, each capitalised", () {
      for (final (slug, name) in [
        ('some-venue', 'Some Venue'),
        ('mezcal-tlv-2', 'Mezcal Tlv 2'),
        ('hamosad', 'Hamosad'),
        ('-a--b-', 'A B'),
      ]) {
        expect(
          VenueRefResolver.nameFromLink(
            VenueRef(source: MenuSource.wolt, platformId: slug),
          ),
          name,
          reason: slug,
        );
      }
    });

    test('is null for a Wolt slug with no word', () {
      expect(
        VenueRefResolver.nameFromLink(
          const VenueRef(source: MenuSource.wolt, platformId: '---'),
        ),
        isNull,
      );
    });

    test("is a website's host", () {
      expect(
        VenueRefResolver.nameFromLink(
          const VenueRef(
            source: MenuSource.website,
            platformId: 'https://cafe-noir.co.il/menu',
          ),
        ),
        'cafe-noir.co.il',
      );
    });

    test('is null where the link names nothing: a 10bis number, a scan', () {
      for (final ref in const [
        VenueRef(source: MenuSource.tenbis, platformId: '38716'),
        VenueRef(source: MenuSource.tabit, platformId: 'abc'),
        VenueRef(source: MenuSource.ontopo, platformId: 'abc'),
        VenueRef(source: MenuSource.scan, platformId: '0badf00d'),
        VenueRef(
          source: MenuSource.wolt,
          platformId: VenueRefResolver.unnamedVenueId,
        ),
      ]) {
        expect(VenueRefResolver.nameFromLink(ref), isNull, reason: '$ref');
      }
    });
  });

  group('VenueRefResolver.parseUrl (issue #182)', () {
    test('reads a scheme-qualified URL', () {
      expect(
        VenueRefResolver.parseUrl('https://cafe.co.il/menu')?.host,
        'cafe.co.il',
      );
    });

    test('reads a scheme-less domain and path as https', () {
      expect(VenueRefResolver.parseUrl('cafe.co.il/menu')?.scheme, 'https');
    });

    test('trims surrounding whitespace', () {
      expect(
        VenueRefResolver.parseUrl('  https://cafe.co.il/menu\n')?.host,
        'cafe.co.il',
      );
    });

    test('is null for a bare token, plain text and blank input', () {
      for (final input in <String>['', '   ', 'vitrina-lilinblum', '123456']) {
        expect(VenueRefResolver.parseUrl(input), isNull, reason: input);
      }
      expect(VenueRefResolver.parseUrl('Table 12'), isNull);
    });
  });

  group('VenueRefResolver.normaliseWebsiteUrl (D19)', () {
    test('rejects a host that starts or ends with a dot', () {
      expect(
        VenueRefResolver.normaliseWebsiteUrl(Uri.parse('https://.co.il/')),
        isNull,
      );
      expect(
        VenueRefResolver.normaliseWebsiteUrl(Uri.parse('https://cafe.il./')),
        isNull,
      );
    });

    test('the same page pasted twice normalises the same', () {
      expect(
        VenueRefResolver.normaliseWebsiteUrl(
          Uri.parse('https://cafe.co.il:443/menu/'),
        ),
        VenueRefResolver.normaliseWebsiteUrl(
          Uri.parse('https://CAFE.co.il/menu#top'),
        ),
      );
    });
  });

  group('VenueRefResolver: a host in Hebrew letters (R5 T8)', () {
    test('is stored in its ASCII form and shown in its letters', () {
      final ref = VenueRefResolver.resolve('https://קפה.co.il/תפריט/');
      expect(ref, isNotNull);
      expect(
        ref!.platformId,
        'https://xn--8db5ai.co.il/%D7%AA%D7%A4%D7%A8%D7%99%D7%98',
      );
      expect(VenueRefResolver.websiteHost(ref), 'קפה.co.il');
      expect(VenueRefResolver.nameFromLink(ref), 'קפה.co.il');
    });

    test('without a scheme too', () {
      expect(
        VenueRefResolver.resolve('קפה.co.il/menu')?.platformId,
        'https://xn--8db5ai.co.il/menu',
      );
    });

    test('an escape that names no host character is refused', () {
      expect(VenueRefResolver.resolve('https://a%2Fb.co.il/'), isNull);
    });
  });

  group('VenueRefResolver: links as people paste them (issue #477)', () {
    const inventa = VenueRef(source: MenuSource.wolt, platformId: 'inventa');
    const woltUrl = 'https://wolt.com/en/isr/tel-aviv/restaurant/inventa';

    for (final input in const [
      '$woltUrl Check it out',
      '$woltUrl\nCheck out Inventa on Wolt!',
      'Check out Inventa on Wolt! $woltUrl',
      '$woltUrl.',
      '$woltUrl,',
      '($woltUrl)',
      '$woltUrl!',
      '"$woltUrl"',
      '<$woltUrl>',
      '\u200F$woltUrl',
      '\u200E$woltUrl\u200F',
      '\u200B$woltUrl',
      'https://wolt.com/en/isr/tel-aviv/restaurant/Inventa',
      'wolt.com/en/isr/tel-aviv/restaurant/inventa.',
    ]) {
      test('reads the Wolt slug out of ${input.replaceAll('\n', r'\n')}', () {
        // Act and assert
        expect(VenueRefResolver.resolve(input), inventa);
        expect(VenueRefResolver.isExplicitLink(input), isTrue);
      });
    }

    test('drops the second line after a website link', () {
      // Act
      final ref = VenueRefResolver.resolve(
        'https://mycafe.co.il/menu\nTable 4',
      );

      // Assert
      expect(
        ref,
        const VenueRef(
          source: MenuSource.website,
          platformId: 'https://mycafe.co.il/menu',
        ),
      );
    });

    test('cuts trailing punctuation from a bare slug or id', () {
      // Act and assert
      expect(
        VenueRefResolver.resolve('vitrina-lilinblum.'),
        const VenueRef(
          source: MenuSource.wolt,
          platformId: 'vitrina-lilinblum',
        ),
      );
      expect(
        VenueRefResolver.resolve('"123456"'),
        const VenueRef(source: MenuSource.tenbis, platformId: '123456'),
      );
    });

    test('a name with spaces and no link stays a name', () {
      // Act and assert
      expect(VenueRefResolver.resolve('Cafe Noir.'), isNull);
      expect(VenueRefResolver.isExplicitLink('Cafe Noir.'), isFalse);
    });

    for (final (input, source) in const [
      // As typed, with no scheme (issue #934).
      ('wolt.com', MenuSource.wolt),
      ('wolt.com/he/isr/tel-aviv', MenuSource.wolt),
      ('www.wolt.com/he/discovery', MenuSource.wolt),
      ('https://wolt.com/en/isr/tel-aviv/restaurant/', MenuSource.wolt),
      ('https://wolt.app.link/AbCdEf', MenuSource.wolt),
      ('10bis.co.il', MenuSource.tenbis),
      ('https://www.10bis.co.il/Restaurants/Menu/abc123', MenuSource.tenbis),
      // Never a throw for a bad percent escape.
      ('https://wolt.com/he/isr/tel-aviv/restaurant/%E0%A4', MenuSource.wolt),
      (
        'https://www.10bis.co.il/next/restaurants/menu/delivery/%D7%A/123',
        MenuSource.tenbis,
      ),
    ]) {
      test('a platform link that names no venue is that platform, never a '
          'website and never nothing: $input', () {
        // Act and assert
        expect(
          VenueRefResolver.resolve(input),
          VenueRef(source: source, platformId: VenueRefResolver.unnamedVenueId),
        );
        expect(VenueRefResolver.isExplicitLink(input), isTrue);
      });
    }

    test('another short link is still nothing Komeet can open', () {
      expect(VenueRefResolver.resolve('https://cafe.app.link/x'), isNull);
    });
  });

  group('VenueRefResolver.isExplicitLink', () {
    test('is true for URLs, with or without a scheme, and for digits', () {
      // Act and assert
      for (final input in const [
        'https://wolt.com/en/isr/tel-aviv/restaurant/vitrina',
        'wolt.com/en/isr/tel-aviv/restaurant/vitrina',
        'https://www.cafe.co.il/menu',
        'www.mycafe.co.il',
        '  123456  ',
      ]) {
        expect(VenueRefResolver.isExplicitLink(input), isTrue, reason: input);
      }
    });

    test('is false for a bare word, even one that resolves as a slug', () {
      // Act and assert
      for (final input in const [
        'pizza',
        'vitrina-lilinblum',
        '',
        '   ',
        'a/b',
      ]) {
        expect(VenueRefResolver.isExplicitLink(input), isFalse, reason: input);
      }
      expect(VenueRefResolver.resolve('vitrina-lilinblum'), isNotNull);
    });
  });
}
