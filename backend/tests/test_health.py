"""Tests for ``GET /v1/health``."""

import json
import logging
from pathlib import Path

import pytest
from fastapi.testclient import TestClient

from app import __version__
from app.config import Settings
from app.main import create_app
from tests.keton_bundle import build_bundle, example_card


def test_health_reports_ok_with_no_key_configured(client: TestClient) -> None:
    response = client.get("/v1/health")

    assert response.status_code == 200
    assert response.json() == {
        "status": "ok",
        "version": __version__,
        "llm_configured": False,
        "model_configured": False,
        "model_version": None,
    }


def test_llm_configured_is_always_false() -> None:
    """Gemini was removed (#557); the field stays so the body keeps its
    shape, and a retired key left in the environment turns nothing on."""
    app = create_app(
        settings=Settings.model_validate(
            {"DATABASE_URL": "sqlite:///:memory:", "GEMINI_API_KEY": "sk-test"}
        )
    )
    with TestClient(app) as client:
        response = client.get("/v1/health")

    assert response.json()["llm_configured"] is False


@pytest.fixture(scope="module")
def bundle(tmp_path_factory: pytest.TempPathFactory) -> Path:
    """One stand-in Keton bundle (#522) for the module."""
    return build_bundle(tmp_path_factory.mktemp("keton") / "bundle")


def _health(**overrides: object) -> dict[str, object]:
    app = create_app(
        settings=Settings(DATABASE_URL="sqlite:///:memory:", **overrides)  # type: ignore[arg-type]
    )
    with TestClient(app) as client:
        body: dict[str, object] = client.get("/v1/health").json()
    return body


def test_health_reports_keton_with_the_setting_and_a_bundle(bundle: Path) -> None:
    body = _health(CLASSIFIER_ENGINE="keton", MODEL_BUNDLE_PATH=str(bundle))

    assert body["model_configured"] is True
    assert body["model_version"] == example_card()["version"]
    assert str(bundle) not in json.dumps(body)
    assert "bundle" not in json.dumps(body)


def test_health_reports_no_keton_with_the_setting_off(bundle: Path) -> None:
    body = _health(CLASSIFIER_ENGINE="off", MODEL_BUNDLE_PATH=str(bundle))

    assert body["model_configured"] is False
    assert body["model_version"] is None


def test_health_reports_no_keton_without_a_bundle(tmp_path: Path) -> None:
    body = _health(CLASSIFIER_ENGINE="keton", MODEL_BUNDLE_PATH=str(tmp_path))

    assert body["model_configured"] is False
    assert body["model_version"] is None
    assert str(tmp_path) not in json.dumps(body)


def test_health_request_is_logged_without_leaking_secrets(
    client: TestClient, caplog: pytest.LogCaptureFixture
) -> None:
    with caplog.at_level(logging.INFO, logger="ketoclub.request"):
        response = client.get(
            "/v1/health", headers={"Authorization": "Bearer super-secret-value"}
        )

    assert response.status_code == 200
    records = [r for r in caplog.records if r.name == "ketoclub.request"]
    assert len(records) == 1

    record = records[0]
    assert record.route == "/v1/health"  # type: ignore[attr-defined]
    assert record.method == "GET"  # type: ignore[attr-defined]
    assert record.status == 200  # type: ignore[attr-defined]
    assert record.latency_ms >= 0  # type: ignore[attr-defined]
    assert isinstance(record.request_id, str) and record.request_id  # type: ignore[attr-defined]

    formatted = caplog.text
    assert "super-secret-value" not in formatted


def test_health_response_carries_request_id_header(client: TestClient) -> None:
    response = client.get("/v1/health")

    assert response.headers["X-Request-Id"]
