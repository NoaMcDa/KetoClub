"""Shared pytest fixtures.

Every test runs the app over an in-memory SQLite database and with respx
blocking any real network call (architecture.md constraint 12): a request
that is not explicitly mocked raises instead of leaving the sandbox.
"""

from collections.abc import Iterator

import pytest
import respx
from fastapi.testclient import TestClient

from app.config import Settings
from app.main import create_app


@pytest.fixture(autouse=True)
def _isolated_settings(monkeypatch: pytest.MonkeyPatch) -> None:
    """Every ``Settings`` a test builds starts from the defaults (#691).

    Neither ``backend/.env`` nor the shell's environment reaches a test: a
    developer's ``GEMINI_BASE_URL`` (or any other setting) would otherwise
    move requests away from the URLs the respx mocks expect. A test that
    needs a value passes it to ``Settings`` or sets it with ``monkeypatch``.
    """
    monkeypatch.setitem(Settings.model_config, "env_file", None)
    for name in Settings.model_fields:
        monkeypatch.delenv(name, raising=False)


@pytest.fixture
def settings() -> Settings:
    """Settings for tests: in-memory database, no keys configured."""
    return Settings(
        _env_file=None,
        DATABASE_URL="sqlite:///:memory:",
        GEMINI_API_KEY="",
        ADMIN_TOKEN="",
    )


@pytest.fixture
def client(settings: Settings) -> Iterator[TestClient]:
    """A ``TestClient`` over the app, running the lifespan on enter/exit."""
    app = create_app(settings=settings)
    with TestClient(app) as test_client:
        yield test_client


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
