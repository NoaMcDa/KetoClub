import 'package:ketoclub/models/menu.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/utils/constants.dart';
import 'package:ketoclub/utils/dish_kind.dart';
import 'package:ketoclub/utils/text_normaliser.dart';

/// Turns pasted text into a [Menu] the existing classifiers read like any
/// other (architecture.md D18; issue #83).
///
/// Pure: no I/O, and [parse] never throws. Text is the one classifier
/// input (D5), so a pasted menu needs no engine of its own; it only needs
/// to become dishes. Each line is first cleaned:
///
/// - Direction marks (U+200E, U+200F, U+202A to U+202E, U+2066 to U+2069)
///   are removed, and a line holding two priced dishes side by side, two
///   spaces or a tab apart (`סלמון בגריל 78    סלט יווני 42`, as a
///   two-column page copies), is split into two (#630).
/// - Lines are trimmed and blank ones dropped, though a blank line is
///   remembered, because it can end a section header.
/// - A line holding a phone number ([holdsPhoneNumber]) is a notice, its
///   digits kept (#631).
/// - A WhatsApp sender prefix (`[12/11/2026, 14:02] Dana: `,
///   [pastedChatPrefix]) is removed (#479).
/// - HTML tags (`<b>`, `</b>`, `<br/>`, `<span class="x">`) are removed,
///   each leaving a space, and the line's spaces are then collapsed (#600).
///   Only a tag's markup goes, and the text between two tags stays, except
///   inside `<script>…</script>` and `<style>…</style>`, which go whole.
/// - A line wrapped in a run of one mark ([headingWrapMarks]: `== דגים
///   ==`, `--- תוספות ---`, `*** שתייה ***`, `~ קינוחים ~`) loses both
///   runs and is "emphasised" (#621). Each run is at least
///   [headingWrapMinRun] long, or one long for `=` and `~`; between
///   them are at most [pastedHeaderMaxWords] words and no such mark, so a
///   list item (`- dish`, `* dish`), a line with two bold words and a
///   sentence between stars keep their own rules.
/// - A line starting with a Markdown heading marker (`#` to `######` and
///   a space: `# ראשונות`) loses it, and a closing run of `#` (`# ראשונות
///   #`), and is "emphasised" (#612).
/// - A line wrapped in `*…*`, `_…_` (WhatsApp bold or italic), `**…**` or
///   `__…__` (Markdown bold) loses the markers and is "emphasised";
///   `**…**` and then `*…*` inside a line lose their markers (#600).
/// - A leading bullet is removed and remembered: a dash (`-`, `–`, `—`),
///   a number (`1.`, `2)`), or any run of symbols (`•`, `*`, `▪️`, `🔸`)
///   (#282).
/// - A price is stripped: a trailing one ([pastedPriceSuffix]: `45`,
///   `45 ₪`, `48 ש"ח`, `(128)`, `........ 48`, `48/56`, `140 🔥`), a
///   leading one
///   ([pastedPricePrefix]: `45 Pasta`, `₪38 Omelette`) and a size's one
///   ([pastedSizedPrice]). A line that was only a price disappears, after
///   it has said which lines above and below it are one dish (below). Prices
///   never reach a dish, so none can reach a prompt or a card. A clock time
///   (`23:00`) is no price. Before that, a line of opening hours or a
///   street address ([holdsVenueDetails]: `פתוח א'-ה' 12:00-23:00`, `רחוב
///   הרצל 12, תל אביב`) is a notice, its digits kept (R5). A line with no
///   price at either end but one in its middle ([pastedInlinePrice]:
///   `המבורגר 68 כולל צ'יפס`) is priced too, and the words after its price
///   are the dish's description (R5). A line that
///   lost a price is "priced". A priced line that holds a notice's words
///   after its name (`כתף טלה בתנור - יש להזמין מראש 320`) is a dish, the
///   notice its description (#629); only a priced line that is nothing but
///   a notice (`מינימום הזמנה 350 ש"ח`) stays one.
///
/// When more prices stand on a line of their own ([_isOwnPrice]: `98 ₪`,
/// `98`) than inside one, as in text copied from a web page, each such
/// price marks one dish (#927): a line near it is the dish's name and the
/// other lines are its description ([_partsByOwnPrices]). Such a name or
/// description is not read by the rules below.
///
/// Then each line is, in this order:
///
/// - A section header when it ends in `:`.
/// - A notice when it speaks about the whole menu ([isNoticeLine]:
///   `מחירים כוללים מע"מ`, `שירות 12% לא כלול`, `יש להזמין מראש`; #620),
///   wherever it stands: first, last, after a blank line or between two
///   priced dishes; unless it is a serving sentence ([servingLineWords]:
///   `מוגש עם אורז. לא כלול בעסקית`) straight under a priced dish, which it
///   describes (#629). It is kept as a dish of the section it stands in,
///   which `dishKindOf` then reads as a notice, so the menu screen lists
///   it with the restaurant's notes. It is never a header or the
///   description of the dish above it; a line after it may join it as it
///   may join any dish; and the rules below that look ahead or count the
///   paste's lines read the paste as if the line were not there.
/// - A section header when it is emphasised and unpriced.
/// - A section header when it is unpriced and all of a section's name
///   ([sectionNamesHe]: `מנות ראשונות`, `Starters`) or a menu's title
///   (`תפריט פסח`, [menuTitleWords]), with or without prices in the
///   paste (#612); unless it is a list item: a dash or a number before
///   it, or symbols before it and a bullet before the next line too. A
///   plural name that is also a dish's ([sectionNamesByDishHe]: `סלטים`)
///   is one only when the next line is a dish of it (`סלט יווני`); with
///   a price of its own, or with no such line after it, it is a dish
///   (#621).
/// - The previous dish's description, straight after a priced dish, when
///   it is unpriced and starts with one of [servingLineWords], whatever
///   its bullet (#629; R5: `- מוגש עם אורז` under `- סלמון בגריל 78`).
/// - The previous dish's description continued (a wrapped line), straight
///   after a dish, when it is unpriced (#630) and starts with `(`; or
///   with a dash, unless the dish above was itself bulleted (then the
///   dashes are a list); or with a lowercase letter, unless the dish above
///   did too (then the paste is an all-lowercase list). A line with any
///   other bullet never is.
/// - In a priced paste (below), a header when it starts with symbols
///   (`🥗 סלטים`), is unpriced, is shaped like a section's name, and the
///   next line read is priced and has no bullet, in a paste whose
///   symbol-started lines are unpriced more than twice as often as priced
///   (#612): there the symbols mark its headings, not its dishes.
/// - When the paste is priced (at least [_minPricedLines] priced lines,
///   and at least half as many as unpriced ones), an unpriced, unbulleted line
///   straight after a priced dish is that dish's description, unless it is
///   a header: a short all-capitals Latin line (`MAINS`), or a line shaped
///   like a section's name (at most [pastedHeaderMaxWords] words, no digit,
///   no comma: `Salads`, `עיקריות`) whose next line is priced, when the
///   paste lists its dishes bare (more of its priced lines are followed
///   straight by another priced line than by a description), or when the
///   dish above already has a description and the paste's described
///   dishes go straight on to the next dish at least as often as they
///   trail a short line (otherwise such lines are the wrapped ends of
///   descriptions, `ושמן זית`; #576). Anywhere else in a priced
///   paste, an unpriced short line (at most [pastedHeaderMaxWords] words,
///   no digits) whose next line is priced is a header (#479). A paste
///   without prices never reaches this rule.
/// - A short unpriced line (at most [pastedHeaderMaxWords] words, no
///   digits) that stands alone, with a blank line (or the start of the
///   text) before it and a blank line and then more text after it, is a
///   section header too. Standing alone matters: the last dish of a group
///   is also followed by a blank line, but has a dish right above it. A
///   line that lost a price is a dish, never such a header (#696). When
///   every line of the paste is separated from the next by a blank one,
///   this rule is off, since otherwise every dish would read as a header.
/// - In a paste without prices whose groups of lines are each one dish and
///   its description ([_groupsAreDishes]), a line standing alone is a dish
///   too, not a header (#928), and the second line of a group is the
///   description. Straight before such a group it may still be a header,
///   so the dish is [Dish.unsure].
/// - Every other line is a dish: `price: 0`, no options, id `p1..pN` in
///   line order. At most [maxAnalysedDishes] dishes are kept.
///
/// A section header loses the runs of symbols it starts and ends with
/// (`★ בשרים ★`, `מרקים ==`), and a line wrapped in a mixed run of marks
/// (`-= ילדים =-`) is emphasised like one wrapped in one mark (#630).
///
/// A header with nothing under it may have been a dish, so it is kept as
/// one that is [Dish.unsure], which is never "order as it is" (#928). Only
/// a section's name and a menu's title ([_isSectionName]) are dropped then:
/// they are no dish.
///
/// The result is `null` when no dish survived, when every dish is a
/// notice (#630), and when the text holds
/// one word and nothing else, with no price (`hello`, a pasted link): a
/// single word is not a menu (#580). Its [VenueRef] is
/// `scan/<hex of TextNormaliser.menuFingerprint>`, so pasting the same
/// dishes again is the same cache entry and the same prompt.
abstract final class TextMenuSource {
  /// The menu [text] describes, stamped [now], or null when it holds no
  /// dish.
  ///
  /// Dishes that appear before any header go into a category named
  /// [uncategorisedName]; a caller shows that name to the user, so a
  /// caller with a locale passes a localised one.
  static Menu? parse(
    String text, {
    required DateTime now,
    String uncategorisedName = 'Pasted menu',
  }) {
    final lines = <String>[
      for (final raw in text.split(_lineBreak))
        ..._columns(raw.replaceAll(_directionMarks, '').trim()),
    ];
    final blankRuleOn = _hasAdjacentLines(lines);
    final all = [for (final line in lines) _read(line)];
    final parts = _partsByOwnPrices(lines, all);
    for (final MapEntry(key: index, value: part) in parts.entries) {
      all[index] = all[index]!.asDish(priced: part == _Part.name);
    }
    if (_isOneWord(all)) return null;
    // A serving sentence straight under a priced dish describes it, even
    // with a notice's words in it (#629): `מוגש עם אורז. לא כלול בעסקית`.
    for (var i = 1; i < all.length; i++) {
      final line = all[i];
      final above = all[i - 1];
      if (line != null &&
          line.notice &&
          above != null &&
          above.priced &&
          !above.notice &&
          _startsServing(line.text)) {
        all[i] = line.asDish();
      }
    }
    // What the rules read (#620): a notice line is no dish, description or
    // header, so the lines around it are read as if it were not there.
    final read = <_Line?>[
      for (final line in all)
        if (line != null && line.notice) null else line,
    ];
    var pricedCount = 0;
    var unpricedCount = 0;
    for (final line in read) {
      if (line == null) continue;
      if (line.priced) {
        pricedCount += 1;
      } else if (!line.text.endsWith(':')) {
        unpricedCount += 1;
      }
    }
    final pricedPaste =
        pricedCount >= _minPricedLines && pricedCount * 2 >= unpricedCount;
    final symbolsHead = pricedPaste && _symbolsHead(read);
    final listsBare = pricedPaste && _listsBare(read);
    final describesOnOneLine = pricedPaste && _describesOnOneLine(read);
    final groupsAreDishes =
        !pricedPaste && blankRuleOn && _groupsAreDishes(lines, read);

    final categories = <MenuCategory>[];
    var categoryId = _uncategorisedId;
    var categoryName = uncategorisedName;
    var dishes = <Dish>[];
    var headerCount = 0;
    var dishCount = 0;
    // The dishes that are not notices: with none, the paste holds no dish
    // (#630).
    var orderable = 0;
    // Whether the previous kept line was a dish, so a wrapped line has
    // something to join: cleared by a blank line and by a header.
    var canContinue = false;
    // The line that made the current dish, which decides what may join it.
    _Line? dishLine;

    // The last header, while nothing stands under it.
    String? emptyHeader;

    // A header with nothing under it goes back to the dishes before it.
    void keepEmptyHeader() {
      final header = emptyHeader;
      emptyHeader = null;
      if (header == null ||
          _isSectionName(header) ||
          dishCount >= maxAnalysedDishes) {
        return;
      }
      dishCount += 1;
      final dish = Dish(
        id: 'p$dishCount',
        name: header,
        description: '',
        price: 0,
        options: const <DishOption>[],
        unsure: true,
      );
      if (categories.isEmpty) {
        categories.add(
          MenuCategory(
            id: _uncategorisedId,
            name: uncategorisedName,
            dishes: <Dish>[dish],
          ),
        );
        return;
      }
      final last = categories.removeLast();
      categories.add(
        MenuCategory(
          id: last.id,
          name: last.name,
          dishes: <Dish>[...last.dishes, dish],
        ),
      );
    }

    void startCategory(String name) {
      keepEmptyHeader();
      if (dishes.isNotEmpty) {
        categories.add(
          MenuCategory(id: categoryId, name: categoryName, dishes: dishes),
        );
        dishes = <Dish>[];
      }
      headerCount += 1;
      categoryId = '$_uncategorisedId-$headerCount';
      categoryName = _headingName(name);
      emptyHeader = categoryName;
      canContinue = false;
    }

    void describe(String part) {
      final last = dishes.removeLast();
      dishes.add(
        Dish(
          id: last.id,
          name: last.name,
          description: last.description.isEmpty
              ? part
              : '${last.description} $part',
          price: 0,
          options: const <DishOption>[],
          unsure: last.unsure,
        ),
      );
    }

    void addDish(_Line line, {bool unsure = false}) {
      emptyHeader = null;
      dishCount += 1;
      dishes.add(
        Dish(
          id: 'p$dishCount',
          name: line.text,
          description: line.note,
          price: 0,
          options: const <DishOption>[],
          unsure: unsure,
        ),
      );
      canContinue = true;
      dishLine = line;
    }

    for (var i = 0; i < lines.length; i++) {
      if (lines[i].isEmpty) {
        canContinue = false;
        continue;
      }
      if (dishCount >= maxAnalysedDishes) break;

      // Nothing left, or nothing but punctuation: not a dish.
      final line = all[i];
      if (line == null) continue;
      final cleaned = line.text;

      final part = parts[i];
      if (part == _Part.name) {
        orderable += 1;
        addDish(line);
        continue;
      }
      if (part == _Part.description && dishes.isNotEmpty) {
        describe(line.whole);
        continue;
      }

      if (cleaned.endsWith(':')) {
        final name = cleaned.substring(0, cleaned.length - 1).trim();
        if (name.isNotEmpty) {
          startCategory(name);
          continue;
        }
      }
      if (line.notice) {
        // A dish of this section, which `dishKindOf` reads as a notice by
        // the same test. A line may join it as it may join any dish.
        addDish(line);
        continue;
      }
      if (line.emphasised && !line.priced) {
        startCategory(cleaned);
        continue;
      }
      final mayHead = _mayHead(read, i);
      if (mayHead &&
          !line.priced &&
          (_isSectionName(cleaned) || _headsItsDishes(cleaned, read, i))) {
        startCategory(cleaned);
        continue;
      }

      final above = dishLine;
      if (groupsAreDishes && canContinue && above != null && !line.priced) {
        describe(line.whole);
        continue;
      }
      if (canContinue &&
          above != null &&
          above.priced &&
          !line.priced &&
          _startsServing(cleaned)) {
        describe(line.whole);
        continue;
      }
      if (canContinue && above != null && _continues(line, above)) {
        describe(line.whole);
        continue;
      }

      if (symbolsHead &&
          !line.priced &&
          line.bullet == _Bullet.symbol &&
          mayHead &&
          _isHeaderShaped(cleaned) &&
          _nextIsPriced(read, i)) {
        startCategory(cleaned);
        continue;
      }

      if (pricedPaste && !line.priced && line.bullet == _Bullet.none) {
        final short =
            !_digit.hasMatch(cleaned) &&
            cleaned.split(_whitespace).length <= pastedHeaderMaxWords;
        if (canContinue && above != null && above.priced) {
          final headsNext =
              _isHeaderShaped(cleaned) &&
              _nextIsPriced(read, i) &&
              (listsBare ||
                  (describesOnOneLine && dishes.last.description.isNotEmpty));
          if ((short && _isCapitalsOnly(cleaned)) || headsNext) {
            startCategory(cleaned);
          } else {
            describe(cleaned);
          }
          continue;
        }
        if (short && _nextIsPriced(read, i)) {
          startCategory(cleaned);
          continue;
        }
      }

      // A line that carried a price is a dish, never a header (#696).
      if (blankRuleOn &&
          !groupsAreDishes &&
          !line.priced &&
          _isShortHeader(cleaned, lines, i)) {
        startCategory(cleaned);
        continue;
      }

      orderable += 1;
      addDish(
        line,
        unsure:
            groupsAreDishes &&
            _isShortHeader(cleaned, lines, i) &&
            _groupFollows(lines, i),
      );
    }
    keepEmptyHeader();
    if (dishes.isNotEmpty) {
      categories.add(
        MenuCategory(id: categoryId, name: categoryName, dishes: dishes),
      );
    }
    if (categories.isEmpty || orderable == 0) return null;

    final provisional = Menu(
      venueRef: const VenueRef(source: MenuSource.scan, platformId: 'pending'),
      currency: _currency,
      fetchedAt: now,
      categories: categories,
    );
    final fingerprint = TextNormaliser.menuFingerprint(provisional);
    return Menu(
      venueRef: VenueRef(
        source: MenuSource.scan,
        platformId: fingerprint.toRadixString(16).padLeft(8, '0'),
      ),
      currency: _currency,
      fetchedAt: now,
      categories: categories,
    );
  }

  /// The id of the category holding dishes that precede any header; each
  /// header's own category is this with `-N` appended.
  static const String _uncategorisedId = pastedCategoryId;

  /// The currency of a pasted menu: it carries none, and Komeet only
  /// serves Israel. No price is ever shown for a scan, so this is only
  /// ever stored.
  static const String _currency = 'ILS';

  /// The fewest priced lines that make a paste "priced", so that its
  /// unpriced lines read as descriptions and headers (#479). The website
  /// locator asks for as many before it reads a page as a menu.
  static const int _minPricedLines = 3;

  static final RegExp _lineBreak = RegExp(r'\r\n|\r|\n');
  static final RegExp _digit = RegExp(r'\d');
  static final RegExp _hasLetterOrDigit = RegExp(
    r'[\p{L}\p{N}]',
    unicode: true,
  );
  static final RegExp _whitespace = RegExp(r'\s+');
  static final RegExp _space = RegExp(r'^\s$');
  static final RegExp _lowercaseStart = RegExp(r'^\p{Ll}', unicode: true);
  static final RegExp _lowercase = RegExp(r'\p{Ll}', unicode: true);
  static final RegExp _latinCapital = RegExp('[A-Z]');
  static final RegExp _dashBullet = RegExp(r'^[-–—]+\s*');
  static final RegExp _markdownHeading = RegExp(r'^#{1,6}\s+');
  static final RegExp _markdownClosing = RegExp(r'\s+#+$');
  static const int _asterisk = 0x2A;
  static final RegExp _numberBullet = RegExp(r'^\d{1,2}[.)]\s+');
  static final RegExp _emphasis = RegExp(
    r'^(\*\*|__|[*_])([^*_\s](?:[^*_]*[^*_\s])?)\1$',
  );
  static final RegExp _innerDoubleBold = RegExp(
    r'\*\*([^*\s](?:[^*]*[^*\s])?)\*\*',
  );
  static final RegExp _innerBold = RegExp(r'\*([^*\s](?:[^*]*[^*\s])?)\*');
  static final RegExp _htmlTag = RegExp(
    r'</?[A-Za-z][A-Za-z0-9]*(?:\s[^<>]*|/)?>',
  );
  // The body may not hold another script or style tag, so each opening
  // tag's search stops at the next one: linear time on any line.
  static final RegExp _htmlCode = RegExp(
    r'<(script|style)(?:\s[^<>]*)?>'
    r'(?:[^<]|<(?!/?(?:script|style)))*</\1\s*>',
    caseSensitive: false,
  );

  /// The characters a line may start with that are not a bullet: an
  /// opening bracket or quote, and the shekel sign of a leading price.
  static const String _notBullets = '(["\'״׳“”„‘’«₪';

  /// [raw], a trimmed line, cleaned as the class docs describe, or null
  /// when nothing but punctuation is left of it.
  static _Line? _read(String raw) {
    var text = raw.replaceFirst(pastedChatPrefix, '');
    if (_htmlTag.hasMatch(text)) {
      text = text
          .replaceAll(_htmlCode, ' ')
          .replaceAll(_htmlTag, ' ')
          .replaceAll(_whitespace, ' ')
          .trim();
    }
    if (holdsPhoneNumber(text)) {
      // A way to reach the restaurant (#631): a notice, and its last
      // digits are no price.
      return _Line(
        text: text,
        priced: false,
        bullet: _Bullet.none,
        emphasised: false,
        notice: true,
      );
    }
    var emphasised = false;
    final unwrapped = _unwrapped(text) ?? _unwrappedMixed(text);
    if (unwrapped != null) {
      text = unwrapped;
      emphasised = true;
    }
    final marker = _markdownHeading.firstMatch(text);
    if (marker != null) {
      text = text.substring(marker.end).replaceFirst(_markdownClosing, '');
      emphasised = true;
    }
    final emphasis = _emphasis.firstMatch(text);
    if (emphasis != null) {
      text = emphasis.group(2)!;
      emphasised = true;
    }
    text = text
        .replaceAllMapped(_innerDoubleBold, (match) => match.group(1)!)
        .replaceAllMapped(_innerBold, (match) => match.group(1)!);
    var bullet = _Bullet.none;
    final dash = _dashBullet.firstMatch(text);
    final number = dash == null ? _numberBullet.firstMatch(text) : null;
    if (dash != null) {
      text = text.substring(dash.end);
      bullet = _Bullet.dash;
    } else if (number != null) {
      text = text.substring(number.end);
      bullet = _Bullet.other;
    } else {
      final runes = text.runes.toList();
      var start = 0;
      while (start < runes.length && _isBulletRune(runes[start])) {
        start += 1;
      }
      if (start > 0) {
        // An asterisk marks a footnote or a list item, never a heading's
        // own emoji (#612).
        bullet = runes.take(start).contains(_asterisk)
            ? _Bullet.other
            : _Bullet.symbol;
        text = String.fromCharCodes(runes.skip(start)).trim();
      }
    }
    if (holdsVenueDetails(text)) {
      // When the restaurant is open, or where it is (R5): a notice, and
      // its last digits are no price.
      return _Line(
        text: text.trim(),
        priced: false,
        bullet: bullet,
        emphasised: emphasised,
        notice: true,
      );
    }
    final withoutSuffix = text.replaceFirst(pastedPriceSuffix, '').trim();
    final withoutPrefix = withoutSuffix.replaceFirst(pastedPricePrefix, '');
    final cleaned = withoutPrefix.replaceAll(pastedSizedPrice, '').trim();
    if (!_hasLetterOrDigit.hasMatch(cleaned)) return null;
    var priced = withoutSuffix != text.trim() || withoutPrefix != withoutSuffix;
    final notice = isNoticeLine(cleaned);
    // A price in the middle of a line (R5): the words after it are the
    // dish's description, `המבורגר 68 כולל צ'יפס`.
    final inline = priced || notice ? null : _splitInlinePrice(cleaned);
    if (inline != null) priced = true;
    // A line with a price of its own is a dish (#629): a notice it carries
    // after its name becomes its description. Only a priced line that is
    // nothing but a notice (`מינימום הזמנה 350 ש"ח`) stays one.
    final split = inline ?? (notice && priced ? _splitNotice(cleaned) : null);
    return _Line(
      text: split?.$1 ?? cleaned,
      priced: priced,
      bullet: bullet,
      emphasised: emphasised,
      notice: notice && split == null,
      note: split?.$2 ?? '',
    );
  }

  /// [text], a line with no price at either end, split at a price in its
  /// middle ([pastedInlinePrice], R5) into the dish's name and the words
  /// after the price: `המבורגר 68 כולל צ'יפס` is (`המבורגר`, `כולל
  /// צ'יפס`). The first such price with a letter before it and a word or
  /// an opening bracket after it ([_describes]); null when there is none.
  static (String, String)? _splitInlinePrice(String text) {
    for (final price in pastedInlinePrice.allMatches(text)) {
      final name = text.substring(0, price.start).trim();
      final rest = text.substring(price.end).trim();
      if (_letter.hasMatch(name) && _describes.hasMatch(rest)) {
        return (name, rest);
      }
    }
    return null;
  }

  /// What the words after a price in a line's middle start with: two
  /// letters, a word and not a lone mark (`x`), or an opening bracket.
  /// Or a weight or a count (`300 גרם`), after `סטייק 120, ` (#928).
  static final RegExp _describes = RegExp(
    r'^(?:\p{L}{2}|\(|\d+\s*'
    '(?:$pastedQuantityUnitSource)'
    r'(?![\p{L}\d]))',
    unicode: true,
  );

  /// Where a clause may start inside a dish line: ` - `, ` – `, ` — `, a
  /// comma, an opening bracket or a full stop and a space.
  static final RegExp _clauseStart = RegExp(r' [-–—] |, ?| ?\(|\. ');

  /// [text], a priced line that holds a notice's words, split into the
  /// dish's name and the notice after it (#629): `כתף טלה בתנור - יש להזמין
  /// מראש` is (`כתף טלה בתנור`, `יש להזמין מראש`), `עוגת יום הולדת (יש
  /// להזמין מראש)` keeps its brackets on the notice. The last clause start
  /// whose name is no notice and whose rest is one; null when there is
  /// none, so the line is nothing but a notice.
  static (String, String)? _splitNotice(String text) {
    final starts = _clauseStart.allMatches(text).toList().reversed;
    for (final start in starts) {
      final name = text.substring(0, start.start).trim();
      var rest = text.substring(start.start).trim();
      if (!rest.startsWith('(')) {
        rest = rest.replaceFirst(_clauseMarks, '');
      }
      if (!_letter.hasMatch(name) || isNoticeLine(name)) continue;
      if (rest.isNotEmpty && isNoticeLine(rest)) return (name, rest);
    }
    return null;
  }

  /// The marks a clause after a dish's name starts with.
  static final RegExp _clauseMarks = RegExp(r'^[-–—,.\s]+');

  /// A letter of any script.
  static final RegExp _letter = RegExp(r'\p{L}', unicode: true);

  /// The invisible marks that set a line's direction (#630): U+200E,
  /// U+200F, U+202A to U+202E and U+2066 to U+2069, as WhatsApp, Word and
  /// web pages leave them. Removed before a line is read, so a price
  /// before one is still at the end of its line.
  static final RegExp _directionMarks = RegExp(
    r'[\u200E\u200F\u202A-\u202E\u2066-\u2069]',
  );

  /// The gap between two columns of a line (#630): a tab, or two spaces
  /// or more.
  static final RegExp _columnGap = RegExp('[ \t]*(?:\t| {2})[ \t]*');

  /// [line] split into the dishes it holds side by side (#630), as a
  /// two-column PDF or page copies them: `סלמון בגריל 78    סלט יווני 42`.
  /// A split is made only at a [_columnGap] with a priced dish on each
  /// side, so a dish whose name holds a number stays whole.
  static List<String> _columns(String line) {
    final parts = <String>[];
    var rest = line;
    while (true) {
      RegExpMatch? cut;
      for (final gap in _columnGap.allMatches(rest)) {
        final left = rest.substring(0, gap.start);
        final right = rest.substring(gap.end);
        if (_isPricedDish(left) && _isPricedDish(right)) {
          cut = gap;
          break;
        }
      }
      if (cut == null) break;
      parts.add(rest.substring(0, cut.start));
      rest = rest.substring(cut.end);
    }
    parts.add(rest);
    return parts;
  }

  /// Whether [text] ends in a price ([pastedPriceSuffix]) and holds a
  /// letter before it.
  static bool _isPricedDish(String text) {
    final price = pastedPriceSuffix.firstMatch(text);
    return price != null && _letter.hasMatch(text.substring(0, price.start));
  }

  /// Whether [text] starts with one of [servingLineWords] (#629): `מוגש
  /// עם אורז`, `Served with fries`.
  static bool _startsServing(String text) {
    final key = TextNormaliser.normalise(text);
    return _servingWords.any((word) => key == word || key.startsWith('$word '));
  }

  /// [servingLineWords], normalised.
  static final List<String> _servingWords = <String>[
    for (final word in servingLineWords) TextNormaliser.normalise(word),
  ];

  /// What a heading may end with that is part of it: a closing bracket or
  /// quote.
  static const String _headingClosers = ')]}"\'״׳”’»';

  /// [name], a line read as a heading, without the runs of symbols it
  /// starts and ends with (#630): `בשרים ★` is `בשרים`, `מרקים ==` is
  /// `מרקים`. A closing bracket or quote stays; a name with nothing left
  /// is kept whole.
  static String _headingName(String name) {
    final runes = name.runes.toList();
    var start = 0;
    while (start < runes.length && _isBulletRune(runes[start])) {
      start += 1;
    }
    var end = runes.length;
    while (end > start && _isTrailingMark(runes[end - 1])) {
      end -= 1;
    }
    final trimmed = String.fromCharCodes(runes.sublist(start, end)).trim();
    return _hasLetterOrDigit.hasMatch(trimmed) ? trimmed : name;
  }

  /// Whether [rune] may end a heading's run of symbols: not a letter, a
  /// number, whitespace or one of [_headingClosers].
  static bool _isTrailingMark(int rune) {
    final char = String.fromCharCode(rune);
    return !_hasLetterOrDigit.hasMatch(char) &&
        !_space.hasMatch(char) &&
        !_headingClosers.contains(char);
  }

  /// [text] without the mixed runs of [headingWrapMarks] it starts and
  /// ends with (`-= ילדים =-`, `=-= קינוחים =-=`; #630), or null: each run
  /// holds two marks or more, both runs use the same marks, at least two
  /// different ones, and what is between them holds a letter or a digit,
  /// none of those marks, and at most [pastedHeaderMaxWords] words. A run
  /// of one mark is [_unwrapped]'s.
  static String? _unwrappedMixed(String text) {
    var start = 0;
    while (start < text.length && headingWrapMarks.contains(text[start])) {
      start += 1;
    }
    var end = text.length;
    while (end > start && headingWrapMarks.contains(text[end - 1])) {
      end -= 1;
    }
    if (start < 2 || text.length - end < 2) return null;
    final leading = text.substring(0, start).split('').toSet();
    final trailing = text.substring(end).split('').toSet();
    if (leading.length < 2 ||
        leading.length != trailing.length ||
        !leading.containsAll(trailing)) {
      return null;
    }
    final inner = text.substring(start, end).trim();
    if (inner.split('').any(leading.contains) ||
        !_hasLetterOrDigit.hasMatch(inner) ||
        inner.split(_whitespace).length > pastedHeaderMaxWords) {
      return null;
    }
    return inner;
  }

  /// [text] without the run of one mark it starts and ends with (`==
  /// דגים ==`, `--- תוספות ---`, `*** שתייה ***`; #621), or null when it
  /// is not wrapped: the mark is one of [headingWrapMarks], each run is at
  /// least [headingWrapMinRun] long (one for [headingWrapSingleMarks]),
  /// and what is between them holds a letter or a digit, not the mark, and
  /// at most [pastedHeaderMaxWords] words: a sentence set between stars
  /// (`*** שימו לב, המנה שונתה ***`) is a line of the menu, not a heading
  /// over the dishes after it.
  static String? _unwrapped(String text) {
    if (text.isEmpty) return null;
    final mark = text[0];
    if (!headingWrapMarks.contains(mark)) return null;
    var start = 0;
    while (start < text.length && text[start] == mark) {
      start += 1;
    }
    var end = text.length;
    while (end > start && text[end - 1] == mark) {
      end -= 1;
    }
    final minRun = headingWrapSingleMarks.contains(mark)
        ? 1
        : headingWrapMinRun;
    if (start < minRun || text.length - end < minRun) return null;
    final inner = text.substring(start, end).trim();
    if (inner.contains(mark) ||
        !_hasLetterOrDigit.hasMatch(inner) ||
        inner.split(_whitespace).length > pastedHeaderMaxWords) {
      return null;
    }
    return inner;
  }

  /// Whether [rune] is part of a leading bullet: not a letter, a number,
  /// whitespace or one of [_notBullets].
  static bool _isBulletRune(int rune) {
    final char = String.fromCharCode(rune);
    return !_hasLetterOrDigit.hasMatch(char) &&
        !_space.hasMatch(char) &&
        !_notBullets.contains(char);
  }

  /// Whether [line] reads as the wrapped tail of the dish [above] made.
  static bool _continues(_Line line, _Line above) {
    // A line with a price of its own is a dish (#630).
    if (line.priced) return false;
    switch (line.bullet) {
      case _Bullet.other:
      case _Bullet.symbol:
        return false;
      case _Bullet.dash:
        return above.bullet == _Bullet.none;
      case _Bullet.none:
        if (line.text.startsWith('(')) return true;
        return _lowercaseStart.hasMatch(line.text) &&
            !_lowercaseStart.hasMatch(above.text);
    }
  }

  /// Whether [text] holds a Latin capital and no lowercase letter: a
  /// heading set in capitals (`MAINS`).
  static bool _isCapitalsOnly(String text) =>
      _latinCapital.hasMatch(text) && !_lowercase.hasMatch(text);

  /// Whether [text] could name a section (#576): at most
  /// [pastedHeaderMaxWords] words, no digit and no comma. A description
  /// lists what is in the dish, so it is longer, or carries a comma or a
  /// weight; a section's name does not.
  static bool _isHeaderShaped(String text) =>
      !_digit.hasMatch(text) &&
      !text.contains(',') &&
      text.split(_whitespace).length <= pastedHeaderMaxWords;

  /// Whether the paste lists its dishes bare (#576): more of its priced
  /// lines are followed straight by another priced line than by a
  /// description, which is a wrapped line ([_continues]) or an unpriced,
  /// unbulleted line that is not [_isHeaderShaped] (nor a `:` or
  /// emphasised header). In such a paste, a line shaped like a section's
  /// name between two priced dishes heads the next one; in a paste whose
  /// dishes carry descriptions, it is more likely a short description.
  static bool _listsBare(List<_Line?> read) {
    var bare = 0;
    var described = 0;
    for (var i = 0; i + 1 < read.length; i++) {
      final line = read[i];
      final next = read[i + 1];
      if (line == null || next == null || !line.priced) continue;
      if (next.priced) {
        bare += 1;
      } else if (_continues(next, line) ||
          (next.bullet == _Bullet.none &&
              !next.emphasised &&
              !next.text.endsWith(':') &&
              !_isHeaderShaped(next.text))) {
        described += 1;
      }
    }
    return bare > described;
  }

  /// Whether the paste's described dishes keep their descriptions to one
  /// line (#576): a priced line, then an unpriced one, is followed by the
  /// next priced line at least as often as by a line shaped like a
  /// section's name ([_isHeaderShaped]) and then a priced one. When the
  /// short line comes after most descriptions, it is their wrapped end
  /// (`ושמן זית`), not a section's name; Hebrew has no lowercase to say so.
  static bool _describesOnOneLine(List<_Line?> read) {
    var straight = 0;
    var trailing = 0;
    for (var i = 0; i + 2 < read.length; i++) {
      final line = read[i];
      final description = read[i + 1];
      final after = read[i + 2];
      if (line == null || description == null || after == null) continue;
      if (!line.priced || description.priced) continue;
      if (after.priced) {
        straight += 1;
      } else if (i + 3 < read.length &&
          (read[i + 3]?.priced ?? false) &&
          after.bullet == _Bullet.none &&
          _isHeaderShaped(after.text)) {
        trailing += 1;
      }
    }
    return straight >= trailing;
  }

  /// Whether [read] holds one line, one word long and unpriced (#580):
  /// `hello`, or a link pasted where a menu's text belongs. One word is
  /// not a menu; a priced one (`Steak 89`) is a dish.
  static bool _isOneWord(List<_Line?> read) {
    _Line? only;
    for (final line in read) {
      if (line == null) continue;
      if (only != null) return false;
      only = line;
    }
    return only != null && !only.priced && !_whitespace.hasMatch(only.text);
  }

  /// Whether [text], a line with no digit, is all of a section's name
  /// ([sectionNamesHe], [sectionNamesEn]: `מנות ראשונות`, `Starters`) once
  /// normalised, or a title of at most [pastedHeaderMaxWords] words whose
  /// first or last word is one of [menuTitleWords] (`תפריט פסח`, `Kids
  /// menu`) (#612).
  static bool _isSectionName(String text) {
    if (_digit.hasMatch(text)) return false;
    final key = TextNormaliser.normalise(text);
    if (key.isEmpty) return false;
    if (_sectionNames.contains(key)) return true;
    final words = key.split(' ');
    return words.length <= pastedHeaderMaxWords &&
        (_menuTitles.contains(words.first) || _menuTitles.contains(words.last));
  }

  /// Whether [text], unpriced line [index], is a plural section name that
  /// is also a dish's ([sectionNamesByDishHe]: `סלטים`) and the next line
  /// read is one of its dishes, holding the singular as a word (`סלט
  /// יווני`; #621). With no line after it, it stands alone and is a dish.
  static bool _headsItsDishes(String text, List<_Line?> read, int index) {
    final singular = _sectionNamesByDish[TextNormaliser.normalise(text)];
    if (singular == null) return false;
    for (var i = index + 1; i < read.length; i++) {
      final next = read[i];
      if (next == null) continue;
      return TextNormaliser.normalise(next.text).split(' ').contains(singular);
    }
    return false;
  }

  /// [sectionNamesByDishHe], both sides normalised.
  static final Map<String, String> _sectionNamesByDish = <String, String>{
    for (final MapEntry(:key, :value) in sectionNamesByDishHe.entries)
      TextNormaliser.normalise(key): TextNormaliser.normalise(value),
  };

  /// [sectionNamesEn] and [sectionNamesHe], normalised.
  static final Set<String> _sectionNames = <String>{
    for (final name in <String>[...sectionNamesEn, ...sectionNamesHe])
      TextNormaliser.normalise(name),
  };

  /// [menuTitleWords], normalised.
  static final Set<String> _menuTitles = <String>{
    for (final word in menuTitleWords) TextNormaliser.normalise(word),
  };

  /// Whether line [index] may be a section header (#612): it has no
  /// bullet, or it starts with symbols (`🥗 סלטים`) and the next line read
  /// has no bullet, so the symbols are the heading's own and not a list's.
  /// A dash or a number always marks a list item.
  static bool _mayHead(List<_Line?> read, int index) {
    final line = read[index];
    if (line == null) return false;
    if (line.bullet == _Bullet.none) return true;
    if (line.bullet != _Bullet.symbol) return false;
    for (var i = index + 1; i < read.length; i++) {
      final next = read[i];
      if (next != null) return next.bullet == _Bullet.none;
    }
    return true;
  }

  /// Whether the lines [read] that start with symbols are unpriced more
  /// than twice as often as priced (#612): then the symbols mark the
  /// paste's headings (`🥗 סלטים`), where a paste that starts its dishes
  /// with them (`🌱 Veggie Box 48`) leaves an unpriced one a dish.
  static bool _symbolsHead(List<_Line?> read) {
    var priced = 0;
    var unpriced = 0;
    for (final line in read) {
      if (line == null || line.bullet != _Bullet.symbol) continue;
      if (line.priced) {
        priced += 1;
      } else {
        unpriced += 1;
      }
    }
    return priced * 2 < unpriced;
  }

  /// Whether the next line after [index] that was read is priced.
  static bool _nextIsPriced(List<_Line?> read, int index) {
    for (var i = index + 1; i < read.length; i++) {
      final next = read[i];
      if (next != null) return next.priced;
    }
    return false;
  }

  /// Whether [line] is a price and nothing else (#927): `98 ₪`, `₪98`,
  /// `48/56`, or a bare number of two or three digits, so that neither a
  /// year nor a page's number is one.
  static bool _isOwnPrice(String line) {
    final text = line.replaceAll('*', '').trim();
    return pastedPriceSuffix.hasMatch(text) &&
        !_hasLetterOrDigit.hasMatch(text.replaceFirst(pastedPriceSuffix, '')) &&
        (_priceCurrency.hasMatch(text) || _barePrice.hasMatch(text));
  }

  static final RegExp _priceCurrency = RegExp(
    priceCurrencySource,
    caseSensitive: false,
  );
  static final RegExp _barePrice = RegExp(r'(?<!\d)\d{2,3}(?!\d)');

  /// What each line is of the dish that a price on its own line marks
  /// (#927), by the line's index: nothing unless more prices stand alone
  /// than inside a line.
  ///
  /// When every group of lines that holds such a price holds one, and a
  /// name too, a group is a dish. Otherwise the blank lines say nothing and
  /// the lines between two prices are one dish, or the end of one and the
  /// name of the next: [_describesAfterPrice] says which.
  static Map<int, _Part> _partsByOwnPrices(
    List<String> lines,
    List<_Line?> all,
  ) {
    final own = <int>[
      for (var i = 0; i < lines.length; i++)
        if (all[i] == null && _isOwnPrice(lines[i])) i,
    ];
    final inline = all.where((line) => line != null && line.priced).length;
    if (own.length <= inline) return const <int, _Part>{};

    // The unpriced lines from [from] up to [to], after the last priced one.
    List<int> between(int from, int to) {
      final found = <int>[];
      for (var i = from; i < to; i++) {
        final line = all[i];
        if (line == null) continue;
        if (line.priced) {
          found.clear();
        } else if (!line.notice || _startsServing(line.text)) {
          found.add(i);
        }
      }
      return found;
    }

    final parts = <int, _Part>{};
    // The first line that is no heading is the name, the rest describe it.
    void nameFirst(List<int> found) {
      var start = 0;
      while (start < found.length - 1 && _headsOwnPrice(all, found[start])) {
        start += 1;
      }
      for (var i = start; i < found.length; i++) {
        if (i > start && _headsOwnPrice(all, found[i])) break;
        parts[found[i]] = i == start ? _Part.name : _Part.description;
      }
    }

    void describeWith(List<int> found) {
      for (final index in found) {
        if (_headsOwnPrice(all, index)) break;
        parts[index] = _Part.description;
      }
    }

    final isOwn = own.toSet();
    List<int> pricesIn(int start, int end) => <int>[
      for (var i = start; i < end; i++)
        if (isOwn.contains(i)) i,
    ];

    final groups = _groups(lines);
    var texts = 0;
    var priced = 0;
    var whole = true;
    for (final (start, end) in groups) {
      final prices = pricesIn(start, end).length;
      final found = between(start, end).isNotEmpty;
      if (prices == 0) {
        if (found) texts += 1;
        continue;
      }
      priced += 1;
      if (prices > 1 || !found) whole = false;
    }
    if (whole && (priced == 1 || texts < priced)) {
      for (final (start, end) in groups) {
        final price = pricesIn(start, end).firstOrNull;
        if (price == null) continue;
        final above = between(start, price);
        final below = between(price + 1, end);
        nameFirst(above.isEmpty ? below : above);
        // One price in all does not say whether the line under it describes
        // the dish or is the next one.
        if (above.isNotEmpty &&
            below.isNotEmpty &&
            (priced > 1 || _describesDish(all[below.first]!.text))) {
          describeWith(below);
        }
      }
      return parts;
    }

    final runs = <List<int>>[
      between(0, own.first),
      for (var i = 0; i < own.length; i++)
        between(own[i] + 1, i + 1 < own.length ? own[i + 1] : lines.length),
    ];
    if (runs.first.isEmpty) {
      runs.skip(1).forEach(nameFirst);
    } else if (_describesAfterPrice(all, runs)) {
      for (var i = 0; i < runs.length; i++) {
        final run = runs[i];
        if (run.isEmpty) continue;
        if (i == runs.length - 1) {
          describeWith(run);
          continue;
        }
        if (i > 0) describeWith(run.sublist(0, run.length - 1));
        parts[run.last] = _Part.name;
      }
    } else {
      runs.take(runs.length - 1).forEach(nameFirst);
    }
    return parts;
  }

  /// Whether the lines before, between and after the prices ([runs]) read
  /// name, price, description, rather than name, description, price
  /// (#927). Two lines before the first price, or a run that ends in words
  /// that describe, speak for the second; a run that starts with such words
  /// for the first, and so do lines after the last price, unless every
  /// price has one line above it and those lines look like a dish.
  static bool _describesAfterPrice(List<_Line?> all, List<List<int>> runs) {
    bool describes(int index) => _describesDish(all[index]!.text);

    final inner = runs.sublist(1, runs.length - 1);
    final last = runs.last;
    var score =
        last.isNotEmpty &&
            (describes(last.first) || inner.any((run) => run.length > 1))
        ? 1
        : 0;
    final first = runs.first.where((i) => !_headsOwnPrice(all, i));
    if (first.length > 1) score -= 1;
    for (final run in inner) {
      if (run.length < 2) continue;
      if (describes(run.first)) score += 1;
      if (describes(run.last)) score -= 1;
    }
    return score > 0;
  }

  /// Whether [text] reads as what is in a dish, not as a name: a serving
  /// sentence, a list, or more words than a name has.
  static bool _describesDish(String text) =>
      _startsServing(text) ||
      text.contains(',') ||
      text.split(_whitespace).length > pastedHeaderMaxWords;

  /// Whether line [index] is a heading among lines that own prices sort
  /// into dishes: one that says so itself (`דגים:`, `Starters`).
  static bool _headsOwnPrice(List<_Line?> all, int index) {
    final text = all[index]!.text;
    return text.endsWith(':') ||
        _isSectionName(text) ||
        _headsItsDishes(text, all, index);
  }

  /// The runs of [lines] with no blank line in them, each as its first
  /// index and the one after its last.
  static List<(int, int)> _groups(List<String> lines) {
    final groups = <(int, int)>[];
    var start = 0;
    for (var i = 0; i <= lines.length; i++) {
      if (i < lines.length && lines[i].isNotEmpty) continue;
      if (i > start) groups.add((start, i));
      start = i + 1;
    }
    return groups;
  }

  /// Whether every group of lines in a paste without prices is one dish
  /// and what describes it (#928): a first line shaped like a name and no
  /// section's, then lines that wrap or say how it is served, or one line
  /// that lists what is in it.
  static bool _groupsAreDishes(List<String> lines, List<_Line?> read) {
    var described = 0;
    for (final (start, end) in _groups(lines)) {
      if (end - start < 2) continue;
      final name = read[start];
      if (name == null ||
          name.emphasised ||
          name.bullet != _Bullet.none ||
          !_isHeaderShaped(name.text) ||
          _headsOwnPrice(read, start)) {
        return false;
      }
      for (var i = start + 1; i < end; i++) {
        final line = read[i];
        if (line == null || line.priced) return false;
        final lists =
            end - start == 2 &&
            line.bullet == _Bullet.none &&
            _describesDish(line.text);
        if (!lists && !_continues(line, name) && !_startsServing(line.text)) {
          return false;
        }
      }
      described += 1;
    }
    return described > 0;
  }

  /// Whether the next group after the lone line [index] holds two lines or
  /// more.
  static bool _groupFollows(List<String> lines, int index) {
    for (var i = index + 1; i < lines.length; i++) {
      if (lines[i].isEmpty) continue;
      return i + 1 < lines.length && lines[i + 1].isNotEmpty;
    }
    return false;
  }

  /// Whether at least two non-blank lines sit next to each other. A paste
  /// with none is double-spaced throughout, so a blank line after a line
  /// says nothing about that line being a header.
  static bool _hasAdjacentLines(List<String> lines) {
    for (var i = 1; i < lines.length; i++) {
      if (lines[i].isNotEmpty && lines[i - 1].isNotEmpty) return true;
    }
    return false;
  }

  /// Whether [cleaned], the price-free text of line [index], is short,
  /// digit-free, alone on its line group and followed by a blank line and
  /// then more text: a header introduces something, so a last line never
  /// is one.
  static bool _isShortHeader(String cleaned, List<String> lines, int index) {
    if (_digit.hasMatch(cleaned)) return false;
    if (index > 0 && lines[index - 1].isNotEmpty) return false;
    if (cleaned.split(_whitespace).length > pastedHeaderMaxWords) return false;
    final next = index + 1;
    if (next >= lines.length || lines[next].isNotEmpty) return false;
    for (var i = next + 1; i < lines.length; i++) {
      if (lines[i].isNotEmpty) return true;
    }
    return false;
  }
}

/// What a line is of the dish that a price on its own line marks (#927).
enum _Part {
  /// The dish's name.
  name,

  /// Its description, or a part of it.
  description,
}

/// How a pasted line started (#282).
enum _Bullet {
  /// No bullet.
  none,

  /// A dash: a description under a plain dish, a list item under another.
  dash,

  /// A number (`1.`, `2)`), or a run of symbols holding an asterisk
  /// (`*`, `**`): always a list item.
  other,

  /// A run of symbols (`•`, `▪️`, `🔸`, `#`): a list item, or a
  /// heading's emoji when the next line has no bullet (#612).
  symbol,
}

/// One pasted line after [TextMenuSource] cleaned it.
final class _Line {
  const new({
    required this.text,
    required this.priced,
    required this.bullet,
    required this.emphasised,
    required this.notice,
    this.note = '',
  });

  /// The line with its sender prefix, HTML tags, bullet, emphasis and
  /// price removed, and without [note].
  final String text;

  /// The notice a priced dish line carries after its name (#629): `יש
  /// להזמין מראש` of `כתף טלה בתנור - יש להזמין מראש 320`, which becomes
  /// the dish's description, or the words after a price in a line's middle
  /// (R5: `כולל צ'יפס`); empty for every other line.
  final String note;

  /// [text] and [note] together, as the line read.
  String get whole => note.isEmpty ? text : '$text $note';

  /// This line read as a dish line, not a notice (#629), and as one with a
  /// price when [priced] says so (#927).
  _Line asDish({bool priced = false}) => _Line(
    text: text,
    priced: priced || this.priced,
    bullet: bullet,
    emphasised: emphasised,
    notice: false,
    note: note,
  );

  /// Whether a price was stripped from it.
  final bool priced;

  /// How it started.
  final _Bullet bullet;

  /// Whether it was wrapped in `*…*`, `_…_` or a run of marks (`== …
  /// ==`), or started with a Markdown heading marker.
  final bool emphasised;

  /// Whether it speaks about the whole menu (`isNoticeLine`, #620).
  final bool notice;
}
