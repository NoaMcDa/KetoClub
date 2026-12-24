"""A dish whose price Tesseract damaged or lost is still a dish (D105). Every
menu here is invented, and its words are placed as Tesseract boxes them: the
ink only, so ``ק`` hangs below its line and ``ל`` stands above it."""

from collections.abc import Sequence

import pytest

from app.reading.rhythm import Core, Rhythm, core_of, rhythm_of
from app.reading.structure import deskew, doubtful_pages, read_dishes
from app.reading.words import PageWords, Word

_WIDTH = 2000.0
_RIGHT = 1900.0
_PRICE_X = 100.0
_NAME = 34.0
_TEXT = 26.0


def _ink(text: str, right: float, base: float, size: float, line: int) -> list[Word]:
    """``text``'s words right to left from ``right``, their letters standing
    on ``base`` and ``size`` tall."""
    words = []
    x = right
    for word in text.split():
        width = 0.7 * size * len(word)
        top = base - size * (1.25 if "ל" in word else 1.0)
        bottom = base + size * (0.3 if set(word) & set("קךןףץ") else 0.0)
        words.append(Word(word, x - width, top, x, bottom, bottom - top, None, line))
        x -= width + 0.5 * size
    return words


Row = tuple[str, str | None, str]
"""A dish as printed: its name, what was read of its price (``None``:
nothing) and its description (empty: none)."""


def _menu(
    rows: Sequence[Row],
    *,
    right: float = _RIGHT,
    price_x: float = _PRICE_X,
    top: float = 300.0,
    line: int = 0,
) -> list[Word]:
    """``rows`` down one column: a name to a description 44 apart, and the
    next name 64 below."""
    words: list[Word] = []
    base = top
    for name, price, description in rows:
        if name:
            words += _ink(name, right, base, _NAME, line)
        if price is not None:
            width = 22.0 * len(price)
            words.append(
                Word(
                    price,
                    price_x,
                    base - _NAME,
                    price_x + width,
                    base,
                    _NAME,
                    None,
                    line + 100,
                )
            )
        if description:
            base += 44
            words += _ink(description, right, base, _TEXT, line + 1)
        base += 64
        line += 2
    return words


def _page(words: Sequence[Word], width: float = _WIDTH) -> PageWords:
    return PageWords(1, width, 2800, tuple(words), styled=False)


_ROWS: list[Row] = [
    ("סינטה בגריל", "139", "חמאת עשבים, מלח גס ושום קלוי עם סלט ירוק"),
    ("קבב הבית", "84", "שלושה שיפודים עם טחינה ועגבנייה צלויה"),
    ("דג בתנור", "112", "עם שעועית ירוקה ושמן זית"),
    ("חציל שרוף", "62", "טחינה גולמית ורימון"),
    ("כרוב צלוי", "46", "חמאה חומה ושקדים"),
]


def _with_price(number: int, price: str | None) -> list[Row]:
    rows = list(_ROWS)
    name, _, description = rows[number]
    rows[number] = (name, price, description)
    return rows


def _read(words: Sequence[Word]) -> list[tuple[str, str]]:
    return [(dish.name, dish.description) for dish in read_dishes([_page(words)])]


_WHOLE = [(name, description) for name, _, description in _ROWS]


@pytest.mark.parametrize("price", ["84", "4", "ay", None])
@pytest.mark.parametrize("number", range(len(_ROWS)))
def test_a_dish_is_kept_whatever_was_read_of_its_price(
    number: int, price: str | None
) -> None:
    assert _read(_menu(_with_price(number, price))) == _WHOLE


def test_a_damaged_price_is_in_no_dish() -> None:
    dishes = read_dishes([_page(_menu(_with_price(1, "4")))])

    assert not any("4" in dish.name + dish.description for dish in dishes)


def test_two_lost_prices_in_a_row_are_two_dishes() -> None:
    rows = _with_price(1, None)
    rows[2] = (rows[2][0], None, rows[2][2])

    assert _read(_menu(rows)) == _WHOLE


def test_a_lone_digit_away_from_the_prices_is_no_price() -> None:
    words = _menu(_with_price(1, None))
    stray = Word("4", 700, 390, 720, 424, 34, None, 50)

    assert _read([*words, stray]) == _WHOLE


def test_a_price_far_across_the_page_is_its_names() -> None:
    # The names are over three quarters of the page away from their prices.
    rows: list[Row] = [
        ("חומוס", "38", ""),
        ("סביח", "42", ""),
        ("טחינה", "24", ""),
        ("כרובית", "44", ""),
    ]
    page = _page(_menu(rows))

    assert [dish.name for dish in read_dishes([page])] == [row[0] for row in rows]
    assert doubtful_pages([page]) == []


def test_two_columns_keep_their_own_prices() -> None:
    others: list[Row] = [
        ("אסאדו", "98", "צלעות בקר וסלט קצוץ"),
        ("סביצה מוסר", "72", "בצל סגול וכוסברה"),
        ("פבלובה", "44", "קצפת ותותים"),
    ]
    right = _menu(_ROWS, right=1900, price_x=1050)
    left = _menu(others, right=900, price_x=60, line=40)

    assert _read([*right, *left]) == _WHOLE + [(row[0], row[2]) for row in others]


def test_the_plural_of_a_dish_over_any_priced_dish_is_a_heading() -> None:
    rows: list[Row] = [("פאטוש", "48", ""), ("קינואה", "52", ""), ("ניסואז", "58", "")]
    words = [*_ink("סלטים", _RIGHT, 230, 36, 30), *_menu(rows)]

    dishes = read_dishes([_page(words)])

    assert [(dish.category, dish.name) for dish in dishes] == [
        ("סלטים", "פאטוש"),
        ("סלטים", "קינואה"),
        ("סלטים", "ניסואז"),
    ]


# --- a page that may miss a dish --------------------------------------------


def test_a_page_read_whole_is_not_doubtful() -> None:
    assert doubtful_pages([_page(_menu(_ROWS))]) == []
    assert doubtful_pages([_page([])]) == []


def test_a_price_with_no_name_is_doubtful() -> None:
    words = _menu([*_ROWS, ("", "74", "")])

    assert doubtful_pages([_page(words)]) == [1]


def test_a_hole_where_a_dish_was_is_doubtful() -> None:
    whole = _menu(_ROWS)
    read = [word for word in whole if word.line not in (4, 5, 104)]

    assert len(_read(read)) == len(_ROWS) - 1
    assert doubtful_pages([_page(read)]) == [1]


def test_a_pdf_with_text_is_never_doubtful() -> None:
    words = tuple(_menu([*_ROWS, ("", "74", "")]))

    assert doubtful_pages([PageWords(1, _WIDTH, 2800, words, styled=True)]) == []


# --- the tilt of a page of short names ---------------------------------------


def test_letters_that_hang_or_stand_are_no_tilt() -> None:
    words = [
        word
        for row in range(4)
        for word in _ink("פילה על הרוטב", _RIGHT, 300 + 90 * row, _NAME, row)
    ]

    assert deskew(words) == words


def test_a_page_of_short_names_is_levelled_by_its_price_column() -> None:
    tilt = 0.02
    words = [
        Word(
            w.text,
            w.x0 - tilt * w.y0,
            w.y0 + tilt * w.x0,
            w.x1 - tilt * w.y0,
            w.y1 + tilt * w.x0,
            w.size,
            None,
            w.line,
        )
        for w in _menu([(name, price, "") for name, price, _ in _ROWS])
    ]

    levelled = deskew(words)

    prices = [word.x0 for word in levelled if word.text.isdigit()]
    assert max(prices) - min(prices) < 2
    before = [word.x0 for word in words if word.text.isdigit()]
    assert max(before) - min(before) > 5


# --- the measures ---------------------------------------------------------------


def test_the_core_of_a_line_leaves_out_what_hangs_and_stands() -> None:
    plain = core_of(_ink("כרוב תנור", 900, 100, 30, 0))
    hanging = core_of(_ink("קרון שלם", 900, 100, 30, 0))

    assert plain is not None and hanging is not None
    assert plain == Core(100, 30)
    assert hanging.base == pytest.approx(100)
    assert hanging.height == pytest.approx(30)
    assert core_of(_ink("4", 900, 100, 30, 0)) is None


def test_a_page_whose_names_are_set_like_the_rest_says_nothing() -> None:
    line = Core(100, 30)
    rhythm = rhythm_of([(line, None)] * 5, [(line, line)] * 5)

    assert not rhythm.known
    assert rhythm.vote(line, line) == 0
    assert Rhythm().vote(None, None) == 0
