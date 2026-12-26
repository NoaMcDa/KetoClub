"""Tests for telling a text that is no menu from a menu (#931, D111). Every text
here is invented."""

import pytest

from app.reading.no_menu import food_share, is_no_menu
from app.reading.tesseract import parse_tsv
from app.reading.words import PageWords
from tests.reading_support import ocr_line_rtl, tsv

NOTICE = """הודעה לדיירי הבניין
ביום שלישי הקרוב תתבצע עבודת תחזוקה במערכת המים
במהלך העבודה תהיה הפסקת מים בכל הקומות
אנא הקפידו לסגור את הברזים לפני היציאה מהבית
תודה על שיתוף הפעולה, ועד הבית"""


def page(text: str, *, confidence: float = 95.0, styled: bool = False) -> PageWords:
    """``text``, a line a row, as a reader gives it."""
    words = []
    for index, line in enumerate(text.splitlines()):
        words += ocr_line_rtl(line, 1100, 60 + 90 * index, index)
    read = parse_tsv(tsv(words).replace("\t95.0\t", f"\t{confidence}\t"))
    return PageWords(1, 1200, 1600, tuple(read), styled)


@pytest.mark.parametrize(
    "text",
    [
        NOTICE,
        "שיעורי פסנתר לילדים\nשיעור ראשון חינם\n120 ₪ לשעה\n"
        "אפשר גם בבית התלמיד\nהתקשרו לפרטים נוספים",
        "שימו לב\nהחניה לדיירים בלבד\nרכב זר ייגרר על חשבון בעליו\nדמי גרירה 480 ₪",
        "מרפאת שיניים\nשעות קבלה בימים ראשון עד חמישי\n"
        "בין השעות 8:00 ל-16:00\nיש לתאם תור מראש בטלפון",
    ],
    ids=["notice", "advert", "sign", "clinic"],
)
def test_a_text_is_no_menu(text: str) -> None:
    assert is_no_menu([page(text)])


def test_a_pdfs_own_text_is_judged_too() -> None:
    assert is_no_menu([page(NOTICE, styled=True)])


@pytest.mark.parametrize(
    "text",
    [
        "סלמון צלוי בחמאה\nחזה עוף בגריל\nסלט ירקות\nקבב כבש וטחינה\nמרק עדשים",
        "שישברק\nמקלובה\nמנסף\nחוביזה\nמלוחיה\nפתיית\nערייס\nסיניה\nמוסחאן",
        "הזקן והים\nשיר השירים\nסוף הקיץ\nלילה בעיר\nהגינה של סבתא\nזיכרון מהכפר",
        "לקוחות יקרים, אנא עדכנו את המלצר לפני ההזמנה על כל אלרגיה\n"
        "אין כפל מבצעים\nסלט ירקות\nפילה דג\nקבב בקר",
        "יקב הרי גליל\nקברנה סוביניון\nמרלו שמור\nשרדונה עמק\nריזלינג יבש",
    ],
    ids=["dishes", "names_nobody_knows", "poetic_names", "menu_with_a_notice", "wines"],
)
def test_a_menu_without_prices_is_a_menu(text: str) -> None:
    assert not is_no_menu([page(text)])


def test_a_list_with_prices_may_be_a_menu() -> None:
    text = "\n".join([NOTICE, "המיוחד של דני 54", "הקלאסי 48", "הגדול באמת 62"])

    assert not is_no_menu([page(text)])


def test_a_text_that_was_read_badly_is_not_judged() -> None:
    assert not is_no_menu([page(NOTICE, confidence=50.0)])


def test_a_few_words_an_english_text_and_nothing_are_not_judged() -> None:
    assert not is_no_menu([page("אנא אין לחנות כאן תודה")])
    assert not is_no_menu([page("Please keep the front door closed at all times")])
    assert not is_no_menu([])


def test_one_page_of_a_menu_makes_the_scan_a_menu() -> None:
    menu = page("סלמון צלוי בחמאה\nחזה עוף בגריל\nסלט ירקות\nקבב כבש וטחינה")

    assert not is_no_menu([page(NOTICE), menu])


def test_food_is_known_behind_the_letters_joined_to_it() -> None:
    assert food_share(["והסלמון", "בחמאה", "לבניין", "מים"]) == 0.5
    assert food_share([]) == 0.0
