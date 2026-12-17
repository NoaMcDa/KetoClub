"""A menu in a language no engine answers yet, on every route (D40, #579).

Today that is English, and since #632 any language but Hebrew (422
``otherLanguage``): ``/v1/classify``, ``/v1/text-menu`` and
``/v1/scan`` answer 422 ``unsupportedLanguage`` with nothing spent, cached
or stored; ``/v1/website-menu`` answers the menu with no analysis and stores
nothing; ``POST /v1/menus`` refuses it. A Hebrew menu that names some dishes
in English is served as before. Every menu here is invented, and no test
uses the ``english_served`` fixture: these pin the decision itself.
"""

import base64
import json
from collections.abc import Iterator
from pathlib import Path
from typing import Any

import httpx
import pytest
import respx
from fastapi.testclient import TestClient
from sqlalchemy import func, select
from sqlalchemy.orm import Session

from app.keto.models import AnalysisOptionsSnapshot, Menu
from app.main import create_app
from app.models import AnalysisCache, StoredMenu
from app.reading.reader import PageReader
from app.reading.words import PageWords, Word
from app.services.scan import in_other_script
from app.services.scan_improve import ImproveProgress
from tests.analysis_support import HEADERS, client, keton_settings
from tests.reading_support import FakeTesseract, TextLine, text_pdf
from tests.server_engine import sign_in

_OPTIONS = {"netCarbLimitGrams": 6, "dietaryConstraints": []}
_UNSUPPORTED = {"reason": "unsupportedLanguage", "status_code": 422}
_OTHER = {"reason": "otherLanguage", "status_code": 422}
_SITE = "https://cafe-noir.example"
_PUBLIC = "93.184.216.34"

_ENGLISH_PDF = text_pdf(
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

_CYRILLIC = "АБВГДЕЖЗИЙКЛМНОПРСТУФХЦЧШЩЪЫЬЭЮЯабвгдежзийклмнопрстуфхцчшщъыьэюя"
_ARABIC_LETTERS = "ابتثجحخدذرزسشصضطظعغفقكلمنهوية"

_RUSSIAN_PDF = text_pdf(
    [
        [
            TextLine("Горячее", 72, 60, size=18, bold=True),
            TextLine("Лосось на гриле", 72, 100, bold=True),
            TextLine("68", 480, 100),
            TextLine("Сливочное масло, зелёная фасоль", 72, 116),
            TextLine("Стейк рибай", 72, 150, bold=True),
            TextLine("112", 480, 150),
        ]
    ],
    alphabet=_CYRILLIC + "ё",
)
"""A Russian menu with a text layer: the structurer reads none of its
words (R5 T5)."""

_ARABIC_PDF = text_pdf(
    [
        [
            TextLine("سلمون مشوي", 72, 100, bold=True),
            TextLine("68", 480, 100),
            TextLine("سلطة يونانية مع جبنة", 72, 150, bold=True),
            TextLine("42", 480, 150),
        ]
    ],
    alphabet=_ARABIC_LETTERS,
)


def _menu(*names: str, source: str = "wolt") -> dict[str, Any]:
    """A one-category menu, one dish per name, as the app's ``toJson``."""
    return {
        "venueRef": {"source": source, "platformId": "language-venue"},
        "currency": "ILS",
        "fetchedAt": "2026-12-08T10:00:00.000Z",
        "categories": [
            {
                "id": "c1",
                "name": "Mains",
                "dishes": [
                    {"id": f"d{i}", "name": name, "price": 40, "options": []}
                    for i, name in enumerate(names)
                ],
            }
        ],
    }


_ENGLISH = _menu("Grilled salmon", "Caesar salad", "Ribeye steak")
_HEBREW_WITH_ENGLISH_NAMES = _menu("סלמון על הגריל", "Caesar salad", "שניצל")
_RUSSIAN = _menu("Греческий салат", "Лосось на гриле", "Шницель")
_ARABIC = _menu("سلطة يونانية", "سلمون مشوي", "شنيتسل")
_HEBREW_WITH_RUSSIAN_NAMES = _menu("סלמון על הגריל", "Шницель", "שניצל")


def _rows(test_client: TestClient, table: type[StoredMenu | AnalysisCache]) -> int:
    app: Any = test_client.app
    with Session(app.state.engine) as session:
        return int(session.scalar(select(func.count()).select_from(table)) or 0)


@pytest.fixture
def keton_client(keton_bundle: Path) -> Iterator[TestClient]:
    """Keton on for every source a route can name, with a roomy bucket."""
    app_settings = keton_settings(keton_bundle, KETON_SOURCES="wolt,scan,website")
    with client(app_settings) as test_client:
        yield test_client


# --- /v1/classify ---------------------------------------------------------


def _classify(test_client: TestClient, menu: dict[str, Any]) -> httpx.Response:
    return test_client.post(
        "/v1/classify",
        content=json.dumps({"menu": menu, "options": _OPTIONS}).encode(),
        headers={"Content-Type": "application/json", **HEADERS},
    )


def test_classify_refuses_an_english_menu_with_nothing_spent(
    keton_client: TestClient,
) -> None:
    response = _classify(keton_client, _ENGLISH)

    assert response.status_code == 422
    assert response.json() == _UNSUPPORTED
    assert _rows(keton_client, AnalysisCache) == 0


@pytest.mark.parametrize("menu", [_RUSSIAN, _ARABIC], ids=["russian", "arabic"])
def test_classify_refuses_a_menu_in_another_language_without_naming_english(
    keton_client: TestClient, menu: dict[str, Any]
) -> None:
    """#632: whatever its script, a menu with (almost) no Hebrew is unserved."""
    response = _classify(keton_client, menu)

    assert response.status_code == 422
    assert response.json() == _OTHER
    assert _rows(keton_client, AnalysisCache) == 0


def test_classify_serves_a_hebrew_menu_with_a_russian_name(
    keton_client: TestClient,
) -> None:
    response = _classify(keton_client, _HEBREW_WITH_RUSSIAN_NAMES)

    assert response.status_code == 200


def test_classify_serves_a_hebrew_menu_with_english_names(
    keton_client: TestClient,
) -> None:
    response = _classify(keton_client, _HEBREW_WITH_ENGLISH_NAMES)

    assert response.status_code == 200
    assert response.json()["analysis"]["engine"]["kind"] == "model"


# --- /v1/text-menu --------------------------------------------------------


def _paste(test_client: TestClient, text: str) -> httpx.Response:
    return test_client.post(
        "/v1/text-menu", json={"text": text, "options": _OPTIONS}, headers=HEADERS
    )


def test_text_menu_refuses_pasted_english(keton_client: TestClient) -> None:
    response = _paste(keton_client, "Grilled salmon 68\nCaesar salad 39\nRibeye 112")

    assert response.status_code == 422
    assert response.json() == _UNSUPPORTED
    assert _rows(keton_client, AnalysisCache) == 0


def test_text_menu_refuses_pasted_russian(keton_client: TestClient) -> None:
    response = _paste(
        keton_client, "Греческий салат 42\nЛосось на гриле 78\nШницель 60"
    )

    assert response.status_code == 422
    assert response.json() == _OTHER
    assert _rows(keton_client, AnalysisCache) == 0


def test_text_menu_serves_pasted_hebrew_with_an_english_name(
    keton_client: TestClient,
) -> None:
    response = _paste(keton_client, "סלמון על הגריל 68\nCaesar salad 39\nשניצל 52")

    assert response.status_code == 200
    assert response.json()["analysis"] is not None


# --- /v1/scan -------------------------------------------------------------


def _scan(test_client: TestClient, pdf: bytes) -> httpx.Response:
    app: Any = test_client.app
    app.state.page_reader = PageReader(tesseract=None, runner=FakeTesseract([]))
    page = {"mimeType": "application/pdf", "data": base64.b64encode(pdf).decode()}
    return test_client.post(
        "/v1/scan", json={"pages": [page], "options": _OPTIONS}, headers=HEADERS
    )


def test_scan_refuses_english_pages_with_nothing_spent_or_queued(
    keton_client: TestClient,
) -> None:
    response = _scan(keton_client, _ENGLISH_PDF)

    assert response.status_code == 422
    assert response.json() == _UNSUPPORTED
    assert _rows(keton_client, AnalysisCache) == 0
    assert _rows(keton_client, StoredMenu) == 0


@pytest.mark.parametrize("pdf", [_RUSSIAN_PDF, _ARABIC_PDF], ids=["russian", "arabic"])
def test_scan_names_a_pdf_in_another_script_other_language(
    keton_client: TestClient, pdf: bytes
) -> None:
    # R5 T5: its words are no Hebrew or Latin dish, so it used to be 422
    # noDishesFound, and the app blamed the photographs.
    response = _scan(keton_client, pdf)

    assert response.status_code == 422
    assert response.json() == _OTHER
    assert _rows(keton_client, AnalysisCache) == 0


def _page(*texts: str) -> PageWords:
    words = tuple(
        Word(text, 10.0, 20.0 * row, 90.0, 20.0 * row + 12, 12.0)
        for row, text in enumerate(texts)
    )
    return PageWords(page=1, width=600, height=800, words=words, styled=True)


@pytest.mark.parametrize(
    ("texts", "other"),
    [
        (("Лосось", "на", "гриле", "68"), True),
        (("سلمون", "مشوي", "سلطة"), True),
        (("Борщ", "45"), False),  # too few letters to name a language
        (("סלמון על הגריל", "Шницель"), False),  # mostly Hebrew
        (("Grilled salmon", "Шницель"), False),
        ((), False),
    ],
)
def test_pages_are_in_another_script_when_most_letters_are(
    texts: tuple[str, ...], other: bool
) -> None:
    assert in_other_script([_page(*texts)]) is other


def test_a_better_reading_in_english_is_no_better(keton_client: TestClient) -> None:
    """The scan improver's classifier answers nothing for it, so the first
    reading stands (#568)."""
    app: Any = keton_client.app
    answer = app.state.background_classifier.classify(
        Menu.model_validate(_ENGLISH),
        AnalysisOptionsSnapshot.model_validate(_OPTIONS),
        ImproveProgress(),
    )

    assert answer is None
    assert _rows(keton_client, AnalysisCache) == 0


# --- /v1/website-menu -----------------------------------------------------


@pytest.fixture
def web() -> Iterator[respx.MockRouter]:
    with respx.mock(assert_all_called=False) as router:
        router.get(f"{_SITE}/robots.txt").respond(404)
        yield router


def test_website_menu_answers_an_english_menu_unanalysed_and_unstored(
    keton_bundle: Path, web: respx.MockRouter
) -> None:
    web.get(f"{_SITE}/menu.pdf").mock(
        return_value=httpx.Response(
            200, content=_ENGLISH_PDF, headers={"content-type": "application/pdf"}
        )
    )
    app = create_app(
        settings=keton_settings(keton_bundle, KETON_SOURCES="wolt,website")
    )

    async def resolve(host: str) -> list[str]:
        return [_PUBLIC]

    app.state.resolve_host = resolve
    app.state.website_clock = lambda: 1000.0
    with TestClient(app) as test_client:
        response = test_client.post(
            "/v1/website-menu",
            json={"url": f"{_SITE}/menu.pdf", "options": _OPTIONS},
            headers=HEADERS,
        )
        stored = _rows(test_client, StoredMenu)
        cached = _rows(test_client, AnalysisCache)

    assert response.status_code == 200
    body = response.json()
    assert body["analysis"] is None
    names = [d["name"] for c in body["menu"]["categories"] for d in c["dishes"]]
    assert "Grilled salmon" in names
    assert response.headers["X-KetoClub-Cache"] == "bypass"
    assert stored == 0
    assert cached == 0


def test_website_menu_names_a_russian_pdf_other_language(
    keton_bundle: Path, web: respx.MockRouter
) -> None:
    web.get(f"{_SITE}/menu.pdf").mock(
        return_value=httpx.Response(
            200, content=_RUSSIAN_PDF, headers={"content-type": "application/pdf"}
        )
    )
    app = create_app(
        settings=keton_settings(keton_bundle, KETON_SOURCES="wolt,website")
    )

    async def resolve(host: str) -> list[str]:
        return [_PUBLIC]

    app.state.resolve_host = resolve
    app.state.website_clock = lambda: 1000.0
    with TestClient(app) as test_client:
        response = test_client.post(
            "/v1/website-menu",
            json={"url": f"{_SITE}/menu.pdf", "options": _OPTIONS},
            headers=HEADERS,
        )

    assert response.status_code == 422
    assert response.json() == _OTHER


# --- POST /v1/menus -------------------------------------------------------


def _store(test_client: TestClient, menu: dict[str, Any]) -> httpx.Response:
    platform_id = "https://bistro.example/menu"
    return test_client.post(
        "/v1/menus",
        json={
            "source": "website",
            "platform_id": platform_id,
            "venue_name": None,
            "city": None,
            # The menu is this venue's, as the app sends it (#688).
            "menu": {
                **menu,
                "venueRef": {"source": "website", "platformId": platform_id},
            },
            "analysis": None,
        },
        headers={**HEADERS, **sign_in(test_client)},
    )


def test_the_store_refuses_an_english_menu(keton_client: TestClient) -> None:
    response = _store(keton_client, _menu("Grilled salmon", "Caesar salad"))

    assert response.status_code == 422
    assert response.json() == _UNSUPPORTED
    assert _rows(keton_client, StoredMenu) == 0


def test_the_store_refuses_a_russian_menu(keton_client: TestClient) -> None:
    response = _store(keton_client, _RUSSIAN)

    assert response.status_code == 422
    assert response.json() == _OTHER
    assert _rows(keton_client, StoredMenu) == 0


def test_the_store_keeps_a_hebrew_menu_with_english_names(
    keton_client: TestClient,
) -> None:
    response = _store(keton_client, _HEBREW_WITH_ENGLISH_NAMES)

    assert response.status_code == 201
    assert _rows(keton_client, StoredMenu) == 1


# --- a menu printed in Hebrew and then in English (#725) ------------------

_BILINGUAL_COPIES = ["Grilled salmon", "Schnitzel", "Greek salad", "Fish of the day"]
_BILINGUAL: dict[str, Any] = {
    "venueRef": {"source": "wolt", "platformId": "bilingual-venue"},
    "currency": "ILS",
    "fetchedAt": "2026-12-08T10:00:00.000Z",
    "categories": [
        {
            "id": "he",
            "name": "עיקריות",
            "dishes": [
                {"id": f"h{i}", "name": name, "price": 40, "options": []}
                for i, name in enumerate(["סלמון על הגריל", "שניצל", "סלט יווני"])
            ],
        },
        {
            "id": "en",
            "name": "Mains",
            "dishes": [
                {"id": f"e{i}", "name": name, "price": 40, "options": []}
                for i, name in enumerate(_BILINGUAL_COPIES)
            ],
        },
    ],
}
"""Three Hebrew dishes, then their English copies and one English special:
43% Hebrew, so Hebrew by its Hebrew part (#725)."""


def test_classify_judges_only_the_hebrew_part_of_a_bilingual_menu(
    keton_client: TestClient,
) -> None:
    first = _classify(keton_client, _BILINGUAL)
    again = _classify(keton_client, _BILINGUAL)

    assert first.status_code == 200
    analysis = first.json()["analysis"]
    assert analysis["engine"]["kind"] == "model"
    # Keton saw the Hebrew dishes only (the stand-in bundle places some);
    # the English ones follow whatever it left unclassified.
    judged = [dish["dishId"] for dish in analysis["dishes"]]
    assert judged
    assert set(judged) <= {"h0", "h1", "h2"}
    unclassified = analysis["unclassified"]
    assert unclassified[-len(_BILINGUAL_COPIES) :] == _BILINGUAL_COPIES
    assert set(unclassified[: -len(_BILINGUAL_COPIES)]) <= {
        "סלמון על הגריל",
        "שניצל",
        "סלט יווני",
    }
    # The cache holds the Hebrew part's analysis: the copies are added once.
    assert again.headers["X-KetoClub-Cache"] == "hit"
    assert again.json()["analysis"] == analysis


def test_text_menu_serves_a_pasted_bilingual_menu(keton_client: TestClient) -> None:
    text = "\n".join(["סלמון על הגריל", "שניצל", "סלט יווני", *_BILINGUAL_COPIES])

    response = _paste(keton_client, text)

    assert response.status_code == 200
    analysis = response.json()["analysis"]
    hebrew = {"סלמון על הגריל", "שניצל", "סלט יווני"}
    assert {dish["name"] for dish in analysis["dishes"]} <= hebrew
    assert analysis["unclassified"][-len(_BILINGUAL_COPIES) :] == _BILINGUAL_COPIES


def test_the_store_keeps_a_bilingual_menu(keton_client: TestClient) -> None:
    response = _store(keton_client, _BILINGUAL)

    assert response.status_code == 201
