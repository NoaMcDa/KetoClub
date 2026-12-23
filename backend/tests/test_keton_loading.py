"""The server while Keton's bundle is still loading (D88, #848).

``app.main._load_keton`` is held at a gate, so each test decides when the
load ends. The bundle is the stand-in of ``tests/keton_bundle.py``.
"""

import asyncio
import logging
import threading
import time
from collections.abc import Iterator
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
from typing import Any

import httpx
import pytest
from fastapi.testclient import TestClient
from sqlalchemy import func, select
from sqlalchemy.orm import Session

import app.main
from app.config import Settings
from app.keto.models import Menu, ModelEngine
from app.model.runtime_state import (
    ModelLoading,
    ModelNotConfigured,
    ModelReady,
    ModelState,
    settled,
)
from app.models import AnalysisCache
from app.services.classify import ClassifyContext
from app.services.store_analysis import own_analysis
from tests.analysis_support import HEADERS, client, keton_settings
from tests.keton_bundle import build_bundle, seal_bundle

# The menus are English and their subject is not the menu's language (D40).
pytestmark = pytest.mark.usefixtures("english_served")

_KETON = {"kind": "model", "model": "keton", "version": "0.4"}
_WAIT = "/v1/health?wait_for_model=true"


class _Gate:
    """Holds each load until :meth:`open`, and counts them."""

    def __init__(self) -> None:
        self.loads = 0
        self._open = threading.Event()

    def open(self) -> None:
        self._open.set()

    def wait(self) -> None:
        self.loads += 1
        assert self._open.wait(30), "the test never opened the gate"


@pytest.fixture
def gate(monkeypatch: pytest.MonkeyPatch) -> Iterator[_Gate]:
    held = _Gate()
    real = app.main._load_keton

    def load(settings: Settings) -> ModelReady | ModelNotConfigured:
        held.wait()
        return real(settings)

    monkeypatch.setattr(app.main, "_load_keton", load)
    yield held


def _menu(name: str = "Grilled steak", source: str = "website") -> dict[str, Any]:
    return {
        "venueRef": {"source": source, "platformId": "loading-venue"},
        "currency": "ILS",
        "fetchedAt": "2026-01-01T00:00:00.000Z",
        "categories": [
            {
                "id": "cat-1",
                "name": "Mains",
                "dishes": [{"id": "d1", "name": name, "price": 10, "options": []}],
            }
        ],
    }


def _post(test_client: TestClient, menu: dict[str, Any]) -> httpx.Response:
    body = {
        "menu": menu,
        "options": {"netCarbLimitGrams": 6, "dietaryConstraints": []},
    }
    response: httpx.Response = test_client.post(
        "/v1/classify", json=body, headers=HEADERS
    )
    return response


def _state(test_client: TestClient) -> Any:
    return test_client.app.state  # type: ignore[attr-defined]


def _cached_rows(test_client: TestClient) -> int:
    with Session(_state(test_client).engine) as session:
        return session.scalar(select(func.count()).select_from(AnalysisCache)) or 0


def _fallbacks(test_client: TestClient) -> dict[str, int]:
    found = _state(test_client).metrics.snapshot()["keton"]["fallbacks"]
    return {cause: count for cause, count in found.items() if count}


def test_the_light_routes_answer_while_the_bundle_loads(
    keton_bundle: Path, gate: _Gate
) -> None:
    with client(keton_settings(keton_bundle)) as test_client:
        # The gate is shut: only a server that does not wait gets this far.
        tile = test_client.get("/v1/map/tiles/sv8wr", headers=HEADERS)
        config = test_client.get("/v1/map/config")
        health = test_client.get("/v1/health").json()
        gate.open()
        after = test_client.get(_WAIT).json()

    assert tile.status_code == 200
    assert tile.json()["pins"] == []
    assert config.status_code == 200
    assert (health["status"], health["model_loading"]) == ("ok", True)
    assert (health["model_configured"], health["model_version"]) == (False, None)
    assert after["model_loading"] is False
    assert (after["model_configured"], after["model_version"]) == (True, "0.4")


def test_two_menus_wait_for_one_load_and_keton_answers_both(
    keton_bundle: Path, gate: _Gate
) -> None:
    with client(keton_settings(keton_bundle)) as test_client:
        with ThreadPoolExecutor(2) as pool:
            answers = [
                pool.submit(_post, test_client, _menu(name))
                for name in ("Grilled steak", "Fish soup")
            ]
            time.sleep(0.2)
            assert not any(answer.done() for answer in answers)
            # The map is not behind them.
            assert test_client.get("/v1/map/tiles/sv8wr").status_code == 200
            gate.open()
            responses = [answer.result(30) for answer in answers]
        rows = _cached_rows(test_client)
        fallbacks = _fallbacks(test_client)

    for response in responses:
        assert response.status_code == 200
        assert response.json()["analysis"]["engine"] == _KETON
        assert response.headers["X-KetoClub-Cache"] == "miss"
    assert gate.loads == 1
    assert rows == 2
    assert fallbacks == {}


def test_a_load_past_the_deadline_is_the_rules_and_is_not_kept(
    keton_bundle: Path, gate: _Gate
) -> None:
    settings = keton_settings(keton_bundle, KETON_DEADLINE_SECONDS=0.1)
    with client(settings) as test_client:
        late = _post(test_client, _menu())
        rows = _cached_rows(test_client)
        fallbacks = _fallbacks(test_client)
        gate.open()
        test_client.get(_WAIT)
        then = _post(test_client, _menu())

    assert late.status_code == 200
    assert late.json()["analysis"]["engine"] == {"kind": "rules", "reason": "timeout"}
    assert late.headers["X-KetoClub-Cache"] == "bypass"
    assert rows == 0
    assert fallbacks == {"load_timeout": 1}
    # The same menu, once the bundle is there, is Keton's own fresh answer.
    assert then.json()["analysis"]["engine"] == _KETON
    assert then.headers["X-KetoClub-Cache"] == "miss"


def test_a_menu_keton_does_not_read_never_waits_for_the_load(
    keton_bundle: Path, gate: _Gate
) -> None:
    settings = keton_settings(keton_bundle, KETON_SOURCES=frozenset({"website"}))
    with client(settings) as test_client:
        response = _post(test_client, _menu(source="scan"))
        still_loading = _state(test_client).keton.status
        gate.open()

    assert response.json()["analysis"]["engine"] == {
        "kind": "rules",
        "reason": "notConfigured",
    }
    assert still_loading == "loading"


def test_a_bundle_that_fails_its_pin_under_a_waiting_menu_is_the_rules(
    keton_bundle: Path, gate: _Gate, caplog: pytest.LogCaptureFixture
) -> None:
    settings = keton_settings(
        keton_bundle, MODEL_BUNDLE_SHA256="0" * 64, MODEL_BUNDLE_VERSION="0.4"
    )
    with caplog.at_level(logging.WARNING, logger="ketoclub.model"):
        with client(settings) as test_client, ThreadPoolExecutor(1) as pool:
            waiting = pool.submit(_post, test_client, _menu())
            time.sleep(0.2)
            assert not waiting.done()
            gate.open()
            response = waiting.result(30)
            health = test_client.get("/v1/health").json()
            rows = _cached_rows(test_client)

    assert response.status_code == 200
    assert response.json()["analysis"]["engine"] == {
        "kind": "rules",
        "reason": "notConfigured",
    }
    assert rows == 0
    assert (health["model_configured"], health["model_loading"]) == (False, False)
    lines = [r.getMessage() for r in caplog.records if r.name == "ketoclub.model"]
    assert len(lines) == 1
    assert "does not match MODEL_BUNDLE_SHA256" in lines[0]


def test_a_load_that_raises_leaves_a_server_that_answers(
    keton_bundle: Path,
    monkeypatch: pytest.MonkeyPatch,
    caplog: pytest.LogCaptureFixture,
) -> None:
    def broken(settings: Settings) -> ModelReady | ModelNotConfigured:
        raise ImportError("no such library")

    monkeypatch.setattr(app.main, "_load_keton", broken)
    with caplog.at_level(logging.WARNING, logger="ketoclub.model"):
        with client(keton_settings(keton_bundle)) as test_client:
            health = test_client.get(_WAIT).json()
            response = _post(test_client, _menu())

    assert (health["model_configured"], health["model_loading"]) == (False, False)
    assert response.json()["analysis"]["engine"]["reason"] == "notConfigured"
    assert "keton bundle not loaded: ImportError" in caplog.text


def test_the_server_can_stop_while_the_bundle_loads(
    keton_bundle: Path, gate: _Gate
) -> None:
    with client(keton_settings(keton_bundle)) as test_client:
        state = _state(test_client)
        threading.Timer(0.2, gate.open).start()

    # The load was let go of: nothing swapped the bundle in after the stop.
    assert state.keton.status == "loading"


def test_an_upload_during_a_long_load_keeps_no_analysis(
    keton_bundle: Path, gate: _Gate
) -> None:
    menu = Menu.model_validate(_menu())
    settings = keton_settings(
        keton_bundle, KETON_DEADLINE_SECONDS=0.1, MODEL_BUNDLE_SHA256=""
    )
    with client(settings) as test_client:
        state = _state(test_client)

        async def judged() -> Any:
            return await own_analysis(menu, ClassifyContext.from_state(state))

        during = test_client.portal.call(judged)  # type: ignore[union-attr]
        gate.open()
        test_client.get(_WAIT)
        after = test_client.portal.call(judged)  # type: ignore[union-attr]

    assert during is None
    assert after.engine == ModelEngine(model="keton", version="0.4")


def test_a_bundle_that_matches_its_pin_serves_once_loaded(
    tmp_path: Path,
) -> None:
    bundle = build_bundle(tmp_path / "bundle")
    pin = seal_bundle(bundle)
    settings = keton_settings(
        bundle, MODEL_BUNDLE_SHA256=pin, MODEL_BUNDLE_VERSION="0.4"
    )
    with client(settings) as test_client:
        assert test_client.get(_WAIT).json()["model_configured"] is True


def test_who_stops_waiting_does_not_stop_the_load() -> None:
    async def run() -> tuple[ModelState, ModelState, ModelState]:
        end = asyncio.Event()
        none = ModelNotConfigured("a test")

        async def load() -> ModelReady | ModelNotConfigured:
            await end.wait()
            return none

        loading = ModelLoading(load())
        early = await settled(loading, 0.01)
        end.set()
        late = await settled(loading, 5)
        return early, late, await settled(none, 0)

    early, late, plain = asyncio.run(run())

    assert early.status == "loading"
    assert late is plain
