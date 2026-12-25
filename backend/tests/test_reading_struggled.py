"""Which photographed pages may go to a model: only those Tesseract struggled
with (D107). Every menu is invented."""

import pytest

from app.reading.struggled import WELL_READ_DISHES, WELL_READ_SHARE, struggled
from app.reading.words import PageWords, Word

ENOUGH = WELL_READ_DISHES
NAMES = ["שניצל", "סלט", "סלמון", "אנטריקוט", "מרק", "קבב", "חציל", "פסטה"]


def page(
    sure: float = 1.0, *, side: float = 1200, count: int = 100, styled: bool = False
) -> PageWords:
    """A page of ``count`` words, ``sure`` of them read with confidence."""
    words = [
        Word(NAMES[n % len(NAMES)], 100, 12 * n, 200, 12 * n + 30, 30, confidence=c)
        for n in range(count)
        for c in [95.0 if n < round(sure * count) else 30.0]
    ]
    return PageWords(1, side, side, tuple(words), styled)


def test_a_page_read_well_did_not_struggle() -> None:
    assert not struggled(page(), ENOUGH)
    assert not struggled(page(WELL_READ_SHARE), ENOUGH)


@pytest.mark.parametrize(
    ("read", "dishes"),
    [
        (None, 0),
        (page(count=0), 0),
        (page(0.0), ENOUGH),
        (page(WELL_READ_SHARE - 0.01), 40),
        (page(), ENOUGH - 1),
        (page(count=2001), ENOUGH),
        (page(0.1, side=500), ENOUGH),
    ],
    ids=[
        "not read",
        "blank",
        "sure of nothing",
        "sure of too little",
        "too few dishes",
        "too many words",
        "too small",
    ],
)
def test_one_bad_sign_is_enough(read: PageWords | None, dishes: int) -> None:
    assert struggled(read, dishes)


def test_a_price_with_no_name_is_a_bad_sign(monkeypatch: pytest.MonkeyPatch) -> None:
    monkeypatch.setattr("app.reading.struggled.doubtful_pages", lambda _pages: [1])
    assert struggled(page(), ENOUGH)


def test_a_pdfs_own_text_is_never_in_doubt() -> None:
    assert not struggled(page(0.0, styled=True), 0)
