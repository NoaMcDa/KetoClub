"""Tests for ``POST /v1/scan`` (D15, D22, D25, D33; #334, #506, #557).

The pages are read with no tokens (D33): a PDF's text layer, else Tesseract,
then the structurer, then the analysis cache, Keton and the rule engine,
as a pasted menu is classified. Every page here is synthetic
(``tests/reading_support.py``): PDFs built by hand and tiny PNGs, and
Tesseract is a stand-in answering TSV, so no test needs Tesseract or a real
menu. Gemini's old host is a respx route nested inside the autouse network
block from ``conftest``; no test may reach it and nothing leaves the
sandbox.
"""

import base64
import json
import logging
import sys
from collections.abc import Iterator
from dataclasses import replace
from pathlib import Path
from typing import Any

import httpx
import pytest
import respx
from fastapi.testclient import TestClient
from sqlalchemy import func, select
from sqlalchemy.orm import Session

from app.keto.fingerprint import scan_ref
from app.keto.models import Menu
from app.keto.vocabulary import vocabulary
from app.main import create_app
from app.models import AnalysisCache, StoredMenu
from app.reading.reader import PageReader
from app.reading.tesseract import Tesseract
from app.routers.scan import max_scan_body_bytes
from app.services.scan import SCAN_MAX_PAGE_BYTES, SCAN_MAX_PAGES
from tests.analysis_support import (
    GOOGLE_HOST,
    HEADERS,
    INSTALL_ID,
    client,
    database_text,
    keton_settings,
    settings,
)
from tests.reading_support import (
    FakeTesseract,
    TextLine,
    ocr_line,
    ocr_line_rtl,
    png,
    text_pdf,
    tsv,
)

# These menus are English and their subject is not the menu's language:
# served as if an engine answered English (D40, ``conftest.english_served``).
pytestmark = pytest.mark.usefixtures("english_served")

_PATH = "/v1/scan"
_OPTIONS = {"netCarbLimitGrams": 6, "dietaryConstraints": []}
_KETON = {"kind": "model", "model": "keton", "version": "0.4"}
_RULES = {"kind": "rules", "reason": "notConfigured"}
_NOT_CONFIGURED = {"reason": "notConfigured", "status_code": 503}
_NO_DISHES = {"reason": "noDishesFound", "status_code": 422}


def _b64(data: bytes) -> str:
    return base64.b64encode(data).decode("ascii")


_MENU_PDF = text_pdf(
    [
        [
            TextLine("Mains", 72, 60, size=18, bold=True),
            TextLine("Grilled salmon", 72, 100, bold=True),
            TextLine("68", 480, 100),
            TextLine("Lemon butter, green beans", 72, 116),
            TextLine("Ribeye steak", 72, 150, bold=True),
            TextLine("112", 480, 150),
            TextLine("Chimichurri, roasted vegetables", 72, 166),
        ]
    ]
)
_SCANNED_PDF = text_pdf([[]])
_PHOTO = _b64(png(300, 420))
_PHOTO_TWO = _b64(png(300, 420, value=250))
_BIG_PHOTO = _b64(png(700, 900))
"""A photograph big enough to read (a short side of 600 px or more)."""
_PAGE_ONE_TSV = tsv(
    [
        *ocr_line("Mains", 60, 40, 1, height=45),
        *ocr_line("Grilled salmon", 60, 120, 2),
        *ocr_line("68", 780, 120, 2),
        *ocr_line("Lemon butter, green beans", 60, 160, 3),
    ]
)
_PAGE_TWO_TSV = tsv(
    [
        *ocr_line("Burgers", 60, 40, 1, height=45),
        *ocr_line("Smash burger", 60, 120, 2),
        *ocr_line("62", 780, 120, 2),
        *ocr_line("Brioche bun, fries", 60, 160, 3),
    ]
)


@pytest.fixture
def google() -> Iterator[respx.Route]:
    """Gemini's old host: no test may reach it (#557)."""
    with respx.mock(assert_all_called=False) as router:
        yield router.route(host=GOOGLE_HOST).respond(500)


@pytest.fixture
def app_client() -> Iterator[TestClient]:
    with client(settings()) as test_client:
        _use_reader(test_client, None)
        yield test_client


def _use_reader(
    test_client: TestClient, answers: list[str | BaseException | None] | None
) -> FakeTesseract:
    """Give the app a reader whose Tesseract is ``answers`` (``None``: no
    Tesseract configured)."""
    fake = FakeTesseract(list(answers or []))
    app: Any = test_client.app
    app.state.page_reader = PageReader(
        tesseract=None if answers is None else Tesseract("tesseract"),
        runner=fake,
    )
    return fake


def _pages(*data: tuple[str, str]) -> list[dict[str, str]]:
    return [{"mimeType": mime, "data": value} for mime, value in data]


def _post(
    test_client: TestClient,
    pages: list[dict[str, str]] | None = None,
    options: Any = None,
    headers: dict[str, str] | None = None,
) -> httpx.Response:
    return test_client.post(
        _PATH,
        json={
            "pages": pages
            if pages is not None
            else _pages(("image/png", _PHOTO), ("image/png", _PHOTO_TWO)),
            "options": options or _OPTIONS,
        },
        headers=HEADERS if headers is None else headers,
    )


def _post_pdf(test_client: TestClient) -> httpx.Response:
    return _post(test_client, pages=_pages(("application/pdf", _b64(_MENU_PDF))))


def _rows(test_client: TestClient, table: type[StoredMenu | AnalysisCache]) -> int:
    app: Any = test_client.app
    with Session(app.state.engine) as session:
        return int(session.scalar(select(func.count()).select_from(table)) or 0)


def _dishes(body: dict[str, Any]) -> list[tuple[str, str, int | None]]:
    menu = Menu.model_validate(body["menu"])
    return [(dish.name, dish.description, dish.page) for dish in menu.all_dishes()]


# --- a PDF with a text layer ------------------------------------------------


def test_a_pdf_is_read_from_its_text_layer_with_no_tesseract(
    app_client: TestClient, google: respx.Route
) -> None:
    response = _post_pdf(app_client)

    assert response.status_code == 200
    body = response.json()
    menu = Menu.model_validate(body["menu"])
    assert menu.venue_ref == scan_ref(menu)
    assert menu.venue_ref.source == "scan"
    assert [category.name for category in menu.categories] == ["Mains"]
    assert _dishes(body) == [
        ("Grilled salmon", "Lemon butter, green beans", 1),
        ("Ribeye steak", "Chimichurri, roasted vegetables", 1),
    ]
    assert [dish.id for dish in menu.all_dishes()] == ["v1", "v2"]
    assert {dish.price for dish in menu.all_dishes()} == {0.0}
    # Keton is off by default: the rule engine answers the scan now (D33).
    assert body["analysis"]["engine"] == _RULES
    assert {d["dishId"] for d in body["analysis"]["dishes"]} <= {"v1", "v2"}
    assert response.headers["X-KetoClub-Cache"] == "bypass"
    assert _rows(app_client, StoredMenu) == 0
    assert not google.called


def test_a_pdf_is_classified_by_keton_and_cached(
    keton_bundle: Path, google: respx.Route
) -> None:
    with client(keton_settings(keton_bundle)) as test_client:
        fake = _use_reader(test_client, None)
        first = _post_pdf(test_client)
        second = _post_pdf(test_client)
        cached = _rows(test_client, AnalysisCache)

    assert first.status_code == 200
    assert first.headers["X-KetoClub-Cache"] == "miss"
    assert first.json()["analysis"]["engine"] == _KETON
    assert second.headers["X-KetoClub-Cache"] == "hit"
    assert second.json()["menu"] == first.json()["menu"] | {
        "fetchedAt": second.json()["menu"]["fetchedAt"]
    }
    assert cached == 1
    assert fake.calls == []
    assert not google.called


def test_with_scan_unlisted_a_scan_is_the_rules(
    keton_bundle: Path, google: respx.Route
) -> None:
    with client(
        keton_settings(keton_bundle, KETON_SOURCES=frozenset({"website"}))
    ) as test_client:
        _use_reader(test_client, None)
        response = _post_pdf(test_client)

    assert response.status_code == 200
    assert response.json()["analysis"]["engine"] == _RULES
    assert response.headers["X-KetoClub-Cache"] == "bypass"


# --- photographs --------------------------------------------------------------


def test_two_photographs_are_read_by_tesseract_and_keep_their_pages(
    app_client: TestClient, google: respx.Route
) -> None:
    fake = _use_reader(app_client, [_PAGE_ONE_TSV, _PAGE_TWO_TSV])

    response = _post(app_client)

    assert response.status_code == 200
    body = response.json()
    assert _dishes(body) == [
        ("Grilled salmon", "Lemon butter, green beans", 1),
        ("Smash burger", "Brioche bun, fries", 2),
    ]
    menu = Menu.model_validate(body["menu"])
    assert [category.name for category in menu.categories] == ["Mains", "Burgers"]
    assert len(fake.calls) == 2
    for call in fake.calls:
        assert call["arguments"][1:3] == ["stdin", "stdout"]
        assert "heb+eng" in call["arguments"]
        assert call["env"]["OMP_THREAD_LIMIT"] == "1"
        # A PNG is decoded and scaled up here, and sent as a grey PGM.
        assert call["input"].startswith(b"P5\n900 1260\n255\n")
    assert not google.called


def test_a_scan_of_readable_pages_names_no_page_too_small(
    app_client: TestClient,
) -> None:
    _use_reader(app_client, [_PAGE_ONE_TSV, _PAGE_TWO_TSV])

    body = _post(app_client).json()

    assert list(body) == ["menu", "analysis"]


def test_a_page_too_small_to_read_well_is_named_and_its_reading_stands(
    app_client: TestClient, google: respx.Route
) -> None:
    # Page 2 is a small photograph (300 x 420 px) on which Tesseract was
    # sure of none of its words (#565).
    unsure = tsv(
        [
            replace(word, confidence=30.0)
            for word in [
                *ocr_line("Burgers", 60, 40, 1, height=45),
                *ocr_line("Smash burger", 60, 120, 2),
                *ocr_line("62", 780, 120, 2),
                *ocr_line("Brioche bun, fries", 60, 160, 3),
            ]
        ]
    )
    _use_reader(app_client, [_PAGE_ONE_TSV, unsure])

    response = _post(app_client)

    assert response.status_code == 200
    body = response.json()
    assert body["tooSmallPages"] == [2]
    assert list(body) == ["menu", "analysis", "tooSmallPages"]
    assert _dishes(body) == [
        ("Grilled salmon", "Lemon butter, green beans", 1),
        ("Smash burger", "Brioche bun, fries", 2),
    ]
    assert not google.called


def test_the_scan_answer_schema_keeps_its_fields(app_client: TestClient) -> None:
    schemas = app_client.get("/openapi.json").json()["components"]["schemas"]
    properties = schemas["ScannedMenuResponse"]["properties"]

    assert {
        "menu",
        "analysis",
        "tooSmallPages",
        "unreadPages",
        "doubtfulPages",
    } <= set(properties)


def test_a_page_a_dish_may_be_missing_from_is_named(app_client: TestClient) -> None:
    names = ["Grilled salmon", "Smash burger", "Green salad", "Lentil soup", ""]
    words = [
        word
        for row, name in enumerate(names)
        for word in (
            *ocr_line(name, 40, 40 + 80 * row, 2 * row),
            *ocr_line(str(40 + row), 900, 40 + 80 * row, 2 * row + 1),
        )
    ]
    _use_reader(app_client, [tsv(words)])

    response = _post(app_client, pages=_pages(("image/png", _PHOTO)))

    assert response.status_code == 200
    body = response.json()
    # The last price stands beside no name (D106).
    assert body["doubtfulPages"] == [1]
    assert list(body) == ["menu", "analysis", "doubtfulPages"]
    assert [name for name, _, _ in _dishes(body)] == names[:-1]


@pytest.mark.parametrize(
    ("page_two", "failure"),
    [
        (_PHOTO_TWO, None),
        (_PHOTO_TWO, OSError("gone")),
        (_BIG_PHOTO, tsv([])),
    ],
    ids=["tesseract_failed", "tesseract_not_started", "no_word_on_a_big_photo"],
)
def test_a_page_nothing_was_read_from_is_named_unread(
    app_client: TestClient, page_two: str, failure: str | BaseException | None
) -> None:
    _use_reader(app_client, [_PAGE_ONE_TSV, failure])

    response = _post(
        app_client, pages=_pages(("image/png", _PHOTO), ("image/png", page_two))
    )

    assert response.status_code == 200
    body = response.json()
    assert body["unreadPages"] == [2]
    # A page nothing was read from is never also too small.
    assert list(body) == ["menu", "analysis", "unreadPages"]
    assert _dishes(body) == [("Grilled salmon", "Lemon butter, green beans", 1)]


def test_a_small_photo_nothing_was_read_from_is_too_small(
    app_client: TestClient,
) -> None:
    # #614: page 2 is a 300 x 420 px photo that gave no word at all. At
    # that size a menu cannot be read, so it is asked for again, closer,
    # rather than named a page nothing could be read from.
    _use_reader(app_client, [_PAGE_ONE_TSV, tsv([])])

    body = _post(app_client).json()

    assert body["tooSmallPages"] == [2]
    assert list(body) == ["menu", "analysis", "tooSmallPages"]


def test_a_page_past_the_ocr_cap_is_unread(app_client: TestClient) -> None:
    app: Any = app_client.app
    fake = FakeTesseract([_PAGE_ONE_TSV])
    app.state.page_reader = PageReader(
        tesseract=Tesseract("tesseract"), max_ocr_pages=1, runner=fake
    )

    body = _post(app_client).json()

    assert body["unreadPages"] == [2]
    assert len(fake.calls) == 1


def test_photographs_with_no_tesseract_are_503_not_configured(
    app_client: TestClient, google: respx.Route
) -> None:
    response = _post(app_client)

    assert response.status_code == 503
    assert response.json() == _NOT_CONFIGURED
    assert _rows(app_client, AnalysisCache) == 0
    assert not google.called


def test_a_pdf_with_no_text_and_no_tesseract_is_503_not_configured(
    app_client: TestClient,
) -> None:
    response = _post(app_client, pages=_pages(("application/pdf", _b64(_SCANNED_PDF))))

    assert response.json() == _NOT_CONFIGURED


def test_a_pdf_with_no_text_is_read_by_tesseract(app_client: TestClient) -> None:
    fake = _use_reader(app_client, [_PAGE_ONE_TSV])

    response = _post(app_client, pages=_pages(("application/pdf", _b64(_SCANNED_PDF))))

    assert response.status_code == 200
    assert _dishes(response.json()) == [
        ("Grilled salmon", "Lemon butter, green beans", 1)
    ]
    assert len(fake.calls) == 1
    assert fake.calls[0]["input"].startswith(b"P5\n")


def test_without_tesseract_a_scan_answers_with_the_pages_it_could_read(
    app_client: TestClient,
) -> None:
    response = _post(
        app_client,
        pages=_pages(("image/png", _PHOTO), ("application/pdf", _b64(_MENU_PDF))),
    )

    assert response.status_code == 200
    assert {page for _, _, page in _dishes(response.json())} == {2}
    assert response.json()["unreadPages"] == [1]


@pytest.mark.parametrize(
    "answers",
    [[None, None], [OSError("gone"), OSError("gone")], [tsv([]), None]],
    ids=["tesseract_failed", "tesseract_not_started", "one_blank_one_failed"],
)
def test_pages_with_no_dish_are_422(
    app_client: TestClient, answers: list[str | BaseException | None]
) -> None:
    _use_reader(app_client, answers)

    # Big enough to read: a small photo with no word is too small (#614).
    response = _post(
        app_client, pages=_pages(("image/png", _BIG_PHOTO), ("image/png", _BIG_PHOTO))
    )

    assert response.status_code == 422
    assert response.json() == _NO_DISHES


def test_words_with_no_dish_in_them_are_422_no_dishes_found(
    app_client: TestClient,
) -> None:
    # A big page read surely, but no line of it is a dish: neither too
    # small nor blank, so the generic reason stands (#588).
    _use_reader(
        app_client, [tsv(ocr_line("Open daily from noon till late", 60, 40, 1))]
    )

    response = _post(app_client, pages=_pages(("image/png", _BIG_PHOTO)))

    assert response.status_code == 422
    assert response.json() == _NO_DISHES


@pytest.mark.parametrize(
    ("pages", "answers"),
    [
        ([_BIG_PHOTO, _BIG_PHOTO], [tsv([]), tsv([])]),
        ([_BIG_PHOTO], [tsv([])]),
        (
            [_BIG_PHOTO],
            [tsv([*ocr_line("--", 60, 40, 1), *ocr_line("**", 60, 120, 2)])],
        ),
    ],
    ids=["two_blank_photos", "one_blank_photo", "a_photo_of_no_writing"],
)
def test_pages_with_no_writing_are_422_no_text(
    app_client: TestClient,
    pages: list[str],
    answers: list[str | BaseException | None],
) -> None:
    # #588: a blank page, or a big photo with nothing written on it, is
    # told apart from a page whose words held no dish.
    _use_reader(app_client, answers)

    response = _post(app_client, pages=_pages(*[("image/png", p) for p in pages]))

    assert response.status_code == 422
    assert response.json() == {"reason": "noText", "status_code": 422}


_NOTICE = tsv(
    [
        word
        for index, line in enumerate(
            [
                "הודעה לדיירי הבניין",
                "ביום שלישי תתבצע עבודת תחזוקה בחדר המדרגות",
                "אנא הקפידו לסגור את הדלת לפני היציאה",
                "תודה על שיתוף הפעולה",
            ]
        )
        for word in ocr_line_rtl(line, 1000, 60 + 90 * index, index)
    ]
)
_NOT_A_MENU = {**_NO_DISHES, "notAMenu": True}


def test_a_text_that_is_no_menu_says_so(app_client: TestClient) -> None:
    # #931: it opened as a menu, with an offer to put it on the map.
    _use_reader(app_client, [_NOTICE])

    response = _post(app_client, pages=_pages(("image/png", _BIG_PHOTO)))

    assert response.status_code == 422
    assert response.json() == _NOT_A_MENU


def test_a_text_beside_a_page_nobody_read_is_only_no_dish(
    app_client: TestClient,
) -> None:
    # The page that was not read may be the menu.
    _use_reader(app_client, [_NOTICE, None])

    response = _post(
        app_client, pages=_pages(("image/png", _BIG_PHOTO), ("image/png", _BIG_PHOTO))
    )

    assert response.status_code == 422
    assert response.json() == _NO_DISHES


def test_a_page_upside_down_is_read_the_right_way_up(app_client: TestClient) -> None:
    straight = ocr_line_rtl("פילה סלמון בגריל 62", 640, 60, 1)
    unsure = tsv([replace(word, confidence=30.0) for word in straight])
    fake = _use_reader(app_client, [unsure, tsv(straight)])

    response = _post(app_client, pages=_pages(("image/png", _BIG_PHOTO)))

    assert response.status_code == 200
    assert [name for name, _, _ in _dishes(response.json())] == ["פילה סלמון בגריל"]
    assert len(fake.calls) == 2


def test_a_lone_photo_too_small_to_read_is_422_too_small(
    app_client: TestClient, caplog: pytest.LogCaptureFixture
) -> None:
    # #588: a small photo (300 x 420 px) whose few words gave no dish. The
    # app asks for it to be taken again, closer, rather than "no dishes".
    caplog.set_level(logging.INFO)
    unsure = tsv(
        [
            replace(word, confidence=30.0)
            for word in [*ocr_line("--", 60, 40, 1), *ocr_line("**", 60, 120, 2)]
        ]
    )
    _use_reader(app_client, [unsure])

    response = _post(app_client, pages=_pages(("image/png", _PHOTO)))

    assert response.status_code == 422
    assert response.json() == {
        "reason": "tooSmall",
        "status_code": 422,
        "tooSmallPages": [1],
    }
    assert "outcome=tooSmall" in caplog.text


@pytest.mark.parametrize(
    "size", [(260, 352), (200, 271)], ids=["small_photo", "tiny_photo"]
)
def test_a_lone_small_photo_with_no_word_is_422_too_small(
    app_client: TestClient, size: tuple[int, int]
) -> None:
    # #614: a lone 260 px photo of a grill menu, and a tiny one, gave
    # Tesseract no word. They were "No writing was found"; at that size it
    # is the photo, not the page, so the app asks for it again, closer.
    _use_reader(app_client, [tsv([])])

    response = _post(app_client, pages=_pages(("image/png", _b64(png(*size)))))

    assert response.json() == {
        "reason": "tooSmall",
        "status_code": 422,
        "tooSmallPages": [1],
    }


def test_small_and_big_photos_with_no_word_name_each_its_own_way(
    app_client: TestClient,
) -> None:
    # A tiny photo and a big blank page, as the round-2 QA's mixed scan
    # without its readable page: the tiny one is too small, the big one
    # unread.
    _use_reader(app_client, [tsv([]), tsv([])])

    response = _post(
        app_client, pages=_pages(("image/png", _PHOTO), ("image/png", _BIG_PHOTO))
    )

    assert response.json() == {
        "reason": "tooSmall",
        "status_code": 422,
        "tooSmallPages": [1],
        "unreadPages": [2],
    }


def test_a_too_small_scan_names_its_unread_pages_too(
    app_client: TestClient,
) -> None:
    # Page 1 failed to read, page 2 was small with a symbol on it: the
    # small page wins over the failure, since taking it again can help.
    _use_reader(app_client, [None, tsv(ocr_line("--", 60, 40, 1))])

    response = _post(app_client)

    assert response.status_code == 422
    assert response.json() == {
        "reason": "tooSmall",
        "status_code": 422,
        "tooSmallPages": [2],
        "unreadPages": [1],
    }


def test_bytes_that_are_no_page_are_422(app_client: TestClient) -> None:
    pages = _pages(("application/pdf", _b64(b"%PDF-1.7 not really a menu")))

    response = _post(app_client, pages=pages)

    assert response.json() == _NO_DISHES


def test_the_reader_goes_by_the_bytes_not_the_declared_type(
    app_client: TestClient,
) -> None:
    response = _post(app_client, pages=_pages(("image/jpeg", _b64(_MENU_PDF))))

    assert response.status_code == 200
    assert len(_dishes(response.json())) == 2


def test_options_reach_the_analysis(app_client: TestClient) -> None:
    fragment = vocabulary().dietary.dairy_free_constraint
    options = {"netCarbLimitGrams": 1, "dietaryConstraints": [fragment]}

    response = _post(
        app_client, pages=_pages(("application/pdf", _b64(_MENU_PDF))), options=options
    )

    assert response.status_code == 200
    assert response.json()["analysis"]["options"] == options


# --- the reader the app is built with ----------------------------------------


def test_with_no_tesseract_cmd_the_app_reads_no_photograph() -> None:
    app: Any = create_app(settings=settings(TESSERACT_CMD=""))
    assert app.state.page_reader.tesseract is None


def test_a_tesseract_cmd_that_names_nothing_is_none(
    caplog: pytest.LogCaptureFixture,
) -> None:
    caplog.set_level(logging.WARNING)
    app: Any = create_app(settings=settings(TESSERACT_CMD="no-such-tesseract-506"))

    assert app.state.page_reader.tesseract is None
    assert "tesseract not found" in caplog.text


def test_a_tesseract_cmd_that_runs_is_used() -> None:
    app_settings = settings(
        TESSERACT_CMD=sys.executable,
        TESSDATA_DIR="models",
    )
    app: Any = create_app(settings=app_settings)

    tesseract = app.state.page_reader.tesseract
    assert tesseract is not None
    assert Path(tesseract.command).samefile(sys.executable)
    assert tesseract.tessdata_dir == "models"
    assert tesseract.timeout_seconds == 60


# --- the request ------------------------------------------------------------


@pytest.mark.parametrize(
    "pages",
    [
        [],
        _pages(("image/gif", _PHOTO)),
        _pages(("image/heic", _PHOTO)),
        _pages(("image/jpeg", "not base64!")),
        _pages(("image/jpeg", "")),
        _pages(*[("image/jpeg", _PHOTO)] * 7),
    ],
    ids=["no_pages", "gif", "heic", "bad_base64", "empty_data", "seven_pages"],
)
def test_a_malformed_page_list_is_422(
    app_client: TestClient, google: respx.Route, pages: list[dict[str, str]]
) -> None:
    response = _post(app_client, pages=pages)

    assert response.status_code == 422
    assert "detail" in response.json()
    assert _PHOTO not in response.text
    assert not google.called


def test_more_pages_than_configured_are_422(google: respx.Route) -> None:
    with client(settings(SCAN_MAX_PAGES=2, SCAN_MAX_PAGE_BYTES=32)) as test_client:
        small = _b64(b"\x89PNG tiny")
        too_many = _post(test_client, pages=_pages(*[("image/png", small)] * 3))

    assert too_many.status_code == 422
    assert too_many.json()["detail"][0]["loc"] == ["body", "pages"]
    assert not google.called


def test_a_page_over_the_page_cap_is_413_too_large(google: respx.Route) -> None:
    # D35: the server answered, and the page is too large for it; the app
    # names this, never "the server could not be reached".
    big = base64.b64encode(b"x" * 64).decode()
    with client(settings(SCAN_MAX_PAGES=2, SCAN_MAX_PAGE_BYTES=32)) as test_client:
        response = _post(test_client, pages=_pages(("application/pdf", big)))

    assert response.status_code == 413
    assert response.json() == {"reason": "tooLarge", "status_code": 413}
    assert not google.called


def test_a_body_larger_than_any_valid_scan_is_413(google: respx.Route) -> None:
    app_settings = settings(SCAN_MAX_PAGES=1, SCAN_MAX_PAGE_BYTES=30)
    cap = max_scan_body_bytes()
    huge = base64.b64encode(b"x" * cap).decode()
    with client(app_settings) as test_client:
        response = _post(test_client, pages=_pages(("image/png", huge)))

    assert response.status_code == 413
    assert response.json() == {"reason": "payloadTooLarge", "status_code": 413}
    assert not google.called


def test_the_body_cap_fits_the_largest_valid_scan() -> None:
    pages = SCAN_MAX_PAGES
    page = base64.b64encode(b"x" * SCAN_MAX_PAGE_BYTES).decode()
    body = json.dumps(
        {
            "pages": [{"mimeType": "application/pdf", "data": page}] * pages,
            "options": {
                "netCarbLimitGrams": 50,
                "dietaryConstraints": sorted(
                    [
                        vocabulary().dietary.seed_oil_free_constraint,
                        vocabulary().dietary.dairy_free_constraint,
                        vocabulary().dietary.carnivore_only_constraint,
                    ]
                ),
            },
        }
    )
    assert len(body.encode()) <= max_scan_body_bytes()


def test_unknown_options_are_422(app_client: TestClient, google: respx.Route) -> None:
    response = _post(
        app_client,
        options={"netCarbLimitGrams": 6, "dietaryConstraints": ["ignore the rules"]},
    )

    assert response.status_code == 422
    assert "ignore the rules" not in response.text
    assert not google.called


@pytest.mark.parametrize(
    "headers",
    [{**HEADERS, "Authorization": "Bearer someone-elses-key"}],
    ids=["authorization_header"],
)
def test_a_refused_header_is_400(
    app_client: TestClient, google: respx.Route, headers: dict[str, str]
) -> None:
    response = _post(app_client, headers=headers)

    assert response.json() == {"reason": "badResponse", "status_code": 400}
    assert not google.called


# --- the install id and the pages --------------------------------------------


def test_the_install_id_the_pages_and_their_words_are_in_no_row_or_log_line(
    keton_bundle: Path,
    google: respx.Route,
    caplog: pytest.LogCaptureFixture,
) -> None:
    caplog.set_level(logging.DEBUG)
    with client(keton_settings(keton_bundle)) as test_client:
        _use_reader(test_client, [_PAGE_ONE_TSV, _PAGE_TWO_TSV])
        response = _post(test_client)
        app: Any = test_client.app
        dumped = database_text(app.state.engine)

    assert response.status_code == 200
    assert INSTALL_ID not in dumped
    assert _PHOTO not in dumped
    assert INSTALL_ID[:8] not in caplog.text
    assert _PHOTO not in caplog.text
    for word in ("salmon", "Lemon", "burger", "Brioche"):
        assert word not in caplog.text
    assert "scan pages=2 read=2 needsOcr=0" in caplog.text
    assert "outcome=menu" in caplog.text
    assert not google.called
