"""Gemini is gone from the backend, and stays gone (#557).

The owner's words: "remove the dependency on Gemini completely". These pin
it: no code names Google's generative-language host or its key header, no
setting turns a language model on, ``/v1/chat`` no longer exists, and no
analysis route sends a request to the old host under either engine. A
retired setting left in ``.env`` is dropped with a warning that names it,
never its value.
"""

import importlib.util
import logging
from collections.abc import Iterator
from pathlib import Path

import pytest
import respx
from fastapi.testclient import TestClient

from app.config import RETIRED_SETTINGS, Settings
from app.main import create_app
from tests.analysis_support import (
    GOOGLE_HOST,
    HEADERS,
    client,
    keton_settings,
    settings,
)

_BACKEND = Path(__file__).resolve().parents[1]
_OPTIONS = {"netCarbLimitGrams": 6, "dietaryConstraints": []}
_SECRET = "AIza-a-key-nobody-should-ever-see"


# --- the code ----------------------------------------------------------------


def _shipped_files() -> list[Path]:
    """Every file of the server and its tools."""
    return sorted(
        path
        for folder in ("app", "tools")
        for path in (_BACKEND / folder).rglob("*")
        if path.is_file() and "__pycache__" not in path.parts
    )


@pytest.mark.parametrize(
    "needle", ["generativelanguage", "googleapis", "x-goog-api-key"]
)
def test_no_shipped_file_names_googles_model_host_or_key_header(
    needle: str,
) -> None:
    files = _shipped_files()
    assert files
    named = [
        str(path.relative_to(_BACKEND))
        for path in files
        if needle in path.read_bytes().decode("utf-8", "replace").lower()
    ]
    assert named == []


@pytest.mark.parametrize(
    "module",
    [
        "app.services.gemini",
        "app.services.chat_cache",
        "app.services.single_flight",
        "app.routers.chat",
        "tools.vision_smoke",
    ],
)
def test_the_gemini_modules_are_deleted(module: str) -> None:
    assert importlib.util.find_spec(module) is None


# --- the settings --------------------------------------------------------------


def test_no_setting_enables_a_language_model() -> None:
    fields = set(Settings.model_fields)
    assert not fields & RETIRED_SETTINGS
    assert not [name for name in fields if "GEMINI" in name or "LLM" in name]
    assert not hasattr(Settings(), "llm_configured")


def test_a_retired_setting_is_dropped_with_a_warning_naming_only_the_key(
    caplog: pytest.LogCaptureFixture,
) -> None:
    with caplog.at_level(logging.WARNING, logger="ketoclub.config"):
        built = Settings.model_validate(
            {
                "DATABASE_URL": "sqlite:///:memory:",
                "GEMINI_API_KEY": _SECRET,
                "ANALYSIS_RATE_LIMIT_PER_DAY": "60",
            }
        )

    assert built.CLASSIFIER_ENGINE == "off"
    assert "GEMINI_API_KEY" in caplog.text
    assert "ANALYSIS_RATE_LIMIT_PER_DAY" in caplog.text
    assert _SECRET not in caplog.text
    assert _SECRET not in repr(built)


def test_a_retired_setting_in_dot_env_does_not_stop_the_server(
    tmp_path: Path, caplog: pytest.LogCaptureFixture
) -> None:
    env = tmp_path / ".env"
    env.write_text(
        f"GEMINI_API_KEY={_SECRET}\nGEMINI_MODEL=gemini-3.5-flash\n"
        "CHAT_CACHE_TTL_SECONDS=60\nDATABASE_URL=sqlite:///:memory:\n",
        encoding="utf-8",
    )
    with caplog.at_level(logging.WARNING, logger="ketoclub.config"):
        built = Settings(_env_file=env)  # type: ignore[call-arg]

    assert built.DATABASE_URL == "sqlite:///:memory:"
    assert "GEMINI_API_KEY" in caplog.text
    assert "GEMINI_MODEL" in caplog.text
    assert _SECRET not in caplog.text
    with TestClient(create_app(settings=built)) as test_client:
        body = test_client.get("/v1/health").json()
    assert body["llm_configured"] is False


def test_an_unknown_setting_that_was_never_gemini_is_still_refused(
    tmp_path: Path,
) -> None:
    """The retired list drops only what Gemini needed, so a typo of a live
    setting still fails at startup."""
    env = tmp_path / ".env"
    env.write_text("KETON_SORCES=wolt\n", encoding="utf-8")
    with pytest.raises(ValueError, match="KETON_SORCES"):
        Settings(_env_file=env)  # type: ignore[call-arg]


# --- the routes ------------------------------------------------------------------


@pytest.fixture
def google() -> Iterator[respx.Route]:
    """Gemini's old host: no test may reach it."""
    with respx.mock(assert_all_called=False) as router:
        yield router.route(host=GOOGLE_HOST).respond(500)


def test_chat_is_gone(google: respx.Route) -> None:
    with client(settings()) as test_client:
        posted = test_client.post(
            "/v1/chat",
            json={"system_prompt": "s", "user_prompt": "u"},
            headers=HEADERS,
        )
        paths = test_client.app.openapi()["paths"]  # type: ignore[attr-defined]

    assert posted.status_code == 404
    assert "/v1/chat" not in paths
    assert not google.called


def test_no_analysis_route_answers_429_for_a_model_bucket() -> None:
    """An empty Keton bucket is the rule engine stamped ``rateLimited``
    (#557): only the write endpoints and the website fetches still list
    429."""
    with client(settings()) as test_client:
        paths = test_client.app.openapi()["paths"]  # type: ignore[attr-defined]

    for path in ("/v1/classify", "/v1/text-menu", "/v1/scan"):
        assert "429" not in paths[path]["post"]["responses"], path


def _menu() -> dict[str, object]:
    return {
        "venueRef": {"source": "wolt", "platformId": "venue-1"},
        "currency": "ILS",
        "fetchedAt": "2026-12-01T12:00:00.000Z",
        "categories": [
            {
                "id": "c1",
                "name": "Mains",
                "dishes": [
                    {
                        "id": "d1",
                        "name": "Steak with fries",
                        "price": 50,
                        "options": [],
                    },
                    {"id": "d2", "name": "Pasta carbonara", "price": 40, "options": []},
                ],
            }
        ],
    }


@pytest.mark.parametrize("engine", ["off", "keton"])
def test_no_analysis_route_reaches_googles_host(
    keton_bundle: Path, google: respx.Route, engine: str
) -> None:
    app_settings = (
        keton_settings(keton_bundle, KETON_SOURCES="wolt,scan")
        if engine == "keton"
        else settings()
    )
    with client(app_settings) as test_client:
        classified = test_client.post(
            "/v1/classify",
            json={"menu": _menu(), "options": _OPTIONS},
            headers=HEADERS,
        )
        pasted = test_client.post(
            "/v1/text-menu",
            json={"text": "Steak with fries\nPasta carbonara", "options": _OPTIONS},
            headers=HEADERS,
        )
        scanned = test_client.post(
            "/v1/scan",
            json={
                "pages": [{"mimeType": "image/jpeg", "data": "/9j/4AAQ"}],
                "options": _OPTIONS,
            },
            headers=HEADERS,
        )

    expected = (
        {"kind": "model", "model": "keton", "version": "0.4"}
        if engine == "keton"
        else {"kind": "rules", "reason": "notConfigured"}
    )
    assert classified.json()["analysis"]["engine"] == expected
    assert pasted.json()["analysis"]["engine"] == expected
    assert scanned.json() == {"reason": "notConfigured", "status_code": 503}
    assert not google.called
