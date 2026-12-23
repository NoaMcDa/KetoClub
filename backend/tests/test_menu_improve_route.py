"""Tests for the second pass as the routes serve it (D38): the
``improvement`` ticket on ``POST /v1/classify`` and ``POST /v1/text-menu``,
the menu job behind it, and ``GET /v1/scan/improvements/{id}`` answering it.

Keton is the fake runtime of ``test_classify_keton``, put in
``app.state.keton`` once the app has started. Every dish is invented.
"""

import base64
import json
import logging
import time
from collections.abc import Callable, Iterator, Sequence
from contextlib import contextmanager
from typing import Any, cast

import httpx
import pytest
from fastapi.testclient import TestClient

from app.model.runtime_state import ModelReady
from app.services.scan_improve import MenuImprovementQueue
from tests.analysis_support import HEADERS, INSTALL_ID, client, settings
from tests.reading_support import TextLine, text_pdf
from tests.test_classify_keton import FakeRuntime

# These menus are English and their subject is not the menu's language:
# served as if an engine answered English (D40, ``conftest.english_served``).
pytestmark = pytest.mark.usefixtures("english_served")

_STATUS = "/v1/scan/improvements/"
_OPTIONS = {"netCarbLimitGrams": 6, "dietaryConstraints": []}
_NAMES = ("Steak", "Pasta carbonara", "Grilled fish", "Pasta bake")


def _menu(names: tuple[str, ...] = _NAMES) -> dict[str, Any]:
    return {
        "venueRef": {"source": "wolt", "platformId": "venue-9"},
        "currency": "ILS",
        "fetchedAt": "2026-12-08T12:00:00.000Z",
        "categories": [
            {
                "id": "c1",
                "name": "Mains",
                "dishes": [
                    {"id": f"d{i}", "name": name, "price": 50, "options": []}
                    for i, name in enumerate(names)
                ],
            }
        ],
    }


@contextmanager
def _app(runtime: FakeRuntime, **overrides: object) -> Iterator[TestClient]:
    """The app with Keton on over ``runtime`` and a cap of two dishes."""
    fields: dict[str, object] = {"CLASSIFIER_ENGINE": "keton", "KETON_MAX_DISHES": 2}
    fields.update(overrides)
    with client(settings(**fields)) as test_client:
        state = test_client.app.state  # type: ignore[attr-defined]
        state.keton = ModelReady(cast(Any, runtime))
        yield test_client


def _classify(test_client: TestClient, menu: dict[str, Any]) -> httpx.Response:
    return test_client.post(
        "/v1/classify",
        content=json.dumps({"menu": menu, "options": _OPTIONS}).encode(),
        headers={"Content-Type": "application/json", **HEADERS},
    )


def _until(check: Callable[[], bool], timeout: float = 10.0) -> None:
    deadline = time.monotonic() + timeout
    while not check():
        assert time.monotonic() < deadline, "timed out"
        time.sleep(0.02)


def _status(test_client: TestClient, job_id: str) -> dict[str, Any]:
    response = test_client.get(_STATUS + job_id, headers=HEADERS)
    assert response.status_code == 200
    body: dict[str, Any] = response.json()
    return body


def _judged(analysis: dict[str, Any]) -> list[str]:
    return [d["dishId"] for d in analysis["dishes"] if d.get("confidence") is not None]


def test_an_answer_past_the_cap_carries_a_ticket_and_the_job_judges_the_rest() -> None:
    with _app(FakeRuntime()) as test_client:
        first = _classify(test_client, _menu())
        assert first.status_code == 200
        body = first.json()
        ticket = body["improvement"]
        assert set(ticket) == {"id", "state", "kind"}
        assert (ticket["state"], ticket["kind"]) == ("queued", "dishes")
        assert _judged(body["analysis"]) == ["d0", "d1"]

        _until(lambda: _status(test_client, ticket["id"])["state"] == "done")
        done = _status(test_client, ticket["id"])

        again = _classify(test_client, _menu())

    assert done["keptFirst"] is False
    assert (done["pagesDone"], done["pagesTotal"]) == (0, 0)
    assert done["result"]["menu"]["venueRef"] == _menu()["venueRef"]
    assert _judged(done["result"]["analysis"]) == ["d0", "d1", "d2", "d3"]
    # The analysis cache holds the whole menu: the next open is complete.
    assert again.headers["X-KetoClub-Cache"] == "hit"
    assert "improvement" not in again.json()
    assert again.json()["analysis"]["dishes"] == done["result"]["analysis"]["dishes"]


def test_a_menu_under_the_cap_carries_no_ticket() -> None:
    with _app(FakeRuntime()) as test_client:
        response = _classify(test_client, _menu(_NAMES[:2]))

    assert response.status_code == 200
    assert "improvement" not in response.json()


def test_off_answers_as_before_with_no_ticket() -> None:
    with _app(FakeRuntime(), KETON_BACKGROUND_TAIL=False) as test_client:
        queue: MenuImprovementQueue = test_client.app.state.menu_improvements  # type: ignore[attr-defined]
        response = _classify(test_client, _menu())

    assert not queue.enabled
    assert response.status_code == 200
    assert set(response.json()) == {"analysis"}
    assert _judged(response.json()["analysis"]) == ["d0", "d1"]


def test_keton_off_queues_nothing() -> None:
    with client(settings()) as test_client:
        queue: MenuImprovementQueue = test_client.app.state.menu_improvements  # type: ignore[attr-defined]
        response = _classify(test_client, _menu())

    assert not queue.enabled
    assert "improvement" not in response.json()


def test_the_same_menu_opened_while_it_is_judged_is_one_job() -> None:
    # Each inference takes a moment, so the job is still running when the
    # menu is opened again (an analysis-cache hit still holding the tail).
    with _app(FakeRuntime(delay=0.4)) as test_client:
        first = _classify(test_client, _menu()).json()["improvement"]["id"]
        second = _classify(test_client, _menu()).json()["improvement"]["id"]
        _until(lambda: _status(test_client, first)["state"] == "done")

    assert first == second


_COPIES = ["Steak", "Grilled fish", "Pasta bake", "Fish of the day"]
_BILINGUAL: dict[str, Any] = {
    "venueRef": {"source": "wolt", "platformId": "venue-725"},
    "currency": "ILS",
    "fetchedAt": "2026-12-08T12:00:00.000Z",
    "categories": [
        {
            "id": "he",
            "name": "עיקריות",
            "dishes": [
                {"id": f"h{i}", "name": name, "price": 50, "options": []}
                for i, name in enumerate(["סטייק", "דג על הגריל", "פסטה בתנור"])
            ],
        },
        {
            "id": "en",
            "name": "Mains",
            "dishes": [
                {"id": f"e{i}", "name": name, "price": 50, "options": []}
                for i, name in enumerate(_COPIES)
            ],
        },
    ],
}
"""A menu printed in Hebrew and then in English (#725): three Hebrew
dishes, one past the cap of two, and four English ones withheld."""


def test_a_bilingual_menus_job_keeps_its_english_copies_unclassified() -> None:
    with _app(FakeRuntime()) as test_client:
        first = _classify(test_client, _BILINGUAL).json()
        ticket = first["improvement"]
        _until(lambda: _status(test_client, ticket["id"])["state"] == "done")
        done = _status(test_client, ticket["id"])
        again = _classify(test_client, _BILINGUAL)

    assert _judged(first["analysis"]) == ["h0", "h1"]
    assert first["analysis"]["unclassified"] == _COPIES
    # The job answers the menu as the app showed it, copies still listed.
    menu = done["result"]["menu"]
    assert [c["id"] for c in menu["categories"]] == ["he", "en"]
    assert _judged(done["result"]["analysis"]) == ["h0", "h1", "h2"]
    assert done["result"]["analysis"]["unclassified"] == _COPIES
    # The cache holds the Hebrew part judged whole; the copies added once.
    assert again.headers["X-KetoClub-Cache"] == "hit"
    cached = again.json()["analysis"]
    assert cached["dishes"] == done["result"]["analysis"]["dishes"]
    assert cached["unclassified"] == _COPIES


class _TailFails(FakeRuntime):
    """Answers the request's own pass and fails the background one: it
    fails on any text naming a dish past the cap of two. Setting an error
    after the request raced the job, which could finish first."""

    def infer(self, texts: Sequence[str]) -> dict[str, Any]:
        if any(tail in text for text in texts for tail in _NAMES[2:]):
            raise RuntimeError("boom")
        return super().infer(texts)


def test_a_failed_job_keeps_the_rules_verdicts() -> None:
    runtime = _TailFails()
    with _app(runtime) as test_client:
        ticket = _classify(test_client, _menu()).json()["improvement"]
        # The second pass judges nothing: every tail call fails.
        _until(lambda: _status(test_client, ticket["id"])["state"] == "done")
        done = _status(test_client, ticket["id"])

    assert done["keptFirst"] is True
    assert "result" not in done


def test_the_text_menu_route_carries_the_ticket_too() -> None:
    with _app(FakeRuntime()) as test_client:
        response = test_client.post(
            "/v1/text-menu",
            json={"text": "\n".join(_NAMES), "options": _OPTIONS},
            headers=HEADERS,
        )

    assert response.status_code == 200
    assert response.json()["improvement"]["kind"] == "dishes"


_LETTERS = "אבגדהוזחטיכלמנסעפצקרשת"


def _hebrew_lines(count: int) -> list[str]:
    """``count`` invented Hebrew dish names, each its own (a two-letter tag,
    never a digit a price could be read from); every third a pasta and
    every eleventh a napkin, which the fake runtime calls not a dish."""

    def tag(i: int) -> str:
        return _LETTERS[i // len(_LETTERS)] + _LETTERS[i % len(_LETTERS)]

    def base(i: int) -> str:
        if i % 11 == 5:
            return "מפית"
        return "פסטה ברוטב" if i % 3 == 0 else "סטייק על הגריל"

    return [f"{base(i)} {tag(i)}" for i in range(count)]


def _dishes_of(menu: dict[str, Any]) -> list[dict[str, Any]]:
    return [dish for category in menu["categories"] for dish in category["dishes"]]


def test_a_long_hebrew_paste_keeps_its_first_hundred_and_judges_each_tail_dish() -> (
    None
):
    # Issue #578, end to end: 150 pasted Hebrew dishes, the server's real cap
    # of 100. After the job, dishes 1-100 keep the first answer's verdicts
    # exactly, and each tail verdict is on its own dish id.
    with _app(FakeRuntime(), KETON_MAX_DISHES=100) as test_client:
        first = test_client.post(
            "/v1/text-menu",
            json={"text": "\n".join(_hebrew_lines(150)), "options": _OPTIONS},
            headers=HEADERS,
        )
        assert first.status_code == 200
        body = first.json()
        job_id = body["improvement"]["id"]
        _until(lambda: _status(test_client, job_id)["state"] == "done")
        done = _status(test_client, job_id)

    dishes = _dishes_of(body["menu"])
    assert len(dishes) == 150
    assert _dishes_of(done["result"]["menu"]) == dishes
    before = {dish["dishId"]: dish for dish in body["analysis"]["dishes"]}
    after = {dish["dishId"]: dish for dish in done["result"]["analysis"]["dishes"]}
    head = [dish["id"] for dish in dishes[:100]]
    assert {i: after.get(i) for i in head} == {i: before.get(i) for i in head}
    for dish in dishes[100:]:
        judged = after.get(dish["id"])
        if "מפית" in dish["name"]:
            assert judged is None
            continue
        assert judged is not None
        wanted = "nonKeto" if "פסטה" in dish["name"] else "modifiable"
        assert (judged["name"], judged["verdict"]) == (dish["name"], wanted)
        assert judged.get("confidence") is not None
        assert before[dish["id"]].get("confidence") is None  # the rules' first


def test_a_scan_past_the_cap_carries_the_ticket() -> None:
    dishes = (
        ("Grilled salmon", "Lemon butter, green beans"),
        ("Smash burger", "Brioche bun, fries"),
        ("Green salad", "Olive oil, feta"),
    )
    lines = [
        line
        for i, (name, description) in enumerate(dishes)
        for line in (
            TextLine(name, 72, 100 + 80 * i, bold=True),
            TextLine(description, 72, 116 + 80 * i),
        )
    ]
    page = base64.b64encode(text_pdf([lines])).decode("ascii")
    with _app(FakeRuntime()) as test_client:
        response = test_client.post(
            "/v1/scan",
            json={
                "pages": [{"mimeType": "application/pdf", "data": page}],
                "options": _OPTIONS,
            },
            headers=HEADERS,
        )
        assert response.status_code == 200
        body = response.json()
        assert sum(len(c["dishes"]) for c in body["menu"]["categories"]) == 3, body
        job_id = body["improvement"]["id"]
        _until(lambda: _status(test_client, job_id)["state"] == "done")
        done = _status(test_client, job_id)

    assert body["improvement"]["kind"] == "dishes"
    assert len(_judged(done["result"]["analysis"])) == 3


# --- the status route ---------------------------------------------------------------


def test_an_unknown_id_is_404() -> None:
    with client(settings()) as test_client:
        response = test_client.get(_STATUS + "not-a-job", headers=HEADERS)
    assert response.status_code == 404
    assert response.json() == {"reason": "notFound", "status_code": 404}


def test_a_missing_install_id_is_400() -> None:
    with client(settings()) as test_client:
        response = test_client.get(_STATUS + "not-a-job")
    assert response.status_code == 400
    assert response.json() == {"reason": "badResponse", "status_code": 400}


def test_a_poll_every_twenty_seconds_is_never_refused() -> None:
    # The default allows 30 a minute; the app polls 3 a minute.
    with client(settings()) as test_client:
        codes = {
            test_client.get(_STATUS + "not-a-job", headers=HEADERS).status_code
            for _ in range(15)
        }
    assert codes == {404}


def test_past_the_minute_bucket_a_poll_is_429() -> None:
    limited = settings(SCAN_IMPROVE_STATUS_RATE_LIMIT_PER_MINUTE=2)
    with client(limited) as test_client:
        answers = [
            test_client.get(_STATUS + "not-a-job", headers=HEADERS) for _ in range(3)
        ]
    assert [answer.status_code for answer in answers] == [404, 404, 429]
    assert answers[-1].json() == {"reason": "rateLimited", "status_code": 429}


# --- what is kept --------------------------------------------------------------------


def test_no_install_id_reaches_the_job_or_the_logs(
    caplog: pytest.LogCaptureFixture,
) -> None:
    caplog.set_level(logging.DEBUG)
    with _app(FakeRuntime(delay=0.3)) as test_client:
        queue: MenuImprovementQueue = test_client.app.state.menu_improvements  # type: ignore[attr-defined]
        ticket = _classify(test_client, _menu()).json()["improvement"]
        held = repr(queue._jobs)
        _until(lambda: _status(test_client, ticket["id"])["state"] == "done")
        kept = repr(queue._jobs)

    for stored in (held, kept):
        assert INSTALL_ID not in stored
        assert INSTALL_ID[:8] not in stored
    # The server's own lines (the test client logs the URLs it asks for).
    server = "\n".join(
        record.getMessage()
        for record in caplog.records
        if record.name.startswith("ketoclub")
    )
    assert INSTALL_ID[:8] not in server
    assert ticket["id"] not in server
    assert "menu improvement queued dishes=2" in server
    assert "menu improvement done dishes=2 keptFirst=False" in server
    assert "Pasta" not in server
