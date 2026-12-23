"""The rule engine as a request's answer (#761): off the event loop, in
parts no reader of the answer can see, on a bucket of its own, and for
menus of a bounded length."""

import asyncio
import json
import threading
import time
from pathlib import Path
from typing import Any

import httpx
import pytest
import respx

from app.keto.models import AnalysisOptionsSnapshot, Menu, to_json
from app.main import create_app
from app.model.runtime_state import NO_BUNDLE
from app.routers import menus
from app.services import classify
from app.services.classify import ClassifyContext, menu_parts, rules_answer
from app.services.rate_limit import RateLimiter
from app.services.store_analysis import own_analysis
from tests.analysis_support import HEADERS, client, golden, settings
from tests.test_website_menu_route import _SITE
from tests.test_website_menu_route import _client as website_client

_OPTIONS = {"netCarbLimitGrams": 6, "dietaryConstraints": []}


def _menu(count: int) -> dict[str, Any]:
    return {
        "venueRef": {"source": "scan", "platformId": "scan/1"},
        "currency": "ILS",
        "fetchedAt": "2026-12-01T12:00:00.000Z",
        "categories": [
            {
                "id": "c",
                "name": "עיקריות",
                "dishes": [
                    {
                        "id": f"d{i}",
                        "name": f"סטייק עם צ'יפס {i}",
                        "price": 50,
                        "options": [],
                    }
                    for i in range(count)
                ],
            }
        ],
    }


def _body(count: int) -> bytes:
    return json.dumps({"menu": _menu(count), "options": _OPTIONS}).encode()


def _context(**fields: Any) -> ClassifyContext:
    values: dict[str, Any] = {
        "settings": settings(),
        "analysis_cache": None,
        "install_id": "a" * 32,
        "keton": NO_BUNDLE,
        "keton_limiter": RateLimiter(per_minute=1, per_day=1),
        "keton_slots": asyncio.Semaphore(1),
    }
    return ClassifyContext(**(values | fields))


@pytest.mark.parametrize("size", [1, 3, 40])
def test_a_menu_judged_in_parts_is_the_golden_analysis(
    size: int, monkeypatch: pytest.MonkeyPatch
) -> None:
    monkeypatch.setattr(classify, "RULES_PART_DISHES", size)
    for entry in golden("heuristic.json"):
        menu = Menu.model_validate(entry["menu"])
        if not menu.all_dishes():
            continue
        options = AnalysisOptionsSnapshot.model_validate(entry["options"])
        # The server stamps its schema version, as it always did.
        expected = entry["analysis"] | {"schemaVersion": 1}
        answer = asyncio.run(
            rules_answer(
                menu,
                options,
                "notConfigured",
                _context(),
                now=classify.datetime.fromisoformat(expected["analysedAt"]),
            )
        )
        assert to_json(answer.analysis) == expected, entry["name"]
        parts = list(menu_parts(menu, size))
        assert all(len(part.all_dishes()) <= size for part in parts)


def test_the_event_loop_is_free_while_the_rule_engine_works(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    """The rules, and the reading of the menu's language, in other threads."""
    threads: set[int] = set()
    for name in ("classify_heuristic", "served_part", "menu_language"):
        real = getattr(classify, name)

        def slow(*args: Any, _real: Any = real, **kwargs: Any) -> Any:
            threads.add(threading.get_ident())
            time.sleep(0.05)
            return _real(*args, **kwargs)

        monkeypatch.setattr(classify, name, slow)

    async def run() -> httpx.Response:
        threads.clear()
        app = create_app(settings=settings())
        transport = httpx.ASGITransport(app)
        async with (
            app.router.lifespan_context(app),
            httpx.AsyncClient(transport=transport, base_url="http://testserver") as c,
        ):
            headers = {**HEADERS, "content-type": "application/json"}
            response = await c.post("/v1/classify", content=_body(200), headers=headers)
        assert threading.get_ident() not in threads
        return response

    response = asyncio.run(run())

    assert response.status_code == 200
    assert len(response.json()["analysis"]["dishes"]) == 200
    assert threads


def test_an_uploads_language_is_read_off_the_event_loop(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    real = menus.menu_language
    threads: list[int] = []

    def seen(menu: Menu) -> Any:
        threads.append(threading.get_ident())
        return real(menu)

    monkeypatch.setattr(menus, "menu_language", seen)
    menu = Menu.model_validate(json.loads(_body(3))["menu"])

    assert asyncio.run(menus._unserved_language(menu)) is None
    assert threads and threading.get_ident() not in threads


def test_a_long_menu_lets_a_short_one_in(monkeypatch: pytest.MonkeyPatch) -> None:
    real = classify.classify_heuristic
    order: list[int] = []

    def noted(menu: Menu, *args: Any, **kwargs: Any) -> Any:
        time.sleep(0.01)
        order.append(len(menu.all_dishes()))
        return real(menu, *args, **kwargs)

    monkeypatch.setattr(classify, "classify_heuristic", noted)
    options = AnalysisOptionsSnapshot.model_validate(_OPTIONS)

    async def run() -> None:
        context = _context()
        now = classify.datetime.now(classify.UTC)
        menus = [Menu.model_validate(_menu(count)) for count in (400, 3)]
        await asyncio.gather(
            *(
                rules_answer(menu, options, "notConfigured", context, now=now)
                for menu in menus
            )
        )

    asyncio.run(run())

    assert len(order) == 11
    assert order.index(3) <= 1


def test_a_rules_answer_spends_its_bucket() -> None:
    with client(settings(RULES_RATE_LIMIT_PER_MINUTE=2)) as test_client:
        headers = {**HEADERS, "Content-Type": "application/json"}
        answers = [
            test_client.post("/v1/classify", content=_body(1), headers=headers)
            for _ in range(3)
        ]
        other = test_client.post(
            "/v1/classify",
            content=_body(1),
            headers={**headers, "X-KetoClub-Install-Id": "b" * 32},
        )

    assert [answer.status_code for answer in answers] == [200, 200, 429]
    assert answers[2].json() == {"reason": "rateLimited", "status_code": 429}
    assert other.status_code == 200


def test_a_keton_answer_spends_no_rules_bucket(keton_bundle: Path) -> None:
    app_settings = settings(
        CLASSIFIER_ENGINE="keton",
        MODEL_BUNDLE_PATH=str(keton_bundle),
        RULES_RATE_LIMIT_PER_MINUTE=1,
    )
    with client(app_settings) as test_client:
        headers = {**HEADERS, "Content-Type": "application/json"}
        for count in (1, 2, 3):
            answer = test_client.post(
                "/v1/classify", content=_body(count), headers=headers
            )
            assert answer.json()["analysis"]["engine"]["kind"] == "model"


def test_a_menu_with_too_many_dishes_is_too_large() -> None:
    with client(settings(CLASSIFY_MAX_DISHES=5)) as test_client:
        headers = {**HEADERS, "Content-Type": "application/json"}
        within = test_client.post("/v1/classify", content=_body(5), headers=headers)
        over = test_client.post("/v1/classify", content=_body(6), headers=headers)

    assert within.status_code == 200
    assert over.status_code == 413
    assert over.json() == {"reason": "tooLarge", "status_code": 413}


def test_a_website_menu_past_the_bucket_goes_back_unanalysed() -> None:
    page = "<html><body><h2>עיקריות</h2><p>סטייק אנטריקוט 120</p>" + (
        "<p>סלט חסה עם גבינה 58</p><p>דג בתנור 96</p></body></html>"
    )
    with (
        respx.mock(assert_all_called=False) as router,
        website_client(settings(RULES_RATE_LIMIT_PER_MINUTE=1)) as test_client,
    ):
        router.get(f"{_SITE}/robots.txt").respond(404)
        router.get(url__startswith=_SITE).respond(
            200, html=page, headers={"content-type": "text/html; charset=utf-8"}
        )
        body = {"url": _SITE, "options": _OPTIONS}
        first, second = (
            test_client.post("/v1/website-menu", json=body, headers=HEADERS)
            for _ in range(2)
        )

    assert first.json()["analysis"]["engine"]["kind"] == "rules"
    assert second.status_code == 200
    assert second.json()["analysis"] is None
    assert second.json()["menu"]["categories"] == first.json()["menu"]["categories"]


def test_an_upload_past_the_bucket_is_kept_with_no_analysis() -> None:
    """``own_analysis`` keeps no rules answer, so none can refuse it."""
    from app.model.runtime_state import ModelReady
    from tests.test_classify_keton import FakeRuntime

    class Nothing:
        async def read(self, *_: Any) -> None:
            return None

    empty = RateLimiter(per_minute=0, per_day=0)
    context = _context(
        settings=settings(CLASSIFIER_ENGINE="keton"),
        analysis_cache=Nothing(),
        keton=ModelReady(FakeRuntime()),  # type: ignore[arg-type]
        keton_limiter=empty,
        rules_limiter=empty,
    )

    assert asyncio.run(own_analysis(Menu.model_validate(_menu(1)), context)) is None
