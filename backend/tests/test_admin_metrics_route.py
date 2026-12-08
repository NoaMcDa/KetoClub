"""Tests for ``GET /v1/admin/metrics`` (#539, #553).

Keton runs over the fake runtime of ``test_classify_keton``, put in
``app.state.keton`` once the app has started; Wolt is a respx route; the
prediction log writes to the fake store of ``test_prediction_log``. Nothing
leaves the sandbox.
"""

import base64
import json
import logging
from collections.abc import Iterator
from pathlib import Path
from typing import Any, cast

import httpx
import pytest
import respx
from fastapi.testclient import TestClient

from app.config import Settings
from app.model.runtime_state import NO_BUNDLE, ModelReady
from app.services import prediction_log
from app.services.metrics import FALLBACK_CAUSES
from tests.analysis_support import (
    GOOGLE_HOST,
    HEADERS,
    INSTALL_ID,
    client,
    golden_entry,
    keton_settings,
    settings,
)
from tests.reading_support import TextLine, text_pdf
from tests.test_classify_keton import FakeRuntime
from tests.test_prediction_log import FakeStore, _wait_for

_TOKEN = "an-operator-token-only-the-operator-knows"
_URI = "mongodb://keton-user:s3cret-password@mongo.example.invalid:27017/?tls=true"
_AUTH = {"Authorization": f"Bearer {_TOKEN}"}
_OPTIONS = {"netCarbLimitGrams": 6, "dietaryConstraints": []}
_DISHES = ("Steak with fries", "Pasta carbonara")
_WOLT_URL = (
    "https://consumer-api.wolt.com/consumer-api/consumer-assortment/v1/venues/slug/"
    "inventa/assortment"
)


@pytest.fixture
def upstream() -> Iterator[respx.MockRouter]:
    with respx.mock(assert_all_called=False) as router:
        yield router


def _menu(source: str = "wolt", *, venue: str = "venue-secret-42") -> dict[str, Any]:
    return {
        "venueRef": {"source": source, "platformId": venue},
        "currency": "ILS",
        "fetchedAt": "2026-12-01T12:00:00.000Z",
        "categories": [
            {
                "id": "c1",
                "name": "Mains",
                "dishes": [
                    {"id": f"d{i}", "name": name, "price": 50, "options": []}
                    for i, name in enumerate(_DISHES)
                ],
            }
        ],
    }


def _classify(test_client: TestClient, menu: dict[str, Any]) -> httpx.Response:
    return test_client.post(
        "/v1/classify",
        content=json.dumps({"menu": menu, "options": _OPTIONS}).encode(),
        headers={"Content-Type": "application/json", **HEADERS},
    )


def _metrics(test_client: TestClient) -> dict[str, Any]:
    response = test_client.get("/v1/admin/metrics", headers=_AUTH)
    assert response.status_code == 200
    body: dict[str, Any] = response.json()
    return body


def _fake_keton(test_client: TestClient, runtime: FakeRuntime) -> None:
    app_state = test_client.app.state  # type: ignore[attr-defined]
    app_state.keton = ModelReady(cast(Any, runtime))


def _keton_app(**overrides: object) -> Settings:
    """Keton on (the fake runtime is put in after startup) with a token."""
    return settings(CLASSIFIER_ENGINE="keton", ADMIN_TOKEN=_TOKEN, **overrides)


def _fallbacks(body: dict[str, Any]) -> dict[str, int]:
    found = body["metrics"]["keton"]["fallbacks"]
    return {cause: n for cause, n in found.items() if n}


# --- the guard --------------------------------------------------------------


@pytest.mark.parametrize("token", ["", "   "])
def test_no_admin_token_is_503_whatever_is_sent(token: str) -> None:
    with client(settings(ADMIN_TOKEN=token)) as test_client:
        bare = test_client.get("/v1/admin/metrics")
        guessed = test_client.get(
            "/v1/admin/metrics", headers={"Authorization": "Bearer "}
        )

    for response in (bare, guessed):
        assert response.status_code == 503
        assert response.json() == {"reason": "notConfigured", "status_code": 503}


@pytest.mark.parametrize(
    "headers",
    [
        {},
        {"Authorization": ""},
        {"Authorization": "Bearer"},
        {"Authorization": "Bearer "},
        {"Authorization": "Bearer wrong-token"},
        {"Authorization": f"Bearer {_TOKEN}x"},
        {"Authorization": f"Basic {_TOKEN}"},
        {"Authorization": _TOKEN},
        {"Authorization": "Bearer töken".encode()},
        {"X-KetoClub-Install-Id": INSTALL_ID},
    ],
)
def test_a_missing_or_wrong_token_is_401(headers: dict[str, Any]) -> None:
    with client(settings(ADMIN_TOKEN=_TOKEN)) as test_client:
        response = test_client.get("/v1/admin/metrics", headers=headers)

    assert response.status_code == 401
    assert response.json() == {"reason": "unauthorized", "status_code": 401}


def test_the_right_token_is_200_with_the_snapshot() -> None:
    with client(settings(ADMIN_TOKEN=_TOKEN)) as test_client:
        response = test_client.get(
            "/v1/admin/metrics", headers={"Authorization": f"bearer {_TOKEN}"}
        )

    assert response.status_code == 200
    assert response.headers["Cache-Control"] == "no-store"
    body = response.json()
    assert set(body) == {"started_at", "bundle_version", "metrics"}
    assert body["started_at"].endswith("+00:00")
    assert body["bundle_version"] is None
    assert set(body["metrics"]) == {
        "menus",
        "dishes",
        "unclassified",
        "rules_reasons",
        "keton",
        "prediction_log",
        "scan_improvements",
        "menu_improvements",
        "photo_reader",
    }
    # No MONGODB_URI: the null log, which reports itself not configured.
    assert body["metrics"]["prediction_log"] == {
        "configured": False,
        "written_records": 0,
        "written_batches": 0,
        "dropped_batches": 0,
        "failed_batches": 0,
        "skipped_source_batches": 0,
        "index_failed": 0,
        "last_written_at": None,
    }


def test_the_bundle_version_is_the_loaded_bundles(keton_bundle: Path) -> None:
    with client(keton_settings(keton_bundle, ADMIN_TOKEN=_TOKEN)) as test_client:
        body = _metrics(test_client)

    assert body["bundle_version"] == "0.4"


# --- the numbers ------------------------------------------------------------


def test_a_keton_answer_and_a_cache_hit_are_counted(upstream: respx.MockRouter) -> None:
    google = upstream.route(host="generativelanguage.googleapis.com").respond(500)
    with client(_keton_app()) as test_client:
        _fake_keton(test_client, FakeRuntime())
        first = _classify(test_client, _menu())
        second = _classify(test_client, _menu())
        body = _metrics(test_client)

    assert first.headers["X-KetoClub-Cache"] == "miss"
    assert second.headers["X-KetoClub-Cache"] == "hit"
    assert not google.called
    m = body["metrics"]
    assert m["menus"]["keton"]["wolt"] == 1
    assert m["menus"]["cache_hit"]["wolt"] == 1
    assert sum(sum(row.values()) for row in m["menus"].values()) == 2
    # Two dishes per answer: Steak (modifiable), Pasta (nonKeto).
    assert m["dishes"]["keton"] == {"orderAsIs": 0, "modifiable": 2, "nonKeto": 2}
    assert m["keton"]["dishes"] == 2
    assert m["keton"]["unsure"] == 0
    assert m["keton"]["inference_seconds"]["count"] == 1
    assert _fallbacks(body) == {}
    _assert_nothing_personal(body)


def test_each_fallback_from_keton_is_counted(upstream: respx.MockRouter) -> None:
    upstream.route(host="generativelanguage.googleapis.com").respond(500)
    with client(_keton_app(KETON_SOURCES="wolt")) as test_client:
        _fake_keton(test_client, FakeRuntime())
        _classify(test_client, _menu("tenbis"))  # source_not_listed
        test_client.app.state.keton = NO_BUNDLE  # type: ignore[attr-defined]
        _classify(test_client, _menu())  # no_bundle
        _fake_keton(test_client, FakeRuntime(error=RuntimeError("ort fell over")))
        _classify(test_client, _menu(venue="other-venue"))  # inference_error
        body = _metrics(test_client)

    assert _fallbacks(body) == {
        "source_not_listed": 1,
        "no_bundle": 1,
        "inference_error": 1,
    }
    m = body["metrics"]
    assert m["menus"]["rules"]["tenbis"] == 1
    assert m["menus"]["rules"]["wolt"] == 2
    assert m["rules_reasons"]["notConfigured"] == 2
    assert m["rules_reasons"]["badResponse"] == 1
    assert sum(m["dishes"]["rules"].values()) == 6
    _assert_nothing_personal(body)


def test_an_empty_keton_bucket_on_a_menu_fetch_is_a_rate_limited_fallback(
    upstream: respx.MockRouter,
) -> None:
    upstream.route(host="generativelanguage.googleapis.com").respond(500)
    raw = golden_entry("wolt_menu.json", "synthetic_options_and_labels")["raw"]
    upstream.get(_WOLT_URL).respond(200, json=raw)
    with client(_keton_app(KETON_RATE_LIMIT_PER_MINUTE=0)) as test_client:
        _fake_keton(test_client, FakeRuntime())
        response = test_client.get(
            "/v1/venue-menus/wolt/inventa",
            params={"classify": "true"},
            headers=HEADERS,
        )
        body = _metrics(test_client)

    assert response.json()["analysis"]["engine"]["reason"] == "rateLimited"
    assert _fallbacks(body) == {"rate_limited": 1}
    assert body["metrics"]["rules_reasons"]["rateLimited"] == 1
    assert "inventa" not in json.dumps(body)


def test_a_scan_is_counted_under_scan_like_a_paste(
    upstream: respx.MockRouter,
) -> None:
    """``/v1/scan`` reads its pages and classifies the read menu (D33,
    #507), so its answer is counted as any other, under source ``scan``."""
    upstream.route(host=GOOGLE_HOST).respond(500)
    page = text_pdf(
        [
            [
                TextLine("Steak with butter", 72, 100, bold=True),
                TextLine("68", 480, 100),
                TextLine("Pasta carbonara", 72, 140, bold=True),
                TextLine("54", 480, 140),
            ]
        ]
    )
    body_in = {
        "pages": [
            {
                "mimeType": "application/pdf",
                "data": base64.b64encode(page).decode("ascii"),
            }
        ],
        "options": _OPTIONS,
    }
    with client(_keton_app()) as test_client:
        _fake_keton(test_client, FakeRuntime())
        response = test_client.post(
            "/v1/scan",
            content=json.dumps(body_in).encode(),
            headers={"Content-Type": "application/json", **HEADERS},
        )
        body = _metrics(test_client)

    assert response.status_code == 200
    m = body["metrics"]
    assert m["menus"]["keton"]["scan"] == 1
    assert sum(sum(row.values()) for row in m["menus"].values()) == 1
    assert m["keton"]["dishes"] == 2
    assert "Steak" not in json.dumps(body)


def test_with_keton_off_a_menu_is_counted_as_a_rules_answer(
    upstream: respx.MockRouter,
) -> None:
    """The kill switch is the rule engine stamped ``notConfigured`` and no
    Keton fallback: Keton was not asked (#557)."""
    google = upstream.route(host=GOOGLE_HOST).respond(500)
    with client(settings(ADMIN_TOKEN=_TOKEN)) as test_client:
        response = _classify(test_client, _menu())
        body = _metrics(test_client)

    assert response.json()["analysis"]["engine"] == {
        "kind": "rules",
        "reason": "notConfigured",
    }
    m = body["metrics"]
    assert m["menus"]["rules"]["wolt"] == 1
    assert m["menus"]["keton"]["wolt"] == 0
    assert sum(m["dishes"]["rules"].values()) == 2
    assert m["dishes"]["keton"] == {"orderAsIs": 0, "modifiable": 0, "nonKeto": 0}
    assert m["rules_reasons"]["notConfigured"] == 1
    assert not google.called
    assert m["keton"]["dishes"] == 0
    assert m["keton"]["inference_seconds"]["count"] == 0
    assert m["keton"]["fallbacks"] == dict.fromkeys(FALLBACK_CAUSES, 0)
    _assert_nothing_personal(body)


def test_the_prediction_log_block_counts_its_writes_and_names_no_uri(
    upstream: respx.MockRouter,
    monkeypatch: pytest.MonkeyPatch,
    caplog: pytest.LogCaptureFixture,
) -> None:
    google = upstream.route(host=GOOGLE_HOST).respond(500)
    store = FakeStore()
    monkeypatch.setattr(
        prediction_log, "mongo_store_opener", lambda _settings: lambda: store
    )
    app_settings = _keton_app(
        MONGODB_URI=_URI,
        KETON_SOURCES="wolt,scan",
        PREDICTION_LOG_SKIP_SOURCES="scan",
    )
    # Other dishes: the cache key names the dishes, not the source.
    pasted = _menu("scan")
    pasted["categories"][0]["dishes"] = [
        {"id": "p1", "name": "Grilled fish", "price": 50, "options": []}
    ]
    with caplog.at_level(logging.DEBUG):
        with client(app_settings) as test_client:
            _fake_keton(test_client, FakeRuntime())
            _classify(test_client, _menu())  # written: two records
            _classify(test_client, pasted)  # skipped for its source
            sink = test_client.app.state.prediction_log  # type: ignore[attr-defined]
            _wait_for(lambda: sink.pending == 0)
            body = _metrics(test_client)

    block = body["metrics"]["prediction_log"]
    assert block["configured"] is True
    assert (block["written_batches"], block["written_records"]) == (1, 2)
    assert block["skipped_source_batches"] == 1
    assert block["dropped_batches"] == block["failed_batches"] == 0
    assert block["index_failed"] == 0
    assert block["last_written_at"].endswith("+00:00")
    assert len(store.docs) == 2
    assert not google.called
    text = json.dumps(body)
    for secret in (_URI, "s3cret", "mongo.example", INSTALL_ID, INSTALL_ID[:8]):
        assert secret not in text
        assert secret not in caplog.text
    _assert_nothing_personal(body)


def test_the_counters_belong_to_the_process_and_start_at_zero() -> None:
    with client(settings(ADMIN_TOKEN=_TOKEN)) as test_client:
        first = _metrics(test_client)
    with client(settings(ADMIN_TOKEN=_TOKEN)) as test_client:
        second = _metrics(test_client)

    assert first["metrics"] == second["metrics"]
    assert first["started_at"] <= second["started_at"]


def _assert_nothing_personal(body: dict[str, Any]) -> None:
    text = json.dumps(body)
    assert INSTALL_ID not in text
    assert "venue-secret-42" not in text
    for name in _DISHES:
        assert name not in text
        for word in name.split():
            assert word not in text
