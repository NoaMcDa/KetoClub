"""Gemini is gone from the backend's analysis, and stays gone (#557).

The owner's words on 2026-12-02: "remove the dependency on Gemini
completely". On 2026-12-22 she decided on a hybrid (D64,
``docs/DIET_APP_PLAN.md``): a paid model, picked by measuring several
providers' and not named anywhere in code, reads a menu's dishes into facts
for ``POST /v1/facts``. So the guard is narrower than it was, by exactly one
folder: :data:`_PROVIDER_PACKAGE`, which holds the providers' request shapes
and the price table and is shared by that route and the bake-off tool. It is
off until an operator turns it on.

On 2026-12-23 she chose to reach a model through the server's own Google Cloud
project, with no key (D75, #835). That address contains ``googleapis``, so
inside the folder the hosts are guarded too, file by file
(:data:`_HOST_FILES`): the price table alone holds a Google model address, and
the provider file alone the address of the server's identity.

Everything else is guarded as before: no other file of the server, its tools
or ``.env.example`` names Gemini, Google's generative-language host or its
key header, no setting turns a language model on by default, ``/v1/chat`` no
longer exists, and no *analysis* route (verdicts are Keton's or the rules')
sends a request to the old host under either engine. A setting left in
``.env`` that nothing reads is ignored with a warning that names it, never
its value, and the server starts.
"""

import importlib.util
import json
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
    steak_and_salad_menu,
)

# These menus are English and their subject is not the menu's language:
# served as if an engine answered English (D40, ``conftest.english_served``).
pytestmark = pytest.mark.usefixtures("english_served")

_BACKEND = Path(__file__).resolve().parents[1]
_OPTIONS = {"netCarbLimitGrams": 6, "dietaryConstraints": []}
_SECRET = "AIza-a-key-nobody-should-ever-see"


# --- the code ----------------------------------------------------------------


_PROVIDER_PACKAGE = "app/facts_model/"
"""The one folder that may name a model provider (D64, the owner's decision
of 2026-12-22; see the module docstring)."""


_HOST_FILES = {
    "googleapis": {"app/facts_model/prices.json"},
    "publishers/google": {"app/facts_model/providers.py"},
    "metadata.google": {"app/facts_model/providers.py"},
}
"""The one file that may name each part of Google's model address and of the
server's identity (D75). Any other file that does could reach a paid model
past the spending cap."""


def _shipped_files() -> list[Path]:
    """Every file of the server and its tools, the bake-off's included, and
    ``.env.example``, but for :data:`_PROVIDER_PACKAGE`."""
    return sorted(
        [
            *(
                path
                for folder in ("app", "tools")
                for path in (_BACKEND / folder).rglob("*")
                if path.is_file()
                and "__pycache__" not in path.parts
                and not path.relative_to(_BACKEND)
                .as_posix()
                .startswith(_PROVIDER_PACKAGE)
            ),
            _BACKEND / ".env.example",
        ]
    )


def _importers(module: str) -> set[str]:
    """The guarded files that import ``module``, a dotted-name pattern."""
    imports = re.compile(rf"^\s*(?:from|import)\s+(?:{module})\b", re.MULTILINE)
    return {
        path.relative_to(_BACKEND).as_posix()
        for path in _shipped_files()
        if path.suffix == ".py" and imports.search(path.read_text(encoding="utf-8"))
    }


def test_one_folder_is_exempt_and_the_rest_is_guarded() -> None:
    guarded = {path.relative_to(_BACKEND).as_posix() for path in _shipped_files()}
    assert (_BACKEND / _PROVIDER_PACKAGE / "providers.py").is_file()
    assert not [name for name in guarded if name.startswith(_PROVIDER_PACKAGE)]
    assert {
        "app/services/facts_extract.py",
        "app/routers/facts.py",
        "app/facts_bakeoff/run.py",
        "tools/fact_bakeoff.py",
        "tools/model_eval.py",
        ".env.example",
    } <= guarded


def test_only_the_facts_route_and_the_bake_off_use_the_provider_package() -> None:
    """No verdict can come from it: the classifier, Keton and the scan
    reader never import it."""
    server = {
        name
        for name in _importers(r"app\.facts_model")
        if not name.startswith(("app/facts_bakeoff/", "tools/"))
    }
    assert server == {
        "app/routers/facts.py",
        "app/services/facts.py",
        "app/services/facts_extract.py",
    }


def test_the_server_never_imports_the_bake_off_tool() -> None:
    importers = _importers(
        r"app\.facts_bakeoff|tools\.(?:fact|photo)_bakeoff|tools\.sample_dishes"
    )
    assert {
        name
        for name in importers
        if not name.startswith("app/facts_bakeoff/")
        and name
        not in (
            "tools/fact_bakeoff.py",
            "tools/photo_bakeoff.py",
            "tools/sample_dishes.py",
        )
    } == set()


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


@pytest.mark.parametrize(("needle", "allowed"), _HOST_FILES.items())
def test_one_file_names_each_part_of_the_model_address(
    needle: str, allowed: set[str]
) -> None:
    package = [
        path
        for path in (_BACKEND / _PROVIDER_PACKAGE).rglob("*")
        if path.is_file() and "__pycache__" not in path.parts
    ]
    assert package
    named = {
        path.relative_to(_BACKEND).as_posix()
        for path in [*package, *_shipped_files()]
        if needle in path.read_bytes().decode("utf-8", "replace").lower()
    }
    assert named == allowed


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


def test_no_setting_enables_a_language_model_by_default() -> None:
    """``FACTS_ENGINE`` can (D64), and ships off with no model named."""
    built = Settings(DATABASE_URL="sqlite:///:memory:")
    assert (built.FACTS_ENGINE, built.FACTS_MODEL) == ("off", "")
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
    assert "website" not in caplog.text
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


def test_no_analysis_route_answers_429_for_a_model_bucket(
    keton_bundle: Path,
) -> None:
    """An empty Keton bucket is the rule engine stamped ``rateLimited``
    (#557), never a 429: only the rule engine's own bucket is one (#761)."""
    one = keton_settings(keton_bundle, KETON_RATE_LIMIT_PER_MINUTE=1)
    body = {
        "menu": steak_and_salad_menu(),
        "options": {"netCarbLimitGrams": 6, "dietaryConstraints": []},
    }
    other = json.loads(json.dumps(body))
    other["menu"]["categories"][0]["dishes"][0]["name"] = "Another steak"

    with client(one) as test_client:
        answers = [
            test_client.post("/v1/classify", json=each, headers=HEADERS)
            for each in (body, other)
        ]

    assert [answer.status_code for answer in answers] == [200, 200]
    assert [answer.json()["analysis"]["engine"]["kind"] for answer in answers] == [
        "model",
        "rules",
    ]
    assert answers[1].json()["analysis"]["engine"]["reason"] == "rateLimited"


def _menu() -> dict[str, object]:
    return {
        "venueRef": {"source": "website", "platformId": "venue-1"},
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
        keton_settings(keton_bundle, KETON_SOURCES="website,scan")
        if engine == "keton"
        else settings()
    )
    with client(app_settings) as test_client:
        classified = test_client.post(
            "/v1/classify",
            json={"menu": _menu(), "options": _OPTIONS},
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
    assert scanned.json() == {"reason": "notConfigured", "status_code": 503}
    assert not google.called
