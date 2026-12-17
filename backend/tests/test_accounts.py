"""The account routes and ``require_user`` (D50, #658, #663).

Every test uses :class:`FakeIdentity`: no token reaches Google and
firebase-admin is never initialised here (``test_account_identity.py``
covers the real provider against a patched SDK).
"""

import logging
from collections.abc import Iterator
from contextlib import contextmanager
from typing import Any

import pytest
from fastapi.testclient import TestClient
from sqlalchemy import inspect

from app.accounts.identity import IdentityUnavailable, InvalidToken
from app.config import Settings
from app.main import create_app

_INSTALL_ID = "0123456789abcdef0123456789abcdef"
_TOKEN = "header.payload.signature"
_UID = "firebase-uid-123"
_HEADERS = {
    "X-KetoClub-Install-Id": _INSTALL_ID,
    "Authorization": f"Bearer {_TOKEN}",
}


class FakeIdentity:
    """Accepts :data:`_TOKEN` as :data:`_UID`; records deletions and
    whether each check asked about revocation. A token in ``revoked``
    passes the local check and fails the revocation one, as Firebase's
    does."""

    def __init__(self) -> None:
        self.tokens: dict[str, str] = {_TOKEN: _UID}
        self.revoked: set[str] = set()
        self.unavailable = False
        self.deletion_unavailable = False
        self.deleted: list[str] = []
        self.verified: list[str] = []
        self.revocation_checks: list[bool] = []

    def verify(self, id_token: str, *, check_revoked: bool = False) -> str:
        self.verified.append(id_token)
        self.revocation_checks.append(check_revoked)
        if self.unavailable:
            raise IdentityUnavailable
        uid = self.tokens.get(id_token)
        if uid is None or (check_revoked and id_token in self.revoked):
            raise InvalidToken
        return uid

    def delete_user(self, uid: str) -> None:
        if self.deletion_unavailable:
            raise IdentityUnavailable
        self.deleted.append(uid)


def _settings(**overrides: Any) -> Settings:
    values: dict[str, Any] = {
        "DATABASE_URL": "sqlite:///:memory:",
        "ADMIN_TOKEN": "",
        "FIREBASE_PROJECT_ID": "ketoclub-test",
    }
    values.update(overrides)
    return Settings(**values)


@contextmanager
def _client(
    settings: Settings | None = None, identity: FakeIdentity | None = None
) -> Iterator[tuple[TestClient, FakeIdentity]]:
    app = create_app(settings=settings or _settings())
    fake = identity or FakeIdentity()
    if app.state.identity is not None:
        app.state.identity = fake
    with TestClient(app) as test_client:
        yield test_client, fake


def _users(client: TestClient, method: str, *args: object) -> object:
    """Calls the app's user repository on the client's own event loop."""
    assert client.portal is not None
    users = client.app.state.users  # type: ignore[attr-defined]
    return client.portal.call(getattr(users, method), *args)


@pytest.fixture
def account() -> Iterator[tuple[TestClient, FakeIdentity]]:
    with _client() as pair:
        yield pair


# --- GET /v1/me -------------------------------------------------------------


def test_the_first_get_makes_an_anonymous_profile(
    account: tuple[TestClient, FakeIdentity],
) -> None:
    client, _ = account
    response = client.get("/v1/me", headers=_HEADERS)

    assert response.status_code == 200
    body = response.json()
    assert body["nickname"] is None
    assert body["anonymous"] is True
    assert body["created_at"]
    assert set(body) == {"nickname", "anonymous", "created_at"}
    assert response.headers["Cache-Control"] == "no-store"
    assert _users(client, "count") == 1


def test_a_second_get_answers_the_same_profile(
    account: tuple[TestClient, FakeIdentity],
) -> None:
    client, _ = account
    first = client.get("/v1/me", headers=_HEADERS).json()
    second = client.get("/v1/me", headers=_HEADERS).json()

    assert first == second


def test_no_answer_names_the_uid(account: tuple[TestClient, FakeIdentity]) -> None:
    client, _ = account
    assert _UID not in client.get("/v1/me", headers=_HEADERS).text
    put = client.put(
        "/v1/me", headers=_HEADERS, json={"nickname": "Noa", "anonymous": False}
    )
    assert _UID not in put.text


# --- PUT /v1/me -------------------------------------------------------------


def test_a_nickname_is_saved_and_read_back(
    account: tuple[TestClient, FakeIdentity],
) -> None:
    client, _ = account
    response = client.put(
        "/v1/me",
        headers=_HEADERS,
        json={"nickname": "  קטו_נועה  ", "anonymous": False},
    )

    assert response.status_code == 200
    assert response.json()["nickname"] == "קטו_נועה"
    assert response.json()["anonymous"] is False
    assert client.get("/v1/me", headers=_HEADERS).json()["nickname"] == "קטו_נועה"


def test_anonymous_keeps_a_nickname_unused(
    account: tuple[TestClient, FakeIdentity],
) -> None:
    client, _ = account
    client.put("/v1/me", headers=_HEADERS, json={"nickname": "Noa", "anonymous": False})
    response = client.put(
        "/v1/me", headers=_HEADERS, json={"nickname": "Noa", "anonymous": True}
    )

    assert response.json() == {**response.json(), "nickname": "Noa", "anonymous": True}


def test_anonymous_with_no_nickname_clears_it(
    account: tuple[TestClient, FakeIdentity],
) -> None:
    client, _ = account
    client.put("/v1/me", headers=_HEADERS, json={"nickname": "Noa", "anonymous": False})
    response = client.put(
        "/v1/me", headers=_HEADERS, json={"nickname": " ", "anonymous": True}
    )

    assert response.status_code == 200
    assert response.json()["nickname"] is None


def test_put_makes_the_profile_when_there_is_none(
    account: tuple[TestClient, FakeIdentity],
) -> None:
    client, _ = account
    response = client.put("/v1/me", headers=_HEADERS, json={"anonymous": True})

    assert response.status_code == 200
    assert response.json()["anonymous"] is True


def test_showing_a_name_needs_a_nickname(
    account: tuple[TestClient, FakeIdentity],
) -> None:
    client, _ = account
    response = client.put("/v1/me", headers=_HEADERS, json={"anonymous": False})

    assert response.status_code == 422
    assert response.json() == {"reason": "nicknameRequired", "status_code": 422}


@pytest.mark.parametrize(
    ("nickname", "reason"),
    [
        ("ab", "nicknameTooShort"),
        ("a" * 25, "nicknameTooLong"),
        ("noa!", "nicknameCharacters"),
        ("Keto Club", "nicknameReserved"),
    ],
)
def test_a_refused_nickname_is_422_with_its_reason(
    account: tuple[TestClient, FakeIdentity], nickname: str, reason: str
) -> None:
    client, _ = account
    response = client.put(
        "/v1/me", headers=_HEADERS, json={"nickname": nickname, "anonymous": False}
    )

    assert response.status_code == 422
    assert response.json()["reason"] == reason


def test_an_unknown_field_is_refused(
    account: tuple[TestClient, FakeIdentity],
) -> None:
    client, _ = account
    response = client.put(
        "/v1/me",
        headers=_HEADERS,
        json={"anonymous": True, "email": "someone@example.com"},
    )

    assert response.status_code == 422


def _oversized_profile(settings: Settings) -> bytes:
    """A valid profile padded past ``QUERY_MAX_BODY_BYTES``."""
    raw = b'{"anonymous": true}'
    return raw + b" " * (settings.QUERY_MAX_BODY_BYTES + 1 - len(raw))


def test_an_oversized_profile_body_is_413(
    account: tuple[TestClient, FakeIdentity],
) -> None:
    client, _ = account
    raw = _oversized_profile(client.app.state.settings)  # type: ignore[attr-defined]

    def chunks() -> Iterator[bytes]:
        for start in range(0, len(raw), 16_384):
            yield raw[start : start + 16_384]

    declared = client.put("/v1/me", content=raw, headers=_HEADERS)
    streamed = client.put("/v1/me", content=chunks(), headers=_HEADERS)

    for response in (declared, streamed):
        assert response.status_code == 413
        assert response.json() == {"reason": "payloadTooLarge", "status_code": 413}
    assert _users(client, "count") == 0


def test_the_body_is_read_only_after_every_check(
    account: tuple[TestClient, FakeIdentity],
) -> None:
    """A body FastAPI parsed for the route was parsed whole before the
    install id, the rate limit or the token were looked at: a malformed or
    oversized body with no credential at all was read. Now each check
    answers first, and only a signed-in sender's body is read."""
    client, identity = account
    malformed = b"{not json"
    oversized = _oversized_profile(client.app.state.settings)  # type: ignore[attr-defined]
    json_type = {"Content-Type": "application/json"}
    no_token = {**json_type, "X-KetoClub-Install-Id": _INSTALL_ID}

    for body in (malformed, oversized):
        no_install_id = client.put("/v1/me", content=body, headers=json_type)
        assert no_install_id.status_code == 400
        assert no_install_id.json() == {"reason": "badResponse", "status_code": 400}
        unsigned = client.put("/v1/me", content=body, headers=no_token)
        assert unsigned.status_code == 401
        assert unsigned.json() == {"reason": "unauthorized", "status_code": 401}
    signed_in = client.put(
        "/v1/me", content=malformed, headers={**_HEADERS, **json_type}
    )

    assert signed_in.status_code == 422
    assert signed_in.json()["detail"][0]["loc"][0] == "body"
    assert identity.verified == [_TOKEN]


def test_put_still_documents_its_body(
    account: tuple[TestClient, FakeIdentity],
) -> None:
    client, _ = account
    put = client.get("/openapi.json").json()["paths"]["/v1/me"]["put"]
    schema = put["requestBody"]["content"]["application/json"]["schema"]

    assert set(schema["properties"]) == {"nickname", "anonymous"}
    assert "413" in put["responses"]


# --- DELETE /v1/me ----------------------------------------------------------


def test_delete_removes_the_profile_and_the_firebase_user(
    account: tuple[TestClient, FakeIdentity],
) -> None:
    client, identity = account
    client.put("/v1/me", headers=_HEADERS, json={"nickname": "Noa", "anonymous": False})

    response = client.delete("/v1/me", headers=_HEADERS)

    assert response.status_code == 204
    assert response.content == b""
    assert identity.deleted == [_UID]
    assert _users(client, "get", _UID) is None


def test_delete_with_no_profile_still_deletes_the_firebase_user(
    account: tuple[TestClient, FakeIdentity],
) -> None:
    client, identity = account
    assert client.delete("/v1/me", headers=_HEADERS).status_code == 204
    assert identity.deleted == [_UID]


def test_a_failed_firebase_deletion_is_503_and_can_be_repeated(
    account: tuple[TestClient, FakeIdentity],
) -> None:
    client, identity = account
    client.put("/v1/me", headers=_HEADERS, json={"nickname": "Noa", "anonymous": False})
    identity.deletion_unavailable = True

    failed = client.delete("/v1/me", headers=_HEADERS)

    assert failed.status_code == 503
    assert failed.json()["reason"] == "identityUnavailable"
    assert _users(client, "get", _UID) is None
    identity.deletion_unavailable = False
    assert client.delete("/v1/me", headers=_HEADERS).status_code == 204
    assert identity.deleted == [_UID]


# --- require_user -----------------------------------------------------------


@pytest.mark.parametrize(
    "authorization",
    [
        None,
        "",
        "Bearer",
        "Bearer ",
        f"Basic {_TOKEN}",
        _TOKEN,
        "Bearer not-a-known-token",
        f"Bearer {_TOKEN} extra",
        "Bearer " + "x" * 5000,
    ],
)
def test_without_a_valid_bearer_token_every_route_is_401(
    account: tuple[TestClient, FakeIdentity], authorization: str | None
) -> None:
    client, _ = account
    headers = {"X-KetoClub-Install-Id": _INSTALL_ID}
    if authorization is not None:
        headers["Authorization"] = authorization
    for method in ("GET", "PUT", "DELETE"):
        response = client.request(
            method, "/v1/me", headers=headers, json={"anonymous": True}
        )
        assert response.status_code == 401, method
        assert response.json() == {"reason": "unauthorized", "status_code": 401}


def test_writes_and_deletion_ask_firebase_about_revocation_reads_do_not(
    account: tuple[TestClient, FakeIdentity],
) -> None:
    client, identity = account
    client.get("/v1/me", headers=_HEADERS)
    client.put("/v1/me", headers=_HEADERS, json={"anonymous": True})
    client.delete("/v1/me", headers=_HEADERS)

    assert identity.revocation_checks == [False, True, True]


def test_a_revoked_token_is_401_on_a_write_and_on_deletion(
    account: tuple[TestClient, FakeIdentity],
) -> None:
    client, identity = account
    client.put("/v1/me", headers=_HEADERS, json={"nickname": "Noa", "anonymous": False})
    identity.revoked.add(_TOKEN)

    put = client.put("/v1/me", headers=_HEADERS, json={"anonymous": True})
    delete = client.delete("/v1/me", headers=_HEADERS)
    # A read keeps the local check (D52): the token still verifies there.
    read = client.get("/v1/me", headers=_HEADERS)

    for refused in (put, delete):
        assert refused.status_code == 401
        assert refused.json() == {"reason": "unauthorized", "status_code": 401}
    assert identity.deleted == []
    assert read.status_code == 200
    assert read.json()["nickname"] == "Noa"


def test_the_scheme_is_read_in_any_case(
    account: tuple[TestClient, FakeIdentity],
) -> None:
    client, _ = account
    headers = {**_HEADERS, "Authorization": f"bearer {_TOKEN}"}
    assert client.get("/v1/me", headers=headers).status_code == 200


@pytest.mark.parametrize(
    "install_id", [None, "nope", _INSTALL_ID.upper()], ids=["missing", "bad", "caps"]
)
def test_an_install_id_is_needed(
    account: tuple[TestClient, FakeIdentity], install_id: str | None
) -> None:
    client, identity = account
    headers = {"Authorization": f"Bearer {_TOKEN}"}
    if install_id is not None:
        headers["X-KetoClub-Install-Id"] = install_id
    response = client.get("/v1/me", headers=headers)

    assert response.status_code == 400
    assert identity.verified == []


def test_the_identity_service_being_down_is_503(
    account: tuple[TestClient, FakeIdentity],
) -> None:
    client, identity = account
    identity.unavailable = True
    response = client.get("/v1/me", headers=_HEADERS)

    assert response.status_code == 503
    assert response.json()["reason"] == "identityUnavailable"


def test_no_firebase_project_is_503_not_configured() -> None:
    with _client(_settings(FIREBASE_PROJECT_ID="  ")) as (client, identity):
        response = client.get("/v1/me", headers=_HEADERS)

    assert response.status_code == 503
    assert response.json() == {"reason": "notConfigured", "status_code": 503}
    assert identity.verified == []


def test_the_limit_is_spent_before_the_token_is_checked() -> None:
    with _client(_settings(ACCOUNT_RATE_LIMIT_PER_MINUTE=2)) as (client, identity):
        bad = {**_HEADERS, "Authorization": "Bearer wrong"}
        assert client.get("/v1/me", headers=bad).status_code == 401
        assert client.get("/v1/me", headers=_HEADERS).status_code == 200
        limited = client.get("/v1/me", headers=_HEADERS)
        other = client.get(
            "/v1/me", headers={**_HEADERS, "X-KetoClub-Install-Id": "f" * 32}
        )

    assert limited.status_code == 429
    assert limited.json()["reason"] == "rateLimited"
    assert other.status_code == 200
    assert identity.verified == ["wrong", _TOKEN, _TOKEN]


def test_disabled_accounts_are_404() -> None:
    with _client(_settings(ACCOUNTS_ENABLED=False)) as (client, _):
        response = client.get("/v1/me", headers=_HEADERS)

    assert response.status_code == 404
    assert "reason" not in response.json()


# --- the Authorization header stays refused everywhere else -------------------


def test_routes_before_d50_still_refuse_an_authorization_header(
    account: tuple[TestClient, FakeIdentity],
) -> None:
    client, identity = account
    headers = {**_HEADERS}
    restaurants = client.get("/v1/restaurants?bbox=34,32,35,33", headers=headers)
    stored = client.get("/v1/menus/website/x", headers=headers)

    assert restaurants.status_code == 400
    assert stored.status_code == 400
    assert identity.verified == []


_IGNORE_AUTHORIZATION = frozenset({"/health", "/website/fetch"})
"""Routes that neither refuse nor read an ``Authorization`` header, as
before D50: the header is ignored there."""


def test_every_route_but_the_account_and_admin_ones_refuses_authorization() -> None:
    """A new route must choose: ``reject_authorization`` or
    ``require_user``. Only ``/me`` and ``/admin/*`` read the header."""
    import importlib
    import pkgutil

    from fastapi import APIRouter
    from fastapi.routing import APIRoute

    import app.routers
    from app.accounts.dependencies import optional_authorization, require_user
    from app.routers.admin import require_admin
    from app.services.auth import reject_authorization

    readers: list[str] = []
    checked = 0
    for info in pkgutil.iter_modules(app.routers.__path__):
        module = importlib.import_module(f"app.routers.{info.name}")
        router = getattr(module, "router", None)
        if not isinstance(router, APIRouter):
            continue
        router_calls = {depends.dependency for depends in router.dependencies}
        for route in router.routes:
            if not isinstance(route, APIRoute):
                continue
            calls = router_calls | {
                dependant.call for dependant in route.dependant.dependencies
            }
            if (
                require_user in calls
                or require_admin in calls
                or optional_authorization in calls
            ):
                readers.append(route.path)
                continue
            if route.path in _IGNORE_AUTHORIZATION:
                continue
            checked += 1
            assert reject_authorization in calls, route.path

    assert sorted(set(readers)) == [
        "/admin/contributions/{contribution_id}",
        "/admin/contributions/{contribution_id}/author-trust",
        "/admin/contributions/{contribution_id}/review",
        "/admin/log",
        "/admin/metrics",
        "/admin/queue",
        "/admin/seed-menus",
        "/admin/trusted",
        "/admin/trusted/{handle}",
        "/me",
        # D62: an upload to the shared store needs an account.
        "/menus",
        # D63: a report may carry a token, to say a trusted account sent it.
        "/reports",
        "/suggestions",
        "/suggestions/mine",
    ]
    assert checked >= 10


def test_cors_lets_the_app_send_a_token_to_the_account_routes(
    account: tuple[TestClient, FakeIdentity],
) -> None:
    client, _ = account
    response = client.options(
        "/v1/me",
        headers={
            "Origin": "http://localhost:5000",
            "Access-Control-Request-Method": "DELETE",
            "Access-Control-Request-Headers": "authorization,x-ketoclub-install-id",
        },
    )

    assert response.status_code == 200
    assert "DELETE" in response.headers["access-control-allow-methods"]
    assert "authorization" in response.headers["access-control-allow-headers"].lower()


def test_cors_refuses_another_origin(
    account: tuple[TestClient, FakeIdentity],
) -> None:
    client, _ = account
    response = client.options(
        "/v1/me",
        headers={
            "Origin": "https://evil.example",
            "Access-Control-Request-Method": "GET",
            "Access-Control-Request-Headers": "authorization",
        },
    )

    assert "access-control-allow-origin" not in response.headers


# --- privacy ----------------------------------------------------------------


def test_no_log_line_carries_the_token_or_the_uid(
    caplog: pytest.LogCaptureFixture,
) -> None:
    with caplog.at_level(logging.DEBUG), _client() as (client, _):
        client.get("/v1/me", headers=_HEADERS)
        client.put(
            "/v1/me", headers=_HEADERS, json={"nickname": "Noa", "anonymous": False}
        )
        client.delete("/v1/me", headers=_HEADERS)

    for record in caplog.records:
        rendered = record.getMessage()
        assert _TOKEN not in rendered
        assert _UID not in rendered
        assert _INSTALL_ID[:8] not in rendered


def test_the_users_table_has_no_column_for_an_install_id_or_an_email(
    account: tuple[TestClient, FakeIdentity],
) -> None:
    client, _ = account
    engine = client.app.state.engine  # type: ignore[attr-defined]
    columns = {
        column["name"] for column in inspect(engine).get_columns("user_accounts")
    }

    assert columns == {"uid", "nickname", "anonymous", "created_at", "trusted_at"}
