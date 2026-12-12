"""Tests for the structurer's headings and brackets (#633, #634): synthetic
word boxes in, dishes out, every line invented.

QA round 4 found dish names read as section headings: a line whose price was
left inside it, ``Name:`` dishes on a page that prints every name so, and a
PDF that sets each dish name larger than its description; and brackets
reversed in a Hebrew PDF's text.
"""

from app.reading.structure import (
    glue_brackets,
    read_dishes,
    reading_order,
    split_number_brackets,
)
from app.reading.words import Word
from tests.test_reading_structure import _ltr, _named, _ocr_page, _pdf_page, _rtl

# --- brackets (#634) ------------------------------------------------------------


def test_a_pdf_rtl_run_has_its_brackets_mirrored() -> None:
    # A PDF's text layer gives the shapes drawn: ")חיטה(" for "(חיטה)".
    words = [
        Word("(Inside/Out)", 0, 0, 60, 10, 10),
        Word(")", 65, 0, 70, 10, 10),
        Word("גלוטן", 75, 0, 100, 10, 10),
        Word(")חיטה(", 105, 0, 135, 10, 10),
        Word("סויה", 140, 0, 160, 10, 10),
    ]

    mirrored = [word.text for word in reading_order(words, rtl=True, mirror=True)]
    as_read = [word.text for word in reading_order(words, rtl=True)]

    assert mirrored == ["סויה", "(חיטה)", "גלוטן", "(", "(Inside/Out)"]
    assert as_read == ["סויה", ")חיטה(", "גלוטן", ")", "(Inside/Out)"]


def test_a_pdf_heading_reads_its_brackets_the_right_way() -> None:
    page = _pdf_page(
        _rtl("משקאות קלים )בבקבוקים אישיים(", 520, 60, size=16, bold=True),
        _rtl("קולה", 520, 90, bold=True),
        _ltr("12", 70, 90),
        _rtl("תפוזים", 520, 110, bold=True),
        _ltr("14", 70, 110),
        _rtl("לימונדה", 520, 130, bold=True),
        _ltr("14", 70, 130),
    )

    categories = {dish.category for dish in read_dishes([page])}

    assert categories == {"משקאות קלים (בבקבוקים אישיים)"}


def _priced_pdf_page(*name: Word) -> list[Word]:
    """A PDF page's words: the dish ``name`` (bold, its top at 100), priced
    48 on the left, and a plain second dish under it."""
    return [
        *name,
        *_ltr("48", 70, 100),
        *_rtl("שניצל", 520, 130, bold=True),
        *_ltr("52", 70, 130),
    ]


def _w(text: str, x0: float, x1: float) -> Word:
    return Word(text, x0, 100, x1, 110, 10, True)


def test_a_pdf_that_gives_brackets_as_meant_is_not_mirrored() -> None:
    # R5 T20 (giraffe.co.il): this PDF's text layer gives "(" and ")" as
    # the characters meant, not the shapes drawn, so mirroring them reversed
    # "גיוזה (2/4 יח׳)" to "גיוזה ) 2/4 יח׳(".
    page = _pdf_page(
        _priced_pdf_page(
            _w("גיוזה", 490, 520),
            _w("(", 486, 490),
            _w("2/4", 470, 486),
            _w("יח׳)", 450, 467),
        )
    )

    assert read_dishes([page])[0].name == "גיוזה (2/4 יח׳)"


def test_a_pdf_bracket_drawn_apart_is_joined_to_its_word() -> None:
    # R5 T20 (a browser's print to PDF): the opening bracket is its own
    # word, a hair from the word it opens, so it read "( עם פטה)".
    page = _pdf_page(
        _priced_pdf_page(
            _w("סלט", 500, 520),
            _w("יווני", 475, 497),
            _w(")", 466, 469),
            _w("עם", 450, 465.5),
            _w("פטה(", 425, 447),
        )
    )

    assert read_dishes([page])[0].name == "סלט יווני (עם פטה)"


def test_a_pdf_number_glued_to_a_drawn_bracket_is_read_inside_it() -> None:
    # The shapes drawn: "2/4)" is the number with the opening bracket on
    # its right, "יח׳(" the word with the closing one.
    page = _pdf_page(
        _priced_pdf_page(
            _w("גיוזה", 490, 520),
            _w("2/4)", 467, 487),
            _w("יח׳(", 447, 464),
        )
    )

    assert read_dishes([page])[0].name == "גיוזה (2/4 יח׳)"


def test_a_bracket_that_pairs_with_nothing_is_not_joined() -> None:
    # A reversed closing bracket must not swallow the price after it.
    words = [_w("dry", 0, 15), _w("(", 15, 18), _w("28", 18, 28)]

    assert [word.text for word in glue_brackets(words)] == ["dry", "(", "28"]


def test_a_bracket_a_space_away_is_not_joined() -> None:
    words = [_w("(", 0, 3), _w("still", 6, 30), _w(")", 33, 36)]

    assert [word.text for word in glue_brackets(words)] == ["(", "still", ")"]


def test_only_a_number_with_one_bracket_of_a_pair_is_split() -> None:
    assert [w.text for w in split_number_brackets(_w("2/4)", 0, 40))] == [
        "2/4",
        ")",
    ]
    assert [w.text for w in split_number_brackets(_w("(300", 0, 40))] == [
        "(",
        "300",
    ]
    for whole in ("(45)", "(spicy", "חיטה)", "))", "48"):
        assert split_number_brackets(_w(whole, 0, 40)) == [_w(whole, 0, 40)]


def test_a_photograph_keeps_its_brackets_as_read() -> None:
    # Tesseract gives brackets in reading order already.
    page = _ocr_page(
        _rtl("שקשוקה (חריפה)", 900, 100, size=30),
        _ltr("54", 100, 100, size=30),
        _rtl("עגבניות, פלפלים וביצים", 900, 140, size=24),
    )

    assert [dish.name for dish in read_dishes([page])] == ["שקשוקה (חריפה)"]


# --- a line holding a price (#633) ------------------------------------------------


def test_a_line_holding_a_price_is_never_a_heading() -> None:
    # The name is set larger than the descriptions, as a heading would be;
    # its price is in the line, before a count of pieces.
    page = _pdf_page(
        _rtl("מיוחדים", 520, 60, size=20, bold=True),
        _rtl("טונה קצוצה", 520, 100, size=11),
        _ltr("93", 70, 100, size=11),
        _rtl("טונה על אורז סושי, אצות ושומשום", 520, 115, size=8),
        _rtl("אורז פריך", 520, 140, size=11),
        _ltr("56 2p", 437.5, 140, size=11),
        _rtl("טונה קצוצה על אורז פריך, מיסו ויוזו", 520, 155, size=8),
        _rtl("טטאקי", 520, 180, size=11),
        _ltr("89", 70, 180, size=11),
        _rtl("טונה צרובה, שומשום ובצל פריך", 520, 195, size=8),
    )

    assert _named(read_dishes([page])) == [
        ("מיוחדים", "טונה קצוצה", "טונה על אורז סושי, אצות ושומשום"),
        ("מיוחדים", "אורז פריך 2p", "טונה קצוצה על אורז פריך, מיסו ויוזו"),
        ("מיוחדים", "טטאקי", "טונה צרובה, שומשום ובצל פריך"),
    ]


def test_a_currency_word_over_a_price_column_leaves_the_heading() -> None:
    page = _pdf_page(
        _rtl("מתוק ש׳׳ח", 520, 60, size=14),
        _rtl("מרנג", 520, 90, bold=True),
        _ltr("48", 70, 90),
        _rtl("נמסיס שוקולד", 520, 110, bold=True),
        _ltr("52", 70, 110),
        _rtl("עוגת גבינה", 520, 130, bold=True),
        _ltr("46", 70, 130),
    )

    assert {dish.category for dish in read_dishes([page])} == {"מתוק"}


# --- dish names that end in a colon (#633) ---------------------------------------


def test_on_a_page_of_name_colon_dishes_the_colon_marks_a_name() -> None:
    page = _ocr_page(
        _rtl("ראשונות", 900, 40, size=30),
        _rtl("טרטר דגים:", 900, 100, size=24),
        _rtl("דג ים טרי על טורטייה פריכה וקרם חציל", 900, 130, size=20),
        _rtl("סלט קפרזה:", 900, 190, size=24),
        _rtl("עגבניות שרי. בצל סגול, פסטו ובזיליקום", 900, 220, size=20),
        _rtl("ריזוטו פטריות:", 900, 280, size=24),
        _rtl("שמנת ועשבי תיבול", 900, 310, size=20),
        _rtl("פטוצ'יני:", 900, 370, size=24),
        _rtl("ברוטב שמנת / עגבניות / רוזה, פטריות ופרמזן", 900, 400, size=20),
    )

    assert _named(read_dishes([page])) == [
        ("ראשונות", "טרטר דגים", "דג ים טרי על טורטייה פריכה וקרם חציל"),
        ("ראשונות", "סלט קפרזה", "עגבניות שרי. בצל סגול, פסטו ובזיליקום"),
        ("ראשונות", "ריזוטו פטריות", "שמנת ועשבי תיבול"),
        ("ראשונות", "פטוצ'יני", "ברוטב שמנת / עגבניות / רוזה, פטריות ופרמזן"),
    ]


def test_a_colon_heading_over_plain_names_is_still_a_heading() -> None:
    page = _ocr_page(
        _rtl("מנות חמות:", 900, 40, size=30),
        _rtl("שניצל", 900, 100, size=24),
        _ltr("62", 100, 100, size=24),
        _rtl("המבורגר", 900, 140, size=24),
        _ltr("68", 100, 140, size=24),
        _rtl("פרגית", 900, 180, size=24),
        _ltr("64", 100, 180, size=24),
    )

    assert {dish.category for dish in read_dishes([page])} == {"מנות חמות"}


# --- names set larger than their descriptions (#633, cafecafe) -------------------


def test_names_set_larger_than_their_descriptions_are_dishes() -> None:
    page = _pdf_page(
        _rtl("כריכים", 520, 40, size=20, bold=True),
        _rtl("חביתת ירק", 520, 80, size=14),
        _rtl("חביתה ובצל מטוגן, גבינת שמנת, מלפפון חמוץ", 520, 98, size=10),
        _rtl("עגבנייה וחסה.", 520, 110, size=10),
        _rtl("כריך סביח", 520, 140, size=14),
        _rtl("חציל קלוי, ביצה קשה, טחינה ועשבי תיבול.", 520, 158, size=10),
        _rtl("טונה", 520, 190, size=14),
        _rtl("סלט טונה במיונז, ביצה קשה ומלפפון חמוץ.", 520, 208, size=10),
        _rtl("בולגרית", 520, 240, size=14),
        _rtl("פלפלים קלויים, פסטו בזיליקום ורוקט.", 520, 258, size=10),
    )

    assert _named(read_dishes([page])) == [
        (
            "כריכים",
            "חביתת ירק",
            "חביתה ובצל מטוגן, גבינת שמנת, מלפפון חמוץ עגבנייה וחסה.",
        ),
        ("כריכים", "כריך סביח", "חציל קלוי, ביצה קשה, טחינה ועשבי תיבול."),
        ("כריכים", "טונה", "סלט טונה במיונז, ביצה קשה ומלפפון חמוץ."),
        ("כריכים", "בולגרית", "פלפלים קלויים, פסטו בזיליקום ורוקט."),
    ]


def test_larger_headings_over_priced_dishes_stay_headings() -> None:
    page = _pdf_page(
        _rtl("פתיחה", 520, 40, size=14, bold=True),
        _rtl("לחם הבית", 520, 70, bold=True),
        _ltr("28", 70, 70),
        _rtl("מטבלים, שמן זית ומלח גס", 520, 84),
        _rtl("סלטים", 520, 120, size=14, bold=True),
        _rtl("סלט יווני", 520, 150, bold=True),
        _ltr("54", 70, 150),
        _rtl("עגבניות, מלפפון ופטה", 520, 164),
        _rtl("עיקריות", 520, 200, size=14, bold=True),
        _rtl("אנטריקוט", 520, 230, bold=True),
        _ltr("112", 70, 230),
        _rtl("צ'ימיצ'ורי, ירקות צלויים", 520, 244),
    )

    assert [dish.category for dish in read_dishes([page])] == [
        "פתיחה",
        "סלטים",
        "עיקריות",
    ]


# --- notes that are no dishes (#633) ----------------------------------------------


def test_an_allergy_statement_and_an_icon_legend_are_no_dishes() -> None:
    page = _pdf_page(
        _rtl("המנות בתפריט עשויות להכיל חלב, ביצים, סויה וגלוטן", 520, 40),
        _rtl("ניתן להחליף את הלחם בלחמנייה ללא גלוטן.", 520, 52),
        _rtl("שקשוקה", 520, 90, bold=True),
        _ltr("58", 70, 90),
        _rtl("עגבניות, פלפלים ושתי ביצים", 520, 104),
        _rtl("חביתה", 520, 130, bold=True),
        _ltr("48", 70, 130),
        _rtl("שלוש ביצים, סלט ולחם", 520, 144),
        _rtl("מנה טבעונית מנה צמחונית", 520, 300),
    )

    assert [dish.name for dish in read_dishes([page])] == ["שקשוקה", "חביתה"]
