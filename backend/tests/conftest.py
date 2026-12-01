"""Shared pytest fixtures.

Every test runs the app over an in-memory SQLite database and with respx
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


@pytest.fixture
def settings() -> Settings:
    """Settings for tests: in-memory database, no keys configured."""
    return Settings(
        DATABASE_URL="sqlite:///:memory:",
        GEMINI_API_KEY="",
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


@pytest.fixture(autouse=True)
def _test_client_host(monkeypatch: pytest.MonkeyPatch) -> None:
    """Admit ``TestClient``'s ``Host: testserver`` (#271) on every app a test
    builds, unless the test passes ``ALLOWED_HOSTS`` itself."""
    monkeypatch.setenv("ALLOWED_HOSTS", "testserver,localhost,127.0.0.1,[::1]")


@pytest.fixture(autouse=True)
def _block_network() -> Iterator[None]:
    """Fail any request that is not mocked by respx in the test itself."""
    with respx.mock(assert_all_called=False):
        yield
