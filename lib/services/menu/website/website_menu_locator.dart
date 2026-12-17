import 'package:flutter/foundation.dart';
import 'package:ketoclub/models/menu.dart';
import 'package:ketoclub/services/menu/website/json_ld_menu_mapper.dart';
import 'package:ketoclub/services/menu/website/website_html.dart';
import 'package:ketoclub/utils/constants.dart';
import 'package:ketoclub/utils/platform_hosts.dart';
import 'package:ketoclub/utils/text_normaliser.dart';

/// Where [WebsiteMenuLocator.locate] found a page's menu (D19).
@immutable
sealed class MenuLocation {
  /// Subclasses only.
  const new();
}

/// The page carries a schema.org menu with items: step 1.
final class JsonLdMenuFound extends MenuLocation {
  /// Creates a location holding [categories].
  const new(this.categories);

  /// The menu's sections and items, mapped by [JsonLdMenuMapper].
  final List<MenuCategory> categories;
}

/// The page links to its menu — a menu page or a PDF: step 2.
final class MenuLinkFound extends MenuLocation {
  /// Creates a location pointing at [uri]; [ownTextFirst] when the page's
  /// own text goes before it.
  const new(this.uri, {this.ownTextFirst = false});

  /// The menu page or PDF to fetch next.
  final Uri uri;

  /// Whether the page's own text, when it reads as a menu, is taken before
  /// [uri] is fetched: the page's own address names the menu (`/menu/`,
  /// `/תפריט-ערב/`, #726), so it is the menu the person meant, or the page
  /// is Hebrew and [uri] is its menu in another language, with no Hebrew
  /// twin linked (#716). The link is still followed when the page's text
  /// holds no menu.
  final bool ownTextFirst;

  /// Whether [uri] names a PDF.
  bool get isPdf => uri.path.toLowerCase().endsWith('.pdf');
}

/// Neither: the page's own text is all there is to read: step 3.
final class NoMenuLink extends MenuLocation {
  /// The one instance.
  const new();
}

/// Finds a restaurant page's menu (architecture.md D19; issue #181), and
/// reads a menu out of a page's text.
///
/// Pure: no I/O and nothing throws, so it runs the same on every platform
/// whichever way the page was fetched (the backend on web, directly on a
/// phone, D17). [locate] tries, in order:
///
/// 1. JSON-LD `Menu` / `MenuSection` / `MenuItem` markup with named items.
/// 2. A link to the menu: the JSON-LD `hasMenu` URL first, then the page's
///    own links whose address or text says "menu" or "תפריט", or that end
///    in `.pdf`. A menu-named PDF comes first, then a page whose own
///    address names the menu (`/menu/food`, `/dairy_menu/`), then a page
///    only its link text names (an events page linked as "תפריט בהתאמה",
///    #480), then any PDF, each group in page order. A page link must stay
///    on the same site (`www.` aside); a PDF may live elsewhere (menus are
///    often on a file host). A link back to the page itself is skipped.
///    So is a link to a delivery or reservation platform, in the JSON-LD
///    or on the page ([isPlatformLink]: Wolt, 10bis, Tabit, Ontopo; issue
///    #603): their terms forbid copying their menus, so such a link is
///    treated as absent and never fetched. A link to an image
///    ([imageExtensions]) is never a menu page either: the reader cannot
///    read one (#716). Nor is a link whose text or address names another
///    kind of document ([nonMenuDocumentWords]: an accessibility
///    statement, terms, a privacy policy; #717), which Israeli sites
///    publish as a PDF on every page.
///
///    On a Hebrew page ([pageLanguage]), a link marked as another language
///    ([linkLanguages]) ranks below every menu-named link that is Hebrew
///    or unmarked, though still above a PDF nothing names (#716): a Hebrew
///    menu page's `EN` switcher to `/en/menu-2/` is its menu in English,
///    which KetoClub cannot classify yet. When such a link is still the
///    best, its Hebrew twin is taken instead: the same address without its
///    language mark, when the page links it. With no twin, the link is kept
///    but marked [MenuLinkFound.ownTextFirst], so the page's own text is
///    read first. A page in any other language ranks its links as before.
///
///    On a page whose own address names the menu ([menuWords] in its path:
///    `/menu/`, `/תפריט-ערב/`), every link found is marked
///    [MenuLinkFound.ownTextFirst] (#726): a pasted menu page, or a seed
///    row's chosen one, is the menu the person meant, read before its tabs
///    to the other menus. The link is followed only when the page's own
///    text holds no menu.
/// 3. Nothing: the caller reads the page itself with [menuText].
abstract final class WebsiteMenuLocator {
  /// Where [html], fetched from [pageUrl], keeps its menu.
  static MenuLocation locate(String html, Uri pageUrl) {
    final blocks = WebsiteHtml.jsonLdBlocks(html);
    final categories = JsonLdMenuMapper.categoriesFrom(blocks);
    if (categories != null) return JsonLdMenuFound(categories);

    // A menu page's own text is read before any link it has (#726).
    final menuPage = _pathNamesMenu(pageUrl);
    final fromJsonLd = JsonLdMenuMapper.menuUrlFrom(blocks, pageUrl);
    if (fromJsonLd != null && !_samePage(fromJsonLd, pageUrl)) {
      return MenuLinkFound(fromJsonLd, ownTextFirst: menuPage);
    }

    final links = WebsiteHtml.links(html, pageUrl);
    final languages = linkLanguages(links);
    // The page's language is read only when a link is marked with another
    // language than Hebrew.
    bool? hebrewPage;
    bool isHebrewPage() => hebrewPage ??= pageLanguage(html) == _hebrew;

    PageLink? best;
    var bestRank = 0;
    var bestOther = false;
    for (final (index, link) in links.indexed) {
      if (_samePage(link.uri, pageUrl) ||
          isPlatformLink(link.uri) ||
          _isImage(link.uri) ||
          _namesNonMenuDocument(link)) {
        continue;
      }
      final isPdf = link.uri.path.toLowerCase().endsWith('.pdf');
      final addressNamed = _addressNamesMenu(link);
      final named = addressNamed || _textNamesMenu(link);
      if (!isPdf && !(named && _sameSite(link.uri, pageUrl))) continue;
      final score = isPdf ? (named ? 4 : 1) : (addressNamed ? 3 : 2);
      final language = languages[index];
      final other = language != null && language != _hebrew && isHebrewPage();
      final rank =
          score + (score > 1 ? _namedRank : 0) + (other ? 0 : _ownRank);
      if (rank > bestRank) {
        best = link;
        bestRank = rank;
        bestOther = other;
      }
    }
    if (best == null) return const NoMenuLink();
    if (bestOther) {
      final twin = _hebrewTwin(best, links, languages, pageUrl);
      return twin != null
          ? MenuLinkFound(twin, ownTextFirst: menuPage)
          : MenuLinkFound(best.uri, ownTextFirst: true);
    }
    return MenuLinkFound(best.uri, ownTextFirst: menuPage);
  }

  /// What a menu-named link adds to its score in [locate]'s ranking: any
  /// of them, in either language, beats a PDF nothing names (`today.pdf`;
  /// an accessibility statement is no candidate at all, #717).
  static const int _namedRank = 20;

  /// What a link adds to its score in [locate]'s ranking unless it is
  /// marked as another language than a Hebrew page's own (#716).
  static const int _ownRank = 10;

  static const String _hebrew = 'he';

  /// The words that mark a link as the menu, in its address or its text.
  static const List<String> menuWords = <String>['menu', 'תפריט'];

  /// The endings of an image's address (#716): a menu link to a picture
  /// (`תפריט טעימות` → `tasting.png`) is never fetched as a page. A menu
  /// that is only pictures is the Scan tab's.
  static const List<String> imageExtensions = <String>[
    '.png',
    '.jpg',
    '.jpeg',
    '.gif',
    '.webp',
    '.avif',
    '.svg',
  ];

  static bool _isImage(Uri uri) {
    final path = uri.path.toLowerCase();
    return imageExtensions.any(path.endsWith);
  }

  /// Words that name a document other than a menu, in a link's text or
  /// its address (#717): an accessibility statement (`הצהרת נגישות`, which
  /// Israeli law has every site publish, often as a PDF), terms of use
  /// (`תקנון`) and a privacy policy (`מדיניות פרטיות`). Such a link is
  /// never a menu candidate, even when it is the page's only PDF, nor is
  /// an accessibility toolbar's `תפריט נגישות`.
  static const List<String> nonMenuDocumentWords = <String>[
    'נגישות',
    'accessibility',
    'תקנון',
    'terms',
    'פרטיות',
    'privacy',
  ];

  static bool _namesNonMenuDocument(PageLink link) {
    final text = link.text.toLowerCase();
    final address = _decodePath(link.uri.path).toLowerCase();
    return nonMenuDocumentWords.any(
      (word) => text.contains(word) || address.contains(word),
    );
  }

  /// The language codes a link can be marked with (#716): an `hreflang`,
  /// a `lang=` query value, an `en.` subdomain, a `/en/` or `/en-us/` path
  /// segment, or link text that is the code alone (`EN`). `iw` is read as
  /// `he`, its old code.
  static const List<String> languageCodes = <String>[
    'he',
    'iw',
    'en',
    'ar',
    'ru',
    'fr',
    'es',
    'de',
    'it',
  ];

  /// Names of a language that mark a link as that language when its
  /// address or text holds them (`/english-menu/`, `English Menu`,
  /// `תפריט באנגלית`; #716), in the order they are tried.
  static const Map<String, String> languageNames = <String, String>{
    'english': 'en',
    'אנגלית': 'en',
    'hebrew': 'he',
    'עברית': 'he',
  };

  /// The query parameters whose value names the page's language
  /// (`?lang=en`; #716).
  static const List<String> languageParameters = <String>[
    'lang',
    'language',
    'locale',
  ];

  /// The language [html]'s visible text is written in (#716): `he` when
  /// at least as many of its [WebsiteHtml.lines] hold a Hebrew letter as
  /// hold a Latin letter and no Hebrew one, `en` when more do, else null
  /// (a page with no letters). A tie is Hebrew, as a menu's is (D40).
  /// The text decides, not `<html lang>`, which a Hebrew WordPress site
  /// often leaves at `en-US`.
  static String? pageLanguage(String html) {
    var hebrew = 0;
    var latin = 0;
    for (final line in WebsiteHtml.lines(html)) {
      if (TextNormaliser.containsHebrew(line)) {
        hebrew += 1;
      } else if (_latinLetter.hasMatch(line)) {
        latin += 1;
      }
    }
    if (hebrew == 0 && latin == 0) return null;
    return hebrew >= latin ? _hebrew : 'en';
  }

  /// A Latin letter: ASCII, Latin-1 Supplement without × and ÷, and Latin
  /// Extended-A and -B, as `utils/menu_language.dart` reads one.
  static final RegExp _latinLetter = RegExp('[A-Za-zÀ-ÖØ-öø-ɏ]');

  /// The language each of [links] is marked with, or null (#716), in
  /// order:
  ///
  /// 1. its `hreflang` (`en-US` is `en`);
  /// 2. its address: a `lang`/`language`/`locale` query value, a language
  ///    subdomain (`en.cafe.example`), a path segment that is a code
  ///    (`/en/`, `/en-us/`), or a language's name in the path
  ///    (`/english-menu/`);
  /// 3. its text: a code alone (`EN`) or a language's name (`English
  ///    Menu`, `באנגלית`);
  /// 4. the script of its text, when the page labels its menu links in
  ///    both scripts: a page with `תפריט` and `MENU` links means its
  ///    Latin-script menu link is the English one. Without a Hebrew label
  ///    beside it, a Latin `Menu` is only how the site names its menu.
  static List<String?> linkLanguages(List<PageLink> links) {
    var hebrewLabel = false;
    var latinLabel = false;
    for (final link in links) {
      if (!_textNamesMenu(link)) continue;
      if (TextNormaliser.containsHebrew(link.text)) {
        hebrewLabel = true;
      } else if (_latinLetter.hasMatch(link.text)) {
        latinLabel = true;
      }
    }
    final scripts = hebrewLabel && latinLabel;
    return <String?>[
      for (final link in links) _linkLanguage(link, scripts: scripts),
    ];
  }

  static String? _linkLanguage(PageLink link, {required bool scripts}) {
    final marked =
        _tagLanguage(link.hreflang) ??
        _addressLanguage(link.uri) ??
        _textLanguage(link.text);
    if (marked != null || !scripts) return marked;
    if (TextNormaliser.containsHebrew(link.text)) return _hebrew;
    return _latinLetter.hasMatch(link.text) ? 'en' : null;
  }

  /// The language a tag names (`en-US`, `he_IL`): its first subtag, when
  /// that is one of [languageCodes].
  static String? _tagLanguage(String tag) {
    final primary = tag.trim().toLowerCase().split(_subtagMark).first;
    return _codeLanguage(primary);
  }

  static final RegExp _subtagMark = RegExp('[-_]');

  /// [code] as a language, when it is one of [languageCodes].
  static String? _codeLanguage(String code) {
    if (!languageCodes.contains(code)) return null;
    return code == 'iw' ? _hebrew : code;
  }

  /// The language [segment] (a path segment, a host label, a link's text)
  /// is the code of: `en`, `EN`, `en-us`, `en_GB`.
  static String? _segmentLanguage(String segment) {
    final match = _languageSegment.firstMatch(segment.toLowerCase());
    return match == null ? null : _codeLanguage(match.group(1)!);
  }

  static final RegExp _languageSegment = RegExp(
    r'^([a-z]{2})(?:[-_][a-z]{2})?$',
  );

  /// The language [uri]'s address is marked with (step 2 of
  /// [linkLanguages]).
  static String? _addressLanguage(Uri uri) {
    for (final parameter in uri.query.split('&')) {
      final equals = parameter.indexOf('=');
      if (equals < 0) continue;
      final name = parameter.substring(0, equals).toLowerCase();
      if (!languageParameters.contains(name)) continue;
      final language = _tagLanguage(parameter.substring(equals + 1));
      if (language != null) return language;
    }
    final labels = uri.host.toLowerCase().split('.');
    if (labels.length > 2) {
      final language = _segmentLanguage(labels.first);
      if (language != null) return language;
    }
    for (final segment in uri.path.split('/')) {
      final language = _segmentLanguage(segment);
      if (language != null) return language;
    }
    return _namedLanguage(_decodePath(uri.path).toLowerCase());
  }

  /// The language [text], a link's label, is marked with (step 3 of
  /// [linkLanguages]).
  static String? _textLanguage(String text) =>
      _segmentLanguage(text.trim()) ?? _namedLanguage(text.toLowerCase());

  /// The language whose name [text] (lower-cased) holds first in
  /// [languageNames]' order.
  static String? _namedLanguage(String text) {
    for (final MapEntry(key: name, value: language) in languageNames.entries) {
      if (text.contains(name)) return language;
    }
    return null;
  }

  /// The link in the page's own language that [link] is the other-language
  /// copy of (#716): on the same site, marked with no other language, and
  /// at [link]'s address with its language segments and query values
  /// dropped (`/en/menu/` → `/menu/`, `/menu?lang=en` → `/menu`). Null
  /// when [link]'s address carries no such mark, when the page links no
  /// such twin, or when the twin is the page itself, whose own text is
  /// then read first.
  static Uri? _hebrewTwin(
    PageLink link,
    List<PageLink> links,
    List<String?> languages,
    Uri pageUrl,
  ) {
    final twin = _withoutLanguage(link.uri);
    if (twin == null) return null;
    for (final (index, candidate) in links.indexed) {
      final language = languages[index];
      if ((language != null && language != _hebrew) ||
          isPlatformLink(candidate.uri) ||
          !_sameSite(candidate.uri, link.uri) ||
          _trimSlash(candidate.uri.path) != twin.$1 ||
          candidate.uri.query != twin.$2) {
        continue;
      }
      return _samePage(candidate.uri, pageUrl) ? null : candidate.uri;
    }
    return null;
  }

  /// [uri]'s path, without a trailing `/`, and its query, with its
  /// language path segments and language query parameters dropped; null
  /// when it has neither.
  static (String, String)? _withoutLanguage(Uri uri) {
    final segments = uri.path.split('/');
    final path = <String>[
      for (final segment in segments)
        if (_segmentLanguage(segment) == null) segment,
    ];
    final parameters = uri.query.isEmpty ? <String>[] : uri.query.split('&');
    final query = <String>[
      for (final parameter in parameters)
        if (!_isLanguageParameter(parameter)) parameter,
    ];
    if (path.length == segments.length && query.length == parameters.length) {
      return null;
    }
    return (_trimSlash(path.join('/')), query.join('&'));
  }

  static bool _isLanguageParameter(String parameter) {
    final equals = parameter.indexOf('=');
    return equals >= 0 &&
        languageParameters.contains(
          parameter.substring(0, equals).toLowerCase(),
        );
  }

  /// The fewest priced lines a page needs before its text is read as a
  /// menu, and the fewest of the dishes it reads that must be evidence of
  /// one (#577, [menuText]): a homepage with one "from 45" line is not one.
  static const int minPricedLines = 3;

  /// The most words a dish's name may have and still count as evidence of
  /// a menu (#577): a news headline or a review sentence is longer.
  static const int dishNameMaxWords = 12;

  /// The most characters a dish's description may have and still count as
  /// evidence of a menu (#577): an article's teaser or a chapter's
  /// introduction is prose, not a description.
  static const int dishDescriptionMaxChars = 300;

  /// The largest number written without a currency that reads as a star
  /// rating or a step rather than a price (#577): a review's "4.8".
  static const int ratingMax = 5;

  /// A line that is only a price: an optional `מחיר:`/`price:` label, an
  /// optional currency, the number, an optional currency (one source with
  /// a paste's, [priceCurrencySource]: `₪`, `ש"ח`, `שקלים`, `shkalim`).
  /// Two sizes' prices with a slash (`35/30 ש"ח`, #717) are one price
  /// line too, but only with a currency: a bare `16/12` is as likely a
  /// date.
  static final RegExp _priceOnly = RegExp(
    r'^(?:(?:מחיר|price)\s*:?\s*)?(?:'
    '(?:$priceCurrencySource'
    r'\s*)?'
    '$_amount'
    r'\s*(?:'
    '$priceCurrencySource)?'
    '|$priceCurrencySource'
    r'\s*'
    '$_sizes'
    r'\s*(?:'
    '$priceCurrencySource)?'
    '|$_sizes'
    r'\s*'
    '$priceCurrencySource)\$',
    caseSensitive: false,
  );

  /// A price's number: `45`, `45.90`, `45,90`.
  static const String _amount = r'\d{1,4}(?:[.,]\d{1,2})?';

  /// Two sizes' prices or more with a slash: `35/30` (#717).
  static const String _sizes = '$_amount(?:\\s*/\\s*$_amount)+';

  /// A price ending a dish line, after a separator: whitespace, or a run of
  /// the marks `-`, `–`, `—`, `:`, `.`, `…`, `|` and `/` with optional
  /// whitespace around it (`פוקצ'ת הבית // 28 ₪`, #718). The price may be
  /// for a weight ([_perWeight], `פריים ריב // 65 ₪ ל100 ג'`, #735).
  static final RegExp _trailingPrice = RegExp(
    r'(?:\s+|\s*[-–—:.…|/]+\s*)(?:(?:מחיר|price)\s*:?\s*)?(?:'
    '$priceCurrencySource'
    r'\s*)?\d{1,4}(?:[.,]\d{1,2})?(?:\s*'
    '$priceCurrencySource'
    ')?(?:'
    '$_perWeight'
    r')?\s*$',
    caseSensitive: false,
  );

  /// The weight a price is for, after it (#735): `ל` ("per"), `per` or
  /// `/`, an optional dash, an optional amount and a unit of weight
  /// (`ל100 ג'`, `ל-100 גרם`, `לק"ג`, `per 100g`, `/kg`). A price for a
  /// glass, a person or two is not read: only a weight is.
  static const String _perWeight =
      r'\s*(?:ל|per|/)\s*-?\s*(?:\d{1,4}\s*)?'
      r'(?:גרם|גר|ג|ק"ג|ק״ג|קילו|kg|grams?|gr|g)[\x27׳.]?';

  /// Where a [_trailingPrice] match can start (#268; the Python port's
  /// `_SEPARATOR_RUN_START`). `firstMatch` tries every position, and on a
  /// long run of dashes or spaces each try scans the rest of the run:
  /// quadratic time or worse. The separator opens with whitespace or a
  /// dash-like mark, and a match starting inside a run of either also
  /// starts at the run's first character, so only run starts are tried.
  static final RegExp _separatorRunStart = RegExp(
    r'(?<!\s)\s|(?<![-–—:.…|/])[-–—:.…|/]',
  );

  /// One maximal run of whitespace, marks, digits or anything else. A
  /// match ends the line and spans at most twenty-four of them (the
  /// separator 3, a `מחיר:` label and its spaces 4, a leading currency and
  /// space 2, whole part 1, fraction 2, currency and its space 2, a weight
  /// 9: space, `ל`, space, dash, space, amount, space, unit, full stop;
  /// trailing space 1; #480, #735), so only the line's last [_priceRuns]
  /// runs are tried.
  static final RegExp _run = RegExp(r'\s+|[-–—:.…|/]+|\d+|[^\d\s\-–—:.…|/]+');
  static const int _priceRuns = 25;

  /// `_trailingPrice.firstMatch(line)`, in linear time (#268): the same
  /// match, found by trying only the starts it can have.
  static RegExpMatch? _trailingPriceIn(String line) {
    final runStarts = <int>[for (final run in _run.allMatches(line)) run.start];
    final first = runStarts.length < _priceRuns
        ? 0
        : runStarts[runStarts.length - _priceRuns];
    for (final start in _separatorRunStart.allMatches(line, first)) {
      final match = _trailingPrice.matchAsPrefix(line, start.start);
      if (match != null) return match as RegExpMatch;
    }
    return null;
  }

  /// A dietary tag on a line of its own (`מנה צמחונית`, `ללא גלוטן`,
  /// `vegan`, `GF`): dropped before a page is read, so it never shifts a
  /// dish's name into a header (#480).
  static final RegExp _dietaryTag = RegExp(
    r'^\(?(?:(?:מנה\s+)?(?:צמחונית|צמחוני|טבעונית|טבעוני|חריפה|חריף'
    r'|(?:ללא|נטול(?:ת)?)\s+גלוטן)|vegan|vegetarian|veggie|spicy|v|vg|gf|df'
    r'|gluten[\s-]free|dairy[\s-]free)\)?$',
    caseSensitive: false,
  );

  /// A street address with a number, which ends in a number like a priced
  /// dish does (`Tel Aviv, Dizengoff 99`, `רחוב הרצל 12`, #283): a street
  /// word, or a city before a comma.
  static final RegExp _address = RegExp(
    r'(?:^|[\s,(])(?:רחוב|רח[\x27׳"]|שד[\x27׳"]|שדרות|דרך|כיכר|סמטת)\s'
    r'|\b(?:st|street|ave|avenue|road|rd|blvd|boulevard)\b'
    r'|^(?:tel[\s-]aviv(?:[\s-]yafo)?|jerusalem|haifa|herzliya|ramat[\s-]gan'
    r'|givatayim|holon|bat[\s-]yam|petah[\s-]tikva|ra\x27?anana|kfar[\s-]saba'
    r'|netanya|rishon[\s-]le[\s-]?zion|rehovot|ashdod|ashkelon'
    r'|be\x27?er[\s-]sheva|eilat|modi\x27?in|hod[\s-]hasharon'
    r'|ramat[\s-]hasharon|תל[\s-]אביב(?:[\s-]יפו)?|ירושלים|חיפה|הרצליה'
    r'|רמת[\s-]גן|גבעתיים|חולון|בת[\s-]ים|פתח[\s-]תקו?וה|רעננה|כפר[\s-]סבא'
    r'|נתניה|ראשון[\s-]לציון|רחובות|אשדוד|אשקלון|באר[\s-]שבע|אילת|מודיעין'
    r'|הוד[\s-]השרון|רמת[\s-]השרון)\s*,',
    caseSensitive: false,
  );
  static final RegExp _letter = RegExp(r'\p{L}', unicode: true);
  static final RegExp _endsInDigit = RegExp(r'[\d\-–/]$');
  static final RegExp _bullet = RegExp(r'^[-•*·▪►]+\s*');
  static final RegExp _lowercaseStart = RegExp(r'^\p{Ll}', unicode: true);
  static final RegExp _whitespace = RegExp(r'\s+');

  /// The page's menu as lines `TextMenuSource.parse` reads — a header per
  /// `Name:` line, a dish per line, its description on a `- ` line after
  /// it — or null when fewer than [minPricedLines] of the dishes it reads
  /// are evidence of a menu (#577; [_Evidence]).
  ///
  /// Prices are how a menu is told apart from the rest of a page, and
  /// only the stretch from the first priced line to the last is read, so
  /// navigation above and contact details below never become dishes. A
  /// page whose prices sit on their own lines ("Caesar salad" /
  /// "romaine, parmesan" / "52") reads each price as closing a dish:
  /// the line before it is the description when there are two, and a
  /// third line before those is a section header; a run of names followed
  /// by a run of as many prices is read pair by pair (#717). A page whose
  /// prices end the dish line ("Caesar salad 52", "Prime rib 65 per
  /// 100g") reads each priced line as a dish, and the lines after it as
  /// its description, except a short last line (three words, no comma)
  /// right before the next dish, which is a header, unless it ends a
  /// sentence with a full stop or follows a line ending in a comma: then
  /// it is the description wrapped onto a second line (#735). Nothing
  /// after the last priced dish is read: that is the page's footer. The
  /// prices themselves are dropped, as a paste's are (D18).
  static String? menuText(String html) {
    final lines = <String>[
      for (final line in WebsiteHtml.lines(html))
        if (!_dietaryTag.hasMatch(line) && !_isCounter(line)) line,
    ];
    var priceOnly = 0;
    var inline = 0;
    for (final line in lines) {
      if (_priceOnly.hasMatch(line)) {
        priceOnly += 1;
      } else if (_inlineDish(line) != null) {
        inline += 1;
      }
    }
    if (priceOnly + inline < minPricedLines) return null;
    final (out, evidence) = priceOnly < inline
        ? _fromInlinePrices(lines)
        : _priceFollowsName(lines)
        ? _fromNameThenPrice(lines)
        : _fromSeparatePrices(lines);
    if (evidence.count < minPricedLines) return null;
    return out.isEmpty ? null : out.join('\n');
  }

  /// Whether [line] is a price-only line that reads zero: a cart's or
  /// basket's count (`0`, `₪0.00`; #634). No menu sells a dish for
  /// nothing, and such a count above the menu would start the stretch
  /// read at the site's navigation.
  static bool _isCounter(String line) =>
      _priceOnly.hasMatch(line) && !_nonZeroDigit.hasMatch(line);
  static final RegExp _nonZeroDigit = RegExp('[1-9]');

  /// The price-only lines of [lines], in page order.
  static List<String> _pricesOnly(List<String> lines) => <String>[
    for (final line in lines)
      if (_priceOnly.hasMatch(line)) line,
  ];

  /// The runs of lines between price-only lines: one more run than there
  /// are prices, the first before the first price, the last after the
  /// last.
  static List<List<String>> _runsBetweenPrices(List<String> lines) {
    final runs = <List<String>>[<String>[]];
    for (final line in lines) {
      if (_priceOnly.hasMatch(line)) {
        runs.add(<String>[]);
      } else {
        runs.last.add(line);
      }
    }
    return runs;
  }

  /// Whether the page sets each price straight under the dish's name, with
  /// the description after it (`name / 67 / description`, #480), rather
  /// than after the description: the line after a price is longer than
  /// the line before it for most prices.
  static bool _priceFollowsName(List<String> lines) {
    final runs = _runsBetweenPrices(lines);
    var after = 0;
    var before = 0;
    for (var i = 0; i + 1 < runs.length; i++) {
      if (runs[i].isEmpty || runs[i + 1].isEmpty) continue;
      final wordsBefore = runs[i].last.split(_whitespace).length;
      final wordsAfter = runs[i + 1].first.split(_whitespace).length;
      if (wordsAfter > wordsBefore) {
        after += 1;
      } else if (wordsAfter < wordsBefore) {
        before += 1;
      }
    }
    return after > before;
  }

  /// A page read as `name / price / description`: each price closes the
  /// line before it as a dish name; the first line after it is that
  /// dish's description; a short line between that and the next name is
  /// a section header, and any longer one joins the description. Nothing
  /// after the last dish's description is read.
  static (List<String>, _Evidence) _fromNameThenPrice(List<String> lines) {
    final out = <String>[];
    final runs = _runsBetweenPrices(lines);
    // The price between runs `i` and `i + 1` closes the name run `i` ends
    // with.
    final evidence = _Evidence(_pricesOnly(lines));
    String? name;
    for (var i = 0; i < runs.length; i++) {
      final run = runs[i];
      final isLast = i == runs.length - 1;
      final description = <String>[];
      var rest = run;
      if (name != null && run.isNotEmpty) {
        description.add(run.first);
        rest = run.sublist(1);
      }
      String? next;
      String? header;
      if (!isLast && rest.isNotEmpty) {
        next = rest.last;
        final between = rest.sublist(0, rest.length - 1);
        if (between.isNotEmpty && _looksLikeHeader(between.last)) {
          header = between.last;
          description.addAll(between.sublist(0, between.length - 1));
        } else {
          description.addAll(between);
        }
      }
      final current = name;
      if (current != null) {
        _emitDish(out, current, description, evidence, i - 1);
      }
      if (header != null) _emitHeader(out, header);
      name = next;
    }
    return (out, evidence);
  }

  /// A page read as `name / description / price`: each price closes the
  /// line before it as a dish name, or the two lines before it as a name
  /// and its description, with a third line before those as a section
  /// header. A run of at least [minPricedLines] prices on their own lines
  /// right after as many lines with none is a column (#717): the page
  /// lists its dishes' names, then their prices in the same order, so the
  /// run's prices close that many names, one each, and a short line before
  /// the names is their header. Two sizes' prices on lines of their own
  /// are no column (the run is too short), and nor are three after just a
  /// name and its description (the run is longer than the lines before
  /// it); three after a header, a name and a description would read as
  /// one, the price of reading a column at all.
  static (List<String>, _Evidence) _fromSeparatePrices(List<String> lines) {
    final out = <String>[];
    final evidence = _Evidence(_pricesOnly(lines));
    final isPrice = <bool>[for (final line in lines) _priceOnly.hasMatch(line)];
    var price = -1;
    var pending = <String>[];
    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      if (!isPrice[i]) {
        pending.add(line);
        continue;
      }
      final block = pending;
      pending = <String>[];
      // The run is counted only as far as one past the lines before it,
      // so every line is looked at a bounded number of times (#268).
      var run = 1;
      while (run <= block.length &&
          i + run < lines.length &&
          isPrice[i + run]) {
        run += 1;
      }
      if (run >= minPricedLines && run <= block.length) {
        final names = block.length - run;
        if (names > 0 && _looksLikeHeader(block[names - 1])) {
          _emitHeader(out, block[names - 1]);
        }
        for (final name in block.sublist(names)) {
          price += 1;
          _emitDish(out, name, const <String>[], evidence, price);
        }
        i += run - 1;
        continue;
      }
      price += 1;
      if (block.isEmpty) continue;
      if (block.length == 1) {
        _emitDish(out, block[0], const <String>[], evidence, price);
      } else {
        if (block.length >= 3) _emitHeader(out, block[block.length - 3]);
        _emitDish(
          out,
          block[block.length - 2],
          <String>[block.last],
          evidence,
          price,
        );
      }
    }
    return (out, evidence);
  }

  static (List<String>, _Evidence) _fromInlinePrices(List<String> lines) {
    final out = <String>[];
    final dishes = <(String, String)?>[
      for (final line in lines) _inlineDish(line),
    ];
    final evidence = _Evidence(<String>[
      for (final dish in dishes)
        if (dish != null) dish.$2,
    ]);
    var between = <String>[];
    var description = <String>[];
    var haveDish = false;
    String? name;
    var price = -1;

    void closeDish() {
      final current = name;
      if (current != null) {
        _emitDish(out, current, description, evidence, price);
      }
      name = null;
      description = <String>[];
    }

    for (var i = 0; i < lines.length; i++) {
      final dish = dishes[i];
      if (dish == null) {
        between.add(lines[i]);
        continue;
      }
      final dishName = dish.$1;
      if (!haveDish) {
        if (between.isNotEmpty && _looksLikeHeader(between.last)) {
          _emitHeader(out, between.last);
        }
      } else if (between.isNotEmpty &&
          _headsSection(
            between.length > 1 ? between[between.length - 2] : '',
            between.last,
          )) {
        description.addAll(between.sublist(0, between.length - 1));
        closeDish();
        _emitHeader(out, between.last);
      } else {
        description.addAll(between);
      }
      closeDish();
      name = dishName;
      price += 1;
      haveDish = true;
      between = <String>[];
    }
    // Lines after the last priced dish are the page's footer (an address,
    // a phone number), never its description.
    closeDish();
    return (out, evidence);
  }

  /// The dish name in [line] and the price it ends in, when it ends in
  /// one, else null. The name must hold a letter and must not itself end
  /// in a digit, a dash or a slash, so "Sunday–Thursday 12–23", "Tel
  /// 03-5551234" and "Coffee 12/15" are not dishes, and must not read as a
  /// street address ("Tel Aviv, Dizengoff 99"). A run of slashes between
  /// the name and the price is a separator (`קבב טלה // 62 ₪`, #718).
  static (String, String)? _inlineDish(String line) {
    final match = _trailingPriceIn(line);
    if (match == null) return null;
    final rest = line.substring(0, match.start).trim();
    if (!_letter.hasMatch(rest) || _endsInDigit.hasMatch(rest)) return null;
    if (_address.hasMatch(rest)) return null;
    return (rest, line.substring(match.start));
  }

  static bool _looksLikeHeader(String line) =>
      !line.contains(',') && line.split(_whitespace).length <= 3;

  /// Whether [line], the last of the lines between two priced dishes,
  /// heads the next dish's section rather than ending the description
  /// [previous] is part of (empty when [line] is the only one; #735). A
  /// description wrapped onto a second line is one description: its tail
  /// is a header only when it looks like one ([_looksLikeHeader]), does
  /// not end a sentence with a full stop, and does not follow a line left
  /// open with a comma.
  static bool _headsSection(String previous, String line) =>
      _looksLikeHeader(line) && !line.endsWith('.') && !previous.endsWith(',');

  static void _emitHeader(List<String> out, String line) {
    final name = _clean(line).replaceAll(RegExp(r':+$'), '').trim();
    if (_letter.hasMatch(name)) out.add('$name:');
  }

  /// Writes the dish [line] and its description [about] to [out], and
  /// hands it to [evidence] with the index of the [price] that closed it.
  static void _emitDish(
    List<String> out,
    String line,
    List<String> about,
    _Evidence evidence,
    int price,
  ) {
    var name = _withoutEdgeSeparators(_clean(line));
    if (name.endsWith(':')) name = name.substring(0, name.length - 1).trim();
    if (!_letter.hasMatch(name)) return;
    // TextMenuSource reads a line starting in lower case as the previous
    // dish's description; a dish name is capitalised so it stays a dish.
    if (_lowercaseStart.hasMatch(name)) {
      name = name[0].toUpperCase() + name.substring(1);
    }
    out.add(name);
    final text = about.map(_clean).where(_letter.hasMatch).join(' ');
    if (text.isNotEmpty) out.add('- $text');
    evidence.add(name, text, price);
  }

  static const String _edgeSeparators = r'|·•/\-–—';

  /// [name] without separators at its ends (`בוקר קל |`, #634).
  static String _withoutEdgeSeparators(String name) {
    var result = name;
    while (result.isNotEmpty &&
        (_edgeSeparators.contains(result[0]) ||
            _edgeSeparators.contains(result[result.length - 1]))) {
      var start = 0;
      var end = result.length;
      while (start < end && _edgeSeparators.contains(result[start])) {
        start += 1;
      }
      while (end > start && _edgeSeparators.contains(result[end - 1])) {
        end -= 1;
      }
      result = result.substring(start, end).trim();
    }
    return result;
  }

  static String _clean(String line) =>
      line.replaceFirst(_bullet, '').replaceAll(_whitespace, ' ').trim();

  static bool _addressNamesMenu(PageLink link) => _pathNamesMenu(link.uri);

  /// Whether [uri]'s path, percent-decoded, holds one of [menuWords].
  static bool _pathNamesMenu(Uri uri) {
    final address = _decodePath(uri.path).toLowerCase();
    return menuWords.any(address.contains);
  }

  static bool _textNamesMenu(PageLink link) {
    final text = link.text.toLowerCase();
    return menuWords.any(text.contains);
  }

  /// [path] percent-decoded as UTF-8, else byte by byte as `windows-1255`
  /// (older Hebrew sites encode `תפריט` as `%FA%F4%F8%E9%E8`). Never
  /// throws: [Uri.decodeFull] throws on bytes that are not UTF-8.
  static String _decodePath(String path) {
    try {
      return Uri.decodeFull(path);
    } on FormatException {
      return path.replaceAllMapped(_escape, (match) {
        final byte = int.parse(match.group(1)!, radix: 16);
        // The Hebrew letters of windows-1255 sit at 0xE0–0xFA.
        return String.fromCharCode(
          byte >= 0xE0 && byte <= 0xFA ? 0x05D0 + byte - 0xE0 : byte,
        );
      });
    }
  }

  static final RegExp _escape = RegExp('%([0-9A-Fa-f]{2})');

  static bool _sameSite(Uri a, Uri b) => _bareHost(a) == _bareHost(b);

  static String _bareHost(Uri uri) {
    final host = uri.host.toLowerCase();
    return host.startsWith('www.') ? host.substring(4) : host;
  }

  static bool _samePage(Uri a, Uri b) =>
      _sameSite(a, b) &&
      _trimSlash(a.path) == _trimSlash(b.path) &&
      a.query == b.query;

  static String _trimSlash(String path) =>
      path.endsWith('/') ? path.substring(0, path.length - 1) : path;
}

/// The dishes that show a page's text is a menu (#577; the Python port's
/// `_Evidence`).
///
/// A page of news headlines, an events calendar, a review widget or a
/// table of contents has numbers at the ends of its lines too, so a priced
/// line alone is no proof. A dish read from the page counts when
///
/// - its price reads as one: written with a currency or a price label, or
///   else more than [WebsiteMenuLocator.ratingMax] (a star rating, a step),
///   not a year (1900 to 2099), and not exactly one more than the price
///   before it (calendar days, chapter numbers);
/// - its name reads as a dish's: a word of two letters, at most
///   [WebsiteMenuLocator.dishNameMaxWords] words, and no `!` or `?` (a
///   slogan, a call to action, a question);
/// - its description is at most
///   [WebsiteMenuLocator.dishDescriptionMaxChars] long (prose is not a
///   dish's description);
/// - and no dish counted before it has the same name.
final class _Evidence {
  /// Weighs the dishes closed by [prices], the price texts in page order.
  new(List<String> prices) : _plausible = _plausibleAll(prices);

  final List<bool> _plausible;
  final Set<String> _names = <String>{};

  static final RegExp _number = RegExp(r'\d{1,4}(?:[.,]\d{1,2})?');
  static final RegExp _mark = RegExp(
    'מחיר|price|$priceCurrencySource',
    caseSensitive: false,
  );
  static final RegExp _sentenceMark = RegExp('[!?]');
  static final RegExp _twoLetters = RegExp(r'\p{L}{2}', unicode: true);
  static final RegExp _whitespace = RegExp(r'\s+');

  /// How many dishes counted.
  int get count => _names.length;

  /// Counts the dish [name] read with the [price]-th price.
  void add(String name, String description, int price) {
    if (_plausible[price] && _readsAsDish(name, description)) {
      _names.add(name);
    }
  }

  /// Whether each of [prices], in page order, reads as a price.
  static List<bool> _plausibleAll(List<String> prices) {
    final plausible = <bool>[];
    int? previous;
    for (final price in prices) {
      final number = _number.firstMatch(price)?.group(0) ?? '';
      final value = double.tryParse(number.replaceAll(',', '.')) ?? 0;
      final whole = int.tryParse(number);
      final rating = value <= WebsiteMenuLocator.ratingMax;
      final year =
          whole != null && number.length == 4 && whole >= 1900 && whole < 2100;
      final count = whole != null && previous != null && whole == previous + 1;
      plausible.add(_mark.hasMatch(price) || !(rating || year || count));
      previous = whole;
    }
    return plausible;
  }

  static bool _readsAsDish(String name, String description) =>
      _twoLetters.hasMatch(name) &&
      name.split(_whitespace).length <= WebsiteMenuLocator.dishNameMaxWords &&
      !_sentenceMark.hasMatch(name) &&
      description.length <= WebsiteMenuLocator.dishDescriptionMaxChars;
}
