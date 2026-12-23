"""Tests for how well a photographed page could be read (#565,
``app.reading.readable``).

Every page here is synthetic word boxes: no photograph, no Tesseract. The
thresholds were chosen on real pages (see the module's docstring); these
tests pin the decisions they make on boxes shaped like those pages.
"""

import pytest

from app.reading.readable import (
    MIN_LETTER_PX,
    MIN_SURE_CONFIDENCE,
    MIN_SURE_SHARE,
    MIN_SURE_WORDS,
    SMALL_PAGE_SIDE,
    Readability,
    page_readability,
    readability,
    small_and_blank,
    too_small_pages,
)
from app.reading.tesseract import parse_tsv
from app.reading.words import PageWords, Word
from tests.reading_support import OcrWord, tsv


def _words(
    count: int, *, height: float, confidence: float, text: str = "סלט"
) -> list[Word]:
    """``count`` words of ``height`` pixels in rows down a page."""
    return [
        Word(
            text,
            float(10 + 40 * (index % 8)),
            float(10 + (height + 4) * (index // 8)),
            float(40 + 40 * (index % 8)),
            float(10 + (height + 4) * (index // 8) + height),
            height,
            line=index // 8,
            confidence=confidence,
        )
        for index in range(count)
    ]


def test_a_dense_page_of_253_by_450_px_is_too_small() -> None:
    # The unreadable owner photo, as Tesseract read it: a handful of words,
    # few of them sure, on a small picture.
    words = _words(2, height=9.0, confidence=80) + _words(7, height=9.3, confidence=30)

    assert readability(253, 450, words) is Readability.TOO_SMALL


def test_a_small_page_with_many_unsure_words_is_too_small() -> None:
    # 447 x 447: 39 sure words of 138, a share of 0.28.
    words = _words(39, height=11, confidence=75) + _words(99, height=9, confidence=40)

    assert readability(447, 447, words) is Readability.TOO_SMALL


def test_a_small_page_read_with_confidence_is_readable() -> None:
    # The owner's PNG unit, 586 x 837: 427 sure words of 504, 5.3 px tall.
    words = _words(427, height=5.3, confidence=90) + _words(77, height=5, confidence=30)

    assert readability(586, 837, words) is Readability.READABLE


def test_the_share_threshold_is_exclusive_at_its_value() -> None:
    sure = 32
    words = _words(sure, height=8, confidence=90) + _words(
        100 - sure, height=8, confidence=20
    )
    assert sure / 100 == MIN_SURE_SHARE

    assert readability(500, 500, words) is Readability.READABLE
    assert readability(500, 500, words[1:]) is Readability.TOO_SMALL


def test_a_small_page_with_too_few_sure_words_is_too_small() -> None:
    words = _words(MIN_SURE_WORDS - 1, height=8, confidence=95)

    assert readability(400, 500, words) is Readability.TOO_SMALL
    assert readability(400, 500, []) is Readability.TOO_SMALL


def test_a_big_page_with_few_sure_words_is_no_text() -> None:
    # A photo of a plate: big enough, but nothing to read.
    words = _words(3, height=40, confidence=95) + _words(40, height=30, confidence=20)

    assert readability(3024, 4032, words) is Readability.NO_TEXT
    assert readability(3024, 4032, []) is Readability.NO_TEXT


def test_a_big_photo_of_a_sign_with_few_large_words_is_readable() -> None:
    # The price-sign unit: 12 sure words of 65, letters over 100 px tall.
    words = _words(12, height=107, confidence=85) + _words(
        53, height=150, confidence=30
    )

    assert readability(4032, 3024, words) is Readability.READABLE


def test_letters_under_the_minimum_height_are_too_small_on_any_page() -> None:
    words = _words(200, height=MIN_LETTER_PX - 0.5, confidence=90)

    assert readability(2000, 3000, words) is Readability.TOO_SMALL
    tall_enough = _words(200, height=MIN_LETTER_PX, confidence=90)
    assert readability(2000, 3000, tall_enough) is Readability.READABLE


def test_sizes_are_judged_in_the_photographs_own_pixels() -> None:
    # A 253 x 450 photo scaled up 3 times before Tesseract read it: its
    # words are 3 times taller, and it is still the small photo it was.
    words = _words(2, height=27, confidence=80) + _words(7, height=28, confidence=30)

    assert readability(759, 1350, words, scale=3.0) is Readability.TOO_SMALL
    # Letters 3 px tall in the photo are 9 px in the scaled-up picture.
    tiny = _words(200, height=9, confidence=90)
    assert readability(2400, 3600, tiny, scale=3.0) is Readability.TOO_SMALL
    assert readability(2400, 3600, tiny) is Readability.READABLE
    assert readability(2400, 3600, tiny, scale=0) is Readability.READABLE


@pytest.mark.parametrize(
    ("text", "confidence"),
    [
        ("₪48", 95.0),  # no letter: a price is never a sure word
        ("א", 95.0),  # one character
        ("סלט", MIN_SURE_CONFIDENCE - 1),
    ],
)
def test_what_is_not_a_sure_word(text: str, confidence: float) -> None:
    words = _words(50, height=10, confidence=confidence, text=text)

    assert readability(3000, 3000, words) is Readability.NO_TEXT


def test_a_word_with_no_confidence_is_never_sure() -> None:
    words = [Word("salad", 0, 0, 50, 10, 10) for _ in range(MIN_SURE_WORDS * 2)]

    assert readability(3000, 3000, words) is Readability.NO_TEXT


def test_a_text_layer_page_is_always_readable() -> None:
    page = PageWords(1, 595, 842, (), styled=True)

    assert page_readability(page) is Readability.READABLE


def test_page_readability_goes_by_the_page_and_its_scale() -> None:
    small = PageWords(
        2, 759, 1350, tuple(_words(9, height=27, confidence=30)), False, 3.0
    )
    big = PageWords(1, 2400, 3200, tuple(_words(200, height=30, confidence=90)), False)
    blank = PageWords(3, 2400, 3200, (), False)

    assert page_readability(small) is Readability.TOO_SMALL
    assert page_readability(big) is Readability.READABLE
    assert page_readability(blank) is Readability.NO_TEXT


def test_too_small_pages_names_each_scan_page_once_in_order() -> None:
    small = tuple(_words(3, height=20, confidence=30))
    readable = tuple(_words(200, height=30, confidence=90))
    pages = [
        PageWords(3, 300, 400, small, False),
        PageWords(1, 2400, 3200, readable, False),
        PageWords(2, 300, 400, small, False),
        PageWords(2, 300, 400, small, False),  # a scanned PDF's second page
        PageWords(4, 595, 842, (), True),
    ]

    assert too_small_pages(pages) == [2, 3]
    assert too_small_pages([]) == []


def test_a_small_photo_with_no_word_is_small_and_blank() -> None:
    # #614: a lone 260 x 352 px photo of a grill menu gave Tesseract no
    # word; scaled up 3.5 times before it was read, it is still small.
    assert small_and_blank(PageWords(1, 910, 1232, (), False, 3.5))
    assert small_and_blank(PageWords(1, 200, 271, (), False))


@pytest.mark.parametrize(
    "page",
    [
        PageWords(1, 1200, 1600, (), False),  # a blank page big enough to read
        PageWords(1, 0, 0, (), False),  # a picture the reader did not measure
        PageWords(1, 595, 842, (), True),  # a PDF's text layer
        PageWords(1, 300, 400, tuple(_words(3, height=20, confidence=30)), False),
    ],
    ids=["big_blank", "not_measured", "text_layer", "has_words"],
)
def test_what_is_not_small_and_blank(page: PageWords) -> None:
    assert not small_and_blank(page)


def test_tesseracts_confidence_reaches_the_word() -> None:
    words = parse_tsv(
        tsv(
            [
                OcrWord("sure", 0, 0, 40, 20, confidence=91.5),
                OcrWord("unsure", 50, 0, 40, 20, confidence=12.0),
            ]
        )
    )

    assert [word.confidence for word in words] == [91.5, 12.0]


def test_the_constants_are_the_measured_ones() -> None:
    # A change here is a change to the gate: measure again (the module
    # docstring says how) before changing a test to match.
    assert (SMALL_PAGE_SIDE, MIN_SURE_CONFIDENCE, MIN_SURE_WORDS) == (600, 60, 5)
    assert (MIN_SURE_SHARE, MIN_LETTER_PX) == (0.32, 4.0)
