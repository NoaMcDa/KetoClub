"""Tests for a page that lies on its side or upside down with nothing in its file
to say so (#931, D111). Every page is made of word boxes, or drawn here."""

import os
from collections.abc import Sequence
from dataclasses import replace

import numpy as np
import pytest

from app.reading import pdf, sendable, turned
from app.reading.budget import ReadBudget
from app.reading.reader import PageReader, Reading
from app.reading.structure import read_dishes
from app.reading.struggled import struggled
from app.reading.tesseract import Tesseract, configured, parse_tsv
from tests.reading_support import (
    FakeTesseract,
    OcrWord,
    TextLine,
    ocr_line_rtl,
    png,
    text_pdf,
    tsv,
    webp,
)

WIDTH, HEIGHT = 900, 1200
_NAMES = ["פילה סלמון בגריל", "חזה עוף צלוי", "סלט ירקות קצוץ", "קבב כבש ביתי"]


def upright(*, confidence: float = 95.0) -> list[OcrWord]:
    """A page of four dishes, as Tesseract reads it the right way up."""
    words = []
    for index, name in enumerate(_NAMES):
        words += ocr_line_rtl(name, 840, 100 + 90 * index, 2 * index)
        words += ocr_line_rtl("62", 120, 100 + 90 * index, 2 * index + 1)
    return [replace(word, confidence=confidence) for word in words]


def on_its_side(words: Sequence[OcrWord]) -> list[OcrWord]:
    """``words``, of a :data:`WIDTH` wide page, where they are once the page is
    turned by one quarter with the clock."""
    return [
        replace(
            word,
            left=HEIGHT - word.top - word.height,
            top=word.left,
            width=word.height,
            height=word.width,
        )
        for word in words
    ]


GOOD = tsv(upright())
NONSENSE = tsv(upright(confidence=30.0))
SIDE = tsv(on_its_side(upright()))
SIDE_NONSENSE = tsv(on_its_side(upright(confidence=30.0)))


def read(
    *answers: str | None, page: bytes | None = None, budget: ReadBudget | None = None
) -> tuple[Reading, FakeTesseract]:
    fake = FakeTesseract(list(answers))
    reader = PageReader(tesseract=Tesseract("tesseract"), runner=fake)
    return reader.read([page or png(WIDTH, HEIGHT)], budget), fake


def names(reading: Reading) -> list[str]:
    return [dish.name for dish in read_dishes(reading.pages)]


def test_a_straight_page_is_read_once() -> None:
    reading, fake = read(GOOD)

    assert len(fake.calls) == 1
    assert reading.pages[0].turned == 0
    assert names(reading) == _NAMES


@pytest.mark.parametrize(
    ("answers", "turn"),
    [
        ([NONSENSE, GOOD], 2),
        ([SIDE, GOOD], 1),
        ([SIDE_NONSENSE, GOOD], 3),
        ([SIDE_NONSENSE, NONSENSE, GOOD], 1),
        ([SIDE, NONSENSE, GOOD], 3),
    ],
    ids=["upside_down", "one_side", "other_side", "second_try", "second_try_too"],
)
def test_a_turned_page_is_turned_and_read_again(answers: list[str], turn: int) -> None:
    reading, fake = read(*answers)

    page = reading.pages[0]
    assert page.turned == turn
    assert names(reading) == _NAMES
    assert len(fake.calls) == len(answers)
    size = (WIDTH, HEIGHT) if turn == 2 else (HEIGHT, WIDTH)
    scale = page.scale
    assert (page.width / scale, page.height / scale) == size
    given = fake.calls[-1]["input"]
    assert given.startswith(b"P5\n%d %d\n255\n" % (page.width, page.height))


def test_whether_a_page_is_hard_is_judged_once_it_is_turned() -> None:
    lines = []
    for index, name in enumerate([*_NAMES, "חציל קלוי באש", "כרוב צלוי"]):
        lines += ocr_line_rtl(name, 840, 100 + 90 * index, index)
    side = tsv(on_its_side(lines))

    reading, _ = read(side, tsv(lines))

    dishes = read_dishes(reading.pages)
    assert not struggled(reading.pages[0], len(dishes))


def test_a_poor_straight_page_keeps_its_own_reading() -> None:
    words = upright()
    poor = [
        replace(word, confidence=30.0) if index < 9 else word
        for index, word in enumerate(words)
    ]

    reading, fake = read(tsv(poor), NONSENSE)

    assert len(fake.calls) == 2
    assert reading.pages[0].turned == 0
    assert names(reading) == _NAMES


def test_when_the_turned_page_cannot_be_read_the_first_reading_stands() -> None:
    words = upright()
    poor = tsv([replace(word, confidence=30.0) for word in words[:9]] + words[9:])

    reading, fake = read(poor, None)

    assert len(fake.calls) == 2
    assert reading.pages[0].turned == 0
    assert names(reading) == _NAMES


def test_a_page_on_its_side_read_well_is_stood_up_when_it_cannot_be_read_again() -> (
    None
):
    reading, _ = read(SIDE, None, None)

    page = reading.pages[0]
    assert page.turned == 1
    assert all(word.y1 - word.y0 < word.x1 - word.x0 for word in page.words)


def test_a_page_on_its_side_that_cannot_be_read_again_is_unreadable() -> None:
    """Its first words are nonsense in no order: never a menu."""
    reading, _ = read(SIDE_NONSENSE, None, None)

    assert reading.pages == ()
    assert reading.unreadable == 1


def test_no_page_is_read_again_once_the_time_is_up() -> None:
    budget = ReadBudget()
    fake = FakeTesseract([])

    def run(arguments: list[str], **kwargs: object) -> object:
        budget.stop()
        fake.answers = [SIDE_NONSENSE]
        return fake(arguments, **kwargs)

    reader = PageReader(tesseract=Tesseract("tesseract"), runner=run)  # type: ignore[arg-type]
    reading = reader.read([png(WIDTH, HEIGHT)], budget)

    assert len(fake.calls) == 1
    assert reading.pages == ()
    assert reading.timed_out == 1


# --- a WebP, which nothing here can turn ----------


def test_a_webp_on_its_side_that_was_read_is_stood_up() -> None:
    reading, fake = read(SIDE, page=webp(HEIGHT, WIDTH))

    assert len(fake.calls) == 1
    assert reading.pages[0].turned == 1
    assert names(reading) == _NAMES


@pytest.mark.parametrize("answer", [SIDE_NONSENSE, NONSENSE])
def test_a_webp_that_may_be_turned_counts_as_unread(answer: str) -> None:
    reading, fake = read(answer, page=webp(WIDTH, HEIGHT))

    assert len(fake.calls) == 1
    assert reading.pages[0].words == ()


# --- a page with nothing to read ----------


def test_the_few_words_of_a_blurred_page_are_thrown_away() -> None:
    blurred = [
        OcrWord("TAHT", 80, 90, 200, 40, 1, 30.0),
        OcrWord("יי", 80, 200, 40, 40, 2, 30.0),
    ]

    reading, fake = read(tsv(blurred), page=png(WIDTH, HEIGHT))

    assert len(fake.calls) == 1
    assert reading.pages[0].words == ()


def test_a_board_of_a_few_words_read_well_is_kept() -> None:
    board = [
        *ocr_line_rtl("חומוס 38", 700, 100, 1, height=60),
        *ocr_line_rtl("פלאפל 25", 700, 300, 2, height=60),
    ]

    reading, _ = read(tsv(board))

    assert names(reading) == ["חומוס", "פלאפל"]


# --- the parts ----------


def test_a_picture_is_turned_against_the_clock() -> None:
    pgm = b"P5\n3 2\n255\n" + bytes([1, 2, 3, 4, 5, 6])

    assert turned.turned_picture(pgm, 1) == b"P5\n2 3\n255\n" + bytes(
        [3, 6, 2, 5, 1, 4]
    )
    assert turned.turned_picture(pgm, 2) == b"P5\n3 2\n255\n" + bytes(
        [6, 5, 4, 3, 2, 1]
    )


def test_words_that_stood_on_their_side_go_back_where_they_were() -> None:
    straight = parse_tsv(GOOD)

    assert turned.stood_up(parse_tsv(SIDE), HEIGHT) == straight


def test_too_few_words_tell_no_direction() -> None:
    few = parse_tsv(tsv(upright(confidence=30.0)[:2]))

    assert turned.turns_to_try(few) == ()
    assert turned.turns_to_try([]) == ()


_REAL = configured(
    os.environ.get("TESSERACT_CMD", ""), os.environ.get("TESSDATA_DIR", ""), 60
)


@pytest.mark.skipif(_REAL is None, reason="TESSERACT_CMD names no Tesseract here")
@pytest.mark.parametrize("quarters", [0, 1, 2, 3])
def test_the_real_tesseract_reads_a_drawn_page_in_each_direction(quarters: int) -> None:
    dishes = ["Grilled salmon", "Roasted chicken", "Lamb kebab", "Greek salad"]
    lines = [
        line
        for index, name in enumerate(dishes)
        for line in (
            TextLine(name, 72, 100 + 60 * index, size=20, bold=True),
            TextLine("68", 480, 100 + 60 * index, size=20),
        )
    ]
    with pdf.open_pdf(text_pdf([lines])) as document:
        assert document is not None
        pixels = pdf.render_pixels(document, 0, 2.0)
    assert pixels is not None
    photo = sendable.grey_png(np.rot90(pixels, quarters))

    reading = PageReader(tesseract=_REAL).read([photo])

    assert names(reading) == dishes
    assert reading.pages[0].turned == -quarters % 4
