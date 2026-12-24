"""A model's copy of a photograph against Tesseract's words (D107). Every menu
is invented."""

from dataclasses import replace

import pytest

from app.reading.copied import CopiedPage, merged
from app.reading.structure import ReadDish
from app.reading.words import PageWords, Word

NAMES = [
    "שניצל עוף",
    "סלט ירקות",
    "פילה סלמון",
    "אנטריקוט בגריל",
    "מרק עדשים",
    "קבב טלה",
    "חציל קלוי",
    "פסטה ברוטב",
    "המבורגר ביתי",
    "כרובית אפויה",
]


def dish(name: str, page: int = 1) -> ReadDish:
    return ReadDish("עיקריות", name, "", page)


def page_of(
    *texts: str, page: int = 1, side: float = 1200, confidence: float = 95
) -> PageWords:
    words = [
        Word(word, 100, 50 * row, 200, 50 * row + 30, 30, confidence=confidence)
        for row, text in enumerate(texts)
        for word in text.split()
    ]
    return PageWords(page, side, side, tuple(words), False)


def copy(*names: str, page: int = 1, complete: bool = True) -> CopiedPage:
    return CopiedPage(tuple(dish(name, page) for name in names), complete)


def names(dishes: list[ReadDish]) -> list[str]:
    return [each.name for each in dishes]


def test_a_copy_whose_names_are_all_on_the_page_is_the_answer() -> None:
    read = merged([page_of(*NAMES)], [dish("שניצל")], {1: copy(*NAMES)})
    assert names(read.dishes) == NAMES
    assert (read.copied, read.doubtful) == ({1}, frozenset())


def unsure(dishes: list[ReadDish]) -> list[str]:
    return [each.name for each in dishes if each.unsure]


def test_a_dish_that_was_not_found_stays_and_is_unsure() -> None:
    read = merged([page_of(*NAMES)], [], {1: copy(*NAMES, "טירמיסו")})
    assert names(read.dishes) == [*NAMES, "טירמיסו"]
    assert unsure(read.dishes) == ["טירמיסו"]
    assert read.doubtful == frozenset()


def test_what_the_model_doubted_stays_unsure() -> None:
    doubted = CopiedPage((replace(dish(NAMES[0]), unsure=True), dish(NAMES[1])), True)
    read = merged([page_of(*NAMES)], [], {1: doubted})
    assert unsure(read.dishes) == NAMES[:1]


def test_a_misread_name_is_still_found() -> None:
    misread = [name.replace("ל", "ו", 1) for name in NAMES]
    read = merged([page_of(*misread)], [], {1: copy(*NAMES)})
    assert names(read.dishes) == NAMES


def test_a_name_of_which_too_little_was_read_is_unsure() -> None:
    name = "ניוקי ערמונים מוקפצים בגריל"
    read = merged([page_of(*NAMES)], [], {1: copy(*NAMES, name)})
    assert unsure(read.dishes) == [name]


def test_a_copy_shorter_than_tesseracts_own_is_doubtful() -> None:
    own = [dish(name) for name in NAMES]
    read = merged([page_of(*NAMES)], own, {1: copy(*NAMES[:4])})
    assert (names(read.dishes), read.doubtful) == (NAMES[:4], {1})


def on_lines(*texts: str) -> PageWords:
    page = page_of(*texts)
    rows = [row for row, text in enumerate(texts) for _ in text.split()]
    words = tuple(
        replace(word, line=row) for word, row in zip(page.words, rows, strict=True)
    )
    return replace(page, words=words)


def test_a_name_put_together_from_two_dishes_is_unsure() -> None:
    page = on_lines("סלט ירוק", "עוף בגריל", *NAMES[2:])
    copied = copy("סלט ירוק", "עוף בגריל", *NAMES[2:], "סלט עוף")
    read = merged([page], [], {1: copied})
    assert unsure(read.dishes) == ["סלט עוף"]


def test_a_copy_that_lacks_a_dish_tesseract_found_is_doubtful() -> None:
    own = [dish(name) for name in NAMES[:8]]
    lacking = copy(*NAMES[:6], "טירמיסו", "עוגת גבינה")
    assert merged([page_of(*NAMES)], own, {1: lacking}).doubtful == {1}
    assert merged([page_of(*NAMES)], own, {1: copy(*NAMES)}).doubtful == frozenset()


def test_a_copy_that_is_not_complete_is_doubtful() -> None:
    read = merged([page_of(*NAMES)], [], {1: copy(*NAMES, complete=False)})
    assert names(read.dishes) == NAMES
    assert read.doubtful == {1}


@pytest.mark.parametrize(
    "page",
    [
        page_of(*NAMES, side=500, confidence=20),
        page_of("שלט", side=1200),
        page_of(*NAMES, confidence=10),
        PageWords(1, 1200, 1600, (), False),
    ],
    ids=["too small", "next to no words", "sure of nothing", "blank"],
)
def test_where_nothing_can_be_checked_every_dish_is_doubted(page: PageWords) -> None:
    read = merged([page], [dish("שניצל")], {1: copy(*NAMES)})
    assert names(read.dishes) == NAMES
    assert read.doubtful == {1}
    found = {word.text for word in page.words}
    assert unsure(read.dishes) == [n for n in NAMES if n.split()[0] not in found]


def test_a_page_tesseract_could_not_read_is_the_models_and_doubtful() -> None:
    read = merged([], [], {1: copy(*NAMES)})
    assert names(read.dishes) == NAMES
    assert (read.copied, read.doubtful) == ({1}, {1})


def test_each_page_is_answered_by_one_of_them_in_order() -> None:
    read = merged(
        [page_of("מרק", page=1), page_of(*NAMES, page=2), page_of("עוגה", page=3)],
        [dish("מרק", 1), dish("שניצל", 2), dish("עוגה", 3)],
        {2: copy(*NAMES, page=2)},
    )
    assert names(read.dishes) == ["מרק", *NAMES, "עוגה"]
    assert [each.page for each in read.dishes] == [1, *[2] * len(NAMES), 3]
    assert read.copied == {2}


def test_a_dish_copied_twice_is_shown_once() -> None:
    read = merged([page_of(*NAMES)], [], {1: copy(*NAMES, NAMES[0])})
    assert names(read.dishes) == NAMES
