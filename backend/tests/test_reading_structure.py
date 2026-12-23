"""Tests for the structurer (#506): synthetic word boxes in, dishes out. No
page, no PDF and no OCR is involved: every word is placed by hand."""

import math
from collections.abc import Sequence

import pytest

from app.keto.fingerprint import scan_ref
from app.keto.vocabulary import vocabulary
from app.reading.structure import (
    ReadDish,
    deskew,
    heading_name,
    is_junk,
    primary_script,
    read_dishes,
    reading_order,
    structure,
    to_menu,
)
from app.reading.words import PageWords, Script, Word

_NOW = "2026-12-03T10:00:00.000Z"


def _ltr(
    text: str,
    x: float,
    y: float,
    *,
    size: float = 10,
    bold: bool | None = None,
    line: int | None = None,
) -> list[Word]:
    """``text``'s words left to right from ``x``, ``y`` their top."""
    words = []
    for word in text.split():
        width = 0.55 * size * len(word)
        words.append(Word(word, x, y, x + width, y + size, size, bold, line))
        x += width + 0.3 * size
    return words


def _rtl(
    text: str,
    right: float,
    y: float,
    *,
    size: float = 10,
    bold: bool | None = None,
    line: int | None = None,
) -> list[Word]:
    """``text``'s words (in reading order) right to left from ``right``."""
    words = []
    x = right
    for word in text.split():
        width = 0.55 * size * len(word)
        words.append(Word(word, x - width, y, x, y + size, size, bold, line))
        x -= width + 0.3 * size
    return words


def _pdf_page(*runs: list[Word], page: int = 1) -> PageWords:
    words = tuple(word for run in runs for word in run)
    return PageWords(page, 595, 842, words, styled=True)


def _ocr_page(*runs: list[Word], page: int = 1) -> PageWords:
    words = tuple(word for run in runs for word in run)
    return PageWords(page, 1000, 1400, words, styled=False)


def _named(dishes: Sequence[ReadDish]) -> list[tuple[str | None, str, str]]:
    return [(dish.category, dish.name, dish.description) for dish in dishes]


# --- English, from a PDF's text layer --------------------------------------


def test_a_heading_a_bold_name_a_price_and_a_description() -> None:
    page = _pdf_page(
        _ltr("Starters", 72, 60, size=16, bold=True),
        _ltr("Burrata", 72, 100, bold=True),
        _ltr("52", 480, 100, bold=False),
        _ltr("Tomatoes, basil, olive oil", 72, 114, bold=False),
        _ltr("Beef carpaccio", 72, 140, bold=True),
        _ltr("64", 480, 140, bold=False),
        _ltr("Rocket, parmesan, lemon", 72, 154, bold=False),
    )

    assert _named(read_dishes([page])) == [
        ("Starters", "Burrata", "Tomatoes, basil, olive oil"),
        ("Starters", "Beef carpaccio", "Rocket, parmesan, lemon"),
    ]


def test_a_wrapped_description_is_one_text() -> None:
    page = _pdf_page(
        _ltr("Mains", 72, 60, size=16, bold=True),
        _ltr("Grilled salmon", 72, 100, bold=True),
        _ltr("68", 480, 100, bold=False),
        _ltr("Lemon butter, green beans,", 72, 114, bold=False),
        _ltr("roasted cherry tomatoes", 72, 126, bold=False),
        _ltr("Ribeye steak", 72, 152, bold=True),
        _ltr("112", 480, 152, bold=False),
        _ltr("Chimichurri", 72, 166, bold=False),
    )

    assert _named(read_dishes([page]))[0] == (
        "Mains",
        "Grilled salmon",
        "Lemon butter, green beans, roasted cherry tomatoes",
    )


def test_two_columns_are_read_apart() -> None:
    page = _pdf_page(
        _ltr("Burrata", 50, 100, bold=True),
        _ltr("52", 230, 100, bold=False),
        _ltr("Tomatoes, basil", 50, 114, bold=False),
        _ltr("Carpaccio", 50, 140, bold=True),
        _ltr("64", 230, 140, bold=False),
        _ltr("Rocket, parmesan", 50, 154, bold=False),
        _ltr("Ribeye", 330, 100, bold=True),
        _ltr("112", 510, 100, bold=False),
        _ltr("Chimichurri, fries", 330, 114, bold=False),
        _ltr("Salmon", 330, 140, bold=True),
        _ltr("68", 510, 140, bold=False),
        _ltr("Lemon butter, greens", 330, 154, bold=False),
    )

    assert sorted(
        (name, description) for _, name, description in _named(read_dishes([page]))
    ) == [
        ("Burrata", "Tomatoes, basil"),
        ("Carpaccio", "Rocket, parmesan"),
        ("Ribeye", "Chimichurri, fries"),
        ("Salmon", "Lemon butter, greens"),
    ]


def test_lines_that_are_not_dishes_are_left_out() -> None:
    page = _pdf_page(
        _ltr("Mains", 72, 60, size=16, bold=True),
        _ltr("Grilled salmon", 72, 100, bold=True),
        _ltr("68", 480, 100, bold=False),
        _ltr("Lemon butter", 72, 114, bold=False),
        _ltr("Ribeye steak", 72, 140, bold=True),
        _ltr("112", 480, 140, bold=False),
        _ltr("Chimichurri", 72, 154, bold=False),
        _ltr("Tel: 03-6123456", 72, 700, bold=False),
        _ltr("www.cafe-noir.example", 72, 720, bold=False),
    )

    names = [name for _, name, _ in _named(read_dishes([page]))]
    assert names == ["Grilled salmon", "Ribeye steak"]


@pytest.mark.parametrize(
    "text",
    ["Tel: 03-6123456", "www.cafe-noir.example", "@cafenoir", "052-1234567", "₪"],
)
def test_contact_lines_and_bare_signs_are_junk(text: str) -> None:
    assert is_junk(text)


@pytest.mark.parametrize("text", ["Grilled salmon", "סלט ירוק", "Ribeye 300g"])
def test_a_dish_is_not_junk(text: str) -> None:
    assert not is_junk(text)


def test_a_weight_that_wraps_is_not_read_as_a_price() -> None:
    page = _pdf_page(
        _ltr("Grill", 72, 60, size=16, bold=True),
        _ltr("Entrecote steak, 250", 72, 100, bold=False),
        _ltr("128", 480, 100, bold=False),
        _ltr("grams, fries and salad", 72, 114, bold=False),
        _ltr("Chicken skewers", 72, 140, bold=False),
        _ltr("74", 480, 140, bold=False),
        _ltr("Lamb kebab", 72, 166, bold=False),
        _ltr("82", 480, 166, bold=False),
    )

    dishes = read_dishes([page])
    assert (dishes[0].name, dishes[0].description) == (
        "Entrecote steak, 250",
        "grams, fries and salad",
    )
    assert [dish.name for dish in dishes[1:]] == ["Chicken skewers", "Lamb kebab"]


# --- Hebrew ---------------------------------------------------------------


def test_a_hebrew_page_reads_right_to_left_with_its_prices() -> None:
    page = _pdf_page(
        _rtl("מנות עיקריות", 520, 60, size=16, bold=True),
        _rtl("סלמון בגריל", 520, 100, bold=True),
        _ltr("78", 70, 100, bold=False),
        _rtl("חמאת לימון, שעועית ירוקה", 520, 114, bold=False),
        _rtl("אנטריקוט", 520, 140, bold=True),
        _ltr("112", 70, 140, bold=False),
        _rtl("צ'ימיצ'ורי, ירקות צלויים", 520, 154, bold=False),
    )

    assert _named(read_dishes([page])) == [
        ("מנות עיקריות", "סלמון בגריל", "חמאת לימון, שעועית ירוקה"),
        ("מנות עיקריות", "אנטריקוט", "צ'ימיצ'ורי, ירקות צלויים"),
    ]


def test_a_latin_run_inside_a_hebrew_row_keeps_its_order() -> None:
    words = [
        Word("עוף", 0, 0, 20, 10, 10),
        Word("עם", 25, 0, 40, 10, 10),
        Word("Caesar", 45, 0, 80, 10, 10),
        Word("salad", 85, 0, 110, 10, 10),
        Word("סלט", 115, 0, 135, 10, 10),
    ]

    ordered = [word.text for word in reading_order(words, rtl=True)]

    assert ordered == ["סלט", "Caesar", "salad", "עם", "עוף"]
    assert [word.text for word in reading_order(words, rtl=False)] == [
        "עוף",
        "עם",
        "Caesar",
        "salad",
        "סלט",
    ]


def test_an_english_translation_beside_a_hebrew_dish_is_dropped() -> None:
    page = _pdf_page(
        _rtl("סלט יווני", 520, 100, bold=True),
        _ltr("Greek salad", 300, 100, bold=True),
        _ltr("54", 70, 100, bold=False),
        _rtl("עגבניות, מלפפון, פטה", 520, 114, bold=False),
        _rtl("שקשוקה", 520, 140, bold=True),
        _ltr("Shakshuka", 300, 140, bold=True),
        _ltr("58", 70, 140, bold=False),
        _rtl("ביצים ברוטב עגבניות", 520, 154, bold=False),
    )

    names = [name for _, name, _ in _named(read_dishes([page]))]
    assert names == ["סלט יווני", "שקשוקה"]


def test_the_menu_language_is_hebrew_from_a_fifth_of_its_letters() -> None:
    hebrew = PageWords(1, 100, 100, tuple(_rtl("סלט ירוק", 90, 0)), True)
    mixed = PageWords(
        1, 100, 100, tuple(_rtl("סלט ירוק", 90, 0) + _ltr("Caesar salad", 0, 20)), True
    )
    mostly_latin = PageWords(
        1, 100, 100, tuple(_rtl("סלט", 90, 0) + _ltr("Caesar salad bowl", 0, 20)), True
    )
    latin = PageWords(1, 100, 100, tuple(_ltr("Caesar salad", 0, 0)), True)
    empty = PageWords(1, 100, 100, tuple(_ltr("12 34", 0, 0)), True)

    assert primary_script([hebrew]) == "he"
    assert primary_script([mixed]) == "he"
    assert primary_script([mostly_latin]) == "la"
    assert primary_script([latin]) == "la"
    assert primary_script([empty]) == "none"


# --- photographs (no fonts) -------------------------------------------------


def test_a_photographed_price_list_is_one_dish_a_line() -> None:
    page = _ocr_page(
        _ltr("Coffee", 60, 40, size=45, line=0),
        _ltr("Espresso", 60, 120, size=30, line=1),
        _ltr("12", 780, 120, size=30, line=1),
        _ltr("Cappuccino", 60, 170, size=30, line=2),
        _ltr("16", 780, 170, size=30, line=2),
        _ltr("Flat white", 60, 220, size=30, line=3),
        _ltr("18", 780, 220, size=30, line=3),
    )

    assert _named(read_dishes([page])) == [
        ("Coffee", "Espresso", ""),
        ("Coffee", "Cappuccino", ""),
        ("Coffee", "Flat white", ""),
    ]


def test_a_photographed_hebrew_menu_with_a_name_and_description_a_dish() -> None:
    page = _ocr_page(
        _rtl("סלטים", 940, 40, size=45, line=0),
        _rtl("סלט ירוק", 940, 120, size=30, line=1),
        _ltr("48", 60, 120, size=30, line=1),
        _rtl("חסה, מלפפון, עשבי תיבול", 940, 160, size=30, line=2),
        _rtl("סלט קיסר", 940, 230, size=30, line=3),
        _ltr("56", 60, 230, size=30, line=3),
        _rtl("חסה רומית, פרמזן, קרוטונים", 940, 270, size=30, line=4),
        _rtl("סלט יווני", 940, 340, size=30, line=5),
        _ltr("54", 60, 340, size=30, line=5),
        _rtl("עגבניות, פטה, זיתים", 940, 380, size=30, line=6),
    )

    assert _named(read_dishes([page])) == [
        ("סלטים", "סלט ירוק", "חסה, מלפפון, עשבי תיבול"),
        ("סלטים", "סלט קיסר", "חסה רומית, פרמזן, קרוטונים"),
        ("סלטים", "סלט יווני", "עגבניות, פטה, זיתים"),
    ]


def test_a_photographed_title_and_section_names_are_headings_not_dishes() -> None:
    # #612: a photo whose title and headings are set no larger than its
    # dish names, with its prices lost, read "תפריט פסח" and "מנות ראשונות"
    # as dishes. A section's name or the menu's title is a heading at any
    # size; the title heads nothing, as a section follows it.
    lines = [
        "תפריט פסח",
        "מנות ראשונות",
        "הלחם שלנו",
        "צלחת חריפים, סלסת עגבניות",
        "סלט קיסר",
        "חסה, קרוטונים, פרמזן",
        "עיקריות",
        "סטייק אנטריקוט",
        "חמאה, שום, רוזמרין",
    ]
    page = _ocr_page(
        *(
            _rtl(text, 940, 40 + 40 * row, size=30, line=row)
            for row, text in enumerate(lines)
        )
    )

    assert _named(read_dishes([page])) == [
        ("מנות ראשונות", "הלחם שלנו", "צלחת חריפים, סלסת עגבניות"),
        ("מנות ראשונות", "סלט קיסר", "חסה, קרוטונים, פרמזן"),
        ("עיקריות", "סטייק אנטריקוט", "חמאה, שום, רוזמרין"),
    ]
    menu = structure([page], now=_NOW)
    assert menu is not None
    assert [category.name for category in menu.categories] == [
        "מנות ראשונות",
        "עיקריות",
    ]


def test_a_heading_between_marks_is_a_heading_without_them() -> None:
    # #621: "*** שתייה ***" was dropped (more marks than letters) and the
    # others kept their marks. A list item ("- סודה") is still a dish.
    lines = [
        "== דגים ==",
        "סלמון בגריל 78",
        "דניס שלם 96",
        "--- תוספות ---",
        "אורז לבן 18",
        "ירקות בגריל 22",
        "*** שתייה ***",
        "מים מינרליים 12",
        "- סודה 12",
    ]
    page = _ocr_page(
        *(
            _rtl(text, 940, 40 + 40 * row, size=30, line=row)
            for row, text in enumerate(lines)
        )
    )

    assert _named(read_dishes([page])) == [
        ("דגים", "סלמון בגריל", ""),
        ("דגים", "דניס שלם", ""),
        ("תוספות", "אורז לבן", ""),
        ("תוספות", "ירקות בגריל", ""),
        ("שתייה", "מים מינרליים", ""),
        ("שתייה", "סודה", ""),
    ]


def test_a_line_set_as_a_heading_that_names_no_section_heads_nothing() -> None:
    # #622: on a photograph, misread text set larger than the dish names
    # ("ranch", "דוו.. יהסצא.", "oO ווינגס") became a section and a chip
    # each. It is dropped; where a section's name stands before the marks
    # ("תוספות *** ..."), that name heads the section.
    rows = [
        ("ראשונות", True),
        ("סלט ירוק 42", False),
        ("חומוס 28", False),
        ("טחינה 24", False),
        ("ranch", True),
        ("כבד קצוץ 36", False),
        ("חציל בטחינה 32", False),
        ("דוו.. יהסצא.", True),
        ("מרק עוף 34", False),
        ("מרק עדשים 30", False),
        ("תוספות *** לאחר הזמנת עיקרית", True),
        ("אורז לבן 18", False),
        ("ירקות בגריל 22", False),
        ("oO ווינגס", True),
        ("צ'יפס 22", False),
        ("פירה 20", False),
    ]
    words = []
    top = 40.0
    for row, (text, heading) in enumerate(rows):
        size = 48 if heading else 30
        words.append(_rtl(text, 940, top, size=size, line=row))
        top += size + 14
    page = _ocr_page(*words)

    dishes = _named(read_dishes([page]))

    assert [category for category, _, _ in dishes] == ["ראשונות"] * 7 + ["תוספות"] * 4
    assert [name for _, name, _ in dishes] == [
        "סלט ירוק",
        "חומוס",
        "טחינה",
        "כבד קצוץ",
        "חציל בטחינה",
        "מרק עוף",
        "מרק עדשים",
        "אורז לבן",
        "ירקות בגריל",
        "צ'יפס",
        "פירה",
    ]


@pytest.mark.parametrize(
    ("text", "primary", "expected"),
    [
        # between marks (#621)
        ("== דגים ==", "he", "דגים"),
        ("--- תוספות ---", "he", "תוספות"),
        ("*** שתייה ***", "he", "שתייה"),
        ("~ Desserts ~", "la", "Desserts"),
        # ordinary headings stay as they are
        ("מנות ראשונות", "he", "מנות ראשונות"),
        ("מהגריל שלנו:", "he", "מהגריל שלנו"),
        ("יין אדום / לבן", "he", "יין אדום / לבן"),
        ("Happy Hour", "he", "Happy Hour"),
        ("פיצות PIZZA", "he", "פיצות PIZZA"),
        ("קינוחים Desserts", "he", "קינוחים Desserts"),
        ("Mains", "he", "Mains"),
        ("ranch", "la", "ranch"),
        # marks inside, or two punctuation marks in a row (#622)
        ("דוו.. יהסצא.", "he", None),
        ("תוספות *** לאחר הזמנת עיקרית", "he", "תוספות"),
        ("מבצע *** רק היום", "he", None),
        # a fragment of two scripts, or no real word
        ("סלtים", "he", None),
        ("oO ווינגס", "he", None),
        ("זו ו", "he", None),
        ("וו", "he", None),
        ("שתיה ann", "he", "שתיה"),
        # a lone Latin word in a Hebrew menu, unless the menu printed it:
        # capitals, five letters or more
        ("ranch", "he", None),
        ("oe", "he", None),
        ("LATE", "he", None),
        ("RAMEN", "he", "RAMEN"),
        ("JALAPENO-LIME", "he", "JALAPENO-LIME"),
    ],
)
def test_the_section_name_a_heading_line_carries(
    text: str, primary: Script, expected: str | None
) -> None:
    assert heading_name(text, primary) == expected


def test_a_tilted_photograph_is_levelled() -> None:
    slope = 0.05
    words = []
    for row in range(4):
        for column in range(5):
            x = 100 + column * 150
            y = 100 + row * 80 + x * slope
            words.append(Word(f"w{row}{column}", x, y, x + 100, y + 30, 30, None, row))

    levelled = deskew(words)

    def spread(row_words: Sequence[Word]) -> float:
        centres = [word.center_y for word in row_words]
        return max(centres) - min(centres)

    for row in range(4):
        before = [word for word in words if word.line == row]
        after = [word for word in levelled if word.line == row]
        assert spread(after) < 0.1 * spread(before)
    assert [word.text for word in levelled] == [word.text for word in words]


def test_a_level_page_is_left_as_it_is() -> None:
    words = _ltr("Grilled salmon with lemon", 0, 0, line=0) + _ltr(
        "Ribeye steak with fries", 0, 30, line=1
    )

    assert deskew(words) == words


# --- across pages --------------------------------------------------------------


def test_each_dish_keeps_its_page_and_a_heading_carries_over() -> None:
    first = _pdf_page(
        _ltr("Mains", 72, 60, size=16, bold=True),
        _ltr("Grilled salmon", 72, 100, bold=True),
        _ltr("68", 480, 100, bold=False),
        _ltr("Lemon butter", 72, 114, bold=False),
        page=1,
    )
    second = _pdf_page(
        _ltr("Ribeye steak", 72, 100, bold=True),
        _ltr("112", 480, 100, bold=False),
        _ltr("Chimichurri", 72, 114, bold=False),
        page=2,
    )

    dishes = read_dishes([second, first])

    assert [(dish.category, dish.name, dish.page) for dish in dishes] == [
        ("Mains", "Grilled salmon", 1),
        ("Mains", "Ribeye steak", 2),
    ]


def test_a_dish_read_twice_is_kept_once() -> None:
    def page(number: int) -> PageWords:
        return _pdf_page(
            _ltr("Grilled salmon", 72, 100, bold=True),
            _ltr("68", 480, 100, bold=False),
            _ltr("Lemon butter", 72, 114, bold=False),
            page=number,
        )

    assert len(read_dishes([page(1), page(2)])) == 1


def _letters(number: int) -> str:
    text = ""
    number += 1
    while number:
        number, rest = divmod(number - 1, 26)
        text = chr(ord("a") + rest) + text
    return text


def test_no_more_dishes_are_read_than_are_analysed() -> None:
    cap = vocabulary().caps.max_analysed_dishes
    pages = []
    per_page = 40
    for number in range(math.ceil((cap + 20) / per_page)):
        runs = []
        for row in range(per_page):
            name = f"Plate {_letters(number * per_page + row)}"
            runs.append(_ltr(name, 72, 40 + row * 18, bold=True))
            runs.append(_ltr("48", 480, 40 + row * 18, bold=False))
        pages.append(_pdf_page(*runs, page=number + 1))

    assert len(read_dishes(pages)) == cap


def test_nothing_on_the_pages_is_no_dish() -> None:
    assert read_dishes([]) == []
    assert read_dishes([_pdf_page()]) == []
    assert structure([_pdf_page()], now=_NOW) is None


# --- the menu --------------------------------------------------------------


def test_the_dishes_become_a_scan_menu() -> None:
    dishes = [
        ReadDish(None, "Bread", "Butter", 1),
        ReadDish("Mains", "Grilled salmon", "Lemon butter", 1),
        ReadDish("Mains", "Ribeye steak", "", 2),
        ReadDish("Desserts", "Cheesecake", "", 2),
    ]

    menu = to_menu(dishes, now=_NOW)

    assert menu is not None
    scanned = vocabulary().scanned
    assert [(c.id, c.name) for c in menu.categories] == [
        (scanned.scanned_category_id, scanned.scanned_category_name_en),
        (f"{scanned.scanned_category_id}-1", "Mains"),
        (f"{scanned.scanned_category_id}-2", "Desserts"),
    ]
    all_dishes = menu.all_dishes()
    assert [dish.id for dish in all_dishes] == [
        f"{scanned.scanned_dish_id_prefix}{index}" for index in range(1, 5)
    ]
    assert [dish.page for dish in all_dishes] == [1, 1, 2, 2]
    assert {dish.price for dish in all_dishes} == {0.0}
    assert menu.venue_ref == scan_ref(menu)
    assert menu.fetched_at == _NOW


def test_a_hebrew_scan_with_no_heading_is_named_in_hebrew() -> None:
    menu = to_menu([ReadDish(None, "סלט ירוק", "", 1)], now=_NOW)

    assert menu is not None
    assert menu.categories[0].name == vocabulary().scanned.scanned_category_name_he


def test_the_same_dishes_are_the_same_ref() -> None:
    dishes = [ReadDish("Mains", "Grilled salmon", "Lemon butter", 1)]

    first = to_menu(dishes, now=_NOW)
    second = to_menu(dishes, now="2026-12-04T10:00:00.000Z")

    assert first is not None and second is not None
    assert first.venue_ref == second.venue_ref
    assert to_menu([], now=_NOW) is None
