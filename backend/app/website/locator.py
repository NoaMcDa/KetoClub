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
   treated as absent and never fetched. A link to an image is never a menu
   page either: the reader cannot read one (#716). Nor is a link whose text
   or address names another kind of document (an accessibility statement,
   terms, a privacy policy; #717).

   On a Hebrew page (:func:`page_language`), a link marked as another
   language (:func:`link_languages`) ranks below every menu-named link that
   is Hebrew or unmarked, though still above a PDF nothing names (#716).
   When such a link is still the best, its Hebrew twin is taken instead (the
   same address without its language mark, when the page links it); with no
   twin the link is kept with ``own_text_first``, so the page's own text is
   read first. A page in any other language ranks its links as before.

   On a page whose own address names the menu (a menu word in its path:
   ``/menu/``, ``/תפריט-ערב/``), every link found is marked
   ``own_text_first`` (#726): the page is the menu the person meant, read
   before its tabs to the other menus, and the link is followed only when
   the page's own text holds no menu.
3. Nothing: the caller reads the page itself with :func:`menu_text`.
"""

import re
from dataclasses import dataclass
from typing import Final

from app.keto.dart_text import dart_lower, dart_trim, utf16_len
from app.keto.models import MenuCategory, to_json
from app.keto.normaliser import contains_hebrew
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
    """The page links to its menu, a menu page or a PDF (step 2).

    ``own_text_first``: the page's own text, when it reads as a menu, is
    taken before ``uri`` is fetched: the page's own address names the menu
    (#726), or the page is Hebrew and ``uri`` is its menu in another
    language, with no Hebrew twin linked (#716).
    """

    uri: DartUri
    own_text_first: bool = False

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
        case MenuLinkFound(uri=uri, own_text_first=own_text_first):
            return {
                "kind": "link",
                "uri": uri.to_string(),
                "isPdf": location.is_pdf,
                "ownTextFirst": own_text_first,
            }
        case NoMenuLink():
            return {"kind": "none"}


def locate(html: str, page_url: DartUri) -> MenuLocation:
    """Where ``html``, fetched from ``page_url``, keeps its menu."""
    blocks = json_ld_blocks(html)
    categories = categories_from(blocks)
    if categories is not None:
        return JsonLdMenuFound(categories)

    # A menu page's own text is read before any link it has (#726).
    menu_page = _path_names_menu(page_url)
    from_json_ld = menu_url_from(blocks, page_url)
    if from_json_ld is not None and not _same_page(from_json_ld, page_url):
        return MenuLinkFound(from_json_ld, own_text_first=menu_page)

    page_links = links(html, page_url)
    languages = link_languages(page_links)
    page = _PageLanguage(html)
    best: PageLink | None = None
    best_rank = 0
    best_other = False
    for link, language in zip(page_links, languages, strict=True):
        if (
            _same_page(link.uri, page_url)
            or is_platform_link(link.uri)
            or _is_image(link.uri)
            or _names_non_menu_document(link)
        ):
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
        other = language is not None and language != _HEBREW and page.is_hebrew
        rank = score + (_NAMED_RANK if score > 1 else 0) + (0 if other else _OWN_RANK)
        if rank > best_rank:
            best = link
            best_rank = rank
            best_other = other
    if best is None:
        return NoMenuLink()
    if best_other:
        twin = _hebrew_twin(best, page_links, languages, page_url)
        if twin is not None:
            return MenuLinkFound(twin, own_text_first=menu_page)
        return MenuLinkFound(best.uri, own_text_first=True)
    return MenuLinkFound(best.uri, own_text_first=menu_page)


_NAMED_RANK: Final = 20
"""``WebsiteMenuLocator._namedRank``: what a menu-named link adds to its
score, so any of them, in either language, beats a PDF nothing names."""
_OWN_RANK: Final = 10
"""``WebsiteMenuLocator._ownRank``: what a link adds to its score unless it
is marked as another language than a Hebrew page's own (#716)."""
_HEBREW: Final = "he"
_LATIN_LETTER: Final = re.compile("[A-Za-zÀ-ÖØ-öø-ɏ]")
"""``WebsiteMenuLocator._latinLetter``, as ``app.keto.language`` reads one."""
_SUBTAG_MARK: Final = re.compile("[-_]")
_LANGUAGE_SEGMENT: Final = re.compile(r"^([a-z]{2})(?:[-_][a-z]{2})?\Z")


class _PageLanguage:
    """Whether one page is Hebrew (:func:`page_language`), read only when
    first asked for: when a link is marked with another language."""

    def __init__(self, html: str) -> None:
        self._html = html
        self._hebrew: bool | None = None

    @property
    def is_hebrew(self) -> bool:
        """Whether the page's language is ``he``."""
        if self._hebrew is None:
            self._hebrew = page_language(self._html) == _HEBREW
        return self._hebrew


def page_language(html: str) -> str | None:
    """``WebsiteMenuLocator.pageLanguage``: the language ``html``'s visible
    text is written in (#716). ``he`` when at least as many of its
    :func:`~app.website.html.lines` hold a Hebrew letter as hold a Latin
    letter and no Hebrew one, ``en`` when more do, else ``None``."""
    hebrew = 0
    latin = 0
    for line in lines(html):
        if contains_hebrew(line):
            hebrew += 1
        elif _LATIN_LETTER.search(line):
            latin += 1
    if hebrew == 0 and latin == 0:
        return None
    return _HEBREW if hebrew >= latin else "en"


def link_languages(page_links: list[PageLink]) -> list[str | None]:
    """``WebsiteMenuLocator.linkLanguages``: the language each link is marked
    with, or ``None`` (#716): its ``hreflang``; else its address (a language
    query value, subdomain or path segment, or a language's name in the
    path); else its text (a code alone, or a language's name); else, when the
    page labels its menu links in both scripts, its text's script."""
    hebrew_label = False
    latin_label = False
    for link in page_links:
        if not _text_names_menu(link):
            continue
        if contains_hebrew(link.text):
            hebrew_label = True
        elif _LATIN_LETTER.search(link.text):
            latin_label = True
    scripts = hebrew_label and latin_label
    return [_link_language(link, scripts=scripts) for link in page_links]


def _link_language(link: PageLink, *, scripts: bool) -> str | None:
    marked = (
        _tag_language(link.hreflang)
        or _address_language(link.uri)
        or _text_language(link.text)
    )
    if marked is not None or not scripts:
        return marked
    if contains_hebrew(link.text):
        return _HEBREW
    return "en" if _LATIN_LETTER.search(link.text) else None


def _tag_language(tag: str) -> str | None:
    """The language a tag names (``en-US``, ``he_IL``): its first subtag,
    when that is one of the vocabulary's language codes."""
    return _code_language(_SUBTAG_MARK.split(_lower(dart_trim(tag)))[0])


def _code_language(code: str) -> str | None:
    if code not in vocabulary().website.language_codes:
        return None
    return _HEBREW if code == "iw" else code


def _segment_language(segment: str) -> str | None:
    """The language ``segment`` (a path segment, a host label, a link's text)
    is the code of: ``en``, ``EN``, ``en-us``, ``en_GB``."""
    match = _LANGUAGE_SEGMENT.match(_lower(segment))
    return None if match is None else _code_language(match.group(1))


def _address_language(uri: DartUri) -> str | None:
    parameters = vocabulary().website.language_parameters
    for parameter in uri.query_text.split("&"):
        equals = parameter.find("=")
        if equals < 0 or _lower(parameter[:equals]) not in parameters:
            continue
        language = _tag_language(parameter[equals + 1 :])
        if language is not None:
            return language
    labels = _lower(uri.host_text).split(".")
    if len(labels) > 2:
        language = _segment_language(labels[0])
        if language is not None:
            return language
    for segment in uri.path.split("/"):
        language = _segment_language(segment)
        if language is not None:
            return language
    return _named_language(_lower(_decode_path(uri.path)))


def _text_language(text: str) -> str | None:
    return _segment_language(dart_trim(text)) or _named_language(_lower(text))


def _named_language(text: str) -> str | None:
    for name, language in vocabulary().website.language_names:
        if name in text:
            return language
    return None


def _hebrew_twin(
    link: PageLink,
    page_links: list[PageLink],
    languages: list[str | None],
    page_url: DartUri,
) -> DartUri | None:
    """``WebsiteMenuLocator._hebrewTwin``: the link in the page's own language
    that ``link`` is the other-language copy of, or ``None`` (also when the
    twin is the page itself)."""
    twin = _without_language(link.uri)
    if twin is None:
        return None
    path, query = twin
    for candidate, language in zip(page_links, languages, strict=True):
        if (
            (language is not None and language != _HEBREW)
            or is_platform_link(candidate.uri)
            or not _same_site(candidate.uri, link.uri)
            or _trim_slash(candidate.uri.path) != path
            or candidate.uri.query_text != query
        ):
            continue
        return None if _same_page(candidate.uri, page_url) else candidate.uri
    return None


def _without_language(uri: DartUri) -> tuple[str, str] | None:
    segments = uri.path.split("/")
    path = [segment for segment in segments if _segment_language(segment) is None]
    parameters = uri.query_text.split("&") if uri.query_text else []
    query = [p for p in parameters if not _is_language_parameter(p)]
    if len(path) == len(segments) and len(query) == len(parameters):
        return None
    return _trim_slash("/".join(path)), "&".join(query)


def _is_language_parameter(parameter: str) -> bool:
    equals = parameter.find("=")
    return (
        equals >= 0
        and _lower(parameter[:equals]) in vocabulary().website.language_parameters
    )


_NUMBER: Final = r"[0-9]{1,4}(?:[.,][0-9]{1,2})?"
_SIZES: Final = rf"{_NUMBER}(?:{WS}*/{WS}*{_NUMBER})+"
"""Two sizes' prices or more with a slash (``35/30``, #717)."""
_PRICE_ONLY: Final = re.compile(
    rf"^(?:(?:מחיר|price){WS}*:?{WS}*)?(?:"
    rf"(?:{CURRENCY_SOURCE}{WS}*)?{_NUMBER}{WS}*(?:{CURRENCY_SOURCE})?"
    rf"|{CURRENCY_SOURCE}{WS}*{_SIZES}{WS}*(?:{CURRENCY_SOURCE})?"
    rf"|{_SIZES}{WS}*{CURRENCY_SOURCE})\Z",
    re.IGNORECASE | re.ASCII,
)
"""``WebsiteMenuLocator._priceOnly``: a line that is only a price; sizes'
prices with a slash only with a currency (a bare ``16/12`` may be a date)."""
# The separator is atomic, and tries the marks first: nothing after it can
# start with whitespace or a mark, so giving any of it back never finds a
# match (Dart's ``_trailingPrice`` answers the same), and a long run is
# not re-scanned per character (#268). A run of ``/`` is a separator too
# (``קבב טלה // 62 ₪``, #718). The price may be for a weight (``_PER_WEIGHT``,
# ``פריים ריב // 65 ₪ ל100 ג'``, #735).
_PER_WEIGHT: Final = (
    rf"{WS}*(?:ל|per|/){WS}*-?{WS}*(?:[0-9]{{1,4}}{WS}*)?"
    r"(?:גרם|גר|ג|ק\"ג|ק״ג|קילו|kg|grams?|gr|g)['׳.]?"
)
"""``WebsiteMenuLocator._perWeight``: the weight a price is for, after it
(``ל100 ג'``, ``ל-100 גרם``, ``לק"ג``, ``per 100g``, ``/kg``)."""
_TRAILING_PRICE: Final = re.compile(
    rf"(?>{WS}*[-–—:.…|/]+{WS}*|{WS}+)(?:(?:מחיר|price){WS}*:?{WS}*)?"
    rf"(?:{CURRENCY_SOURCE}{WS}*)?[0-9]{{1,4}}(?:[.,][0-9]{{1,2}})?"
    rf"(?:{WS}*{CURRENCY_SOURCE})?(?:{_PER_WEIGHT})?{WS}*\Z",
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
# * a match ends the line and spans at most twenty-four runs of whitespace,
#   marks, digits and anything else (separator 3, a ``מחיר:`` label and its
#   spaces 4, a leading currency and space 2, whole part 1, fraction 2,
#   currency and its space 2, a weight 9: space, ``ל``, space, dash, space,
#   amount, space, unit, full stop; trailing space 1; #480, #735), so only
#   the line's last ``_PRICE_RUNS`` runs are tried.
_SEPARATOR_MARK: Final = "[-–—:.…|/]"
_SEPARATOR_RUN_START: Final = re.compile(
    rf"(?<!{WS}){WS}|(?<!{_SEPARATOR_MARK}){_SEPARATOR_MARK}"
)
_RUN: Final = re.compile(rf"{WS}+|{_SEPARATOR_MARK}+|[0-9]+|[^0-9{WS_CLASS}\-–—:.…|/]+")
_PRICE_RUNS: Final = 25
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
    those is a section header. A page whose prices end the dish line (also
    a price for a weight, ``per 100g``) reads each priced line as a dish,
    and the lines after it as its description, except a short last line
    (three words, no comma) right before the next dish, which is a header,
    unless it ends a sentence with a full stop or follows a line ending in a
    comma: then it is the description wrapped onto a second line (#735).
    Nothing after the last priced dish is read. The prices themselves are
    dropped, as a paste's are.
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
    """Dart ``_fromSeparatePrices``: ``name / description / price``, and a
    run of at least ``minPricedLines`` prices right after as many lines
    with none read as a column of names and a column of their prices
    (#717)."""
    out: list[str] = []
    is_price = [_PRICE_ONLY.search(line) is not None for line in page_lines]
    evidence = _Evidence(
        [
            line
            for line, price_only in zip(page_lines, is_price, strict=True)
            if price_only
        ]
    )
    min_column = vocabulary().website.min_priced_lines
    price = -1
    pending: list[str] = []
    index = 0
    while index < len(page_lines):
        line = page_lines[index]
        if not is_price[index]:
            pending.append(line)
            index += 1
            continue
        block, pending = pending, []
        # The run is counted only as far as one past the lines before it,
        # so every line is looked at a bounded number of times (#268).
        run = 1
        while (
            run <= len(block)
            and index + run < len(page_lines)
            and is_price[index + run]
        ):
            run += 1
        if min_column <= run <= len(block):
            names = len(block) - run
            if names > 0 and _looks_like_header(block[names - 1]):
                _emit_header(out, block[names - 1])
            for name in block[names:]:
                price += 1
                _emit_dish(out, name, [], evidence, price)
            index += run
            continue
        index += 1
        price += 1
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
        elif between and _heads_section(
            between[-2] if len(between) > 1 else "", between[-1]
        ):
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
    in a digit, a dash or a slash (``Coffee 12/15`` is no dish); a run of
    slashes before the price is a separator (#718)."""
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


def _heads_section(previous: str, line: str) -> bool:
    """Dart ``_headsSection``: whether ``line``, the last of the lines
    between two priced dishes, heads the next dish's section rather than
    ending the description ``previous`` is part of (empty when ``line`` is
    the only one; #735). A wrapped description's tail is a header only when
    it looks like one, does not end a sentence with a full stop, and does
    not follow a line left open with a comma."""
    return (
        _looks_like_header(line)
        and not line.endswith(".")
        and not previous.endswith(",")
    )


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


def _is_image(uri: DartUri) -> bool:
    """``WebsiteMenuLocator._isImage``: a link to a picture is never a menu
    page (#716)."""
    path = _lower(uri.path)
    return any(path.endswith(end) for end in vocabulary().website.image_extensions)


def _names_non_menu_document(link: PageLink) -> bool:
    """``WebsiteMenuLocator._namesNonMenuDocument``: whether ``link``'s text
    or address names a document that is never a menu (#717)."""
    text = _lower(link.text)
    address = _lower(_decode_path(link.uri.path))
    return any(
        word in text or word in address
        for word in vocabulary().website.non_menu_document_words
    )


def _lower(text: str) -> str:
    """Dart ``toLowerCase`` (one-to-one), fast for ASCII."""
    return text.lower() if text.isascii() else dart_lower(text)


def _address_names_menu(link: PageLink) -> bool:
    return _path_names_menu(link.uri)


def _path_names_menu(uri: DartUri) -> bool:
    """Whether ``uri``'s path, percent-decoded, holds one of the menu words."""
    address = _lower(_decode_path(uri.path))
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
