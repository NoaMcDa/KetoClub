"""Finding a restaurant page's menu, and reading it out of its text (D19, #326).

The Python twin of ``WebsiteMenuLocator``. Pure: no I/O and nothing raises.
:func:`locate` tries, in order:

1. JSON-LD ``Menu`` / ``MenuSection`` / ``MenuItem`` markup with named items.
2. A link to the menu: the JSON-LD ``hasMenu`` URL first, then the page's own
   links whose address or text says "menu" or "תפריט", or that end in
   ``.pdf``. A menu-named PDF comes first, then a page whose own address
   names the menu, then a page only its link text names (#480), then any
   PDF, each group in page order. A page link must stay on the same site
   (``www.`` aside); a PDF may live elsewhere. A link back to the page itself
   is skipped. So is a link to a delivery or reservation platform, in the
   JSON-LD or on the page (:func:`is_platform_link`: Wolt, 10bis, Tabit,
   Ontopo; #603): their terms forbid copying their menus, so such a link is
   treated as absent and never fetched.
3. Nothing: the caller reads the page itself with :func:`menu_text`.
"""

import re
from dataclasses import dataclass
from typing import Final

from app.keto.dart_text import dart_lower, dart_trim, utf16_len
from app.keto.models import MenuCategory, to_json
from app.keto.text_menu import (
    CURRENCY_SOURCE,
    WS,
    WS_CLASS,
    dart_upper_first,
    has_letter,
    starts_lowercase,
)
from app.keto.vocabulary import vocabulary
from app.website.html import (
    DartUri,
    PageLink,
    UriFormatError,
    decode_full,
    json_ld_blocks,
    lines,
    links,
)
from app.website.json_ld import categories_from, menu_url_from
from app.website.platform_hosts import is_platform_link


@dataclass(frozen=True)
class JsonLdMenuFound:
    """The page carries a schema.org menu with items (step 1)."""

    categories: list[MenuCategory]


@dataclass(frozen=True)
class MenuLinkFound:
    """The page links to its menu, a menu page or a PDF (step 2)."""

    uri: DartUri

    @property
    def is_pdf(self) -> bool:
        """Whether ``uri`` names a PDF."""
        return _is_pdf(self.uri)


@dataclass(frozen=True)
class NoMenuLink:
    """Neither: the page's own text is all there is to read (step 3)."""


MenuLocation = JsonLdMenuFound | MenuLinkFound | NoMenuLink


def location_to_json(location: MenuLocation) -> dict[str, object]:
    """``location`` as the ``{kind, ...}`` object the golden export writes."""
    match location:
        case JsonLdMenuFound(categories=categories):
            return {"kind": "jsonLd", "categories": [to_json(c) for c in categories]}
        case MenuLinkFound(uri=uri):
            return {"kind": "link", "uri": uri.to_string(), "isPdf": location.is_pdf}
        case NoMenuLink():
            return {"kind": "none"}


def locate(html: str, page_url: DartUri) -> MenuLocation:
    """Where ``html``, fetched from ``page_url``, keeps its menu."""
    blocks = json_ld_blocks(html)
    categories = categories_from(blocks)
    if categories is not None:
        return JsonLdMenuFound(categories)

    from_json_ld = menu_url_from(blocks, page_url)
    if from_json_ld is not None and not _same_page(from_json_ld, page_url):
        return MenuLinkFound(from_json_ld)

    best: MenuLinkFound | None = None
    best_score = 0
    for link in links(html, page_url):
        if _same_page(link.uri, page_url) or is_platform_link(link.uri):
            continue
        is_pdf = _is_pdf(link.uri)
        address_named = _address_names_menu(link)
        named = address_named or _text_names_menu(link)
        if not is_pdf and not (named and _same_site(link.uri, page_url)):
            continue
        if is_pdf:
            score = 4 if named else 1
        else:
            score = 3 if address_named else 2
        if score > best_score:
            best = MenuLinkFound(link.uri)
            best_score = score
    return best if best is not None else NoMenuLink()


_PRICE_ONLY: Final = re.compile(
    rf"^(?:(?:מחיר|price){WS}*:?{WS}*)?(?:{CURRENCY_SOURCE}{WS}*)?"
    rf"[0-9]{{1,4}}(?:[.,][0-9]{{1,2}})?{WS}*(?:{CURRENCY_SOURCE})?\Z",
    re.IGNORECASE | re.ASCII,
)
# The separator is atomic, and tries the marks first: nothing after it can
# start with whitespace or a mark, so giving any of it back never finds a
# match (Dart's ``_trailingPrice`` answers the same), and a long run is
# not re-scanned per character (#268).
_TRAILING_PRICE: Final = re.compile(
    rf"(?>{WS}*[-–—:.…|]+{WS}*|{WS}+)(?:(?:מחיר|price){WS}*:?{WS}*)?"
    rf"(?:{CURRENCY_SOURCE}{WS}*)?[0-9]{{1,4}}(?:[.,][0-9]{{1,2}})?"
    rf"(?:{WS}*{CURRENCY_SOURCE})?{WS}*\Z",
    re.IGNORECASE | re.ASCII,
)
_DIETARY_TAG: Final = re.compile(
    rf"^\(?(?:(?:מנה{WS}+)?(?:צמחונית|צמחוני|טבעונית|טבעוני|חריפה|חריף"
    rf"|(?:ללא|נטול(?:ת)?){WS}+גלוטן)|vegan|vegetarian|veggie|spicy|v|vg|gf|df"
    rf"|gluten[{WS_CLASS}-]free|dairy[{WS_CLASS}-]free)\)?\Z",
    re.IGNORECASE | re.ASCII,
)
"""``WebsiteMenuLocator._dietaryTag``: a tag line dropped before reading."""
_ADDRESS: Final = re.compile(
    rf"(?:^|[{WS_CLASS},(])(?:רחוב|רח['׳\"]|שד['׳\"]|שדרות|דרך|כיכר|סמטת){WS}"
    r"|\b(?:st|street|ave|avenue|road|rd|blvd|boulevard)\b"
    rf"|^(?:tel[{WS_CLASS}-]aviv(?:[{WS_CLASS}-]yafo)?|jerusalem|haifa|herzliya"
    rf"|ramat[{WS_CLASS}-]gan|givatayim|holon|bat[{WS_CLASS}-]yam"
    rf"|petah[{WS_CLASS}-]tikva|ra'?anana|kfar[{WS_CLASS}-]saba"
    rf"|netanya|rishon[{WS_CLASS}-]le[{WS_CLASS}-]?zion|rehovot|ashdod|ashkelon"
    rf"|be'?er[{WS_CLASS}-]sheva|eilat|modi'?in|hod[{WS_CLASS}-]hasharon"
    rf"|ramat[{WS_CLASS}-]hasharon|תל[{WS_CLASS}-]אביב(?:[{WS_CLASS}-]יפו)?"
    rf"|ירושלים|חיפה|הרצליה|רמת[{WS_CLASS}-]גן|גבעתיים|חולון|בת[{WS_CLASS}-]ים"
    rf"|פתח[{WS_CLASS}-]תקו?וה|רעננה|כפר[{WS_CLASS}-]סבא|נתניה"
    rf"|ראשון[{WS_CLASS}-]לציון|רחובות|אשדוד|אשקלון|באר[{WS_CLASS}-]שבע|אילת"
    rf"|מודיעין|הוד[{WS_CLASS}-]השרון|רמת[{WS_CLASS}-]השרון){WS}*,",
    re.IGNORECASE | re.ASCII,
)
"""``WebsiteMenuLocator._address``: a street address, never a dish."""
# Where a ``_TRAILING_PRICE`` match can start (#268). ``re.search`` tries
# every position, and on a long run of dashes or spaces each try scans the
# rest of the run: cubic time. Two facts bound the tries without changing
# the answer:
# * the separator opens with whitespace or a dash-like mark, and a match
#   starting inside a run of either also starts at the run's first
#   character, so only run starts are tried;
# * a match ends the line and spans at most fifteen runs of whitespace,
#   marks, digits and anything else (separator 3, a ``מחיר:`` label and its
#   spaces 4, a leading currency and space 2, whole part 1, fraction 2,
#   currency and its space 2, trailing space 1; #480), so only the line's
#   last ``_PRICE_RUNS`` runs are tried.
_SEPARATOR_MARK: Final = "[-–—:.…|]"
_SEPARATOR_RUN_START: Final = re.compile(
    rf"(?<!{WS}){WS}|(?<!{_SEPARATOR_MARK}){_SEPARATOR_MARK}"
)
_RUN: Final = re.compile(rf"{WS}+|{_SEPARATOR_MARK}+|[0-9]+|[^0-9{WS_CLASS}\-–—:.…|]+")
_PRICE_RUNS: Final = 16
_ENDS_IN_DIGIT: Final = re.compile(r"[0-9\-–/]\Z")
_BULLET: Final = re.compile(rf"^[-•*·▪►]+{WS}*")
_WHITESPACE: Final = re.compile(f"{WS}+")
_ESCAPE: Final = re.compile("%([0-9A-Fa-f]{2})")


def menu_text(html: str) -> str | None:
    """The page's menu as lines ``text_menu.parse`` reads (a header per
    ``Name:`` line, a dish per line, its description on a ``- `` line after
    it), or ``None`` when fewer than ``minPricedLines`` of the dishes it reads
    are evidence of a menu (#577; :class:`_Evidence`).

    Prices are how a menu is told apart from the rest of a page, and only the
    stretch from the first priced line to the last is read, so navigation
    above and contact details below never become dishes. A page whose prices
    sit on their own lines reads each price as closing a dish: the line
    before it is the description when there are two, and a third line before
    those is a section header. A page whose prices end the dish line reads
    each priced line as a dish, and the lines after it as its description,
    except a short last line (three words, no comma) right before the next
    dish, which is a header. Nothing after the last priced dish is read. The
    prices themselves are dropped, as a paste's are.
    """
    page_lines = [
        line
        for line in lines(html)
        if not _DIETARY_TAG.search(line) and not _is_counter(line)
    ]
    price_only = 0
    inline = 0
    for line in page_lines:
        if _PRICE_ONLY.search(line):
            price_only += 1
        elif _inline_dish(line) is not None:
            inline += 1
    min_dishes = vocabulary().website.min_priced_lines
    if price_only + inline < min_dishes:
        return None
    if price_only < inline:
        out, evidence = _from_inline_prices(page_lines)
    elif _price_follows_name(page_lines):
        out, evidence = _from_name_then_price(page_lines)
    else:
        out, evidence = _from_separate_prices(page_lines)
    if evidence.count < min_dishes:
        return None
    return "\n".join(out) if out else None


_PRICE_NUMBER: Final = re.compile(r"[0-9]{1,4}(?:[.,][0-9]{1,2})?")
_PRICE_MARK: Final = re.compile(
    rf"מחיר|price|{CURRENCY_SOURCE}", re.IGNORECASE | re.ASCII
)
_SENTENCE_MARK: Final = re.compile("[!?]")
_YEARS: Final = range(1900, 2100)


class _Evidence:
    """The dishes that show a page's text is a menu (#577): Dart's
    ``_Evidence``.

    A page of news headlines, an events calendar, a review widget or a
    table of contents has numbers at the ends of its lines too, so a priced
    line alone is no proof. A dish read from the page counts when

    * its price reads as one: written with a currency or a price label, or
      else more than ``ratingMax`` (a star rating, a step), not a year (1900
      to 2099), and not exactly one more than the price before it (calendar
      days, chapter numbers);
    * its name reads as a dish's: a word of two letters, at most
      ``dishNameMaxWords`` words, and no ``!`` or ``?`` (a slogan, a call to
      action, a question);
    * its description is at most ``dishDescriptionMaxChars`` long (prose is
      not a dish's description);
    * and no dish counted before it has the same name.
    """

    def __init__(self, prices: list[str]) -> None:
        self._plausible = _plausible_prices(prices)
        self._names: set[str] = set()

    @property
    def count(self) -> int:
        """How many dishes counted."""
        return len(self._names)

    def add(self, name: str, description: str, price: int) -> None:
        """Counts the dish ``name`` read with the ``price``-th price."""
        if self._plausible[price] and _reads_as_dish(name, description):
            self._names.add(name)


def _is_counter(line: str) -> bool:
    """Dart ``_isCounter``: a price-only line that reads zero (a cart's or
    basket's count, ``0``, ``₪0.00``; #634). No menu sells a dish for
    nothing, and such a count above the menu would start the stretch read
    at the site's navigation."""
    return _PRICE_ONLY.search(line) is not None and not any(
        char in "123456789" for char in line
    )


def _plausible_prices(prices: list[str]) -> list[bool]:
    """Whether each of ``prices``, in page order, reads as a price."""
    rating_max = vocabulary().website.rating_max
    plausible: list[bool] = []
    previous: int | None = None
    for price in prices:
        found = _PRICE_NUMBER.search(price)
        number = found.group(0) if found is not None else ""
        value = float(number.replace(",", ".")) if number else 0.0
        whole = int(number) if number.isdigit() else None
        rating = value <= rating_max
        year = whole is not None and len(number) == 4 and whole in _YEARS
        count = whole is not None and previous is not None and whole == previous + 1
        plausible.append(
            _PRICE_MARK.search(price) is not None or not (rating or year or count)
        )
        previous = whole
    return plausible


def _reads_as_dish(name: str, description: str) -> bool:
    website = vocabulary().website
    return (
        _has_two_letters(name)
        and len(_WHITESPACE.split(name)) <= website.dish_name_max_words
        and _SENTENCE_MARK.search(name) is None
        and utf16_len(description) <= website.dish_description_max_chars
    )


def _has_two_letters(text: str) -> bool:
    """``RegExp(r'\\p{L}{2}', unicode: true).hasMatch(text)``."""
    return any(
        has_letter(first) and has_letter(second)
        for first, second in zip(text, text[1:], strict=False)
    )


def _runs_between_prices(page_lines: list[str]) -> list[list[str]]:
    """The runs of lines between price-only lines (Dart
    ``_runsBetweenPrices``)."""
    runs: list[list[str]] = [[]]
    for line in page_lines:
        if _PRICE_ONLY.search(line):
            runs.append([])
        else:
            runs[-1].append(line)
    return runs


def _price_follows_name(page_lines: list[str]) -> bool:
    """Whether the page reads ``name / price / description`` (#480)."""
    runs = _runs_between_prices(page_lines)
    after = 0
    before = 0
    for index in range(len(runs) - 1):
        if not runs[index] or not runs[index + 1]:
            continue
        words_before = len(_WHITESPACE.split(runs[index][-1]))
        words_after = len(_WHITESPACE.split(runs[index + 1][0]))
        if words_after > words_before:
            after += 1
        elif words_after < words_before:
            before += 1
    return after > before


def _from_name_then_price(page_lines: list[str]) -> tuple[list[str], _Evidence]:
    """Dart ``_fromNameThenPrice``."""
    out: list[str] = []
    runs = _runs_between_prices(page_lines)
    # The price between runs ``i`` and ``i + 1`` closes the name run ``i``
    # ends with.
    evidence = _Evidence([line for line in page_lines if _PRICE_ONLY.search(line)])
    name: str | None = None
    for index, run in enumerate(runs):
        is_last = index == len(runs) - 1
        description: list[str] = []
        rest = run
        if name is not None and run:
            description.append(run[0])
            rest = run[1:]
        following: str | None = None
        header: str | None = None
        if not is_last and rest:
            following = rest[-1]
            between = rest[:-1]
            if between and _looks_like_header(between[-1]):
                header = between[-1]
                description.extend(between[:-1])
            else:
                description.extend(between)
        if name is not None:
            _emit_dish(out, name, description, evidence, index - 1)
        if header is not None:
            _emit_header(out, header)
        name = following
    return out, evidence


def _from_separate_prices(page_lines: list[str]) -> tuple[list[str], _Evidence]:
    out: list[str] = []
    evidence = _Evidence([line for line in page_lines if _PRICE_ONLY.search(line)])
    price = -1
    pending: list[str] = []
    for line in page_lines:
        if not _PRICE_ONLY.search(line):
            pending.append(line)
            continue
        price += 1
        block, pending = pending, []
        if not block:
            continue
        if len(block) == 1:
            _emit_dish(out, block[0], [], evidence, price)
        else:
            if len(block) >= 3:
                _emit_header(out, block[-3])
            _emit_dish(out, block[-2], [block[-1]], evidence, price)
    return out, evidence


def _from_inline_prices(page_lines: list[str]) -> tuple[list[str], _Evidence]:
    out: list[str] = []
    dishes = [_inline_dish(line) for line in page_lines]
    evidence = _Evidence([dish[1] for dish in dishes if dish is not None])
    between: list[str] = []
    description: list[str] = []
    have_dish = False
    name: str | None = None
    price = -1

    def close_dish() -> None:
        nonlocal name, description
        if name is not None:
            _emit_dish(out, name, description, evidence, price)
        name = None
        description = []

    for line, dish in zip(page_lines, dishes, strict=True):
        if dish is None:
            between.append(line)
            continue
        dish_name = dish[0]
        if not have_dish:
            if between and _looks_like_header(between[-1]):
                _emit_header(out, between[-1])
        elif len(between) == 1 and _looks_like_header(between[0]):
            close_dish()
            _emit_header(out, between[0])
        elif len(between) > 1:
            description.extend(between[:-1])
            close_dish()
            _emit_header(out, between[-1])
        else:
            description.extend(between)
        close_dish()
        name = dish_name
        price += 1
        have_dish = True
        between = []
    # Lines after the last priced dish are the page's footer, never its
    # description.
    close_dish()
    return out, evidence


def _inline_dish(line: str) -> tuple[str, str] | None:
    """The dish name in ``line`` and the price it ends in, when it ends in
    one, else ``None``. The name must hold a letter and must not itself end
    in a digit or a dash."""
    match = _trailing_price(line)
    if match is None:
        return None
    rest = dart_trim(line[: match.start()])
    if not has_letter(rest) or _ENDS_IN_DIGIT.search(rest):
        return None
    if _ADDRESS.search(rest):
        return None
    return rest, line[match.start() :]


def _trailing_price(line: str) -> re.Match[str] | None:
    """``_TRAILING_PRICE.search(line)``, in linear time (#268)."""
    first = len(line)
    for count, run in enumerate(_RUN.finditer(line[::-1]), start=1):
        first = len(line) - run.end()
        if count == _PRICE_RUNS:
            break
    for start in _SEPARATOR_RUN_START.finditer(line, first):
        match = _TRAILING_PRICE.match(line, start.start())
        if match is not None:
            return match
    return None


def _looks_like_header(line: str) -> bool:
    return "," not in line and len(_WHITESPACE.split(line)) <= 3


def _emit_header(out: list[str], line: str) -> None:
    # ``_TRAILING_COLONS.sub("", ...)``: one trailing run of colons, removed
    # without the regex's quadratic retries on a long run (#268).
    name = dart_trim(_clean(line).rstrip(":"))
    if has_letter(name):
        out.append(f"{name}:")


def _emit_dish(
    out: list[str], line: str, about: list[str], evidence: _Evidence, price: int
) -> None:
    """Writes the dish ``line`` and its description ``about`` to ``out``, and
    hands it to ``evidence`` with the index of the price that closed it."""
    name = _without_edge_separators(_clean(line))
    if name.endswith(":"):
        name = dart_trim(name[:-1])
    if not has_letter(name):
        return
    # ``text_menu.parse`` reads a line starting in lower case as the previous
    # dish's description; a dish name is capitalised so it stays a dish.
    if starts_lowercase(name):
        name = dart_upper_first(name)
    out.append(name)
    text = " ".join(cleaned for cleaned in map(_clean, about) if has_letter(cleaned))
    if text:
        out.append(f"- {text}")
    evidence.add(name, text, price)


_EDGE_SEPARATORS: Final = "|·•/\\-–—"


def _without_edge_separators(name: str) -> str:
    """Dart ``_withoutEdgeSeparators``: ``name`` without separators at its
    ends (``בוקר קל |``, #634), in linear time."""
    while name and (name[0] in _EDGE_SEPARATORS or name[-1] in _EDGE_SEPARATORS):
        name = dart_trim(name.strip(_EDGE_SEPARATORS))
    return name


def _clean(line: str) -> str:
    return dart_trim(_WHITESPACE.sub(" ", _BULLET.sub("", line, count=1)))


def _is_pdf(uri: DartUri) -> bool:
    return _lower(uri.path).endswith(".pdf")


def _lower(text: str) -> str:
    """Dart ``toLowerCase`` (one-to-one), fast for ASCII."""
    return text.lower() if text.isascii() else dart_lower(text)


def _address_names_menu(link: PageLink) -> bool:
    address = _lower(_decode_path(link.uri.path))
    return any(word in address for word in vocabulary().website.menu_words)


def _text_names_menu(link: PageLink) -> bool:
    text = _lower(link.text)
    return any(word in text for word in vocabulary().website.menu_words)


def _decode_path(path: str) -> str:
    """``path`` percent-decoded as UTF-8, else byte by byte as windows-1255
    (older Hebrew sites encode ``תפריט`` as ``%FA%F4%F8%E9%E8``). Never
    raises."""
    try:
        return decode_full(path)
    except UriFormatError:

        def one(match: re.Match[str]) -> str:
            octet = int(match.group(1), 16)
            # The Hebrew letters of windows-1255 sit at 0xE0-0xFA.
            return chr(0x05D0 + octet - 0xE0 if 0xE0 <= octet <= 0xFA else octet)

        return _ESCAPE.sub(one, path)


def _same_site(a: DartUri, b: DartUri) -> bool:
    return _bare_host(a) == _bare_host(b)


def _bare_host(uri: DartUri) -> str:
    host = _lower(uri.host_text)
    return host[4:] if host.startswith("www.") else host


def _same_page(a: DartUri, b: DartUri) -> bool:
    return (
        _same_site(a, b)
        and _trim_slash(a.path) == _trim_slash(b.path)
        and a.query_text == b.query_text
    )


def _trim_slash(path: str) -> str:
    return path[:-1] if path.endswith("/") else path
