"""Shared pytest fixtures.

Every test runs the app with its store in memory and with respx
blocking any real network call (architecture.md constraint 12): a request
that is not explicitly mocked raises instead of leaving the sandbox.
"""

from collections.abc import Iterator
from pathlib import Path

import pytest
import respx
from fastapi.testclient import TestClient

from app.config import Settings
from app.main import create_app
from tests.constants import put_back


@pytest.fixture(autouse=True)
def _isolated_settings(monkeypatch: pytest.MonkeyPatch) -> None:
    """Every ``Settings`` a test builds starts from the defaults (#691).

    Neither ``backend/.env`` nor the shell's environment reaches a test: a
    developer's ``FIRESTORE_PROJECT`` (or any other setting) would otherwise reach
    the test's app. A test that needs a value passes it to ``Settings`` or
    sets it with ``monkeypatch``.
    """
    monkeypatch.setitem(Settings.model_config, "env_file", None)
    for name in Settings.model_fields:
        monkeypatch.delenv(name, raising=False)
    monkeypatch.delenv("K_SERVICE", raising=False)


@pytest.fixture(autouse=True)
def _constants_put_back() -> Iterator[None]:
    """Undo what ``tests.constants.settings_with`` changed (D74)."""
    yield
    put_back()


@pytest.fixture
def settings() -> Settings:
    """Settings for tests: a store in memory, no admin token."""
    return Settings(
        _env_file=None,
        ADMIN_TOKEN="",
    )


@pytest.fixture(scope="session")
def keton_bundle(tmp_path_factory: pytest.TempPathFactory) -> Path:
    """One stand-in Keton bundle (``tests/keton_bundle.py``, a few KB) for
    the route tests that switch Keton on (#527)."""
    from tests.keton_bundle import build_bundle

    return build_bundle(tmp_path_factory.mktemp("keton") / "bundle")


@pytest.fixture
def client(settings: Settings) -> Iterator[TestClient]:
    """A ``TestClient`` over the app, running the lifespan on enter/exit."""
    app = create_app(settings=settings)
    with TestClient(app) as test_client:
        yield test_client


@pytest.fixture
def english_served(monkeypatch: pytest.MonkeyPatch) -> None:
    """Serve an English menu as a Hebrew one, as the server will once
    Keton-en answers English (D40, #579): ``UNSERVED_LANGUAGES`` emptied.

    Only for a test module whose synthetic menus are English (a PDF built
    with a Latin-only font, a pasted golden) and whose subject is not the
    menu's language. ``test_menu_language_routes.py`` pins the decision
    itself and never uses this."""
    monkeypatch.setattr("app.services.classify.UNSERVED_LANGUAGES", frozenset())


@pytest.fixture(autouse=True)
def _test_client_host(
    _isolated_settings: None, monkeypatch: pytest.MonkeyPatch
) -> None:
    """Admit ``TestClient``'s ``Host: testserver`` (#271) on every app a test
    builds, unless the test passes ``ALLOWED_HOSTS`` itself."""
    monkeypatch.setenv("ALLOWED_HOSTS", "testserver,localhost,127.0.0.1,[::1]")


@pytest.fixture(autouse=True)
def _block_network() -> Iterator[None]:
    """Fail any request that is not mocked by respx in the test itself."""
    with respx.mock(assert_all_called=False):
        yield
