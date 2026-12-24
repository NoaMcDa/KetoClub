"""``/v1/me/history`` (D104, #658): the sync of a person's own history."""

import logging
from collections.abc import Iterator
from contextlib import contextmanager
from datetime import UTC, datetime, timedelta
from types import SimpleNamespace
from typing import Any

import pytest
from fastapi.testclient import TestClient

from app.history.access import KEPT_AFTER_PASS, history_access
from app.history.items import HISTORY_MAX_BODY_BYTES
from app.main import create_app
from app.routers.history import account_mark
from tests.constants import settings_with
from tests.test_accounts import FakeIdentity

_URL = "/v1/me/history"
_NOA = {"Authorization": "Bearer header.payload.signature"}
_UID = "firebase-uid-123"
_DANA = {"Authorization": "Bearer dana"}
_LIKE: dict[str, Any] = {
    "source": "website",
    "platformId": "https://grill.example",
    "kind": "like",
    "changedAt": "2026-12-01T12:00:00Z",
    "placeName": "גריל",
    "value": {},
}


class _Passes:
    def __init__(self, ends_at: datetime | None) -> None:
        self.ends_at = ends_at

    async def pass_ends_at(self, uid: str) -> datetime | None:
        return self.ends_at


class _SettingsWithPasses:
    """The app's settings with ``MENU_PASS`` on (D105)."""

    MENU_PASS = True

    def __init__(self, settings: Any) -> None:
        self._settings = settings

    def __getattr__(self, name: str) -> Any:
        return getattr(self._settings, name)


def _sell_passes(state: Any, passes: _Passes) -> None:
    state.settings = _SettingsWithPasses(state.settings)
    state.passes = passes


@contextmanager
def _client(**overrides: Any) -> Iterator[TestClient]:
    values: dict[str, Any] = {
        "DATABASE_URL": "sqlite:///:memory:",
        "FIREBASE_PROJECT_ID": "ketoclub-test",
        "HISTORY_SYNC": True,
        **overrides,
    }
    app = create_app(settings=settings_with(**values))
    identity = FakeIdentity()
    identity.tokens["dana"] = "dana-uid"
    app.state.identity = identity
    with TestClient(app) as client:
        yield client


@pytest.fixture
def client() -> Iterator[TestClient]:
    with _client() as opened:
        yield opened


def _post(client: TestClient, *changes: dict[str, Any], **body: Any) -> Any:
    headers = body.pop("headers", _NOA)
    return client.post(_URL, headers=headers, json={"changes": list(changes), **body})


def test_two_devices_see_the_same_history(client: TestClient) -> None:
    empty = client.get(_URL, headers=_NOA)
    assert empty.status_code == 200
    assert empty.json() == {
        "account": account_mark(_UID),
        "copy_id": None,
        "stopped": False,
        "items": [],
    }

    sent = _post(client, _LIKE, start=True)
    read = client.get(_URL, headers=_NOA)

    assert sent.status_code == 200
    assert sent.json() == read.json()
    assert read.json()["items"] == [{**_LIKE, "key": ""}]
    assert read.headers["Cache-Control"] == "no-store"
    assert _UID not in read.text


def test_one_person_never_sees_anothers(client: TestClient) -> None:
    _post(client, _LIKE)
    assert client.get(_URL, headers=_DANA).json()["items"] == []


def test_a_device_of_another_account_is_refused_before_the_merge(
    client: TestClient,
) -> None:
    refused = _post(client, _LIKE, account=account_mark(_UID), headers=_DANA)
    assert refused.status_code == 409
    assert refused.json()["reason"] == "otherAccount"
    assert client.get(_URL, headers=_DANA).json()["copy_id"] is None
    assert _post(client, _LIKE, account=account_mark(_UID)).status_code == 200


def test_deleting_the_copy_stops_the_other_device(client: TestClient) -> None:
    _post(client, _LIKE)
    assert client.delete(_URL, headers=_NOA).status_code == 204

    answer = _post(client, _LIKE).json()
    assert (answer["stopped"], answer["items"]) == (True, [])
    assert _post(client, _LIKE, start=True).json()["stopped"] is False


def test_deleting_the_account_deletes_the_history(client: TestClient) -> None:
    _post(client, _LIKE)
    assert client.delete("/v1/me", headers=_NOA).status_code == 204
    answer = client.get(_URL, headers=_NOA).json()
    assert (answer["copy_id"], answer["stopped"]) == (None, False)


def test_off_takes_and_answers_nothing_but_still_deletes() -> None:
    with _client(HISTORY_SYNC=False) as client:
        for response in (client.get(_URL, headers=_NOA), _post(client, _LIKE)):
            assert response.status_code == 503
            assert response.json()["reason"] == "notConfigured"
        assert client.delete(_URL, headers=_NOA).status_code == 204


def test_it_is_off_unless_asked() -> None:
    assert settings_with().HISTORY_SYNC is False


def test_every_method_needs_a_signed_in_person(client: TestClient) -> None:
    for method in ("GET", "POST", "DELETE"):
        response = client.request(method, _URL, json={"changes": []})
        assert response.status_code == 401, method


@pytest.mark.parametrize(
    "wrong",
    [
        {"kind": "visit"},
        {"kind": "diet"},
        {"source": "../x"},
        {"platformId": ""},
        {"changedAt": "2026-12-01T12:00:00"},
        {"value": {"diet": "keto"}},
        {"value": {"note": "x" * 1_001}},
        {"email": "a@example.com"},
    ],
)
def test_anything_else_is_refused(client: TestClient, wrong: dict[str, Any]) -> None:
    assert _post(client, {**_LIKE, **wrong}).status_code == 422


def test_a_body_or_a_history_too_large_is_413(client: TestClient) -> None:
    headers = {**_NOA, "Content-Type": "application/json"}
    body = b" " * (HISTORY_MAX_BODY_BYTES + 1)
    assert client.post(_URL, content=body, headers=headers).status_code == 413

    note = "ש" * 200
    for part in range(2):
        changes = [
            {**_LIKE, "kind": "note", "key": f"{part}-{n}", "value": {"note": note}}
            for n in range(700)
        ]
        last = _post(client, *changes)
    assert last.status_code == 413
    assert last.json()["reason"] == "historyFull"


def test_only_a_change_spends_the_write_cap() -> None:
    with _client(MENU_STORE_WRITES_PER_HOUR=1) as client:
        for _ in range(3):
            assert _post(client, _LIKE).status_code == 200
        other = {**_LIKE, "platformId": "https://other.example"}
        refused = _post(client, other)
        assert refused.status_code == 429
        assert refused.json()["reason"] == "storeRateLimited"
        # Deleting one's own copy is never refused.
        assert client.delete(_URL, headers=_NOA).status_code == 204


def test_after_the_pass_nothing_is_taken_and_the_copy_can_be_read(
    client: TestClient,
) -> None:
    state: Any = client.app.state  # type: ignore[attr-defined]
    passes = _Passes(datetime.now(UTC) + timedelta(days=1))
    _sell_passes(state, passes)
    assert _post(client, _LIKE).status_code == 200

    passes.ends_at = datetime.now(UTC) - timedelta(days=1)
    refused = _post(client, _LIKE)
    assert refused.status_code == 403
    assert refused.json()["reason"] == "passRequired"
    assert len(client.get(_URL, headers=_NOA).json()["items"]) == 1


def test_a_renewed_pass_keeps_the_copy_longer(client: TestClient) -> None:
    state: Any = client.app.state  # type: ignore[attr-defined]
    passes = _Passes(datetime.now(UTC) + timedelta(days=1))
    _sell_passes(state, passes)
    _post(client, _LIKE)
    passes.ends_at = datetime.now(UTC) + timedelta(days=30)
    client.get(_URL, headers=_NOA)

    assert client.portal is not None
    record = client.portal.call(state.history.get, _UID, datetime.now(UTC))
    assert record.expires_at == passes.ends_at + KEPT_AFTER_PASS


def test_the_code_of_a_real_pass_opens_the_sync() -> None:
    """Against the store of D105 itself, and not the stand-in above."""
    with _client(MENU_PASS=True) as client:
        state: Any = client.app.state  # type: ignore[attr-defined]
        assert _post(client, _LIKE).status_code == 403

        assert client.portal is not None
        code = client.portal.call(state.passes.make_code, "days30", datetime.now(UTC))
        opened = client.post("/v1/me/pass", json={"code": code}, headers=_NOA)
        assert opened.status_code == 200

        assert _post(client, _LIKE).status_code == 200
        ends_at = client.portal.call(state.passes.pass_ends_at, _UID)
        record = client.portal.call(state.history.get, _UID, datetime.now(UTC))
        assert record.expires_at == ends_at + KEPT_AFTER_PASS


async def test_who_may_sync() -> None:
    now = datetime.now(UTC)
    state: Any = SimpleNamespace(settings=SimpleNamespace(), passes=_Passes(None))
    assert (await history_access(state, _UID, now)).may_write
    state.settings.MENU_PASS = True
    assert not (await history_access(state, _UID, now)).may_write


def test_no_log_line_names_the_person_or_the_item(
    client: TestClient, caplog: pytest.LogCaptureFixture
) -> None:
    with caplog.at_level(logging.INFO):
        _post(client, _LIKE)
        client.delete(_URL, headers=_NOA)
    for secret in (_UID, account_mark(_UID), "grill.example", "גריל"):
        assert secret not in caplog.text
