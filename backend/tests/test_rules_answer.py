"""The rule engine as a request's answer (#761): off the event loop, in
parts no reader of the answer can see, and for
menus of a bounded length."""

import asyncio
import json
import threading
import time
from typing import Any

import httpx
import pytest

from app.keto.models import AnalysisOptionsSnapshot, Menu, to_json
from app.main import create_app
from app.model.runtime_state import NO_BUNDLE
from app.routers import menus
from app.services import classify
from app.services.classify import ClassifyContext, menu_parts, rules_answer
from tests.analysis_support import HEADERS, client, golden, settings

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
        "keton": NO_BUNDLE,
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


def test_a_menu_with_too_many_dishes_is_too_large() -> None:
    with client(settings(CLASSIFY_MAX_DISHES=5)) as test_client:
        headers = {**HEADERS, "Content-Type": "application/json"}
        within = test_client.post("/v1/classify", content=_body(5), headers=headers)
        over = test_client.post("/v1/classify", content=_body(6), headers=headers)

    assert within.status_code == 200
    assert over.status_code == 413
    assert over.json() == {"reason": "tooLarge", "status_code": 413}
