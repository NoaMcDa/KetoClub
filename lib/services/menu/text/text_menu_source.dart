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
/// - Lines are trimmed and blank ones dropped, though a blank line is
///   remembered, because it can end a section header.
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
///   `45 ₪`, `48 ש"ח`, `(128)`, `........ 48`, `48/56`), a leading one
///   ([pastedPricePrefix]: `45 Pasta`, `₪38 Omelette`) and a size's one
///   ([pastedSizedPrice]). A line that was only a price disappears. Prices
///   never reach a dish, so none can reach a prompt or a card. A line that
///   lost a price is "priced".
///
/// Then each line is, in this order:
///
/// - A section header when it ends in `:`.
/// - A notice when it speaks about the whole menu ([isNoticeLine]:
///   `מחירים כוללים מע"מ`, `שירות 12% לא כלול`, `יש להזמין מראש`; #620),
///   wherever it stands: first, last, after a blank line or between two
///   priced dishes. It is kept as a dish of the section it stands in,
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
/// - The previous dish's description continued (a wrapped line), straight
///   after a dish, when it starts with `(`; or with a dash, unless the
///   dish above was itself bulleted (then the dashes are a list); or with
///   a lowercase letter, unless the dish above did too (then the paste is
///   an all-lowercase list). A line with any other bullet never is.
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
/// - A short line (at most [pastedHeaderMaxWords] words, no digits) that
///   stands alone, with a blank line (or the start of the text) before it
///   and a blank line and then more text after it, is a section header
///   too. Standing alone matters: the last dish of a group is also
///   followed by a blank line, but has a dish right above it. When every
///   line of the paste is separated from the next by a blank one, this
///   rule is off, since otherwise every dish would read as a header.
/// - Every other line is a dish: `price: 0`, no options, id `p1..pN` in
///   line order. At most [maxAnalysedDishes] dishes are kept.
///
/// The result is `null` when no dish survived, and when the text holds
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
    final lines = text.split(_lineBreak).map((line) => line.trim()).toList();
    final blankRuleOn = _hasAdjacentLines(lines);
    final all = [for (final line in lines) _read(line)];
    if (_isOneWord(all)) return null;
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

    final categories = <MenuCategory>[];
    var categoryId = _uncategorisedId;
    var categoryName = uncategorisedName;
    var dishes = <Dish>[];
    var headerCount = 0;
    var dishCount = 0;
    // Whether the previous kept line was a dish, so a wrapped line has
    // something to join: cleared by a blank line and by a header.
    var canContinue = false;
    // The line that made the current dish, which decides what may join it.
    _Line? dishLine;

    void startCategory(String name) {
      if (dishes.isNotEmpty) {
        categories.add(
          MenuCategory(id: categoryId, name: categoryName, dishes: dishes),
        );
        dishes = <Dish>[];
      }
      headerCount += 1;
      categoryId = '$_uncategorisedId-$headerCount';
      categoryName = name;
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
        ),
      );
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
        dishCount += 1;
        dishes.add(
          Dish(
            id: 'p$dishCount',
            name: cleaned,
            description: '',
            price: 0,
            options: const <DishOption>[],
          ),
        );
        canContinue = true;
        dishLine = line;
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
      if (canContinue && above != null && _continues(line, above)) {
        describe(cleaned);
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

      if (blankRuleOn && _isShortHeader(cleaned, lines, i)) {
        startCategory(cleaned);
        continue;
      }

      dishCount += 1;
      dishes.add(
        Dish(
          id: 'p$dishCount',
          name: cleaned,
          description: '',
          price: 0,
          options: const <DishOption>[],
        ),
      );
      canContinue = true;
      dishLine = line;
    }
    if (dishes.isNotEmpty) {
      categories.add(
        MenuCategory(id: categoryId, name: categoryName, dishes: dishes),
      );
    }
    if (categories.isEmpty) return null;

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

  /// The currency of a pasted menu: it carries none, and KetoClub only
  /// serves Israel, as `WoltMenuMapper` also assumes. No price is ever
  /// shown for a scan, so this is only ever stored.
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
    var emphasised = false;
    final unwrapped = _unwrapped(text);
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
    final withoutSuffix = text.replaceFirst(pastedPriceSuffix, '').trim();
    final withoutPrefix = withoutSuffix.replaceFirst(pastedPricePrefix, '');
    final cleaned = withoutPrefix.replaceAll(pastedSizedPrice, '').trim();
    if (!_hasLetterOrDigit.hasMatch(cleaned)) return null;
    return _Line(
      text: cleaned,
      priced: withoutSuffix != text.trim() || withoutPrefix != withoutSuffix,
      bullet: bullet,
      emphasised: emphasised,
      notice: isNoticeLine(cleaned),
    );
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
  });

  /// The line with its sender prefix, HTML tags, bullet, emphasis and
  /// price removed.
  final String text;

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
