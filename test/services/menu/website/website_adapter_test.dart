// HTML here is written as adjacent string literals that concatenate into
// one document; markup needs no whitespace between tags, and adding it
// would change what these tests pin.
// ignore_for_file: missing_whitespace_between_adjacent_strings

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ketoclub/models/analysis.dart';
import 'package:ketoclub/models/failures.dart';
import 'package:ketoclub/models/menu.dart';
import 'package:ketoclub/models/scanned_menu.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/services/classifier/menu_classifier.dart';
import 'package:ketoclub/services/classifier/scanned_menu_classifier.dart';
import 'package:ketoclub/services/menu/platform_menu_adapter.dart';
import 'package:ketoclub/services/menu/website/direct_website_fetcher.dart';
import 'package:ketoclub/services/menu/website/website_adapter.dart';
import 'package:ketoclub/services/menu/website/website_fetcher.dart';
import 'package:ketoclub/services/platform/image_downscaler.dart';
import 'package:ketoclub/services/platform/pdf/pdf_shrinker.dart';
import 'package:ketoclub/services/platform/scan_budget.dart';
import 'package:ketoclub/utils/constants.dart';
import 'package:ketoclub/utils/platform_hosts.dart';

import '../../../fakes/fake_clock.dart';
import '../../../fakes/fake_scanned_menu_classifier.dart';
import '../platform_menu_adapter_contract.dart';

/// A synthetic page from `test/fixtures/website/` (issue #181).
String _fixture(String name) =>
    File('test/fixtures/website/$name').readAsStringSync();

const String _homeUrl = 'https://cafe-noir.example';
final Uri _home = Uri.parse(_homeUrl);
const VenueRef _ref = VenueRef(
  source: MenuSource.website,
  platformId: _homeUrl,
);
final DateTime _now = DateTime.utc(2026, 9, 29, 12);
final Uint8List _pdfBytes = Uint8List.fromList(utf8.encode('%PDF-1.7'));

/// A [WebsiteFetcher] answering a scripted result per URL, and
/// [MenuFetchFailureReason.notFound] for anything unscripted.
final class _ScriptedFetcher implements WebsiteFetcher {
  final Map<Uri, WebsiteFetchResult> results = <Uri, WebsiteFetchResult>{};
  final List<Uri> calls = <Uri>[];

  void page(Uri url, String html) =>
      results[url] = WebsitePage(html: html, finalUrl: url);

  @override
  Future<WebsiteFetchResult> fetch(Uri url) async {
    calls.add(url);
    return results[url] ??
        const WebsiteFetchFailed(
          reason: MenuFetchFailureReason.notFound,
          statusCode: 404,
        );
  }
}

const ClassificationOptions _options = ClassificationOptions(
  estimationConsentGiven: true,
  netCarbLimitGrams: 8,
);

WebsiteMenuAdapter _adapter(
  _ScriptedFetcher fetcher, {
  ScannedMenuClassifier? scanned,
  ScanBudget scanBudget = const ScanBudget(downscaler: NoImageDownscaler()),
}) => WebsiteMenuAdapter(
  fetcher: fetcher,
  scannedClassifier: scanned ?? FakeScannedMenuClassifier(),
  readOptions: () async => _options,
  clock: FakeClock(_now),
  scanBudget: scanBudget,
);

/// A PDF shrinker answering a 10-byte PDF, recording the PDFs it saw.
final class _TinyPdfShrinker implements PdfShrinker {
  final List<Uint8List> seen = <Uint8List>[];

  @override
  Future<PdfShrinkResult> shrink(
    Uint8List pdf, {
    required int targetBytes,
  }) async {
    seen.add(pdf);
    return PdfShrunk(
      Uint8List(10),
      const PdfShrinkReport(pageCount: 1, pagesSent: 1),
    );
  }
}

List<String> _dishNames(MenuFetchResult result) => [
  for (final category in (result as MenuFetched).menu.categories)
    for (final dish in category.dishes) dish.name,
];

MenuFetchFailureReason? _reason(MenuFetchResult result) =>
    result is MenuFetchFailed ? result.reason : null;

void main() {
  runPlatformMenuAdapterContract(
    'WebsiteMenuAdapter',
    () =>
        _adapter(_ScriptedFetcher()..page(_home, _fixture('jsonld_menu.html'))),
    refItHandles: _ref,
    refItRejects: const VenueRef(source: MenuSource.wolt, platformId: 'a-b'),
  );

  group('WebsiteMenuAdapter (issue #181)', () {
    test('a ref that is not an http(s) URL is unsupported', () async {
      final fetcher = _ScriptedFetcher();
      for (final id in ['not a url', 'ftp://cafe.example/m', 'http://[x']) {
        final result = await _adapter(fetcher)
            .fetch(VenueRef(source: MenuSource.website, platformId: id));
        expect(_reason(result), MenuFetchFailureReason.unsupportedSource);
      }
      expect(fetcher.calls, isEmpty);
    });

    test('a fetch failure is passed through with its status', () async {
      final fetcher = _ScriptedFetcher();
      for (final reason in [
        MenuFetchFailureReason.disallowedByRobots,
        MenuFetchFailureReason.jsOnlyPage,
        MenuFetchFailureReason.websiteUnreachable,
        MenuFetchFailureReason.websiteTooLarge,
        MenuFetchFailureReason.websiteRateLimited,
        MenuFetchFailureReason.backendUnreachable,
        MenuFetchFailureReason.blockedByBrowser,
      ]) {
        fetcher.results[_home] = WebsiteFetchFailed(
          reason: reason,
          statusCode: 503,
        );
        final result = await _adapter(fetcher).fetch(_ref);
        expect(result, MenuFetchFailed(reason: reason, statusCode: 503));
      }
    });

    test('a JSON-LD menu becomes the menu, unpriced and stamped', () async {
      // Arrange
      final fetcher = _ScriptedFetcher()
        ..page(_home, _fixture('jsonld_menu.html'));

      // Act
      final result = await _adapter(fetcher).fetch(_ref);

      // Assert
      expect(_dishNames(result), [
        'Caesar salad',
        'Entrecote steak',
        'Spaghetti carbonara',
      ]);
      final menu = (result as MenuFetched).menu;
      expect(menu.venueRef, _ref);
      expect(menu.fetchedAt, _now);
      expect(menu.currency, 'ILS');
      expect(menu.allDishes.every((dish) => dish.price == 0), isTrue);
      expect(result.analysis, isNull);
      expect(fetcher.calls, [_home]);
    });

    test('a /menu link is followed once and its text read', () async {
      // Arrange
      final menuPage = Uri.parse('$_homeUrl/food/menu/');
      final fetcher = _ScriptedFetcher()
        ..page(_home, _fixture('menu_link.html'))
        ..page(menuPage, _fixture('menu_page_separate_prices.html'));

      // Act
      final result = await _adapter(fetcher).fetch(_ref);

      // Assert: the Hebrew menu page's dishes, under Hebrew sections.
      expect(_dishNames(result), [
        'סלט קיסר',
        'סלט יווני',
        'אנטריקוט',
        'פסטה ברוטב שמנת',
      ]);
      final menu = (result as MenuFetched).menu;
      expect(menu.categories.map((c) => c.name), ['סלטים', 'עיקריות']);
      expect(menu.allDishes.first.description, 'חסה, פרמזן וקרוטונים');
      expect(menu.allDishes.every((dish) => dish.price == 0), isTrue);
      expect(menu.venueRef, _ref);
      // The menu page's own nav link back to /menu is never followed.
      expect(fetcher.calls, [_home, menuPage]);
    });

    test('a linked page with JSON-LD is mapped', () async {
      final menuPage = Uri.parse('$_homeUrl/food/menu/');
      final fetcher = _ScriptedFetcher()
        ..page(_home, _fixture('menu_link.html'))
        ..page(menuPage, _fixture('jsonld_menu.html'));

      final result = await _adapter(fetcher).fetch(_ref);

      expect(_dishNames(result).first, 'Caesar salad');
    });

    group('a PDF menu', () {
      test('goes to the vision path as one application/pdf page', () async {
        // Arrange
        final pdfUrl = Uri.parse(
          'https://files.example-cdn.com/cafe-noir/Menu-2026.pdf?v=3',
        );
        final fetcher = _ScriptedFetcher()
          ..page(_home, _fixture('pdf_link.html'))
          ..results[pdfUrl] = WebsitePdf(bytes: _pdfBytes, finalUrl: pdfUrl);
        final scanned = FakeScannedMenuClassifier();

        // Act
        final result = await _adapter(fetcher, scanned: scanned).fetch(_ref);

        // Assert: one call, one PDF page, the Settings options.
        expect(scanned.calls, hasLength(1));
        final (scan, options) = scanned.calls.single;
        expect(scan.pages.single.mimeType, ScannedPage.pdf);
        expect(scan.pages.single.bytes, _pdfBytes);
        expect(options, _options);
        // The transcription is re-addressed to the website, and its
        // analysis rides along so nothing classifies it twice.
        final fetched = result as MenuFetched;
        expect(fetched.menu.venueRef, _ref);
        expect(fetched.menu.fetchedAt, _now);
        expect(_dishNames(result), ['Scanned dish 1']);
        expect(fetched.analysis, isA<MenuAnalysed>());
        expect(fetched.analysis!.dishes.single.dishId, 'v1');
      });

      test('pasted directly is read the same way', () async {
        final fetcher = _ScriptedFetcher()
          ..results[_home] = WebsitePdf(bytes: _pdfBytes, finalUrl: _home);

        final result = await _adapter(fetcher).fetch(_ref);

        expect((result as MenuFetched).analysis, isNotNull);
      });

      test(
        'over the scan page cap is shrunk before it is sent (D35)',
        () async {
          final big = Uint8List(maxScanPageBytes + 1);
          final fetcher = _ScriptedFetcher()
            ..results[_home] = WebsitePdf(bytes: big, finalUrl: _home);
          final scanned = FakeScannedMenuClassifier();
          final shrinker = _TinyPdfShrinker();

          final result = await _adapter(
            fetcher,
            scanned: scanned,
            scanBudget: ScanBudget(
              downscaler: const NoImageDownscaler(),
              pdfShrinker: shrinker,
            ),
          ).fetch(_ref);

          expect(result, isA<MenuFetched>());
          expect(shrinker.seen.single, big);
          expect(scanned.calls.single.$1.pages.single.bytes, hasLength(10));
        },
      );

      test(
        'over the scan page cap and not shrunk is websiteTooLarge',
        () async {
          final fetcher = _ScriptedFetcher()
            ..results[_home] = WebsitePdf(
              bytes: Uint8List(maxScanPageBytes + 1),
              finalUrl: _home,
            );
          final scanned = FakeScannedMenuClassifier();

          final result = await _adapter(fetcher, scanned: scanned).fetch(_ref);

          expect(_reason(result), MenuFetchFailureReason.websiteTooLarge);
          expect(scanned.calls, isEmpty);
        },
      );

      test('that cannot be read is websitePdfUnread', () async {
        final fetcher = _ScriptedFetcher()
          ..results[_home] = WebsitePdf(bytes: _pdfBytes, finalUrl: _home);
        final scanned = FakeScannedMenuClassifier()
          ..respondWith(
            const ScannedMenuFailed(
              reason: MenuAnalysisFailureReason.consentWithheld,
            ),
          );

        final result = await _adapter(fetcher, scanned: scanned).fetch(_ref);

        expect(_reason(result), MenuFetchFailureReason.websitePdfUnread);
        // The cause rides along, so the copy can say what to fix (#284).
        expect(
          (result as MenuFetchFailed).pdfFailure,
          MenuAnalysisFailureReason.consentWithheld,
        );
      });
    });

    group('no menu', () {
      test('a page with no link and no priced text is menuNotFound', () async {
        final fetcher = _ScriptedFetcher()
          ..page(_home, _fixture('no_menu.html'));

        final result = await _adapter(fetcher).fetch(_ref);

        expect(_reason(result), MenuFetchFailureReason.menuNotFound);
      });

      test('a page that is itself the menu is read with no link', () async {
        final fetcher = _ScriptedFetcher()
          ..page(_home, _fixture('menu_page_inline_prices.html'));

        final result = await _adapter(fetcher).fetch(_ref);

        expect(_dishNames(result), hasLength(4));
      });

      test("a dead link with no text of the page's own is the link's "
          'failure', () async {
        final fetcher = _ScriptedFetcher()
          ..page(_home, _fixture('menu_link.html'));

        final result = await _adapter(fetcher).fetch(_ref);

        expect(
          result,
          const MenuFetchFailed(
            reason: MenuFetchFailureReason.notFound,
            statusCode: 404,
          ),
        );
      });

      test("a dead link falls back to the page's own menu text", () async {
        final html =
            '<a href="/menu">Menu</a>'
            '${_fixture('menu_page_inline_prices.html')}';
        final fetcher = _ScriptedFetcher()..page(_home, html);

        final result = await _adapter(fetcher).fetch(_ref);

        expect(_dishNames(result), hasLength(4));
      });

      test('a linked page with no menu text is menuNotFound', () async {
        final menuPage = Uri.parse('$_homeUrl/food/menu/');
        final fetcher = _ScriptedFetcher()
          ..page(_home, _fixture('menu_link.html'))
          ..page(menuPage, _fixture('no_menu.html'));

        final result = await _adapter(fetcher).fetch(_ref);

        expect(_reason(result), MenuFetchFailureReason.menuNotFound);
      });

      // #577: priced lines that are not a menu.
      for (final name in <String>[
        'not_a_menu_events_calendar.html',
        'not_a_menu_reviews.html',
        'not_a_menu_table_of_contents.html',
      ]) {
        test('$name is menuNotFound', () async {
          final fetcher = _ScriptedFetcher()..page(_home, _fixture(name));

          final result = await _adapter(fetcher).fetch(_ref);

          expect(_reason(result), MenuFetchFailureReason.menuNotFound);
        });
      }

      test('a news page whose "menu" link is an article is menuNotFound, '
          'its headlines never read as dishes (#577)', () async {
        final article = Uri.parse('$_homeUrl/articles/olive-oil-festival');
        final fetcher = _ScriptedFetcher()
          ..page(_home, _fixture('not_a_menu_news_headlines.html'))
          ..page(
            article,
            '<h1>Olive oil festival</h1><p>Six dishes from 46 NIS a '
            'dish, every weekend this month.</p>',
          );

        final result = await _adapter(fetcher).fetch(_ref);

        expect(fetcher.calls, [_home, article]);
        expect(_reason(result), MenuFetchFailureReason.menuNotFound);
      });
    });

    group('refusals read from the page itself', () {
      test('a noai meta tag is disallowedByRobots', () async {
        final fetcher = _ScriptedFetcher()
          ..page(
            _home,
            '<meta name="robots" content="noai">'
            '${_fixture('menu_page_inline_prices.html')}',
          );

        final result = await _adapter(fetcher).fetch(_ref);

        expect(_reason(result), MenuFetchFailureReason.disallowedByRobots);
      });

      test('a JavaScript-only page is jsOnlyPage, linked or not', () async {
        const shell = '<div id="root"></div><script src="/a.js"></script>';
        final menuPage = Uri.parse('$_homeUrl/food/menu/');
        final direct = _ScriptedFetcher()..page(_home, shell);
        final linked = _ScriptedFetcher()
          ..page(_home, _fixture('menu_link.html'))
          ..page(menuPage, shell);

        expect(
          _reason(await _adapter(direct).fetch(_ref)),
          MenuFetchFailureReason.jsOnlyPage,
        );
        expect(
          _reason(await _adapter(linked).fetch(_ref)),
          MenuFetchFailureReason.jsOnlyPage,
        );
      });

      test('character-reversed Hebrew text is rejected, never shown', () async {
        // "שמן" and "לחם" backwards: words that start with ן and ם.
        const reversed = '<p>ןמש תיז 52</p><p>םחל יתיב 18</p><p>קיסר 40</p>';
        final fetcher = _ScriptedFetcher()..page(_home, reversed);

        final result = await _adapter(fetcher).fetch(_ref);

        expect(_reason(result), MenuFetchFailureReason.menuNotFound);
      });

      test('a reversed description in JSON-LD is rejected too', () async {
        const html =
            '<script type="application/ld+json">{"@type": "Menu", '
            '"hasMenuItem": [{"name": "Salad", "description": "ןמש"}]}'
            '</script>';
        final fetcher = _ScriptedFetcher()..page(_home, html);

        final result = await _adapter(fetcher).fetch(_ref);

        expect(_reason(result), MenuFetchFailureReason.menuNotFound);
      });
    });
  });

  group('WebsiteMenuAdapter reads the Hebrew menu (#716)', () {
    final menuPage = Uri.parse('https://grill.example/menu/');
    final english = Uri.parse('https://grill.example/en/menu-2/');
    const grill = VenueRef(
      source: MenuSource.website,
      platformId: 'https://grill.example/menu/',
    );
    const englishMenu =
        '<p>Tomato salad 38</p><p>Grilled eggplant 42</p>'
        '<p>Entrecote steak 128</p>';

    test("a Hebrew menu page is read, never its EN switcher's copy", () async {
      // Arrange
      final fetcher = _ScriptedFetcher()
        ..page(menuPage, _fixture('language_switcher_menu_page.html'))
        ..page(english, englishMenu);

      // Act
      final result = await _adapter(fetcher).fetch(grill);

      // Assert
      expect(_dishNames(result), [
        'סלט עגבניות',
        'חציל על האש',
        'סטייק אנטריקוט',
        'דג מוסר על הגריל',
      ]);
      expect(fetcher.calls, [menuPage]);
    });

    test('a Hebrew page with no menu of its own still reads the English '
        'one', () async {
      final fetcher = _ScriptedFetcher()
        ..page(
          menuPage,
          '<p>ברוכים הבאים</p>'
          '<a hreflang="en" href="/en/menu-2/">EN</a>',
        )
        ..page(english, englishMenu);

      final result = await _adapter(fetcher).fetch(grill);

      expect(_dishNames(result), [
        'Tomato salad',
        'Grilled eggplant',
        'Entrecote steak',
      ]);
      expect(fetcher.calls, [menuPage, english]);
    });

    test("a MENU link beside תפריט is the English copy: the page's own "
        'menu is read', () async {
      final page = Uri.parse(
        'https://fish.example/%D7%AA%D7%A4%D7%A8%D7%99%D7%98-2/',
      );
      final fetcher = _ScriptedFetcher()
        ..page(page, _fixture('english_menu_label.html'))
        ..page(Uri.parse('https://fish.example/menu-2/'), englishMenu);

      final result = await _adapter(fetcher).fetch(
        VenueRef(source: MenuSource.website, platformId: page.toString()),
      );

      expect(_dishNames(result), hasLength(4));
      expect(fetcher.calls, [page]);
    });

    test("an /en/ link's Hebrew twin is fetched in its place", () async {
      final home = Uri.parse('https://bistro.example');
      final food = Uri.parse('https://bistro.example/food/');
      final fetcher = _ScriptedFetcher()
        ..page(home, _fixture('english_menu_twin.html'))
        ..page(food, '<p>סלט עגבניות 38</p><p>חציל 42</p><p>סטייק 128</p>');

      final result = await _adapter(fetcher).fetch(
        const VenueRef(
          source: MenuSource.website,
          platformId: 'https://bistro.example',
        ),
      );

      expect(_dishNames(result), ['סלט עגבניות', 'חציל', 'סטייק']);
      expect(fetcher.calls, [home, food]);
    });
  });

  group('WebsiteMenuAdapter reads a menu page as itself (#726)', () {
    final dinner = Uri.parse('https://grill.example/menu/');
    final lunch = Uri.parse('https://grill.example/menu/lunch/');
    const grill = VenueRef(
      source: MenuSource.website,
      platformId: 'https://grill.example/menu/',
    );
    const tabs =
        '<nav><a href="https://grill.example/menu/lunch/">תפריט צהריים</a>'
        '</nav>';
    const lunchMenu =
        '<p>שניצל עסקי 62</p><p>סלט עסקי 54</p><p>פסטה עסקית 58</p>';

    test('a page whose address names the menu and whose text is one is '
        'read without following its links', () async {
      // Arrange
      final fetcher = _ScriptedFetcher()
        ..page(
          dinner,
          '$tabs<main><p>אנטריקוט 128</p><p>פילה דניס 112</p>'
          '<p>סלט עגבניות 42</p></main>',
        )
        ..page(lunch, lunchMenu);

      // Act
      final result = await _adapter(fetcher).fetch(grill);

      // Assert
      expect(_dishNames(result), ['אנטריקוט', 'פילה דניס', 'סלט עגבניות']);
      expect(fetcher.calls, [dinner]);
    });

    test(
      'a menu page whose text is no menu still follows its best link',
      () async {
        // Arrange
        final fetcher = _ScriptedFetcher()
          ..page(dinner, '$tabs<main><p>בתיאבון!</p></main>')
          ..page(lunch, lunchMenu);

        // Act
        final result = await _adapter(fetcher).fetch(grill);

        // Assert
        expect(_dishNames(result), ['שניצל עסקי', 'סלט עסקי', 'פסטה עסקית']);
        expect(fetcher.calls, [dinner, lunch]);
      },
    );

    test('a page whose address does not name the menu follows its link '
        'first, as before', () async {
      // Arrange
      final home = Uri.parse('https://grill.example');
      final fetcher = _ScriptedFetcher()
        ..page(
          home,
          '$tabs<main><p>ארוחת שף 240</p><p>טעימות 180</p>'
          '<p>ערב יין 160</p></main>',
        )
        ..page(lunch, lunchMenu);

      // Act
      final result = await _adapter(fetcher).fetch(
        const VenueRef(
          source: MenuSource.website,
          platformId: 'https://grill.example',
        ),
      );

      // Assert
      expect(_dishNames(result), ['שניצל עסקי', 'סלט עסקי', 'פסטה עסקית']);
      expect(fetcher.calls, [home, lunch]);
    });
  });

  group('WebsiteMenuAdapter never requests a platform page (#603)', () {
    /// A JSON-LD `hasMenu`, a menu PDF, a menu page and a subdomain's PDF on
    /// every platform host, then [after].
    String platformLinks(String after) {
      final html = StringBuffer();
      for (final host in platformHosts) {
        html
          ..write('<script type="application/ld+json">')
          ..write('{"hasMenu": "https://$host/cafe-noir/menu"}</script>')
          ..write('<a href="https://$host/cafe-noir/menu.pdf">Menu</a>')
          ..write('<a href="https://www.$host/menu/">תפריט</a>')
          ..write('<a href="https://cdn.$host/files/menu.pdf">Menu</a>');
      }
      return (html..write(after)).toString();
    }

    /// The restaurant's site over a mocked HTTP client: the home page is
    /// [html] and anything else (robots.txt) a 404. A platform host answers
    /// a menu PDF, so following a link there would change the answer.
    /// Every request is recorded in [seen].
    WebsiteMenuAdapter overMockClient(String html, List<Uri> seen) {
      final client = MockClient((request) async {
        seen.add(request.url);
        if (isPlatformLink(request.url)) {
          return http.Response.bytes(
            _pdfBytes,
            200,
            headers: <String, String>{'content-type': 'application/pdf'},
          );
        }
        if (request.url != _home) return http.Response('', 404);
        return http.Response.bytes(
          utf8.encode(html),
          200,
          headers: <String, String>{'content-type': 'text/html; charset=utf-8'},
        );
      });
      return WebsiteMenuAdapter(
        fetcher: DirectWebsiteFetcher(client: client, runsInBrowser: false),
        scannedClassifier: FakeScannedMenuClassifier(),
        readOptions: () async => _options,
        clock: FakeClock(_now),
      );
    }

    final robots = Uri.parse('$_homeUrl/robots.txt');

    test('a link to one is skipped and the page read instead', () async {
      // Arrange
      final seen = <Uri>[];
      final adapter = overMockClient(
        platformLinks('<p>Caesar salad 52</p><p>Steak 98</p><p>Salmon 88</p>'),
        seen,
      );

      // Act
      final result = await adapter.fetch(_ref);

      // Assert: the page's own text, and only the restaurant's site asked.
      expect(_dishNames(result), ['Caesar salad', 'Steak', 'Salmon']);
      expect(seen, [robots, _home]);
      expect(seen.where(isPlatformLink), isEmpty);
    });

    test('a page whose only menu links are on one has no menu', () async {
      final seen = <Uri>[];

      final result = await overMockClient(platformLinks(''), seen).fetch(_ref);

      expect(_reason(result), MenuFetchFailureReason.menuNotFound);
      expect(seen, [robots, _home]);
    });
  });

  group('MenuFetched.analysis', () {
    test('takes part in equality', () {
      final menu = Menu(
        venueRef: _ref,
        currency: 'ILS',
        fetchedAt: _now,
        categories: const <MenuCategory>[],
      );
      final analysed = MenuAnalysed(
        dishes: const <AnalysedDish>[],
        unclassified: const <String>[],
        engine: const ModelEngine(model: 'm', version: '0.4'),
        analysedAt: _now,
      );
      expect(
        MenuFetched(menu: menu, analysis: analysed),
        isNot(MenuFetched(menu: menu)),
      );
      expect(
        MenuFetched(menu: menu, analysis: analysed).hashCode,
        MenuFetched(menu: menu, analysis: analysed).hashCode,
      );
    });
  });
}
