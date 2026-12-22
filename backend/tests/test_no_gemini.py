"""Gemini is gone from the backend, and stays gone (#557).

The owner's words: "remove the dependency on Gemini completely". These pin
it: no file of the server, its tools or ``.env.example`` names Gemini,
Google's generative-language host or its key header, no setting turns a
language model on, ``/v1/chat`` no longer exists, and no analysis route
sends a request to the old host under either engine. A setting left in
``.env`` that nothing reads is ignored with a warning that names it, never
its value, and the server starts.
"""

import importlib.util
import logging
import re
from collections.abc import Iterator
from pathlib import Path

import pytest
import respx
from fastapi.testclient import TestClient

from app.config import Settings
from app.main import create_app
from tests.analysis_support import (
    GOOGLE_HOST,
    HEADERS,
    client,
    keton_settings,
    settings,
)

# These menus are English and their subject is not the menu's language:
# served as if an engine answered English (D40, ``conftest.english_served``).
pytestmark = pytest.mark.usefixtures("english_served")

_BACKEND = Path(__file__).resolve().parents[1]
_OPTIONS = {"netCarbLimitGrams": 6, "dietaryConstraints": []}
_SECRET = "AIza-a-key-nobody-should-ever-see"


# --- the code ----------------------------------------------------------------


_BAKEOFF_ONLY = ("app/facts_bakeoff/", "tools/fact_bakeoff.py")
"""D64 (proposed): the fact-extractor bake-off, a tool a person runs on her
own computer with her own keys, is the one place that may name a model
provider. Exactly this folder and this file; no route, service or setting
of the server imports them (a test below pins it)."""


def _is_bakeoff(path: Path) -> bool:
    relative = path.relative_to(_BACKEND).as_posix()
    return relative.startswith(_BAKEOFF_ONLY[0]) or relative == _BAKEOFF_ONLY[1]


def _shipped_files() -> list[Path]:
    """Every file of the server and its tools, and ``.env.example``, but
    for the bake-off tool (:data:`_BAKEOFF_ONLY`)."""
    return sorted(
        [
            *(
                path
                for folder in ("app", "tools")
                for path in (_BACKEND / folder).rglob("*")
                if path.is_file()
                and "__pycache__" not in path.parts
                and not _is_bakeoff(path)
            ),
            _BACKEND / ".env.example",
        ]
    )


def test_the_bake_off_is_the_only_exception_and_the_server_never_imports_it() -> None:
    assert (_BACKEND / "tools" / "fact_bakeoff.py") not in _shipped_files()
    assert (_BACKEND / "tools" / "model_eval.py") in _shipped_files()
    imports = re.compile(
        r"^\s*(?:from|import)\s+(?:app\.facts_bakeoff|tools\.fact_bakeoff)\b",
        re.MULTILINE,
    )
    importers = [
        str(path.relative_to(_BACKEND))
        for path in _shipped_files()
        if path.suffix == ".py" and imports.search(path.read_text(encoding="utf-8"))
    ]
    assert importers == []


@pytest.mark.parametrize(
    "needle", ["gemini", "generativelanguage", "googleapis", "x-goog-api-key"]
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
        "app.keto.prompt",
        "app.keto.parser",
        "tools.vision_smoke",
    ],
)
def test_the_gemini_modules_are_deleted(module: str) -> None:
    assert importlib.util.find_spec(module) is None


# --- the settings --------------------------------------------------------------


_OLD_SETTINGS = (
    "GEMINI_API_KEY",
    "GEMINI_MODEL",
    "CHAT_CACHE_TTL_SECONDS",
    "ANALYSIS_RATE_LIMIT_PER_DAY",
)
"""Settings an older release read and this one does not."""


def test_no_setting_enables_a_language_model() -> None:
    fields = set(Settings.model_fields)
    assert not fields & set(_OLD_SETTINGS)
    assert not [
        name
        for name in fields
        if any(word in name for word in ("GEMINI", "LLM", "CHAT"))
    ]


def test_an_old_setting_is_ignored_with_a_warning_naming_only_the_key(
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


def test_an_old_setting_in_dot_env_does_not_stop_the_server(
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
    assert "CHAT_CACHE_TTL_SECONDS" in caplog.text
    with TestClient(create_app(settings=built)) as test_client:
        response = test_client.get("/v1/health")
    assert response.status_code == 200
    assert response.json()["model_configured"] is False


def test_a_typo_of_a_live_setting_is_named_and_does_not_apply(
    tmp_path: Path, caplog: pytest.LogCaptureFixture
) -> None:
    """A misspelt name is ignored like an old one: the warning names it,
    the server starts, and the setting it meant keeps its default."""
    env = tmp_path / ".env"
    env.write_text("KETON_SORCES=wolt\n", encoding="utf-8")
    with caplog.at_level(logging.WARNING, logger="ketoclub.config"):
        built = Settings(_env_file=env)  # type: ignore[call-arg]

    assert "KETON_SORCES" in caplog.text
    assert "wolt" not in caplog.text
    assert built.KETON_SOURCES == Settings.model_fields["KETON_SOURCES"].default


def test_settings_with_nothing_unread_log_no_warning(
    caplog: pytest.LogCaptureFixture,
) -> None:
    with caplog.at_level(logging.WARNING, logger="ketoclub.config"):
        Settings.model_validate({"DATABASE_URL": "sqlite:///:memory:"})

    assert caplog.text == ""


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
