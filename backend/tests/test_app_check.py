"""Firebase App Check on the writes (D52, control 3).

Every route test uses :class:`FakeVerifier`: no token reaches Google. The
real verifier is tested against a patched firebase-admin, as
``test_account_identity.py`` tests the identity provider.
"""

import logging
from collections.abc import Iterator
from contextlib import contextmanager
from typing import Any, get_args

import firebase_admin
import httpx
import pytest
from fastapi.testclient import TestClient
from firebase_admin import app_check
from jwt import PyJWKClientConnectionError, PyJWKClientError
from pydantic import ValidationError

from app.accounts.identity import IdentityUnavailable, InvalidToken
from app.config import Settings
from app.main import create_app
from app.services.app_check import (
    APP_CHECK_HEADER,
    APP_CHECK_MODES,
    FIREBASE_APP_NAME,
    MAX_TOKEN_LENGTH,
    AppCheckUnavailable,
    FirebaseAppCheckVerifier,
    InvalidAppCheckToken,
    app_check_verifier_for,
    well_formed,
)
from app.services.metrics import APP_CHECK_STATUSES, Metrics
from tests.store_support import MIXED, menu

_INSTALL_ID = "0123456789abcdef0123456789abcdef"
_VALID = "appcheck.header.valid-signature"
_REFUSED = "appcheck.header.refused-signature"
_DOWN = "appcheck.header.keys-down"
_ID_TOKEN = "id.token.signature"
_UID = "firebase-uid-42"
_MENU_BODY: dict[str, Any] = {
    "source": "website",
    "platform_id": "inventa",
    "venue_name": "Inventa",
    "city": "Tel Aviv",
    # The Dart wire models, this venue's menu (#688).
    "menu": {**menu(), "venueRef": {"source": "website", "platformId": "inventa"}},
    "analysis": MIXED,
}


class FakeVerifier:
    """Accepts :data:`_VALID`, says Google is down for :data:`_DOWN`, and
    refuses anything else."""

    def __init__(self) -> None:
        self.verified: list[str] = []

    def verify(self, token: str) -> None:
        self.verified.append(token)
        if token == _DOWN:
            raise AppCheckUnavailable
        if token != _VALID:
            raise InvalidAppCheckToken


class FakeIdentity:
    """Accepts :data:`_ID_TOKEN` as :data:`_UID`."""

    def verify(self, id_token: str, *, check_revoked: bool = False) -> str:
        if id_token != _ID_TOKEN:
            raise InvalidToken
        return _UID

    def delete_user(self, uid: str) -> None:
        if uid != _UID:
            raise IdentityUnavailable


def _settings(**overrides: Any) -> Settings:
    values: dict[str, Any] = {
        "DATABASE_URL": "sqlite:///:memory:",
        "ADMIN_TOKEN": "",
        "FIREBASE_PROJECT_ID": "ketoclub-test",
        "RATE_LIMIT_PER_MINUTE": 100,
        "RATE_LIMIT_PER_DAY": 1000,
    }
    values.update(overrides)
    return Settings(**values)


@contextmanager
def _client(mode: str) -> Iterator[tuple[TestClient, FakeVerifier]]:
    app = create_app(settings=_settings(APP_CHECK_MODE=mode))
    fake = FakeVerifier()
    if app.state.app_check is not None:
        app.state.app_check = fake
    app.state.identity = FakeIdentity()
    with TestClient(app) as test_client:
        yield test_client, fake


def _headers(app_check_token: str | None = None, **extra: str) -> dict[str, str]:
    headers = {"X-KetoClub-Install-Id": _INSTALL_ID, **extra}
    if app_check_token is not None:
        headers[APP_CHECK_HEADER] = app_check_token
    return headers


def _upload(client: TestClient, token: str | None) -> httpx.Response:
    response: httpx.Response = client.post(
        "/v1/menus",
        json=_MENU_BODY,
        headers=_headers(token, Authorization=f"Bearer {_ID_TOKEN}"),
    )
    return response


def _counts(client: TestClient) -> dict[str, int]:
    metrics: Metrics = client.app.state.metrics  # type: ignore[attr-defined]
    counts: dict[str, int] = metrics.snapshot()["app_check"]
    return counts


# --- Settings ----------------------------------------------------------------


def test_the_setting_names_every_mode_and_defaults_to_off() -> None:
    annotation = Settings.model_fields["APP_CHECK_MODE"].annotation
    assert get_args(annotation) == APP_CHECK_MODES
    assert _settings().APP_CHECK_MODE == "off"


@pytest.mark.parametrize("mode", ["monitor", "enforce-writes"])
def test_a_mode_with_no_project_refuses_to_start(mode: str) -> None:
    with pytest.raises(ValidationError, match="FIREBASE_PROJECT_ID"):
        _settings(APP_CHECK_MODE=mode, FIREBASE_PROJECT_ID="  ")


def test_off_with_no_project_starts() -> None:
    assert _settings(FIREBASE_PROJECT_ID="").APP_CHECK_MODE == "off"


def test_no_verifier_when_off_or_without_a_project() -> None:
    assert app_check_verifier_for("off", "ketoclub-test") is None
    assert app_check_verifier_for("monitor", " ") is None
    verifier = app_check_verifier_for("enforce-writes", "ketoclub-test")
    assert isinstance(verifier, FirebaseAppCheckVerifier)


# --- off ---------------------------------------------------------------------


def test_off_reads_no_header_and_counts_nothing() -> None:
    with _client("off") as (client, fake):
        assert client.app.state.app_check is None  # type: ignore[attr-defined]
        assert _upload(client, None).status_code == 201
        assert _upload(client, _REFUSED).status_code == 200

        assert fake.verified == []
        assert _counts(client) == dict.fromkeys(APP_CHECK_STATUSES, 0)


# --- monitor -----------------------------------------------------------------


def test_monitor_counts_every_write_and_refuses_none() -> None:
    with _client("monitor") as (client, fake):
        statuses = [
            _upload(client, token).status_code
            for token in (_VALID, _VALID, _REFUSED, None, _DOWN, "has space")
        ]

        assert statuses == [201, 200, 200, 200, 200, 200]
        # A malformed token is invalid without asking Google.
        assert fake.verified == [_VALID, _VALID, _REFUSED, _DOWN]
        assert _counts(client) == {
            "valid": 2,
            "invalid": 2,
            "missing": 1,
            "unavailable": 1,
        }


def test_monitor_shows_the_counts_on_the_admin_route() -> None:
    token = "t" * 32
    app = create_app(settings=_settings(APP_CHECK_MODE="monitor", ADMIN_TOKEN=token))
    app.state.app_check = FakeVerifier()
    with TestClient(app) as client:
        _upload(client, None)
        response = client.get(
            "/v1/admin/metrics", headers={"Authorization": f"Bearer {token}"}
        )

    assert response.status_code == 200
    assert response.json()["metrics"]["app_check"]["missing"] == 1


def test_reads_and_analyses_are_never_checked() -> None:
    with _client("enforce-writes") as (client, fake):
        assert _upload(client, _VALID).status_code == 201
        before = _counts(client)

        read = client.get("/v1/menus/website/inventa", headers=_headers())
        classify = client.post(
            "/v1/classify",
            json={
                "menu": _MENU_BODY["menu"],
                "source": "website",
                "options": {},
            },
            headers=_headers(),
        )

        assert read.status_code == 200
        assert classify.status_code != 401
        assert _counts(client) == before
        assert fake.verified == [_VALID]


# --- enforce-writes ----------------------------------------------------------


@pytest.mark.parametrize("token", [None, "", _REFUSED, "x" * (MAX_TOKEN_LENGTH + 1)])
def test_enforce_refuses_an_upload_without_a_valid_token(token: str | None) -> None:
    with _client("enforce-writes") as (client, _):
        response = _upload(client, token)

    assert response.status_code == 401
    assert response.json()["reason"] == "appCheckRequired"


def test_enforce_takes_an_upload_with_a_valid_token() -> None:
    with _client("enforce-writes") as (client, _):
        assert _upload(client, _VALID).status_code == 201
        assert _counts(client)["valid"] == 1


def test_enforce_answers_503_when_the_keys_are_unavailable() -> None:
    with _client("enforce-writes") as (client, _):
        response = _upload(client, _DOWN)

    assert response.status_code == 503
    assert response.json()["reason"] == "appCheckUnavailable"


def test_enforce_refuses_before_the_body_is_read() -> None:
    with _client("enforce-writes") as (client, _):
        response = client.post("/v1/menus", content=b"not json", headers=_headers(None))

    assert response.status_code == 401
    assert response.json()["reason"] == "appCheckRequired"


def _account(token: str | None) -> dict[str, str]:
    return _headers(token, Authorization=f"Bearer {_ID_TOKEN}")


def test_enforce_guards_the_profile_write_only() -> None:
    with _client("enforce-writes") as (client, _):
        body = {"nickname": "Noa K", "anonymous": False}
        refused = client.put("/v1/me", json=body, headers=_account(None))
        saved = client.put("/v1/me", json=body, headers=_account(_VALID))
        read = client.get("/v1/me", headers=_account(None))
        deleted = client.delete("/v1/me", headers=_account(None))

    assert refused.status_code == 401
    # Not "unauthorized": that one tells the app the person is signed out.
    assert refused.json()["reason"] == "appCheckRequired"
    assert saved.status_code == 200
    assert read.status_code == 200
    assert deleted.status_code == 204


def test_enforce_guards_a_suggestion_but_not_its_reads() -> None:
    """#662: sending one is a write; one's own list and the public read
    are not."""
    with _client("enforce-writes") as (client, _):
        body = {"kind": "newRestaurant", "content": {"name": "Cafe Keto"}}
        refused = client.post("/v1/suggestions", json=body, headers=_account(None))
        sent = client.post("/v1/suggestions", json=body, headers=_account(_VALID))
        mine = client.get("/v1/suggestions/mine", headers=_account(None))
        shown = client.get(
            "/v1/suggestions",
            params={"source": "scan", "platform_id": "place/osm:node/1"},
            headers=_headers(None),
        )

    assert refused.status_code == 401
    assert refused.json()["reason"] == "appCheckRequired"
    assert sent.status_code == 201
    assert mine.status_code == 200
    assert shown.status_code == 200


def test_cors_lets_a_browser_send_the_header() -> None:
    with _client("monitor") as (client, _):
        response = client.options(
            "/v1/menus",
            headers={
                "Origin": "http://localhost:5000",
                "Access-Control-Request-Method": "POST",
                "Access-Control-Request-Headers": "x-firebase-appcheck",
            },
        )

    assert response.status_code == 200
    allowed = response.headers["access-control-allow-headers"].lower()
    assert "x-firebase-appcheck" in allowed


# --- Privacy -----------------------------------------------------------------


@pytest.mark.parametrize("mode", ["monitor", "enforce-writes"])
def test_no_token_reaches_a_log_line_or_a_body(
    mode: str, caplog: pytest.LogCaptureFixture
) -> None:
    caplog.set_level(logging.DEBUG)
    with _client(mode) as (client, _):
        bodies = [_upload(client, token).text for token in (_VALID, _REFUSED, _DOWN)]
        bodies.append(
            client.put(
                "/v1/me",
                json={"nickname": None, "anonymous": True},
                headers=_account(_REFUSED),
            ).text
        )

    logged = "\n".join(
        f"{record.getMessage()} {record.args!r}" for record in caplog.records
    )
    for secret in (_VALID, _REFUSED, _DOWN, "appcheck.header", "signature"):
        assert secret not in logged
        assert all(secret not in body for body in bodies)


# --- The real verifier, over a patched firebase-admin ----------------------


@pytest.fixture(autouse=True)
def _no_leftover_app() -> Iterator[None]:
    yield
    try:
        firebase_admin.delete_app(firebase_admin.get_app(FIREBASE_APP_NAME))
    except ValueError:
        pass


def _verify_token(result: Any) -> Any:
    def verify(token: str, app: Any = None, **_: Any) -> Any:
        assert app.name == FIREBASE_APP_NAME
        assert app.project_id == "ketoclub-test"
        if isinstance(result, BaseException):
            raise result
        return result

    return verify


def test_construction_initialises_nothing() -> None:
    FirebaseAppCheckVerifier("ketoclub-test")

    with pytest.raises(ValueError):
        firebase_admin.get_app(FIREBASE_APP_NAME)


def test_a_valid_token_passes(monkeypatch: pytest.MonkeyPatch) -> None:
    monkeypatch.setattr(app_check, "verify_token", _verify_token({"sub": "1:app"}))
    verifier = FirebaseAppCheckVerifier("ketoclub-test")

    verifier.verify(_VALID)
    # The named app is made once and reused.
    verifier.verify(_VALID)


def test_an_existing_named_app_is_reused(monkeypatch: pytest.MonkeyPatch) -> None:
    firebase_admin.initialize_app(
        options={"projectId": "ketoclub-test"}, name=FIREBASE_APP_NAME
    )
    monkeypatch.setattr(app_check, "verify_token", _verify_token({"sub": "1:app"}))

    FirebaseAppCheckVerifier("ketoclub-test").verify(_VALID)


@pytest.mark.parametrize(
    "result",
    [
        ValueError("Verifying App Check token failed: appcheck.header"),
        PyJWKClientError("Unable to find a signing key that matches"),
        {"sub": ""},
        {},
        ["not", "a", "dict"],
    ],
)
def test_a_refused_token_is_invalid(
    monkeypatch: pytest.MonkeyPatch, result: Any
) -> None:
    monkeypatch.setattr(app_check, "verify_token", _verify_token(result))

    with pytest.raises(InvalidAppCheckToken) as raised:
        FirebaseAppCheckVerifier("ketoclub-test").verify(_REFUSED)
    # The exception carries nothing of the token or the SDK's message.
    assert raised.value.args == ()
    assert raised.value.__cause__ is None


@pytest.mark.parametrize(
    "error",
    [PyJWKClientConnectionError("keys down"), RuntimeError("no credentials")],
)
def test_google_being_down_is_unavailable(
    monkeypatch: pytest.MonkeyPatch,
    caplog: pytest.LogCaptureFixture,
    error: Exception,
) -> None:
    monkeypatch.setattr(app_check, "verify_token", _verify_token(error))
    caplog.set_level(logging.WARNING)

    with pytest.raises(AppCheckUnavailable):
        FirebaseAppCheckVerifier("ketoclub-test").verify(_DOWN)
    assert _DOWN not in caplog.text


def test_well_formed() -> None:
    assert well_formed("a.b.c")
    assert not well_formed(None)
    assert not well_formed("")
    assert not well_formed("a b")
    assert not well_formed("a\tb")
    assert well_formed("x" * MAX_TOKEN_LENGTH)
    assert not well_formed("x" * (MAX_TOKEN_LENGTH + 1))


def test_the_counter_drops_an_unknown_status() -> None:
    metrics = Metrics()
    metrics.count_app_check("valid")
    metrics.count_app_check("someone's token")

    assert metrics.snapshot()["app_check"] == {
        "valid": 1,
        "invalid": 0,
        "missing": 0,
        "unavailable": 0,
    }


def test_a_firebase_that_will_not_start_is_unavailable(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    def refuse(*_: Any, **__: Any) -> Any:
        raise ValueError("bad project")

    monkeypatch.setattr(firebase_admin, "initialize_app", refuse)

    with pytest.raises(AppCheckUnavailable):
        FirebaseAppCheckVerifier("ketoclub-test").verify(_VALID)
