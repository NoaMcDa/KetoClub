"""``POST /v1/confirmations`` and ``GET /v1/confirmations/{source}/{id}``
(#656): "I ordered this and it worked", as a count.

Every restaurant is stored through ``POST /v1/menus`` as the app stores a
named menu (D46). The install id is read for rate limiting and the marks
only: the privacy tests assert it reaches no response, no log record, no
table and no document.
"""

import logging
from collections.abc import Iterator
from contextlib import contextmanager
from typing import Any

import httpx
import pytest
from fastapi.testclient import TestClient
from sqlalchemy import Engine, inspect, text

from app.config import Settings
from app.main import create_app
from app.services.app_check import APP_CHECK_HEADER
from app.store.documents import InMemoryDocuments
from app.store.firestore_store import FirestoreStore
from tests.store_support import MIXED, TEL_AVIV, menu, store_settings

_INSTALL_A = "0123456789abcdef0123456789abcdef"
_INSTALL_B = "fedcba9876543210fedcba9876543210"
_KEY = "place/osm:node/42"
_STEAK = {"category": "עיקריות", "dish": "סטייק אנטריקוט"}


def _headers(install_id: str = _INSTALL_A, **extra: str) -> dict[str, str]:
    return {"X-KetoClub-Install-Id": install_id, **extra}


def _settings(**overrides: object) -> Settings:
    fields: dict[str, object] = {
        "DATABASE_URL": "sqlite:///:memory:",
        "RATE_LIMIT_PER_MINUTE": 1000,
        "RATE_LIMIT_PER_DAY": 10000,
    }
    fields.update(overrides)
    return Settings(**fields)  # type: ignore[arg-type]


@contextmanager
def _client(settings: Settings, *, firestore: bool = False) -> Iterator[TestClient]:
    app = create_app(settings=settings)
    if firestore:
        app.state.store = FirestoreStore(InMemoryDocuments(), store_settings())
    with TestClient(app) as client:
        yield client


@pytest.fixture(params=["sql", "firestore"])
def client(request: pytest.FixtureRequest) -> Iterator[TestClient]:
    with _client(_settings(), firestore=request.param == "firestore") as test_client:
        yield test_client


def _store(
    client: TestClient,
    platform_id: str = _KEY,
    *,
    at: tuple[float, float] | None = TEL_AVIV,
) -> None:
    body: dict[str, Any] = {
        "source": "scan",
        "platform_id": platform_id,
        "venue_name": "Hamosad",
        "city": "תל אביב",
        "menu": {**menu(), "venueRef": {"source": "scan", "platformId": platform_id}},
        "analysis": MIXED,
    }
    if at is not None:
        body["latitude"], body["longitude"] = at
    response = client.post("/v1/menus", json=body, headers=_headers())
    assert response.status_code == 201, response.text


def _confirm(
    client: TestClient,
    dish: dict[str, str] = _STEAK,
    *,
    platform_id: str = _KEY,
    headers: dict[str, str] | None = None,
) -> httpx.Response:
    response: httpx.Response = client.post(
        "/v1/confirmations",
        json={"source": "scan", "platform_id": platform_id, **dish},
        headers=_headers() if headers is None else headers,
    )
    return response


def _counts(
    client: TestClient,
    path: str = f"scan/{_KEY}",
    headers: dict[str, str] | None = None,
) -> httpx.Response:
    response: httpx.Response = client.get(
        f"/v1/confirmations/{path}",
        headers=_headers() if headers is None else headers,
    )
    return response


# --- counting -------------------------------------------------------------------


def test_a_confirmation_raises_the_dish_for_everyone(client: TestClient) -> None:
    _store(client)

    first = _confirm(client)
    assert first.status_code == 201, first.text
    assert first.json() == {"counted": True, "diners": 1, "restaurant_diners": 1}

    # Another diner, on another device, sees it.
    read = _counts(client, headers=_headers(_INSTALL_B))
    assert read.status_code == 200
    assert read.json() == {
        "diners": 1,
        "dishes": [{"category": "עיקריות", "name": "סטייק אנטריקוט", "diners": 1}],
    }


def test_a_repeat_from_one_install_counts_once(client: TestClient) -> None:
    _store(client)
    _confirm(client)

    again = _confirm(client)

    assert again.status_code == 200
    assert again.json() == {"counted": False, "diners": 1, "restaurant_diners": 1}
    assert _counts(client).json()["diners"] == 1


def test_two_installs_are_two_diners(client: TestClient) -> None:
    _store(client)
    _confirm(client)

    second = _confirm(client, headers=_headers(_INSTALL_B))

    assert second.json() == {"counted": True, "diners": 2, "restaurant_diners": 2}


def test_the_dish_is_matched_as_the_app_normalises_it(client: TestClient) -> None:
    _store(client)

    response = _confirm(client, {"category": " עיקריות!", "dish": "סטייק, אנטריקוט"})

    assert response.status_code == 201, response.text
    assert _counts(client).json()["dishes"][0]["name"] == "סטייק אנטריקוט"


def test_a_place_reads_its_counts_under_either_source(client: TestClient) -> None:
    _store(client)
    _confirm(client)

    assert _counts(client, f"website/{_KEY}").json()["diners"] == 1


def test_nothing_confirmed_reads_as_zero(client: TestClient) -> None:
    response = _counts(client, "scan/place/osm:node/999")

    assert response.status_code == 200
    assert response.json() == {"diners": 0, "dishes": []}


# --- refusals ---------------------------------------------------------------------


def test_a_restaurant_the_store_does_not_hold_is_404(client: TestClient) -> None:
    response = _confirm(client)

    assert response.status_code == 404
    assert response.json()["reason"] == "restaurantNotFound"


def test_a_menu_not_on_the_map_is_404(client: TestClient) -> None:
    _store(client, at=None)

    response = _confirm(client)

    assert response.status_code == 404
    assert response.json()["reason"] == "restaurantNotFound"


def test_a_dish_the_menu_does_not_list_is_404(client: TestClient) -> None:
    _store(client)

    response = _confirm(client, {"category": "עיקריות", "dish": "פיצה"})

    assert response.status_code == 404
    assert response.json()["reason"] == "dishNotFound"
    assert _counts(client).json() == {"diners": 0, "dishes": []}


def test_a_full_restaurant_is_409(
    client: TestClient, monkeypatch: pytest.MonkeyPatch
) -> None:
    monkeypatch.setattr("app.confirmations.repository.MAX_DISH_COUNTS", 1)
    _store(client)
    _confirm(client)

    response = _confirm(client, {"category": "עיקריות", "dish": "שניצל עוף"})

    assert response.status_code == 409
    assert response.json()["reason"] == "confirmationsFull"


@pytest.mark.parametrize(
    "body",
    [
        {"source": "wolt", "platform_id": _KEY, **_STEAK},
        {"source": "scan", "platform_id": "", **_STEAK},
        {"source": "scan", "platform_id": _KEY, "category": "", "dish": "x"},
        {"source": "scan", "platform_id": _KEY, "category": "x", "dish": "y" * 301},
        {"source": "scan", "platform_id": _KEY, **_STEAK, "install_id": "x"},
        {"source": "scan", "platform_id": _KEY},
    ],
)
def test_a_malformed_body_is_422(client: TestClient, body: dict[str, Any]) -> None:
    response = client.post("/v1/confirmations", json=body, headers=_headers())

    assert response.status_code == 422


def test_no_install_id_is_400(client: TestClient) -> None:
    _store(client)

    assert _confirm(client, headers={}).status_code == 400
    assert _counts(client, headers={}).status_code == 400


def test_an_authorization_header_is_400(client: TestClient) -> None:
    _store(client)
    headers = _headers(Authorization="Bearer x")

    assert _confirm(client, headers=headers).status_code == 400
    assert _counts(client, headers=headers).status_code == 400


def test_the_writes_have_a_minute_and_a_day_limit() -> None:
    settings = _settings(
        CONFIRMATIONS_RATE_LIMIT_PER_MINUTE=2, CONFIRMATIONS_RATE_LIMIT_PER_DAY=3
    )
    with _client(settings) as client:
        _store(client)
        assert _confirm(client).status_code == 201
        assert _confirm(client).status_code == 200
        limited = _confirm(client)
        assert limited.status_code == 429
        assert limited.json()["reason"] == "rateLimited"
        # Another install has its own bucket.
        assert _confirm(client, headers=_headers(_INSTALL_B)).status_code == 201


def test_the_reads_have_their_own_limit() -> None:
    with _client(_settings(CONFIRMATIONS_READ_RATE_LIMIT_PER_MINUTE=1)) as client:
        assert _counts(client).status_code == 200
        assert _counts(client).status_code == 429


def test_disabled_the_routes_are_404() -> None:
    with _client(_settings(CONFIRMATIONS_ENABLED=False)) as client:
        _store(client)
        assert _confirm(client).status_code == 404
        assert _counts(client).status_code == 404


def test_app_check_guards_the_write_but_not_the_read() -> None:
    class Refusing:
        def verify(self, token: str) -> None:
            from app.services.app_check import InvalidAppCheckToken

            raise InvalidAppCheckToken

    settings = _settings(
        APP_CHECK_MODE="enforce-writes", FIREBASE_PROJECT_ID="ketoclub-test"
    )
    app = create_app(settings=settings)
    app.state.app_check = Refusing()
    with TestClient(app) as client:
        response = _confirm(client, headers=_headers(**{APP_CHECK_HEADER: "bad"}))
        assert response.status_code == 401
        assert response.json()["reason"] == "appCheckRequired"
        assert _counts(client).status_code == 200


# --- privacy ----------------------------------------------------------------------


def _engine(client: TestClient) -> Engine:
    engine: Engine = client.app.state.engine  # type: ignore[attr-defined]
    return engine


def test_no_install_id_reaches_a_table_a_log_or_a_body(
    caplog: pytest.LogCaptureFixture,
) -> None:
    with _client(_settings()) as client, caplog.at_level(logging.DEBUG):
        _store(client)
        bodies = [
            _confirm(client).text,
            _confirm(client).text,
            _counts(client).text,
        ]
        engine = _engine(client)
        with engine.connect() as connection:
            for table in inspect(engine).get_table_names():
                rows = connection.execute(text(f'SELECT * FROM "{table}"')).all()
                for row in rows:
                    assert _INSTALL_A not in repr(row), table
                    assert _INSTALL_A[:8] not in repr(row), table

    for body in bodies:
        assert _INSTALL_A not in body
    for record in caplog.records:
        message = record.getMessage()
        assert _INSTALL_A[:8] not in message
        assert "סטייק" not in message


def test_no_install_id_reaches_a_document() -> None:
    documents = InMemoryDocuments()
    app = create_app(settings=_settings())
    app.state.store = FirestoreStore(documents, store_settings())
    with TestClient(app) as client:
        _store(client)
        _confirm(client)

    assert documents.documents
    for path, document in documents.documents.items():
        assert _INSTALL_A not in path
        assert _INSTALL_A not in repr(document)
    marks = [path for path in documents.documents if path.startswith("confirmation_")]
    assert len(marks) == 2
