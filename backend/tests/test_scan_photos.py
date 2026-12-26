"""``POST /v1/scan`` with its photographs copied by a paid model (#850, D107),
over a stand-in for the model and one for Tesseract. No real key, no real
request, and every dish is invented."""

import asyncio
import base64
import json
import logging
import time
from collections.abc import Callable, Iterator
from typing import Any

import httpx
import pytest
import respx
from fastapi.testclient import TestClient

from app.config import Settings
from app.facts_model.photos import photo_prompt
from app.keto.models import Menu
from app.keto.normaliser import normalise
from app.reading.budget import ReadBudget
from app.reading.reader import PageReader
from app.reading.tesseract import Tesseract
from app.services import photo_copy, scan
from app.services.photo_copy import ready_to_send
from tests.analysis_support import (
    HEADERS,
    INSTALL_ID,
    client,
    database_text,
    settings,
)
from tests.fact_bakeoff_support import ENV, gemini_reply
from tests.facts_support import dish, facts_settings, menu
from tests.reading_support import (
    FakeTesseract,
    exif_segment,
    half_dark_jpeg,
    ocr_line_rtl,
    png,
    tsv,
)
from tests.test_facts_google_cloud import METADATA, MODEL_URL, NAME, PROJECT, TOKEN
from tests.test_facts_route import post as post_facts
from tests.test_facts_route import spend
from tests.test_scan_route import (
    _MENU_PDF,
    _NOT_A_MENU,
    _NOTICE,
    _SCANNED_PDF,
    _b64,
    _pages,
)

PROVIDER = "Google"
"""The company whose model copies photographs, which a request must name."""

URL = MODEL_URL
KEY = TOKEN
PHOTO = _pages(("image/png", _b64(png(700, 900))))
OTHER = _pages(("image/png", _b64(png(700, 900, value=250))))
DISHES = [
    ("שניצל עוף", "פירה ולימון"),
    ("סלט ירקות", "עגבניות ומלפפונים"),
    ("פילה סלמון", "שעועית ירוקה"),
    ("אנטריקוט בגריל", "חמאת עשבים"),
    ("מרק עדשים", "כמון וכוסברה"),
    ("קבב טלה", "טחינה ובצל"),
    ("חציל קלוי", "יוגורט ושום"),
    ("כרובית אפויה", "שמן זית"),
    ("המבורגר ביתי", "לחמנייה וחסה"),
]


def tesseract_page(count: int = len(DISHES)) -> str:
    """Tesseract's reading of the first ``count`` dishes, each with a price."""
    words = []
    for index, (name, description) in enumerate(DISHES[:count]):
        top = 60 + 90 * index
        words += ocr_line_rtl(name, 640, top, 3 * index + 1)
        words += ocr_line_rtl("62", 100, top, 3 * index + 2)
        words += ocr_line_rtl(description, 640, top + 40, 3 * index + 3, height=22)
    return tsv(words)


def hard_page(count: int = len(DISHES)) -> str:
    """The same reading, but Tesseract was sure of half of the words only: a
    page it struggled with, which may go to the model."""
    header, *rows = tesseract_page(count).splitlines()
    for index in range(1, len(rows), 2):
        cells = rows[index].split("\t")
        cells[10] = "40"
        rows[index] = "\t".join(cells)
    return "\n".join([header, *rows]) + "\n"


def row(name: str, description: str = "", **changes: Any) -> dict[str, Any]:
    return {
        "page": 1,
        "category": "עיקריות",
        "name": name,
        "description": description,
        "options": [],
        "price": "62",
        "unclear": False,
        **changes,
    }


COPY = [row(name, description) for name, description in DISHES]


def copied(*rows: dict[str, Any], missed: int = 0) -> str:
    return json.dumps({"dishes": list(rows), "missed": missed}, ensure_ascii=False)


def answered(text: str, tokens: tuple[int, int] = (2300, 2000), **more: Any) -> Any:
    return httpx.Response(200, json=gemini_reply(text, *tokens, thoughts=0, **more))


def photo_settings(**overrides: object) -> Settings:
    """Photographs only, with no model named for the dishes."""
    alone = {"FACTS_ENGINE": "photos", "FACTS_MODEL": ""}
    return facts_settings(**{**alone, **overrides})


def both_settings(**overrides: object) -> Settings:
    """Photographs and dish facts, each from its own company's model."""
    return facts_settings(**{"FACTS_ENGINE": "model+photos", **overrides})


@pytest.fixture(autouse=True)
def keys(monkeypatch: pytest.MonkeyPatch) -> None:
    for name, value in ENV.items():
        monkeypatch.setenv(name, value)


@pytest.fixture
def upstream() -> Iterator[respx.MockRouter]:
    """The model, asked through the server's own project: no key anywhere."""
    with respx.mock(assert_all_called=False) as router:
        router.get(f"{METADATA}/project/project-id").respond(text=PROJECT)
        router.get(url__startswith=f"{METADATA}/instance").respond(
            json={"access_token": TOKEN}
        )
        yield router


def read_by(test_client: TestClient, *answers: str | None) -> FakeTesseract:
    """Give the app a Tesseract that answers ``answers``, or none at all."""
    fake = FakeTesseract(list(answers))
    app: Any = test_client.app
    app.state.page_reader = PageReader(
        tesseract=Tesseract("tesseract") if answers else None, runner=fake
    )
    return fake


def post(
    test_client: TestClient,
    pages: list[dict[str, str]] = PHOTO,
    provider: str | None = PROVIDER,
) -> httpx.Response:
    body: dict[str, Any] = {
        "pages": pages,
        "options": {"netCarbLimitGrams": 6, "dietaryConstraints": []},
    }
    if provider is not None:
        body["provider"] = provider
    return test_client.post("/v1/scan", json=body, headers=HEADERS)


def names(response: httpx.Response) -> list[str]:
    assert response.status_code == 200, response.text
    return [d.name for d in Menu.model_validate(response.json()["menu"]).all_dishes()]


NAMES = [name for name, _ in DISHES]


# --- off -----------------------------------------------------------------------------


@pytest.mark.parametrize(
    "off", [settings, facts_settings], ids=["nothing on", "dishes only"]
)
@pytest.mark.parametrize("provider", [None, PROVIDER])
def test_off_no_photo_leaves_and_the_answer_is_the_same(
    upstream: respx.MockRouter, off: Callable[[], Settings], provider: str | None
) -> None:
    """The default, and with a model that reads dishes only: whatever an app
    says, the answer is what a server without this feature gives."""
    with client(off()) as test_client:
        app: Any = test_client.app
        assert app.state.photo_copier is None
        read_by(test_client, tesseract_page(), tesseract_page())
        plain = post(test_client, provider=None)
        response = post(test_client, provider=provider)

    assert not upstream.calls
    assert names(response) == NAMES
    first, second = plain.json(), response.json()
    for body in (first, second):
        del body["menu"]["fetchedAt"], body["analysis"]["analysedAt"]
    assert first == second


def test_photos_are_off_by_default() -> None:
    assert not Settings.model_fields["FACTS_ENGINE"].is_required()
    assert Settings.model_fields["FACTS_ENGINE"].default == "off"
    assert not settings().photos_go_to_a_model


# --- on ------------------------------------------------------------------------------


@pytest.mark.parametrize("on", [photo_settings, both_settings])
def test_the_dishes_are_the_models_and_the_rules_judge_them(
    upstream: respx.MockRouter, on: Callable[[], Settings]
) -> None:
    route = upstream.post(URL).mock(return_value=answered(copied(*COPY)))
    with client(on()) as test_client:
        read_by(test_client, hard_page(count=9))
        response = post(test_client)
        billed, held, requests = spend(test_client)

    body = response.json()
    assert names(response) == NAMES
    menu = Menu.model_validate(body["menu"])
    assert [category.name for category in menu.categories] == ["עיקריות"]
    assert [d.description for d in menu.all_dishes()] == [text for _, text in DISHES]
    assert {(d.page, d.price) for d in menu.all_dishes()} == {(1, 0.0)}
    assert body["analysis"]["engine"]["kind"] == "rules"
    assert not {"doubtfulPages", "unreadPages", "tooSmallPages"} & set(body)
    assert route.call_count == 1
    # 2,300 tokens in at $0.25 a million and 2,000 out at $1.50.
    assert (billed, held, requests) == (3575, 0, 1)
    # Every dish says to check it on the menu, and keeps its verdict.
    assert all(d.copied and not d.unsure for d in menu.all_dishes())
    assert "orderAsIs" in {d["verdict"] for d in body["analysis"]["dishes"]}


def test_each_photo_is_one_request_with_the_measured_words_and_nothing_else(
    upstream: respx.MockRouter,
) -> None:
    route = upstream.post(URL).mock(return_value=answered(copied(*COPY)))
    turned = half_dark_jpeg(900, 700, exif_segment(6, b"32.0853N"))
    pages = [*PHOTO, *_pages(("image/jpeg", _b64(turned)))]
    with client(photo_settings()) as test_client:
        read_by(test_client, hard_page(), hard_page())
        response = post(test_client, pages)

    assert names(response) == NAMES
    assert route.call_count == 2
    kinds = []
    for call in route.calls:
        body = json.loads(call.request.content)
        assert set(body) == {"systemInstruction", "contents", "generationConfig"}
        assert body["systemInstruction"]["parts"] == [{"text": photo_prompt()}]
        picture, ask = body["contents"][0]["parts"]
        assert ask["text"] == "Copy the dishes from these 1 photographs."
        kinds.append(picture["inlineData"]["mimeType"])
        sent = call.request.content.decode()
        assert INSTALL_ID not in sent and "32.0853N" not in sent
    assert kinds == ["image/png", "image/png"]


def test_a_photo_upside_down_is_sent_the_right_way_up(
    upstream: respx.MockRouter,
) -> None:
    """Whether it is hard is judged once it is turned, and so it is sent (D111)."""
    route = upstream.post(URL).mock(return_value=answered(copied(*COPY)))
    photo = half_dark_jpeg(900, 1200)
    with client(photo_settings()) as test_client:
        read_by(test_client, *_upside_down(tesseract_page(count=3)))
        post(test_client, _pages(("image/jpeg", _b64(photo))))
        assert route.call_count == 1
        read_by(test_client, *_upside_down(tesseract_page()))
        well_read = post(test_client, _pages(("image/jpeg", _b64(photo))))

    assert names(well_read) == NAMES
    assert route.call_count == 1  # Read well once it was turned: it never left.
    parts = json.loads(route.calls[0].request.content)["contents"][0]["parts"]
    sent = base64.b64decode(parts[0]["inlineData"]["data"])
    assert sent == ready_to_send(photo, ReadBudget(), 2)[1]  # type: ignore[index]


def _upside_down(page: str) -> tuple[str, str]:
    """What Tesseract reads on ``page`` upside down, and then once it is turned."""
    return page.replace("\t95.0\t", "\t30.0\t"), page


def test_a_text_that_is_no_menu_is_not_sent(upstream: respx.MockRouter) -> None:
    route = upstream.post(URL).mock(return_value=answered(copied(*COPY)))
    with client(photo_settings()) as test_client:
        read_by(test_client, _NOTICE)
        response = post(test_client)

    assert response.json() == _NOT_A_MENU
    assert route.call_count == 0


def test_choices_printed_with_a_dish_are_judged_with_it(
    upstream: respx.MockRouter,
) -> None:
    """As in a pasted menu: a bread to choose is a bread the rules see."""
    rows = [*COPY[:8], row("אנטריקוט", "בגריל", options=["פירה", "אורז"])]
    upstream.post(URL).mock(return_value=answered(copied(*rows)))
    with client(photo_settings()) as test_client:
        read_by(test_client, hard_page())
        response = post(test_client)
    last = Menu.model_validate(response.json()["menu"]).all_dishes()[-1]
    assert (last.name, last.description) == ("אנטריקוט", "בגריל, פירה, אורז")


# --- what never goes to the model ----------------------------------------------------


@pytest.mark.parametrize("provider", [None, "", "Another Company"])
def test_an_app_that_does_not_name_the_company_sends_it_nothing(
    upstream: respx.MockRouter, provider: str | None
) -> None:
    with client(photo_settings()) as test_client:
        read_by(test_client, hard_page())
        assert names(post(test_client, provider=provider)) == NAMES
    assert not upstream.calls


@pytest.mark.usefixtures("english_served")
def test_a_pdf_never_goes_to_the_model(upstream: respx.MockRouter) -> None:
    """One with text, and one that is only a picture."""
    with client(photo_settings()) as test_client:
        read_by(test_client, hard_page())
        written = post(test_client, _pages(("application/pdf", _b64(_MENU_PDF))))
        scanned = post(test_client, _pages(("application/pdf", _b64(_SCANNED_PDF))))
    assert names(written) == ["Grilled salmon", "Ribeye steak"]
    assert names(scanned) == NAMES
    assert not upstream.calls


def test_a_small_photo_never_goes_to_the_model(upstream: respx.MockRouter) -> None:
    small = _pages(("image/png", _b64(png(500, 900))))
    with client(photo_settings()) as test_client:
        read_by(test_client, hard_page())
        assert names(post(test_client, small)) == NAMES
    assert not upstream.calls


def test_a_page_that_was_read_well_never_leaves_the_server(
    upstream: respx.MockRouter,
) -> None:
    """Of two pages, only the one Tesseract struggled with is sent."""
    route = upstream.post(URL).mock(return_value=answered(copied(row("קפה הפוך"))))
    with client(photo_settings()) as test_client:
        read_by(test_client, tesseract_page())
        assert names(post(test_client)) == NAMES
        assert not route.called
        assert spend(test_client) == (0, 0, 0)

        read_by(test_client, tesseract_page(), hard_page(count=3))
        both = post(test_client, [*PHOTO, *OTHER])
    assert route.call_count == 1
    assert names(both) == [*NAMES, "קפה הפוך"]
    sent = json.loads(route.calls[0].request.content)
    picture = sent["contents"][0]["parts"][0]["inlineData"]
    assert picture["data"] == OTHER[0]["data"]


# --- Tesseract answers when the model does not ---------------------------------------


FAILURES: dict[str, Callable[[], Any]] = {
    "refused": lambda: answered("I can't help with that.", finish="SAFETY"),
    "refused with dishes": lambda: answered(copied(*COPY[:2]), finish="SAFETY"),
    "cut off": lambda: answered(copied(*COPY[:2]), finish="MAX_TOKENS"),
    "nonsense": lambda: answered("Here are the dishes: many."),
    "no dishes": lambda: answered(copied()),
    "no text": lambda: httpx.Response(200, json={"candidates": []}),
    "busy": lambda: httpx.Response(503, json={"error": {"message": "overloaded"}}),
    "limited": lambda: httpx.Response(429, headers={"retry-after": "60"}),
    "broken": lambda: httpx.Response(500, text="oops"),
    "not allowed": lambda: httpx.Response(401, json={"error": {"message": KEY}}),
}


@pytest.mark.parametrize("kind", FAILURES)
def test_tesseract_answers_when_the_model_does_not(
    upstream: respx.MockRouter, kind: str
) -> None:
    route = upstream.post(URL).mock(return_value=FAILURES[kind]())
    with client(photo_settings()) as test_client:
        read_by(test_client, hard_page(), hard_page())
        response = post(test_client)
        plain = post(test_client, provider=None)
    assert names(response) == names(plain) == NAMES
    assert set(response.json()) == set(plain.json())
    assert route.call_count == 1  # Never asked twice.


@pytest.mark.parametrize("error", [httpx.ReadTimeout, httpx.ConnectError])
def test_tesseract_answers_when_the_network_fails(
    upstream: respx.MockRouter, error: type[httpx.TransportError]
) -> None:
    upstream.post(URL).mock(side_effect=error("lost"))
    with client(photo_settings()) as test_client:
        read_by(test_client, hard_page())
        assert names(post(test_client)) == NAMES


def test_tesseract_answers_outside_the_project(upstream: respx.MockRouter) -> None:
    """A computer that is no Google Cloud instance has no identity to ask with."""
    upstream.get(f"{METADATA}/project/project-id").mock(
        side_effect=httpx.ConnectError("no such host")
    )
    route = upstream.post(URL)
    with client(photo_settings()) as test_client:
        read_by(test_client, hard_page())
        assert names(post(test_client)) == NAMES
        assert spend(test_client)[:2] == (0, 0)  # Nothing billed or held.
    assert not route.called


def test_tesseract_answers_when_the_money_is_used_up(
    upstream: respx.MockRouter,
) -> None:
    """The month's money is the dish facts' own: one photograph fits, and the
    second would pass it."""
    route = upstream.post(URL).mock(
        return_value=answered(copied(*COPY), tokens=(4000, 8000))
    )
    budget = photo_settings(FACTS_MONTHLY_BUDGET_USD=0.02)
    with client(budget) as test_client:
        read_by(test_client, hard_page(count=9), hard_page(count=3))
        assert names(post(test_client)) == NAMES
        assert names(post(test_client, OTHER)) == NAMES[:3]
        billed, held, requests = spend(test_client)
    assert route.call_count == 1
    assert (billed, held, requests) == (13000, 0, 1)


def test_photos_stop_before_the_dishes(upstream: respx.MockRouter) -> None:
    """While the same money pays for dish facts, photographs leave half of it."""
    route = upstream.post(URL).mock(
        return_value=answered(copied(*COPY), tokens=(4000, 8000))
    )
    budget = both_settings(FACTS_MONTHLY_BUDGET_USD=0.04)
    with client(budget) as test_client:
        read_by(test_client, hard_page(), hard_page(count=3))
        assert names(post(test_client)) == NAMES
        assert names(post(test_client, OTHER)) == NAMES[:3]  # Tesseract's own.
        assert route.call_count == 1
        app: Any = test_client.app
        left = asyncio.run(app.state.facts_spend.hold(0.02))
    assert left is not None  # What a menu's dishes may still use.


def test_the_cost_is_held_before_the_photo_is_sent(upstream: respx.MockRouter) -> None:
    held: list[tuple[int, int, int]] = []
    with client(photo_settings()) as test_client:

        def look(_request: httpx.Request) -> httpx.Response:
            held.append(spend(test_client))
            return answered(copied(*COPY))

        upstream.post(URL).mock(side_effect=look)
        read_by(test_client, hard_page())
        post(test_client)
        app: Any = test_client.app
        most = app.state.photo_copier.most_usd

    assert held == [(0, pytest.approx(most * 1e6, abs=1), 1)]


def test_a_request_that_may_have_been_billed_keeps_its_hold(
    upstream: respx.MockRouter,
) -> None:
    upstream.post(URL).mock(side_effect=httpx.ReadTimeout("late"))
    with client(photo_settings()) as test_client:
        read_by(test_client, hard_page())
        post(test_client)
        billed, held, _ = spend(test_client)
    assert billed == 0
    assert held > 13000


def test_a_slow_model_gets_only_its_part_of_the_scans_time(
    upstream: respx.MockRouter, monkeypatch: pytest.MonkeyPatch
) -> None:
    assert photo_copy.PHOTO_SECONDS <= 0.6 * scan.SCAN_DEADLINE_SECONDS
    asked: list[float] = []

    async def never(request: httpx.Request) -> httpx.Response:
        asked.append(request.extensions["timeout"]["read"])
        await asyncio.sleep(30)
        raise AssertionError("not waited for")

    monkeypatch.setattr(photo_copy, "PHOTO_SECONDS", 0.6)
    monkeypatch.setattr(photo_copy, "MIN_REQUEST_SECONDS", 0.1)
    monkeypatch.setattr("app.services.paid_model.MIN_REQUEST_SECONDS", 0.1)
    upstream.post(URL).mock(side_effect=never)
    with client(photo_settings()) as test_client:
        read_by(test_client, hard_page())
        started = time.monotonic()
        assert names(post(test_client)) == NAMES
        assert time.monotonic() - started < 5
    assert len(asked) == 1


def test_an_error_nobody_foresaw_never_fails_a_scan(
    upstream: respx.MockRouter, caplog: pytest.LogCaptureFixture
) -> None:
    class Broken:
        def named_by(self, _company: str | None) -> bool:
            return True

        async def copy(self, *_: Any) -> Any:
            raise RuntimeError("שניצל")

    with client(photo_settings()) as test_client:
        app: Any = test_client.app
        app.state.photo_copier = Broken()
        read_by(test_client, hard_page())
        assert names(post(test_client)) == NAMES
    assert "RuntimeError" in caplog.text and "שניצל" not in caplog.text


def test_the_model_answers_on_a_server_with_no_tesseract(
    upstream: respx.MockRouter,
) -> None:
    """Nothing checks the copy then, and the answer says to look at the menu."""
    upstream.post(URL).mock(return_value=answered(copied(*COPY)))
    with client(photo_settings()) as test_client:
        read_by(test_client)
        response = post(test_client)
        without = post(test_client, provider=None)
    assert names(response) == NAMES
    assert response.json()["doubtfulPages"] == [1]
    assert "unreadPages" not in response.json()
    assert without.json()["reason"] == "notConfigured"


# --- a dish that is not on the page --------------------------------------------------


def by_name(response: httpx.Response) -> dict[str, tuple[bool, str | None]]:
    """Each dish: whether it is marked unsure, and its verdict (``None``: not
    read)."""
    body = response.json()
    verdicts = {d["dishId"]: d["verdict"] for d in body["analysis"]["dishes"]}
    return {
        d.name: (d.unsure, verdicts.get(d.id))
        for d in Menu.model_validate(body["menu"]).all_dishes()
    }


GREEN = row("פילה דניס", "בגריל עם סלט ירוק")


def test_a_dish_that_was_not_found_is_shown_unsure_and_never_green(
    upstream: respx.MockRouter,
) -> None:
    """It may be a real dish Tesseract missed, or one the model made up."""
    rows = [*COPY, GREEN, row("פסטה קרבונרה", "שמנת")]
    upstream.post(URL).mock(return_value=answered(copied(*rows)))
    with client(photo_settings()) as test_client:
        read_by(test_client, hard_page())
        response = post(test_client)
    dishes = by_name(response)
    assert dishes["פילה דניס"] == (True, None)
    assert response.json()["analysis"]["unclassified"] == ["פילה דניס"]
    assert dishes["פסטה קרבונרה"] == (True, "nonKeto")  # A skip stays a skip.
    assert not any(dishes[name][0] for name in NAMES)


def test_a_dish_the_model_doubts_is_unsure_and_never_green(
    upstream: respx.MockRouter,
) -> None:
    salmon = row("פילה סלמון", "שעועית ירוקה")
    with client(photo_settings()) as test_client:
        seen = []
        for doubt in (False, True):
            rows = [*COPY[:2], {**salmon, "unclear": doubt}, *COPY[3:]]
            upstream.post(URL).mock(return_value=answered(copied(*rows)))
            read_by(test_client, hard_page())
            seen.append(by_name(post(test_client))["פילה סלמון"])
    assert seen == [(False, "orderAsIs"), (True, None)]


def test_the_mark_holds_when_the_same_menu_is_judged_again(
    upstream: respx.MockRouter,
) -> None:
    upstream.post(URL).mock(return_value=answered(copied(*COPY, GREEN)))
    with client(photo_settings()) as test_client:
        read_by(test_client, hard_page())
        read = post(test_client).json()["menu"]
        options = {"netCarbLimitGrams": 6, "dietaryConstraints": []}
        again = test_client.post(
            "/v1/classify", json={"menu": read, "options": options}
        )
    assert again.status_code == 200, again.text
    analysis = again.json()["analysis"] if "analysis" in again.json() else again.json()
    assert analysis["unclassified"] == ["פילה דניס"]


@pytest.mark.parametrize(
    "text",
    [
        copied(*COPY, missed=1),
        copied(*COPY, row("פסטה", page=2)),
        copied(*COPY[:6]),
    ],
    ids=["missed", "a page that is not there", "fewer than Tesseract found"],
)
def test_a_page_that_may_miss_a_dish_is_doubtful(
    upstream: respx.MockRouter, text: str
) -> None:
    upstream.post(URL).mock(return_value=answered(text))
    with client(photo_settings()) as test_client:
        read_by(test_client, hard_page())
        response = post(test_client)
    assert names(response) == NAMES[: len(names(response))]
    assert response.json()["doubtfulPages"] == [1]


# --- what is kept and logged ---------------------------------------------------------


def test_no_picture_word_or_reply_is_logged_or_kept(
    upstream: respx.MockRouter, caplog: pytest.LogCaptureFixture
) -> None:
    upstream.post(URL).mock(
        side_effect=[
            answered(copied(*COPY)),
            answered("Sorry: שניצל"),
            httpx.Response(400, json={"error": {"message": "bad: שניצל " + KEY}}),
        ]
    )
    with caplog.at_level(logging.DEBUG), client(photo_settings()) as test_client:
        read_by(test_client, *[hard_page()] * 3)
        for _ in range(3):
            assert post(test_client).status_code == 200
        app: Any = test_client.app
        kept = database_text(app.state.engine)

    said = caplog.text
    assert "photos pages=1 copied=1" in said
    words = {word for text in DISHES for word in " ".join(text).split()}
    for word in words | {normalise(word) for word in words}:
        assert word not in said and word not in kept
    assert KEY not in said + kept
    assert INSTALL_ID not in said + kept
    assert PHOTO[0]["data"][:60] not in said + kept
    assert "Copy the dishes" not in said + kept


# --- the settings --------------------------------------------------------------------


def test_only_the_dishes_need_a_model_named() -> None:
    assert photo_settings().photos_go_to_a_model
    with pytest.raises(ValueError, match="needs FACTS_MODEL"):
        both_settings(FACTS_MODEL="")


def test_photos_alone_read_no_dish_facts(upstream: respx.MockRouter) -> None:
    with client(photo_settings()) as test_client:
        refused = post_facts(test_client, menu(dish("a", "סטייק")))
    assert refused.json()["reason"] == "notConfigured"
    assert not upstream.calls


def test_the_operator_sees_both_models_when_both_are_on() -> None:
    token = "t" * 40
    with client(both_settings(ADMIN_TOKEN=token)) as test_client:
        body = test_client.get(
            "/v1/admin/metrics", headers={"Authorization": f"Bearer {token}"}
        ).json()
    assert body["facts"]["model"] == f"claude-haiku-5-5 + {NAME}"


def test_the_operator_sees_what_photos_cost(upstream: respx.MockRouter) -> None:
    upstream.post(URL).mock(return_value=answered(copied(*COPY)))
    token = "t" * 40
    with client(photo_settings(ADMIN_TOKEN=token)) as test_client:
        read_by(test_client, hard_page())
        post(test_client)
        body = test_client.get(
            "/v1/admin/metrics", headers={"Authorization": f"Bearer {token}"}
        ).json()
    facts = body["facts"]
    assert (facts["engine"], facts["model"]) == ("photos", NAME)
    assert (facts["billed_usd"], facts["requests"]) == (0.003575, 1)
