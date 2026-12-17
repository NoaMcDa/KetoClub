"""Tests for Surya's structurer (#569): invented menu pages as Surya would
read them (blocks of lines with a box each) in, dishes out. No picture and no
model is involved: every block is placed by hand."""

import ast
from pathlib import Path

from app.reading.structure import ReadDish
from app.reading.surya_blocks import SuryaBlock, SuryaPage
from app.reading.surya_structure import (
    is_price_token,
    is_tag_line,
    keep_language,
    name_shaped,
    name_split,
    primary_script,
    read_dishes,
    split_price,
    structure,
)

_NOW = "2026-12-07T10:00:00.000Z"
_LINE = 40.0
"""The height of one line of text, in pixels."""


def _block(
    lines: list[str],
    x0: float,
    y0: float,
    x1: float,
    *,
    label: str = "text",
) -> SuryaBlock:
    """A block of ``lines`` from ``x0`` to ``x1``, its top at ``y0``, one
    :data:`_LINE` per line."""
    return SuryaBlock(
        lines=tuple(lines),
        x0=x0,
        y0=y0,
        x1=x1,
        y1=y0 + _LINE * len(lines),
        label=label,
    )


def _page(*blocks: SuryaBlock, page: int = 1) -> SuryaPage:
    return SuryaPage(page=page, width=1000, height=1400, blocks=tuple(blocks))


def _read(*blocks: SuryaBlock) -> list[tuple[str | None, str, str]]:
    return [
        (dish.category, dish.name, dish.description)
        for dish in read_dishes([_page(*blocks)])
    ]


# --- prices ------------------------------------------------------------------


def test_a_price_is_a_number_with_or_without_a_currency() -> None:
    for token in ("45", "45₪", "₪45", "ש45", "60-65", "29/48", "(45)", "18.50", "8ש"):
        assert is_price_token(token), token
    for token in ("4", "word", "2026x", "ש"):
        assert not is_price_token(token), token


def test_split_price_cuts_the_price_and_its_currency_off_the_end() -> None:
    assert split_price("סלט ירוק 45 ש") == ("סלט ירוק", "45 ש")
    assert split_price("סלט ירוק 39 שח") == ("סלט ירוק", "39 שח")
    assert split_price("Caesar Salad ..... 52") == ("Caesar Salad", "52")
    assert split_price("Steak | 98 NIS") == ("Steak", "98 NIS")
    assert split_price("עלים ושקדים - 62 .") == ("עלים ושקדים", "62")
    assert split_price("קציצות 39 ש 45") == ("קציצות", "39 ש 45")
    assert split_price("כבד עוף 105 £") == ("כבד עוף", "105 £")


def test_a_line_that_is_only_a_price_has_no_text_left() -> None:
    assert split_price("נש 39") == ("", "נש 39")
    assert split_price("₪ 60-65") == ("", "₪ 60-65")
    assert split_price("45") == ("", "45")


def test_a_number_before_a_unit_is_a_quantity_not_a_price() -> None:
    assert split_price("צלעות כבש 300 גרם") == ("צלעות כבש 300 גרם", None)
    assert split_price("Ribeye 300 g") == ("Ribeye 300 g", None)
    assert split_price("Salad") == ("Salad", None)


# --- tags and languages ---------------------------------------------------------


def test_a_tag_line_is_recognised_in_both_languages() -> None:
    for line in ("vegan", "Vegan | GF", "טבעוני", "צמחוני / חריף", "ללא גלוטן", "V"):
        assert is_tag_line(line), line
    for line in ("Vegan burger", "ללא", "סלט חריף עם עגבניות", "", "free"):
        assert not is_tag_line(line), line


def test_the_other_language_half_of_a_line_is_set_aside() -> None:
    assert keep_language("פופיה - SPRING ROLL", "he") == ("פופיה", ["SPRING ROLL"])
    assert keep_language("Hummus / חומוס", "la") == ("Hummus", ["חומוס"])
    assert keep_language("סלט - קטן", "he") == ("סלט - קטן", [])
    assert keep_language("Salad", "he") == ("Salad", [])


def test_a_name_is_short_with_no_comma() -> None:
    assert name_shaped("סלט קיסר")
    assert name_shaped("Caesar Salad")
    assert not name_shaped("חסה, קרוטונים, פרמזן")
    assert not name_shaped("with lemon and herbs")
    assert not name_shaped("עם לימון ועשבי תיבול")
    assert not name_shaped("one two three four five six")
    assert not name_shaped("")


def test_the_menu_language_is_hebrew_from_a_fifth_of_its_letters() -> None:
    hebrew = _page(_block(["סלט ירקות קצוץ", "Salad with herbs"], 0, 0, 500))
    latin = _page(_block(["Salad", "Soup"], 0, 0, 500))
    nothing = _page(_block(["45"], 0, 0, 100))
    assert primary_script([hebrew]) == "he"
    assert primary_script([latin]) == "la"
    assert primary_script([nothing]) == "none"


# --- pages -----------------------------------------------------------------------


def test_a_price_below_the_name_keeps_the_description_with_its_dish() -> None:
    # One block a dish, as Surya often reads it: name, price, description.
    dishes = _read(
        _block(["סלט קיסר", "45 ש", "חסה, קרוטונים, פרמזן"], 400, 100, 900),
        _block(["מרק עגבניות", "38 ש", "עגבניות צלויות, בזיליקום"], 400, 260, 900),
        _block(["שניצל", "52 ש", "חזה עוף בפירורי לחם"], 400, 420, 900),
    )
    assert dishes == [
        (None, "סלט קיסר", "חסה, קרוטונים, פרמזן"),
        (None, "מרק עגבניות", "עגבניות צלויות, בזיליקום"),
        (None, "שניצל", "חזה עוף בפירורי לחם"),
    ]


def test_a_price_below_the_name_inside_one_block_of_many_dishes() -> None:
    dishes = _read(
        _block(
            [
                "סלט קיסר",
                "45 ש",
                "חסה, קרוטונים, פרמזן",
                "מרק עגבניות",
                "38 ש",
                "עגבניות צלויות, בזיליקום",
            ],
            400,
            100,
            900,
        )
    )
    assert dishes == [
        (None, "סלט קיסר", "חסה, קרוטונים, פרמזן"),
        (None, "מרק עגבניות", "עגבניות צלויות, בזיליקום"),
    ]


def test_a_price_beside_the_name_in_a_column_of_its_own() -> None:
    # Latin menu: names and descriptions on the left, prices in a column on
    # the right, read by Surya as a block of prices.
    dishes = _read(
        _block(["Starters"], 100, 40, 400, label="sectionheader"),
        _block(["Caesar Salad", "Romaine, croutons, parmesan"], 100, 100, 600),
        _block(["Tomato Soup", "Roasted tomatoes and basil"], 100, 200, 600),
        _block(["Grilled Salmon", "Lemon butter and greens"], 100, 300, 600),
        SuryaBlock(lines=("52", "38", "89"), x0=800, y0=70, x1=880, y1=370),
    )
    assert dishes == [
        ("Starters", "Caesar Salad", "Romaine, croutons, parmesan"),
        ("Starters", "Tomato Soup", "Roasted tomatoes and basil"),
        ("Starters", "Grilled Salmon", "Lemon butter and greens"),
    ]


def test_a_price_beside_a_hebrew_name_on_its_left() -> None:
    dishes = _read(
        _block(["פתיחה"], 500, 40, 900, label="sectionheader"),
        _block(["חומוס", "עם שמן זית ופפריקה"], 400, 100, 900),
        _block(["פלאפל", "כדורי חומוס מטוגנים"], 400, 200, 900),
        SuryaBlock(lines=("32", "28"), x0=100, y0=70, x1=180, y1=270),
    )
    assert dishes == [
        ("פתיחה", "חומוס", "עם שמן זית ופפריקה"),
        ("פתיחה", "פלאפל", "כדורי חומוס מטוגנים"),
    ]


def test_a_tag_line_is_neither_a_dish_nor_a_description() -> None:
    dishes = _read(
        _block(
            ["Mushroom Risotto", "vegetarian", "Arborio rice, parmesan", "64"],
            100,
            100,
            700,
        ),
        _block(
            ["Lentil Soup", "vegan | GF", "Red lentils, cumin", "36"], 100, 300, 700
        ),
    )
    assert dishes == [
        (None, "Mushroom Risotto", "Arborio rice, parmesan"),
        (None, "Lentil Soup", "Red lentils, cumin"),
    ]


def test_a_wrapped_description_stays_whole() -> None:
    dishes = _read(
        _block(
            [
                "אנטריקוט",
                "נתח מיושן על הגריל, מוגש עם",
                "ירקות קלויים וצ'ימיצ'ורי",
                "98 ש",
            ],
            400,
            100,
            900,
        ),
        _block(
            ["פילה דג", "דג ים טרי בחמאת לימון, תרד", "ותפוחי אדמה", "88 ש"],
            400,
            300,
            900,
        ),
    )
    assert dishes == [
        (None, "אנטריקוט", "נתח מיושן על הגריל, מוגש עם ירקות קלויים וצ'ימיצ'ורי"),
        (None, "פילה דג", "דג ים טרי בחמאת לימון, תרד ותפוחי אדמה"),
    ]


def test_a_description_block_follows_its_name_block() -> None:
    # The name is a heading-labelled block, its description and price the
    # next block (Surya's way with a bold name).
    dishes = _read(
        _block(["ראשונות"], 400, 20, 900, label="sectionheader"),
        _block(["סלט עלים"], 600, 80, 900, label="sectionheader"),
        _block(["עלי חורף, אגוזים וגבינה - 62 ."], 300, 120, 900),
        _block(["קרפצ'יו"], 600, 180, 900, label="sectionheader"),
        _block(["פרוסות בקר דקות, שמן זית - 58 ."], 300, 220, 900),
    )
    assert dishes == [
        ("ראשונות", "סלט עלים", "עלי חורף, אגוזים וגבינה"),
        ("ראשונות", "קרפצ'יו", "פרוסות בקר דקות, שמן זית"),
    ]


def test_two_columns_are_read_one_after_the_other() -> None:
    # Surya gave the blocks across the page (a name from each column, then
    # the descriptions); the boxes put each description under its name. On
    # a Hebrew page the right column is read first.
    right_name = _block(["שקשוקה"], 600, 100, 950)
    left_name = _block(["חביתה"], 50, 100, 400)
    right_text = _block(["ביצים, רוטב עגבניות", "42 ש"], 600, 140, 950)
    left_text = _block(["שלוש ביצים, עשבים", "36 ש"], 50, 140, 400)
    dishes = _read(right_name, left_name, right_text, left_text)
    assert dishes == [
        (None, "שקשוקה", "ביצים, רוטב עגבניות"),
        (None, "חביתה", "שלוש ביצים, עשבים"),
    ]


def test_a_bilingual_row_keeps_the_hebrew_and_drops_the_translation() -> None:
    dishes = _read(
        _block(["מנות ראשונות"], 400, 20, 900, label="sectionheader"),
        _block(["פופיה - SPRING ROLL", "כרוב, גזר, אטריות", "נש 39"], 400, 80, 900),
        _block(
            ["BLUEFIN TUNA", "טונה בלופין", "דג נא, סויה ושאלוט", "68 ש"], 400, 240, 900
        ),
        _block(
            ["טום יאם", "עוף, שרימפס, קלמרי", "CHICKEN, SHRIMP, SQUID", "65 ש"],
            400,
            420,
            900,
        ),
    )
    assert dishes == [
        ("מנות ראשונות", "פופיה", "כרוב, גזר, אטריות"),
        ("מנות ראשונות", "טונה בלופין", "דג נא, סויה ושאלוט"),
        ("מנות ראשונות", "טום יאם", "עוף, שרימפס, קלמרי"),
    ]


def test_hebrew_names_with_prices_and_numbers_in_them() -> None:
    dishes = _read(
        _block(["בשרים על האש"], 400, 20, 900, label="sectionheader"),
        _block(
            [
                "צלעות כבש 300 גרם",
                "198 ש",
                "נקניקיות מרגז (5 יחידות)",
                "88 ש",
                "סטייק פרגית",
                "105 ש",
            ],
            400,
            80,
            900,
        ),
    )
    assert dishes == [
        ("בשרים על האש", "צלעות כבש 300 גרם", ""),
        ("בשרים על האש", "נקניקיות מרגז (5 יחידות)", ""),
        ("בשרים על האש", "סטייק פרגית", ""),
    ]


def test_a_list_of_names_without_prices_is_a_dish_each() -> None:
    dishes = _read(
        _block(["שתייה קרה"], 400, 20, 900, label="sectionheader"),
        _block(["קולה", "ספרייט", "מים מינרליים"], 400, 80, 900),
    )
    assert dishes == [
        ("שתייה קרה", "קולה", ""),
        ("שתייה קרה", "ספרייט", ""),
        ("שתייה קרה", "מים מינרליים", ""),
    ]


def test_a_title_and_a_section_name_head_an_unpriced_page_unlabelled() -> None:
    # #612: Surya called neither line a heading and the page has no prices,
    # so "תפריט פסח" and "מנות ראשונות" were dishes. A section's name or the
    # menu's title heads its dishes whatever the label; the title heads
    # nothing, as a section follows it.
    dishes = _read(
        _block(["תפריט פסח"], 400, 20, 900),
        _block(["מנות ראשונות"], 400, 80, 900),
        _block(["הלחם שלנו", "צלחת חריפים, סלסת עגבניות"], 400, 140, 900),
        _block(["Mains"], 400, 260, 900),
        _block(["Ribeye", "Butter, garlic, rosemary"], 400, 320, 900),
    )
    assert dishes == [
        ("מנות ראשונות", "הלחם שלנו", "צלחת חריפים, סלסת עגבניות"),
        ("Mains", "Ribeye", "Butter, garlic, rosemary"),
    ]


def test_a_heading_between_marks_is_a_heading_without_them() -> None:
    # #621: a heading wrapped in marks heads its dishes wherever it stands
    # in its block, and with a block to itself. A list item ("- סודה") is
    # still a dish.
    dishes = _read(
        _block(
            [
                "== דגים ==",
                "סלמון בגריל 78",
                "דניס שלם 96",
                "--- תוספות ---",
                "אורז לבן 18",
                "ירקות בגריל 22",
            ],
            400,
            20,
            900,
        ),
        _block(["*** שתייה ***"], 400, 300, 900),
        _block(["מים מינרליים 12", "- סודה 12"], 400, 360, 900),
        _block(["__ קינוחים __"], 400, 480, 900),
        _block(["מלבי 28", "סורבה 26"], 400, 540, 900),
    )
    assert dishes == [
        ("דגים", "סלמון בגריל", ""),
        ("דגים", "דניס שלם", ""),
        ("תוספות", "אורז לבן", ""),
        ("תוספות", "ירקות בגריל", ""),
        ("שתייה", "מים מינרליים", ""),
        ("שתייה", "סודה", ""),
        ("קינוחים", "מלבי", ""),
        ("קינוחים", "סורבה", ""),
    ]


def test_a_block_that_stands_as_a_heading_and_names_no_section_heads_nothing() -> None:
    # #622: on a priced page a line with a block to itself is a heading, so
    # misread text ("ranch", "דוו.. יהסצא.") became a section and a chip
    # each. It is dropped; where a section's name stands before the marks
    # ("תוספות *** ..."), that name heads the section.
    dishes = _read(
        _block(["ראשונות"], 400, 20, 900),
        _block(["סלט ירוק 42", "חומוס 28", "טחינה 24"], 400, 80, 900),
        _block(["ranch"], 400, 220, 900),
        _block(["כבד קצוץ 36", "חציל בטחינה 32"], 400, 280, 900),
        _block(["דוו.. יהסצא."], 400, 380, 900),
        _block(["מרק עוף 34", "מרק עדשים 30"], 400, 440, 900),
        _block(["תוספות *** לאחר הזמנת עיקרית"], 400, 540, 900),
        _block(["אורז לבן 18", "ירקות בגריל 22"], 400, 600, 900),
    )
    assert dishes == [
        ("ראשונות", "סלט ירוק", ""),
        ("ראשונות", "חומוס", ""),
        ("ראשונות", "טחינה", ""),
        ("ראשונות", "כבד קצוץ", ""),
        ("ראשונות", "חציל בטחינה", ""),
        ("ראשונות", "מרק עוף", ""),
        ("ראשונות", "מרק עדשים", ""),
        ("תוספות", "אורז לבן", ""),
        ("תוספות", "ירקות בגריל", ""),
    ]


def test_pictures_footers_junk_and_notes_are_not_dishes() -> None:
    dishes = _read(
        _block(["Bistro Example"], 100, 0, 700, label="pageheader"),
        _block(["Steak Frites", "Hand-cut fries, pepper sauce", "92"], 100, 100, 700),
        _block(["Burger", "Brioche bun, cheddar", "68"], 100, 250, 700),
        _block(["Fish and Chips", "Beer batter, tartare", "74"], 100, 400, 700),
        _block(["Tel 03-555-1234", "www.example.co.il"], 100, 550, 700),
        _block(["a logo"], 100, 650, 300, label="picture"),
        _block(
            ["Prices include VAT and we hope you enjoy your meal today"], 100, 700, 700
        ),
    )
    assert dishes == [
        (None, "Steak Frites", "Hand-cut fries, pepper sauce"),
        (None, "Burger", "Brioche bun, cheddar"),
        (None, "Fish and Chips", "Beer batter, tartare"),
    ]


def test_blocks_without_boxes_keep_suryas_order() -> None:
    page = SuryaPage(
        page=2,
        width=0,
        height=0,
        blocks=(
            SuryaBlock(lines=("Soups",), label="sectionheader"),
            SuryaBlock(lines=("Onion Soup", "Gratinated with gruyere", "42")),
            SuryaBlock(lines=("Pea Soup", "Mint and cream", "38")),
        ),
    )
    assert read_dishes([page]) == [
        ReadDish("Soups", "Onion Soup", "Gratinated with gruyere", 2),
        ReadDish("Soups", "Pea Soup", "Mint and cream", 2),
    ]


def test_an_empty_scan_reads_nothing_and_makes_no_menu() -> None:
    assert read_dishes([]) == []
    assert read_dishes([_page()]) == []
    assert structure([_page(_block(["", " "], 0, 0, 10))], now=_NOW) is None


def test_the_menu_keeps_each_dish_page() -> None:
    first = _page(_block(["Soup", "Lentils and cumin", "36"], 0, 0, 500), page=1)
    second = _page(_block(["Salad", "Leaves and lemon", "42"], 0, 0, 500), page=2)
    menu = structure([second, first], now=_NOW)
    assert menu is not None
    dishes = [dish for category in menu.categories for dish in category.dishes]
    assert [(dish.name, dish.page) for dish in dishes] == [("Soup", 1), ("Salad", 2)]
    assert menu.venue_ref.source == "scan"


def test_a_repeated_dish_is_read_once() -> None:
    block = _block(["Soup", "Lentils and cumin", "36"], 0, 0, 500)
    assert len(read_dishes([_page(block), _page(block, page=2)])) == 1
    assert len(read_dishes([_page(block, block)])) == 1


def test_a_name_and_its_description_on_one_line() -> None:
    assert name_split("שקשוקה - תבשיל עגבניות פיקנטי") == (
        "שקשוקה",
        "תבשיל עגבניות פיקנטי",
    )
    assert name_split("Greek salad: tomato, feta") == ("Greek salad", "tomato, feta")
    assert name_split("סלט - קטן") is None
    assert name_split("Just a name") is None
    dishes = _read(
        _block(["מזטים"], 400, 20, 900, label="sectionheader"),
        _block(
            [
                "חומוס גלילי - עם גרגירי חומוס ושמן זית",
                "מסבחה - גרגירי חומוס עם טחינה",
                "באבא גנוש - חציל קלוי עם טחינה",
            ],
            100,
            80,
            900,
        ),
    )
    assert dishes == [
        ("מזטים", "חומוס גלילי", "עם גרגירי חומוס ושמן זית"),
        ("מזטים", "מסבחה", "גרגירי חומוס עם טחינה"),
        ("מזטים", "באבא גנוש", "חציל קלוי עם טחינה"),
    ]


def test_a_dish_runs_over_blocks_until_its_price() -> None:
    # Each printed line its own block; the price closes the dish.
    dishes = _read(
        _block(["שקשוקה - תבשיל עגבניות עם שתי ביצים, סלט,"], 300, 100, 900),
        _block(["טחינה ולחם הבית ..... 50 ש"], 100, 140, 900),
        _block(["חביתה - שלוש ביצים, סלט ולחם ..... 44 ש"], 100, 180, 900),
        _block(["כרובית מטוגנת ..... 38 ש"], 100, 220, 900),
    )
    assert dishes == [
        (None, "שקשוקה", "תבשיל עגבניות עם שתי ביצים, סלט, טחינה ולחם הבית"),
        (None, "חביתה", "שלוש ביצים, סלט ולחם"),
        (None, "כרובית מטוגנת", ""),
    ]


def test_a_numbered_list_with_glued_leaders() -> None:
    dishes = _read(
        _block(["אורז"], 400, 20, 900, label="sectionheader"),
        _block(
            [
                "28. אורז מטוגן עם ביצים.....12/18",
                "29. אורז לבן.....10/12",
                "30. אורז מוקפץ עם בקר.....30",
            ],
            100,
            80,
            900,
        ),
    )
    assert dishes == [
        ("אורז", "אורז מטוגן עם ביצים", ""),
        ("אורז", "אורז לבן", ""),
        ("אורז", "אורז מוקפץ עם בקר", ""),
    ]


def test_a_table_of_long_names_and_prices_is_a_dish_each() -> None:
    dishes = _read(
        _block(["בשרים על גחלים"], 400, 20, 900, label="sectionheader"),
        _block(
            [
                "כבד עוף מוקפץ עם פטריות ובצל ברוטב צ'ילי מתוק",
                "105 £",
                "נקניקיות מרגז",
                "88 £",
                "חזה עוף מוקפץ עם פטריות ובצל ברוטב צ'ילי",
                "105 £",
            ],
            100,
            80,
            900,
            label="table",
        ),
    )
    assert [name for _, name, _ in dishes] == [
        "כבד עוף מוקפץ עם פטריות ובצל ברוטב צ'ילי מתוק",
        "נקניקיות מרגז",
        "חזה עוף מוקפץ עם פטריות ובצל ברוטב צ'ילי",
    ]
    assert {category for category, _, _ in dishes} == {"בשרים על גחלים"}


def test_prices_printed_before_their_dishes() -> None:
    # A block that opens with a price: each run between prices is a dish,
    # its description printed above its name.
    dishes = _read(
        _block(
            [
                "18",
                "פוקצ'ה עשבי תיבול, זיתים מתובלים",
                "לחם הבית",
                "22",
                "פלפל פדרון, מלח ים",
                "נשנושי בר",
            ],
            100,
            80,
            900,
        )
    )
    assert dishes == [
        (None, "לחם הבית", "פוקצ'ה עשבי תיבול, זיתים מתובלים"),
        (None, "נשנושי בר", "פלפל פדרון, מלח ים"),
    ]


def test_a_heading_with_a_colon_on_an_unpriced_page() -> None:
    dishes = _read(
        _block(["Soups:"], 100, 20, 700),
        _block(["Onion Soup", "Gratinated with gruyere"], 100, 80, 700),
        _block(
            ["Long sentence of a note that is not a dish at all here"], 100, 200, 700
        ),
    )
    assert dishes[0] == ("Soups", "Onion Soup", "Gratinated with gruyere")


def test_the_surya_structurer_is_pure() -> None:
    # No process, file, network or model: blocks in, dishes out.
    source = Path(__file__).resolve().parents[1] / "app" / "reading"
    forbidden = {"os", "subprocess", "io", "httpx", "socket", "urllib", "fastapi"}
    for name in ("surya_structure.py", "surya_blocks.py"):
        tree = ast.parse((source / name).read_text(encoding="utf-8"))
        roots: set[str] = set()
        for node in ast.walk(tree):
            if isinstance(node, ast.Import):
                roots.update(alias.name.split(".")[0] for alias in node.names)
            elif isinstance(node, ast.ImportFrom) and node.module:
                roots.add(node.module.split(".")[0])
        assert roots & forbidden == set(), name
