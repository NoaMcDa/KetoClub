// HTML here is written as adjacent string literals that concatenate into
// one document; markup needs no whitespace between tags, and adding it
// would change what these tests pin.
// ignore_for_file: missing_whitespace_between_adjacent_strings

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/services/menu/website/json_ld_menu_mapper.dart';
import 'package:ketoclub/services/menu/website/website_html.dart';
import 'package:ketoclub/services/menu/website/website_menu_locator.dart';

/// A synthetic page from `test/fixtures/website/` (issue #181).
String _fixture(String name) =>
    File('test/fixtures/website/$name').readAsStringSync();

final Uri _home = Uri.parse('https://cafe-noir.example/');

void main() {
  group('WebsiteMenuLocator.locate (issue #181)', () {
    test('step 1: a JSON-LD menu is mapped straight to categories', () {
      // Act
      final location = WebsiteMenuLocator.locate(
        _fixture('jsonld_menu.html'),
        _home,
      );

      // Assert
      expect(location, isA<JsonLdMenuFound>());
      final categories = (location as JsonLdMenuFound).categories;
      expect(categories.map((c) => c.name), ['Starters', 'Mains', 'Pasta']);
      final dishes = [for (final c in categories) ...c.dishes];
      expect(dishes.map((d) => d.name), [
        'Caesar salad',
        'Entrecote steak',
        'Spaghetti carbonara',
      ]);
      expect(dishes.map((d) => d.id), ['j1', 'j2', 'j3']);
      expect(dishes.first.description, 'Romaine, parmesan, croutons');
      expect(dishes.every((d) => d.price == 0), isTrue);
    });

    test('step 2: a same-site /menu link is followed, not the Wolt one', () {
      // Act
      final location = WebsiteMenuLocator.locate(
        _fixture('menu_link.html'),
        _home,
      );

      // Assert
      expect(location, isA<MenuLinkFound>());
      final link = location as MenuLinkFound;
      expect(link.uri, Uri.parse('https://cafe-noir.example/food/menu/'));
      expect(link.isPdf, isFalse);
    });

    test('step 2: a link whose address names the menu beats one whose '
        'text alone does (#480)', () {
      // Act
      final location = WebsiteMenuLocator.locate(
        _fixture('menu_text_link_first.html'),
        Uri.parse('https://www.cafe.example/'),
      );

      // Assert
      expect(
        (location as MenuLinkFound).uri,
        Uri.parse('https://www.cafe.example/dairy_menu/morning/'),
      );
    });

    test('step 2: a Hebrew תפריט link is found by its text', () {
      final location = WebsiteMenuLocator.locate(
        _fixture('hebrew_menu_link.html'),
        Uri.parse('https://www.cafe-noir.example/'),
      );

      expect(
        (location as MenuLinkFound).uri,
        Uri.parse('https://www.cafe-noir.example/page-3'),
      );
    });

    test('step 2: a menu PDF on a file host beats a wine-list PDF', () {
      final location = WebsiteMenuLocator.locate(
        _fixture('pdf_link.html'),
        _home,
      );

      final link = location as MenuLinkFound;
      expect(
        link.uri,
        Uri.parse('https://files.example-cdn.com/cafe-noir/Menu-2026.pdf?v=3'),
      );
      expect(link.isPdf, isTrue);
    });

    test('step 2: any PDF is a candidate when nothing names the menu', () {
      final location = WebsiteMenuLocator.locate(
        '<a href="/docs/today.pdf">Today</a>',
        _home,
      );

      expect((location as MenuLinkFound).uri.path, '/docs/today.pdf');
    });

    test('step 2: the JSON-LD hasMenu URL comes before page links', () {
      const html =
          '<script type="application/ld+json">{"@type": "Restaurant", '
          '"hasMenu": "/our-food"}</script><a href="/menu">Menu</a>';

      final location = WebsiteMenuLocator.locate(html, _home);

      expect(
        (location as MenuLinkFound).uri,
        Uri.parse('https://cafe-noir.example/our-food'),
      );
    });

    test('a link percent-encoded in windows-1255 is found, not thrown', () {
      // Act: `%FA%F4%F8%E9%E8` is not UTF-8, so a strict decode throws.
      final location = WebsiteMenuLocator.locate(
        _fixture('legacy_encoded_menu_link.html'),
        _home,
      );

      // Assert
      expect(
        (location as MenuLinkFound).uri,
        Uri.parse('https://cafe-noir.example/%FA%F4%F8%E9%E8.html'),
      );
    });

    test('a malformed escape beside a menu word still locates the link', () {
      final location = WebsiteMenuLocator.locate(
        '<a href="/about%FF.html">About</a><a href="/menu%FF">Food</a>',
        _home,
      );

      expect(
        (location as MenuLinkFound).uri,
        Uri.parse('https://cafe-noir.example/menu%FF'),
      );
    });

    test('step 3: a page with no menu link finds nothing', () {
      expect(
        WebsiteMenuLocator.locate(_fixture('no_menu.html'), _home),
        isA<NoMenuLink>(),
      );
    });

    test('a link back to the page itself is skipped', () {
      final location = WebsiteMenuLocator.locate(
        '<a href="/menu/">Menu</a><a href="/menu?x=1">Menu again</a>',
        Uri.parse('https://cafe-noir.example/menu'),
      );

      expect(
        (location as MenuLinkFound).uri,
        Uri.parse('https://cafe-noir.example/menu?x=1'),
      );
    });
  });

  group('WebsiteMenuLocator.locate skips the platforms (issue #603)', () {
    test('a JSON-LD hasMenu on Wolt or 10bis is skipped for the next', () {
      const html =
          '<script type="application/ld+json">{"@type": "Restaurant", '
          '"hasMenu": ["https://wolt.com/he/isr/tel-aviv/restaurant/x", '
          '{"url": "https://www.10bis.co.il/next/restaurants/menu/'
          'delivery/42"}, "/our-food"]}</script><a href="/menu">Menu</a>';

      final location = WebsiteMenuLocator.locate(html, _home);

      expect(
        (location as MenuLinkFound).uri,
        Uri.parse('https://cafe-noir.example/our-food'),
      );
    });

    test('a menu PDF on any platform host loses to any other PDF', () {
      final html = StringBuffer();
      for (final host in <String>[
        'WOLT.com.',
        'cdn.wolt.com',
        'wolt.app.link',
        'www.10bis.co.il',
        'pay.tabit.cloud',
        'tabitisrael.co.il',
        'www.tabitorder.co.il',
        'tabit.us',
        'ontopo.com',
        'ontopo.co.il',
      ]) {
        html.write('<a href="https://$host/files/menu.pdf">Menu</a>');
      }
      html.write('<a href="/docs/today.pdf">Today</a>');

      final location = WebsiteMenuLocator.locate(html.toString(), _home);

      expect(
        (location as MenuLinkFound).uri,
        Uri.parse('https://cafe-noir.example/docs/today.pdf'),
      );
    });

    test('a page with only platform links finds nothing', () {
      const html =
          '<script type="application/ld+json">{"hasMenu": '
          '"https://tabitisrael.co.il/tabit-order?siteName=x"}</script>'
          '<a href="https://ontopo.co.il/en/x/menu">Menu</a>'
          '<a href="https://wolt.com/menu.pdf">Menu</a>';

      expect(WebsiteMenuLocator.locate(html, _home), isA<NoMenuLink>());
    });

    test('a page on a platform follows none of its own links', () {
      final location = WebsiteMenuLocator.locate(
        '<script type="application/ld+json">{"hasMenu": "menu"}</script>'
        '<a href="/en/x/menu">Menu</a><a href="menu.pdf">תפריט</a>',
        Uri.parse('https://ontopo.co.il/en/x/'),
      );

      expect(location, isA<NoMenuLink>());
    });

    test('a lookalike host is an ordinary site', () {
      final location = WebsiteMenuLocator.locate(
        '<a href="https://notwolt.com/menu.pdf">Menu</a>'
        '<a href="/docs/today.pdf">Today</a>',
        _home,
      );

      expect(
        (location as MenuLinkFound).uri,
        Uri.parse('https://notwolt.com/menu.pdf'),
      );
    });
  });

  group('WebsiteMenuLocator.locate prefers the page language (#716)', () {
    MenuLinkFound locateLink(String fixture, String pageUrl) =>
        WebsiteMenuLocator.locate(_fixture(fixture), Uri.parse(pageUrl))
            as MenuLinkFound;

    test("a Hebrew menu page's EN switcher is kept behind its own text", () {
      // Act
      final link = locateLink(
        'language_switcher_menu_page.html',
        'https://grill.example/menu/',
      );

      // Assert: the English copy, read only if the page holds no menu.
      expect(link.uri, Uri.parse('https://grill.example/en/menu-2/'));
      expect(link.ownTextFirst, isTrue);
    });

    test('a Hebrew menu tab beats an earlier /en/ switcher', () {
      final link = locateLink(
        'language_switcher_before_hebrew_tab.html',
        'https://grill.example/menu/',
      );

      expect(link.uri, Uri.parse('https://grill.example/menu/lunch/'));
      // A menu page's own text goes first (#726); this one holds none.
      expect(link.ownTextFirst, isTrue);
    });

    test('a MENU link beside a תפריט one is the English copy', () {
      final link = locateLink(
        'english_menu_label.html',
        'https://fish.example/%D7%AA%D7%A4%D7%A8%D7%99%D7%98-2/',
      );

      expect(link.uri, Uri.parse('https://fish.example/menu-2/'));
      expect(link.ownTextFirst, isTrue);
    });

    test('an English menu is still the menu when nothing else is, never a '
        'picture or an accessibility statement', () {
      final link = locateLink(
        'english_menu_in_path.html',
        'https://bistro.example/%D7%AA%D7%A4%D7%A8%D7%99%D7%98/',
      );

      expect(link.uri, Uri.parse('https://bistro.example/english-menu/'));
      expect(link.ownTextFirst, isTrue);
    });

    test("an /en/ link's Hebrew twin is taken when the page links it", () {
      final link = locateLink(
        'english_menu_twin.html',
        'https://bistro.example/',
      );

      expect(link.uri, Uri.parse('https://bistro.example/food/'));
      expect(link.ownTextFirst, isFalse);
    });

    test("a ?lang=en link's twin, and an en. PDF's Hebrew one", () {
      final query = WebsiteMenuLocator.locate(
        '<p>ברוכים הבאים</p><a href="/food?lang=en">Menu</a>'
        '<a href="/food">אוכל</a>',
        _home,
      );
      final pdf = WebsiteMenuLocator.locate(
        '<p>ברוכים הבאים</p>'
        '<a href="https://en.files.example/menu.pdf">Menu</a>'
        '<a href="https://files.example/menu.pdf">תפריט</a>',
        _home,
      );

      expect(
        (query as MenuLinkFound).uri,
        Uri.parse('https://cafe-noir.example/food'),
      );
      expect(
        (pdf as MenuLinkFound).uri,
        Uri.parse('https://files.example/menu.pdf'),
      );
    });

    test('an English page ranks its links as before: page order', () {
      final link = locateLink(
        'english_page_language_links.html',
        'https://bistro.example/en/',
      );

      expect(link.uri, Uri.parse('https://bistro.example/he/menu/'));
      expect(link.ownTextFirst, isFalse);
    });

    test('an English-only site with an /en/ menu link is unchanged', () {
      final location = WebsiteMenuLocator.locate(
        '<h1>Welcome</h1><p>A bistro by the sea.</p>'
        '<a href="/en/menu/">Menu</a>',
        _home,
      );

      final link = location as MenuLinkFound;
      expect(link.uri, Uri.parse('https://cafe-noir.example/en/menu/'));
      expect(link.ownTextFirst, isFalse);
    });

    test('a link to a picture is never a menu page', () {
      final location = WebsiteMenuLocator.locate(
        '<a href="/files/menu.jpg">תפריט</a><a href="/files/Menu.PNG">Menu</a>',
        _home,
      );

      expect(location, isA<NoMenuLink>());
    });
  });

  group('WebsiteMenuLocator.locate on a menu page (#726)', () {
    test('a page whose address names the menu reads its own text before '
        'its best link', () {
      for (final page in const <String>[
        'https://grill.example/menu/',
        'https://grill.example/our-menus',
        'https://grill.example/%D7%AA%D7%A4%D7%A8%D7%99%D7%98-%D7%A2%D7%A8%D7%91/',
      ]) {
        // Act
        final location = WebsiteMenuLocator.locate(
          '<a href="https://grill.example/menu/lunch/">עסקיות</a>'
          '<a href="https://grill.example/files/wine.pdf">תפריט יין</a>',
          Uri.parse(page),
        );

        // Assert: the best link is still named, behind the page's text.
        final link = location as MenuLinkFound;
        expect(link.uri.path, '/files/wine.pdf', reason: page);
        expect(link.ownTextFirst, isTrue, reason: page);
      }
    });

    test("so does a JSON-LD hasMenu link and an /en/ link's Hebrew twin", () {
      // Act
      final jsonLd = WebsiteMenuLocator.locate(
        '<script type="application/ld+json">{"@type": "Restaurant", '
        '"hasMenu": "/our-food"}</script>',
        Uri.parse('https://grill.example/menu/'),
      );
      final twin = WebsiteMenuLocator.locate(
        '<p>ברוכים הבאים</p><a href="/en/food/">Menu</a>'
        '<a href="/food/">אוכל</a>',
        Uri.parse('https://grill.example/menu/'),
      );

      // Assert
      expect((jsonLd as MenuLinkFound).ownTextFirst, isTrue);
      expect((twin as MenuLinkFound).uri.path, '/food/');
      expect(twin.ownTextFirst, isTrue);
    });

    test('a page whose address does not name the menu still follows its '
        'link first', () {
      // Act
      final location = WebsiteMenuLocator.locate(
        '<a href="https://grill.example/menu/lunch/">תפריט צהריים</a>',
        Uri.parse('https://grill.example/about/'),
      );

      // Assert
      expect((location as MenuLinkFound).ownTextFirst, isFalse);
    });
  });

  group('WebsiteMenuLocator.locate never takes another document (#717)', () {
    test('an accessibility statement PDF is no menu, even the only one', () {
      // Act
      final location = WebsiteMenuLocator.locate(
        _fixture('dish_column_with_accessibility_pdf.html'),
        Uri.parse('https://grill-house.example/'),
      );

      // Assert: the page's own text is all there is to read.
      expect(location, isA<NoMenuLink>());
    });

    test('by its link text or its file name, in Hebrew or English', () {
      for (final link in const <String>[
        '<a href="/files/doc-12.pdf">הצהרת נגישות</a>',
        '<a href="/files/%D7%A0%D7%92%D7%99%D7%A9%D7%95%D7%AA.pdf">PDF</a>',
        '<a href="/files/Accessibility-Statement.pdf">Read</a>',
        '<a href="/files/site.pdf">תקנון האתר</a>',
        '<a href="/files/terms-of-use.pdf">Download</a>',
        '<a href="/files/policy.pdf">מדיניות פרטיות</a>',
        '<a href="/files/privacy.pdf">Privacy</a>',
        // An accessibility toolbar's "menu" is no menu page either.
        '<a href="/accessibility/">תפריט נגישות</a>',
      ]) {
        expect(
          WebsiteMenuLocator.locate(link, _home),
          isA<NoMenuLink>(),
          reason: link,
        );
      }
    });

    test('a menu PDF beside them is still the menu', () {
      // Act
      final location = WebsiteMenuLocator.locate(
        '<a href="/files/accessibility.pdf">הצהרת נגישות</a>'
        '<a href="/files/today.pdf">Today</a>',
        _home,
      );

      // Assert
      expect((location as MenuLinkFound).uri.path, '/files/today.pdf');
    });
  });

  group('WebsiteMenuLocator.linkLanguages (#716)', () {
    List<String?> languagesOf(String html) =>
        WebsiteMenuLocator.linkLanguages(WebsiteHtml.links(html, _home));

    test('reads hreflang, the address and the text, in that order', () {
      expect(
        languagesOf(
          '<a hreflang="en-US" href="/he/menu/">x</a>'
          '<a hreflang="IW" href="/x">x</a>'
          '<a href="/menu?lang=en_GB">x</a>'
          '<a href="/menu?Locale=ru">x</a>'
          '<a href="https://en.cafe-noir.example/menu">x</a>'
          '<a href="/EN-us/menu">x</a>'
          '<a href="/menu-english/dinner/">x</a>'
          '<a href="/%D7%90%D7%A0%D7%92%D7%9C%D7%99%D7%AA/">x</a>'
          '<a href="/x"> EN </a>'
          '<a href="/x">גרסה באנגלית</a>'
          '<a href="/x">עברית</a>'
          '<a href="/x">Menu</a>'
          '<a href="/menu-2/">x</a>'
          '<a href="/x?lang=xx">x</a>'
          '<a href="/it-menu/">x</a>',
        ),
        <String?>[
          'en',
          'he',
          'en',
          'ru',
          'en',
          'en',
          'en',
          'en',
          'en',
          'en',
          'he',
          null,
          null,
          null,
          null,
        ],
      );
    });

    test('marks by script only when the page labels its menu both ways', () {
      expect(
        languagesOf(
          '<a href="/x">תפריט</a><a href="/y">MENU</a>'
          '<a href="/z"><img src="logo.png"></a>',
        ),
        <String?>['he', 'en', null],
      );
      expect(
        languagesOf('<a href="/x">אודות</a><a href="/y">MENU</a>'),
        <String?>[null, null],
      );
    });
  });

  group('WebsiteMenuLocator.pageLanguage (#716)', () {
    test('is the script most of the visible lines use; a tie is Hebrew', () {
      expect(
        WebsiteMenuLocator.pageLanguage(
          '<html lang="en-US"><p>סלט 38</p><p>Salad 38</p><p>מרק 30</p>',
        ),
        'he',
      );
      expect(
        WebsiteMenuLocator.pageLanguage('<p>Soup</p><p>Salad</p><p>מרק</p>'),
        'en',
      );
      expect(WebsiteMenuLocator.pageLanguage('<p>סלט</p><p>Salad</p>'), 'he');
      expect(WebsiteMenuLocator.pageLanguage('<p>38</p><p>₪</p>'), isNull);
    });
  });

  group('WebsiteMenuLocator.menuText', () {
    test('reads a 100 KB run of marks or spaces in linear time', () {
      for (final run in const ['-', ':', '.', ' ', ' .', '-  ', '/', ' / ']) {
        // Arrange: a line the trailing-price pattern must give up on.
        final filler = run * (100000 ~/ run.length);
        final html =
            '<main><p>Steak 45</p><p>Salad 48</p>'
            '<p>Soup${filler}x</p></main>';
        final watch = Stopwatch()..start();

        // Act
        WebsiteMenuLocator.menuText(html);

        // Assert
        expect(
          watch.elapsed,
          lessThan(const Duration(seconds: 2)),
          reason: run,
        );
      }
    });

    test('still strips a price after a long dash leader', () {
      // Act
      final text = WebsiteMenuLocator.menuText(
        '<main><p>Steak ${'-' * 5000} 45</p><p>Salad ${'.' * 3000} 48</p>'
        '<p>Soup | 32</p></main>',
      );

      // Assert
      expect(text, 'Steak\nSalad\nSoup');
    });

    test('reads a Hebrew page whose prices sit on their own lines', () {
      // Act
      final text = WebsiteMenuLocator.menuText(
        _fixture('menu_page_separate_prices.html'),
      );

      // Assert: headers, dishes and descriptions; no nav, footer or price.
      expect(
        text,
        '''
סלטים:
סלט קיסר
- חסה, פרמזן וקרוטונים
סלט יווני
- עגבניות, מלפפון, פטה
עיקריות:
אנטריקוט
- 300 גרם עם צ׳יפס
פסטה ברוטב שמנת'''
            .trim(),
      );
    });

    test('reads an English page whose prices end each dish line', () {
      final text = WebsiteMenuLocator.menuText(
        _fixture('menu_page_inline_prices.html'),
      );

      expect(
        text,
        '''
Starters:
Caesar salad
- romaine, parmesan, croutons
Soup of the day
Mains:
Grilled salmon
Burger & fries'''
            .trim(),
      );
    });

    test('reads name / tags / price / description, dropping the tags and '
        'the screen-reader currency word (#480)', () {
      // Act
      final text = WebsiteMenuLocator.menuText(
        _fixture('name_price_description_menu.html'),
      );

      // Assert
      expect(
        text,
        '''
ראשונות:
חציל שרוף באש
- טחינה, שמן זית, עגבניות שרי ופלפל חריף
כרובית וברוקולי פריכים
- רוטב יוגורט, לימון כבוש ועשבי תיבול
עיקריות:
שניצל עוף
- פירורי לחם, תפוחי אדמה מעוכים וסלט ירוק
סטייק אנטריקוט
- 300 גרם, חמאת עשבים, צ׳יפס בצד'''
            .trim(),
      );
    });

    test('reads "מחיר: 89 שקלים" as a price (#480)', () {
      // Act
      final text = WebsiteMenuLocator.menuText(
        _fixture('price_label_menu.html'),
      );

      // Assert
      expect(
        text,
        '''
ארוחות בוקר:
ארוחת בוקר ישראלית
- ארוחת הבוקר מוגשת עם סלסלת לחמים, סלט קצוץ, גבינות וממרחים
שקשוקה
- עגבניות, פלפלים ושתי ביצים, מוגשת עם לחם
חביתת ירק
- שלוש ביצים, עשבי תיבול וסלט ירוק'''
            .trim(),
      );
    });

    test('a price followed by a currency word counts (#480)', () {
      // Act
      final text = WebsiteMenuLocator.menuText(
        '<p>Salad 42 shekels</p><p>Soup 30 שקלים</p><p>Steak 98 ש״ח</p>',
      );

      // Assert
      expect(text, 'Salad\nSoup\nSteak');
    });

    test('a street address is not a priced dish (#283)', () {
      // Act
      final text = WebsiteMenuLocator.menuText(
        '<p>Tel Aviv, Dizengoff 99</p><p>Salad 42</p><p>Soup 30</p>'
        '<p>Steak 98</p><p>רחוב הרצל 12</p>',
      );
      final notEnough = WebsiteMenuLocator.menuText(
        '<p>Tel Aviv, Dizengoff 99</p><p>Salad 42</p><p>Soup 30</p>'
        '<p>רח׳ אלנבי 5</p>',
      );

      // Assert
      expect(text, 'Salad\nSoup\nSteak');
      expect(notEnough, isNull);
    });

    test('a page with fewer than three prices is not a menu', () {
      expect(WebsiteMenuLocator.menuText(_fixture('no_menu.html')), isNull);
      expect(
        WebsiteMenuLocator.menuText('<p>Salad 40</p><p>Soup 30</p>'),
        isNull,
      );
    });

    test('inline: a lone description and multi-line gaps between dishes', () {
      const html =
          '<p>Kebab 50</p><p>With tahini, salad</p><p>Grill</p>'
          '<p>Steak 90</p><p>Aged 30 days</p><p>From the farm</p>'
          '<p>Desserts</p><p>Tiramisu 40</p><p>Classic</p>';

      expect(
        WebsiteMenuLocator.menuText(html),
        '''
Kebab
- With tahini, salad
Grill:
Steak
- Aged 30 days From the farm
Desserts:
Tiramisu'''
            .trim(),
      );
    });

    test('a price after a // separator is read (#718)', () {
      // Act
      final text = WebsiteMenuLocator.menuText(
        "<p>פוקצ'ת הבית // 28 ₪</p><p>קבב טלה // 62 ₪</p>"
        '<p>סלט אנדיב // 68 ₪</p>',
      );
      final oneSlash = WebsiteMenuLocator.menuText(
        '<p>Salad / 42</p><p>Soup/30</p><p>Steak ///98 NIS</p>',
      );

      // Assert
      expect(text, "פוקצ'ת הבית\nקבב טלה\nסלט אנדיב");
      expect(oneSlash, 'Salad\nSoup\nSteak');
    });

    test('two prices with a slash are still not a name and a price '
        '(#718)', () {
      // Act
      final text = WebsiteMenuLocator.menuText(
        '<p>35/30</p><p>28/20 ש"ח</p><p>Coffee 12/15</p><p>Tea 9/12 ₪</p>'
        '<p>Open 24/7</p>',
      );

      // Assert
      expect(text, isNull);
    });

    test('a description wrapped onto a second line is one description, and '
        'the heading after it is still a heading (#735)', () {
      // Act
      final text = WebsiteMenuLocator.menuText(
        _fixture('menu_page_wrapped_descriptions.html'),
      );

      // Assert
      expect(
        text,
        '''
ראשונות:
לחם הבית
- בציפוי שמן זית ומלח ים.
קרפצ'יו בקר
- פרוסות בקר דקות עם לימון, שמן זית ופלפל שחור מוגש עם רוקט ושבבי פרמזן
סלט עלים
- חסות, עשבי תיבול, אגוזים קלויים, ובצל סגול
טרטר דג
- דג ים טרי עם צ'ילי ירוק ושמן זית ובצל ירוק.
ריזוטו פטריות
- פטריות יער, ירקות שורש, יין לבן ופרמזן.
עיקריות:
אנטריקוט על העצם
- נתח מיושן על הגריל
פילה בקר 250 גרם
שיפודי פרגית'''
            .trim(),
      );
    });

    test('the last of several lines between dishes is a heading only when '
        'shaped like one (#735)', () {
      // Act: a long tail, a tail after an open comma, a lone line and a
      // tail ending a sentence, then a real heading after a two-line
      // description.
      final text = WebsiteMenuLocator.menuText(
        '<p>Steak 90</p><p>Aged thirty days on the bone</p>'
        '<p>served with chimichurri and fries</p>'
        '<p>Salad 40</p><p>Lettuce, radish, walnuts,</p><p>and feta</p>'
        '<p>Burger 60</p><p>House sauce.</p>'
        '<p>Soup 30</p><p>Roasted tomato and basil</p><p>with cream.</p>'
        '<p>Fish 80</p><p>Sea bass, lemon,</p><p>capers and herbs</p>'
        '<p>Desserts</p><p>Tiramisu 40</p>',
      );

      // Assert
      expect(
        text,
        '''
Steak
- Aged thirty days on the bone served with chimichurri and fries
Salad
- Lettuce, radish, walnuts, and feta
Burger
- House sauce.
Soup
- Roasted tomato and basil with cream.
Fish
- Sea bass, lemon, capers and herbs
Desserts:
Tiramisu'''
            .trim(),
      );
    });

    test('a price for a weight ends a dish line (#735)', () {
      // Act
      final text = WebsiteMenuLocator.menuText(
        "<p>פריים ריב // 65 ₪ ל100 ג'</p><p>אסאדו 58 ₪ ל-100 גרם</p>"
        '<p>נקניקיות 120 לק"ג</p><p>Prime rib 65 NIS per 100g</p>'
        '<p>Brisket 60 / 100 g.</p><p>Sausages 110 per kg</p>',
      );
      // A weight with no price before it, or a price for anything but a
      // weight, is still no priced line.
      final notWeights = WebsiteMenuLocator.menuText(
        '<p>Steak 300 גרם</p><p>Wine 35 per glass</p>'
        '<p>Platter 90 ל2</p><p>Salad 42</p><p>Soup 30</p>',
      );

      // Assert
      expect(text, 'פריים ריב\nאסאדו\nנקניקיות\nPrime rib\nBrisket\nSausages');
      expect(notWeights, isNull);
    });

    test('a price using every optional part is still found after a long '
        'name (#735, #268)', () {
      // Arrange: a label, currencies on both sides, a fraction and a
      // weight, each part with the whitespace it may carry: as many runs
      // as a match can span.
      const price =
          ' \u2003// \u2003מחיר \u2003: \u2003₪ \u20031.25 \u2003₪ \u2003ל '
          '\u2003- \u2003100 \u2003גר. \u2003';
      // One word of many runs, so the name still reads as a dish's.
      const name = 'Dish1x2y3z4w5v6u7t8s9r';

      // Act
      final text = WebsiteMenuLocator.menuText(
        '<p>Steak$price</p><p>Salad$price</p><p>$name$price</p>',
      );

      // Assert
      expect(text, 'Steak\nSalad\n$name');
    });

    test('a column of names, then a column of their prices, reads as '
        'pairs (#717)', () {
      // Act
      final text = WebsiteMenuLocator.menuText(
        _fixture('dish_column_with_accessibility_pdf.html'),
      );

      // Assert
      expect(
        text,
        '''
The restaurant menu:
חומוס עם גרגרים
חציל קלוי עם טחינה
סלט ירקות קצוץ
כבד עוף על הפלנצ'ה
שיפוד פרגית'''
            .trim(),
      );
    });

    test('two columns, each under its own header (#717)', () {
      // Act
      final text = WebsiteMenuLocator.menuText(
        '<p>סלטים</p><p>סלט ירוק</p><p>סלט טאבולה</p><p>סלט חצילים</p>'
        '<p>28 ₪</p><p>32 ₪</p><p>30 ₪</p>'
        '<p>עיקריות</p><p>שניצל</p><p>אנטריקוט</p><p>קבב</p><p>פרגיות</p>'
        '<p>62 ₪</p><p>118 ₪</p><p>64 ₪</p><p>72 ₪</p>',
      );

      // Assert
      expect(
        text,
        'סלטים:\nסלט ירוק\nסלט טאבולה\nסלט חצילים\n'
        'עיקריות:\nשניצל\nאנטריקוט\nקבב\nפרגיות',
      );
    });

    test('a long run of prices after one name is read in linear time '
        '(#717, #268)', () {
      // Arrange
      final html = '<p>Steak</p>${'<p>45 ₪</p>' * 40000}';
      final watch = Stopwatch()..start();

      // Act
      WebsiteMenuLocator.menuText(html);

      // Assert
      expect(watch.elapsed, lessThan(const Duration(seconds: 2)));
    });

    test('sizes on their own lines are no column (#717)', () {
      // Act: two sizes each, and three after just a name and description.
      final text = WebsiteMenuLocator.menuText(
        '<p>Pizza</p><p>Tomato, mozzarella</p><p>45</p><p>60</p>'
        '<p>Focaccia</p><p>Rosemary, sea salt</p><p>30</p><p>38</p>'
        '<p>Calzone</p><p>Ricotta, ham</p><p>48</p><p>58</p><p>66</p>',
      );

      // Assert
      expect(
        text,
        'Pizza\n- Tomato, mozzarella\nFocaccia\n- Rosemary, sea salt\n'
        'Calzone\n- Ricotta, ham',
      );
    });

    test('a price written ש”ח, or as two sizes with a currency, is a price '
        'line; bare sizes are not (#717)', () {
      // Act
      final text = WebsiteMenuLocator.menuText(
        '<p>Salad</p><p>42 ש”ח</p><p>Soup</p><p>30/24 ש”ח</p>'
        '<p>Steak</p><p>₪ 98/120</p>',
      );
      final dates = WebsiteMenuLocator.menuText(
        '<p>Jazz night</p><p>16/12</p><p>Wine tasting</p><p>20/12</p>'
        '<p>Brunch</p><p>27/12</p>',
      );

      // Assert
      expect(text, 'Salad\nSoup\nSteak');
      expect(dates, isNull);
    });

    test('separate: a single-line block is a dish with no description', () {
      const html =
          '<p>Olives</p><p>12</p><p>12</p><p>Bread</p><p>- warm</p>'
          '<p>15</p><p>:</p><p>9</p><p>Soup</p><p>30</p>';

      expect(
        WebsiteMenuLocator.menuText(html),
        '''
Olives
Bread
- warm
Soup'''
            .trim(),
      );
    });
  });

  group('WebsiteMenuLocator.menuText reads only the menu (#634)', () {
    const menu =
        '<p>מגוון ארוחות</p>'
        '<p>ארוחה ראשונה |</p><p>89</p><p>ביצים לבחירה, סלט טרי ולחם הבית.</p>'
        '<p>| ארוחה שנייה</p><p>75</p><p>שקשוקה חריפה, טחינה, סלט ולחם הבית.</p>'
        '<p>ארוחה קלה ·</p><p>65</p><p>טוסט עם גבינה, סלט קטן וקפה.</p>'
        '<p>ארוחה מתוקה /</p><p>32</p><p>יוגורט כבשים, גרנולה, פירות העונה ודבש.</p>';

    test('a zero count above the menu does not start it', () {
      // Arrange: the site's navigation, each link list closed by a
      // cart's or a search's count of 0.
      const html =
          '<header><p>הסיפור שלנו</p><p>סניפים</p><p>שירות לקוחות</p>'
          '<p>0</p><p>ניקוי</p><p>נמצאו תוצאות</p><p>לכל התוצאות</p>'
          '<p>₪0.00</p></header><main>$menu</main>';

      // Act
      final text = WebsiteMenuLocator.menuText(html);

      // Assert
      expect(text, isNot(contains('סניפים')));
      expect(text, isNot(contains('שירות לקוחות')));
      expect(text, startsWith('מגוון ארוחות:'));
    });

    test('a dish name loses a separator at either end', () {
      // Act
      final text = WebsiteMenuLocator.menuText('<main>$menu</main>');

      // Assert
      expect(
        text,
        '''
מגוון ארוחות:
ארוחה ראשונה
- ביצים לבחירה, סלט טרי ולחם הבית.
ארוחה שנייה
- שקשוקה חריפה, טחינה, סלט ולחם הבית.
ארוחה קלה
- טוסט עם גבינה, סלט קטן וקפה.
ארוחה מתוקה
- יוגורט כבשים, גרנולה, פירות העונה ודבש.'''
            .trim(),
      );
    });
  });

  group('WebsiteMenuLocator.menuText needs evidence of a menu (#577)', () {
    for (final name in <String>[
      'not_a_menu_events_calendar.html',
      'not_a_menu_news_headlines.html',
      'not_a_menu_reviews.html',
      'not_a_menu_table_of_contents.html',
    ]) {
      test('$name has priced lines but is not a menu', () {
        expect(WebsiteMenuLocator.menuText(_fixture(name)), isNull);
      });
    }

    test('every real menu fixture still reads', () {
      for (final name in <String>[
        'menu_page_inline_prices.html',
        'menu_page_separate_prices.html',
        'name_price_description_menu.html',
        'price_label_menu.html',
        'menu_page_double_slash_prices.html',
        'menu_page_wrapped_descriptions.html',
      ]) {
        expect(WebsiteMenuLocator.menuText(_fixture(name)), isNotNull);
      }
    });

    /// Two priced dishes that are evidence of a menu, then [extra].
    String? withTwoDishes(String extra) =>
        WebsiteMenuLocator.menuText('<p>Steak 90</p><p>Salmon 80</p>$extra');

    test('a third dish makes a menu of two', () {
      expect(withTwoDishes('<p>Burger 60</p>'), isNotNull);
      expect(withTwoDishes(''), isNull);
    });

    test('a year, a rating or a count is not a price', () {
      expect(withTwoDishes('<p>Opening night 2026</p>'), isNull);
      expect(withTwoDishes('<p>Opening night 1900</p>'), isNull);
      expect(withTwoDishes('<p>Rated 4.8</p>'), isNull);
      expect(withTwoDishes('<p>Extra egg 5</p>'), isNull);
      // 80 then 81: a count.
      expect(withTwoDishes('<p>Burger 81</p>'), isNull);
      // Neither a year nor a rating, nor one more than 80.
      expect(withTwoDishes('<p>Cellar 2100</p>'), isNotNull);
      expect(withTwoDishes('<p>Cellar 1899</p>'), isNotNull);
      expect(withTwoDishes('<p>Extra egg 5.5</p>'), isNotNull);
      expect(withTwoDishes('<p>Burger 80.5</p>'), isNotNull);
      expect(withTwoDishes('<p>Burger 82</p>'), isNotNull);
    });

    test('a price written with a currency or a label always counts', () {
      expect(withTwoDishes('<p>Espresso ₪4</p>'), isNotNull);
      expect(withTwoDishes('<p>Port 1977 NIS</p>'), isNotNull);
      expect(withTwoDishes('<p>Burger price: 81</p>'), isNotNull);
    });

    test('a count runs through prices on their own lines too', () {
      const days =
          '<p>Yoga</p><p>14</p><p>Pilates</p><p>15</p><p>Running</p><p>16</p>'
          '<p>Swimming</p><p>17</p>';
      expect(WebsiteMenuLocator.menuText(days), isNull);
      expect(
        WebsiteMenuLocator.menuText(days.replaceFirst('15', '25')),
        isNotNull,
      );
    });

    test('a dish name needs a two-letter word, and no ! or ?', () {
      expect(withTwoDishes('<p>ו 60</p>'), isNull);
      expect(withTwoDishes('<p>Book now! 60</p>'), isNull);
      expect(withTwoDishes('<p>Hungry? 60</p>'), isNull);
      expect(withTwoDishes('<p>Ox 60</p>'), isNotNull);
    });

    test('a name of more than twelve words is not a dish', () {
      final twelve = List<String>.filled(12, 'word').join(' ');
      expect(withTwoDishes('<p>$twelve 60</p>'), isNotNull);
      expect(withTwoDishes('<p>$twelve more 60</p>'), isNull);
    });

    test('a description over 300 characters is not a dish', () {
      // Sixty words, 300 characters: Burger's description, not a header.
      final fits = '${'abcd ' * 59}abcde';
      expect(fits.length, WebsiteMenuLocator.dishDescriptionMaxChars);
      String? burgerAbout(String about) => WebsiteMenuLocator.menuText(
        '<p>Steak 90</p><p>Burger 60</p><p>$about</p><p>Fries 20</p>',
      );

      expect(burgerAbout(fits), contains('Burger\n- abcd'));
      expect(burgerAbout('${fits}f'), isNull);
    });

    test('a name counts once', () {
      expect(withTwoDishes('<p>Salmon 60</p>'), isNull);
      expect(withTwoDishes('<p>Salmon 60</p><p>Tuna 70</p>'), isNotNull);
    });
  });

  group('JsonLdMenuMapper', () {
    test('items directly on a Menu go under the menu name', () {
      final categories = JsonLdMenuMapper.categoriesFrom(<Object?>[
        <String, Object?>{
          '@type': <Object?>['Menu', 'CreativeWork'],
          'hasMenuItem': <Object?>[
            <String, Object?>{'@type': 'MenuItem', 'name': 'Soup'},
            'not an item',
          ],
        },
      ]);

      expect(categories!.single.name, 'Menu');
      expect(categories.single.dishes.single.name, 'Soup');
    });

    test('a menu with no named item is no menu', () {
      expect(
        JsonLdMenuMapper.categoriesFrom(<Object?>[
          <String, Object?>{'@type': 'Menu', 'hasMenuItem': <Object?>[]},
          42,
        ]),
        isNull,
      );
    });

    test('hasMenu may be an object with a url, or a Menu with its own url', () {
      expect(
        JsonLdMenuMapper.menuUrlFrom(<Object?>[
          <String, Object?>{
            'hasMenu': <String, Object?>{'url': 'https://x.example/m'},
          },
        ], _home),
        Uri.parse('https://x.example/m'),
      );
      expect(
        JsonLdMenuMapper.menuUrlFrom(<Object?>[
          <String, Object?>{'@type': 'Menu', 'url': '/food'},
        ], _home),
        Uri.parse('https://cafe-noir.example/food'),
      );
    });

    test('a non-http or malformed hasMenu is ignored', () {
      expect(
        JsonLdMenuMapper.menuUrlFrom(<Object?>[
          <String, Object?>{'hasMenu': 'mailto:a@b.c'},
          <String, Object?>{'hasMenu': 'http://[bad'},
          <String, Object?>{'hasMenu': 7},
        ], _home),
        isNull,
      );
    });

    test('a hasMenu or Menu url on a platform is skipped (#603)', () {
      expect(
        JsonLdMenuMapper.menuUrlFrom(<Object?>[
          <String, Object?>{'hasMenu': 'https://ontopo.co.il/en/x/menu'},
          <String, Object?>{'@type': 'Menu', 'url': 'https://tabit.us/m'},
        ], _home),
        isNull,
      );
      expect(
        JsonLdMenuMapper.menuUrlFrom(<Object?>[
          <String, Object?>{
            'hasMenu': <String, Object?>{'@id': 'https://pay.tabit.cloud/m'},
          },
          <String, Object?>{'@type': 'Menu', 'url': '/food'},
        ], _home),
        Uri.parse('https://cafe-noir.example/food'),
      );
    });
  });
}
