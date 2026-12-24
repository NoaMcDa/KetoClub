"""Reports and the operator's review queue (#660): ``POST /v1/reports`` and
``/v1/admin/queue``, ``/v1/admin/contributions/*`` and ``/v1/admin/log``."""

import json
import logging
from collections.abc import Iterator
from datetime import UTC, datetime, timedelta
from typing import Any

import pytest
from fastapi.testclient import TestClient

from app.config import Settings
from app.main import create_app
from app.moderation.contributions import Target, restaurant_report_id
from app.store import geohash
from tests.constants import settings_with
from tests.server_engine import sign_in, trust_uploader
from tests.store_support import MIXED, TEL_AVIV, menu

_INSTALL_ID = "0123456789abcdef0123456789abcdef"
_ADMIN_TOKEN = "a-test-admin-token-of-at-least-32-characters"
_PUBLIC = {"X-KetoClub-Install-Id": _INSTALL_ID}
_ADMIN = {"Authorization": f"Bearer {_ADMIN_TOKEN}"}
_PLACE = {"source": "scan", "platform_id": "place/osm:node/42"}


def _settings(**overrides: Any) -> Settings:
    values: dict[str, Any] = {
        "DATABASE_URL": "sqlite:///:memory:",
        "ADMIN_TOKEN": _ADMIN_TOKEN,
    }
    values.update(overrides)
    return settings_with(**values)


@pytest.fixture
def client() -> Iterator[TestClient]:
    with TestClient(create_app(settings=_settings())) as test_client:
        yield test_client


def _call(client: TestClient, name: str, method: str, *args: Any, **kwargs: Any) -> Any:
    """Calls ``app.state.<name>.<method>`` on the client's own event loop."""
    assert client.portal is not None
    target = getattr(client.app.state, name)  # type: ignore[attr-defined]
    if kwargs:
        return client.portal.call(lambda: getattr(target, method)(*args, **kwargs))
    return client.portal.call(getattr(target, method), *args)


def _put_restaurant(
    client: TestClient,
    *,
    platform_id: str = "place/osm:node/42",
    at: tuple[float, float] | None = TEL_AVIV,
) -> None:
    assert client.portal is not None
    store = client.app.state.store  # type: ignore[attr-defined]
    client.portal.call(
        lambda: store.menus.upsert(
            source="scan",
            platform_id=platform_id,
            venue_name="Hamosad",
            city="Tel Aviv",
            menu=menu(),
            analysis=MIXED,
            now=datetime.now(UTC),
            latitude=None if at is None else at[0],
            longitude=None if at is None else at[1],
            address="Herzl 5",
        )
    )


def _add_contribution(client: TestClient, *, approve: bool = True) -> str:
    made = _call(
        client,
        "contributions",
        "add",
        kind="waiterLine",
        author_uid=None,
        target=Target(**_PLACE),
        content={"text": "Salad instead of fries"},
        now=datetime.now(UTC),
    )
    if approve:
        _call(client, "contributions", "review", made.id, "approve", datetime.now(UTC))
    return str(made.id)


def _report(client: TestClient, body: dict[str, Any], **headers: str) -> Any:
    return client.post("/v1/reports", json=body, headers={**_PUBLIC, **headers})


# --- POST /v1/reports: a restaurant ----------------------------------------------


def test_a_restaurant_report_joins_the_queue_and_the_pin_stays(
    client: TestClient,
) -> None:
    _put_restaurant(client)

    response = _report(client, {"restaurant": _PLACE, "reason": "incorrect"})

    assert response.status_code == 202
    assert response.json() == {"received": True}
    queue = client.get("/v1/admin/queue", headers=_ADMIN).json()
    [item] = queue["items"]
    assert item["id"] == restaurant_report_id(Target(**_PLACE))
    assert item["kind"] == "restaurantReport"
    assert item["restaurant"]["platform_id"] == _PLACE["platform_id"]
    assert item["content"] == {
        "name": "Hamosad",
        "address": "Herzl 5",
        "city": "Tel Aviv",
    }
    assert item["reports"] == 1
    assert item["report_reasons"] == {"incorrect": 1}
    assert item["author"] is None
    assert item["from_account"] is False
    assert item["overdue"] is False
    assert queue["review_hours"] == 48
    cell = geohash.encode(*TEL_AVIV, geohash.TILE_PRECISION)
    tile = client.get(f"/v1/map/tiles/{cell}", headers=_PUBLIC).json()
    assert len(tile["pins"]) == 1


def test_two_reports_of_one_restaurant_are_one_item(client: TestClient) -> None:
    _put_restaurant(client)

    _report(client, {"restaurant": _PLACE, "reason": "incorrect"})
    _report(client, {"restaurant": _PLACE, "reason": "closed"})

    [item] = client.get("/v1/admin/queue", headers=_ADMIN).json()["items"]
    assert item["reports"] == 2
    assert item["report_reasons"] == {"incorrect": 1, "closed": 1}


@pytest.mark.parametrize("at", [None, "missing"])
def test_a_restaurant_not_on_the_map_is_404(client: TestClient, at: Any) -> None:
    if at is None:
        _put_restaurant(client, at=None)

    response = _report(client, {"restaurant": _PLACE, "reason": "spam"})

    assert response.status_code == 404
    assert response.json()["reason"] == "restaurantNotFound"
    assert client.get("/v1/admin/queue", headers=_ADMIN).json()["items"] == []


# --- POST /v1/reports: a contribution --------------------------------------------


def _shown(client: TestClient) -> list[str]:
    """The ids of the approved contributions the public read shows."""
    shown = _call(
        client,
        "contributions",
        "approved_for",
        Target(**_PLACE).restaurant_id,
        limit=10,
    )
    return [item.id for item in shown]


def test_an_anonymous_report_queues_it_and_keeps_it_shown(
    client: TestClient,
) -> None:
    contribution_id = _add_contribution(client)

    response = _report(client, {"contribution_id": contribution_id, "reason": "spam"})

    assert response.status_code == 202
    [item] = client.get("/v1/admin/queue", headers=_ADMIN).json()["items"]
    assert item["id"] == contribution_id
    assert item["status"] == "approved"
    assert item["flagged"] is True
    assert item["reports"] == 1
    assert _shown(client) == [contribution_id]


def test_a_trusted_reporter_hides_it_at_once(client: TestClient) -> None:
    contribution_id = _add_contribution(client)
    headers = sign_in(client)
    trust_uploader(client)

    response = _report(
        client, {"contribution_id": contribution_id, "reason": "offensive"}, **headers
    )

    assert response.status_code == 202
    [item] = client.get("/v1/admin/queue", headers=_ADMIN).json()["items"]
    assert (item["status"], item["flagged"]) == ("pending", False)
    assert _shown(client) == []


@pytest.mark.parametrize("trusted", [False, None])
def test_a_signed_in_reporter_the_owner_has_not_trusted_hides_nothing(
    client: TestClient, trusted: bool | None
) -> None:
    contribution_id = _add_contribution(client)
    headers = sign_in(client)
    if trusted is not None:
        trust_uploader(client, trusted=trusted)

    response = _report(
        client, {"contribution_id": contribution_id, "reason": "spam"}, **headers
    )

    assert response.status_code == 202
    assert _shown(client) == [contribution_id]


def test_a_bad_token_is_an_anonymous_report(client: TestClient) -> None:
    contribution_id = _add_contribution(client)
    sign_in(client)
    trust_uploader(client)

    response = _report(
        client,
        {"contribution_id": contribution_id, "reason": "spam"},
        Authorization="Bearer not.a.token",
    )

    assert response.status_code == 202
    assert _shown(client) == [contribution_id]


def test_every_report_tells_the_owner_and_names_no_one(
    client: TestClient, caplog: pytest.LogCaptureFixture
) -> None:
    from app.routers.reports import REPORT_ALERT_TEXT
    from tests.server_engine import UPLOADER_TOKEN, UPLOADER_UID

    _put_restaurant(client)
    contribution_id = _add_contribution(client)
    headers = sign_in(client)
    trust_uploader(client)

    with caplog.at_level(logging.INFO, logger="ketoclub.moderation"):
        _report(client, {"restaurant": _PLACE, "reason": "closed"})
        _report(
            client, {"contribution_id": contribution_id, "reason": "spam"}, **headers
        )

    alerts = [
        record
        for record in caplog.records
        if record.getMessage().startswith(REPORT_ALERT_TEXT)
    ]
    assert [record.levelno for record in alerts] == [logging.WARNING] * 2
    assert "target=restaurant reason=closed hidden=False" in alerts[0].getMessage()
    assert "kind=waiterLine reason=spam hidden=True" in alerts[1].getMessage()
    for record in caplog.records:
        message = record.getMessage()
        for secret in (UPLOADER_UID, UPLOADER_TOKEN, "Hamosad", "Salad", _INSTALL_ID):
            assert secret not in message


def test_keeping_a_flagged_one_answers_the_reports_and_keeps_it_shown(
    client: TestClient,
) -> None:
    contribution_id = _add_contribution(client)
    _report(client, {"contribution_id": contribution_id, "reason": "spam"})

    kept = _review(client, contribution_id, action="approve")

    assert kept.status_code == 200
    assert (kept.json()["status"], kept.json()["flagged"]) == ("approved", False)
    assert client.get("/v1/admin/queue", headers=_ADMIN).json()["items"] == []
    assert _shown(client) == [contribution_id]


def test_rejecting_a_flagged_one_takes_it_down(client: TestClient) -> None:
    contribution_id = _add_contribution(client)
    _report(client, {"contribution_id": contribution_id, "reason": "spam"})

    taken = _review(client, contribution_id, action="reject")

    assert taken.status_code == 200
    assert taken.json()["status"] == "rejected"
    assert _shown(client) == []


def test_a_flagged_one_waiting_past_its_due_time_is_overdue(
    client: TestClient,
) -> None:
    contribution_id = _add_contribution(client)
    _call(
        client,
        "contributions",
        "report",
        contribution_id,
        "spam",
        datetime.now(UTC) - timedelta(hours=49),
        hide=False,
    )

    [item] = client.get("/v1/admin/queue", headers=_ADMIN).json()["items"]

    assert item["flagged"] is True
    assert item["overdue"] is True


def test_a_contribution_nobody_sees_cannot_be_reported(client: TestClient) -> None:
    waiting = _add_contribution(client, approve=False)
    _put_restaurant(client)
    _report(client, {"restaurant": _PLACE, "reason": "spam"})
    report_id = restaurant_report_id(Target(**_PLACE))

    for contribution_id in (waiting, report_id, "nothing_here"):
        response = _report(
            client, {"contribution_id": contribution_id, "reason": "spam"}
        )
        assert response.status_code == 404, contribution_id
        assert response.json()["reason"] == "contributionNotFound"


# --- POST /v1/reports: a dish (#543) ----------------------------------------------

_DISH = {"name": "שניצל עוף", "category": "עיקריות", "shown": "orderAsIs"}


def _queue(client: TestClient) -> list[dict[str, Any]]:
    items: list[dict[str, Any]] = client.get("/v1/admin/queue", headers=_ADMIN).json()[
        "items"
    ]
    return items


def test_a_wrong_dish_on_the_map_joins_the_queue_in_the_menus_own_words(
    client: TestClient,
) -> None:
    _put_restaurant(client)
    dish = {**_DISH, "restaurant": _PLACE, "description": "words the menu lacks"}

    first = _report(
        client,
        {"dish": {**dish, "contains": ["flour"]}, "reason": "unsuitable"},
    )
    _report(client, {"dish": {**dish, "name": " שניצל  עוף"}, "reason": "misread"})

    assert (first.status_code, first.json()) == (202, {"received": True})
    [item] = _queue(client)
    assert item["kind"] == "dishReport"
    assert item["restaurant"]["platform_id"] == _PLACE["platform_id"]
    assert item["content"] == {
        "dish_name": "שניצל עוף",
        "description": "",
        "category": "עיקריות",
        "name": "Hamosad",
        "address": "Herzl 5",
        "city": "Tel Aviv",
        "shown": {"orderAsIs": 2},
        "contains": {"flour": 1},
    }
    assert item["report_reasons"] == {"unsuitable": 1, "misread": 1}
    assert item["from_account"] is False


def test_a_wrong_dish_of_an_unshared_menu_keeps_its_words_and_no_restaurant(
    client: TestClient,
) -> None:
    body = {"dish": {**_DISH, "description": "עם  פירורי לחם"}, "reason": "suitable"}

    assert _report(client, body).status_code == 202

    [item] = _queue(client)
    assert item["restaurant"] is None
    assert item["content"] == {
        "dish_name": "שניצל עוף",
        "description": "עם פירורי לחם",
        "category": "עיקריות",
        "shown": {"orderAsIs": 1},
        "contains": {},
    }


def test_a_dish_the_map_does_not_hold_is_404(client: TestClient) -> None:
    dish = {**_DISH, "restaurant": _PLACE}
    missing = _report(client, {"dish": dish, "reason": "other"})
    _put_restaurant(client)
    unlisted = _report(client, {"dish": {**dish, "name": "סושי"}, "reason": "other"})

    assert (missing.status_code, missing.json()["reason"]) == (
        404,
        "restaurantNotFound",
    )
    assert (unlisted.status_code, unlisted.json()["reason"]) == (404, "dishNotFound")
    assert _queue(client) == []


def test_upholding_a_dish_report_changes_nothing_a_diner_sees(
    client: TestClient,
) -> None:
    _put_restaurant(client)
    _report(client, {"dish": {**_DISH, "restaurant": _PLACE}, "reason": "unsuitable"})
    [item] = _queue(client)

    upheld = _review(client, item["id"], action="approve")

    assert upheld.json()["status"] == "approved"
    assert _queue(client) == []
    assert _shown(client) == []
    cell = geohash.encode(*TEL_AVIV, geohash.TILE_PRECISION)
    assert len(client.get(f"/v1/map/tiles/{cell}").json()["pins"]) == 1
    # A report is not something a diner can report, nor the owner edit.
    again = _report(client, {"contribution_id": item["id"], "reason": "spam"})
    assert again.status_code == 404
    edited = _review(client, item["id"], action="edit", content={"dish_name": "x"})
    assert edited.json()["reason"] == "notEditable"


def test_a_dish_report_logs_no_words(
    client: TestClient, caplog: pytest.LogCaptureFixture
) -> None:
    with caplog.at_level(logging.INFO, logger="ketoclub.moderation"):
        _report(client, {"dish": _DISH, "reason": "unsuitable"})

    [record] = [r for r in caplog.records if r.levelno == logging.WARNING]
    assert record.getMessage().endswith("target=dish reason=unsuitable hidden=False")
    assert "שניצל" not in caplog.text


# --- POST /v1/reports: what is refused --------------------------------------------


@pytest.mark.parametrize(
    "body",
    [
        {"reason": "spam"},
        {"restaurant": _PLACE, "contribution_id": "abc", "reason": "spam"},
        {"restaurant": _PLACE, "reason": "boring"},
        {"restaurant": _PLACE, "reason": "unsuitable"},
        {"restaurant": _PLACE, "dish": _DISH, "reason": "other"},
        {"dish": _DISH, "reason": "closed"},
        {"dish": {**_DISH, "name": "  "}, "reason": "other"},
        {"dish": {**_DISH, "name": "a\u0000b"}, "reason": "other"},
        {"dish": {**_DISH, "description": "a" * 301}, "reason": "other"},
        {"dish": {**_DISH, "shown": "green"}, "reason": "other"},
        {"dish": {**_DISH, "contains": ["egg"]}, "reason": "misread"},
        {"dish": {**_DISH, "contains": ["egg", "egg"]}, "reason": "unsuitable"},
        {"dish": {**_DISH, "install_id": "x"}, "reason": "other"},
        {"restaurant": {**_PLACE, "source": "wolt"}, "reason": "spam"},
        {"contribution_id": "../etc", "reason": "spam"},
        {"restaurant": _PLACE, "reason": "spam", "note": "free text"},
    ],
)
def test_a_malformed_report_is_422_and_spends_nothing(
    client: TestClient, body: dict[str, Any]
) -> None:
    assert _report(client, body).status_code == 422
    cap = client.app.state.store_write_cap  # type: ignore[attr-defined]
    assert cap.used("hour") == 0


def test_a_report_needs_no_install_id_and_reads_a_token_only_if_sent(
    client: TestClient,
) -> None:
    _put_restaurant(client)
    body = {"restaurant": _PLACE, "reason": "spam"}

    assert client.post("/v1/reports", json=body).status_code == 202
    # D63: a token is optional; one nobody can check is no account at all.
    assert _report(client, body, Authorization="Bearer x").status_code == 202
    assert _report(client, body, Authorization="Basic x").status_code == 202


def test_reports_stop_at_half_the_stores_write_cap() -> None:
    """A report needs no account, so it may take only half the cap (D74)."""
    settings = _settings(MENU_STORE_WRITES_PER_HOUR=4)
    with TestClient(create_app(settings=settings)) as client:
        _put_restaurant(client)
        body = {"restaurant": _PLACE, "reason": "spam"}
        codes = [_report(client, body).status_code for _ in range(3)]

    assert codes == [202, 202, 429]


def test_an_oversized_report_is_413(client: TestClient) -> None:
    raw = json.dumps({"restaurant": _PLACE, "reason": "spam"}).encode()
    padded = raw + b" " * 70_000

    response = client.post(
        "/v1/reports",
        content=padded,
        headers={**_PUBLIC, "Content-Type": "application/json"},
    )

    assert response.status_code == 413


def test_no_install_id_reaches_a_log_line_or_the_store(
    client: TestClient, caplog: pytest.LogCaptureFixture
) -> None:
    _put_restaurant(client)
    with caplog.at_level(logging.DEBUG):
        _report(client, {"restaurant": _PLACE, "reason": "spam"})

    for record in caplog.records:
        assert _INSTALL_ID[:8] not in record.getMessage()
    [item] = _call(client, "contributions", "pending", limit=5)
    assert _INSTALL_ID not in repr(item)


# --- the queue is the operator's alone --------------------------------------------


_ADMIN_ROUTES = [
    ("GET", "/v1/admin/queue"),
    ("GET", "/v1/admin/contributions/abc"),
    ("POST", "/v1/admin/contributions/abc/review"),
    ("GET", "/v1/admin/log"),
]


@pytest.mark.parametrize(("method", "path"), _ADMIN_ROUTES)
def test_every_queue_route_needs_the_admin_token(
    client: TestClient, method: str, path: str
) -> None:
    body = {"action": "approve"}
    anonymous = client.request(method, path, json=body, headers=_PUBLIC)
    wrong = client.request(
        method, path, json=body, headers={"Authorization": "Bearer wrong"}
    )

    assert anonymous.status_code == 401
    assert wrong.status_code == 401


@pytest.mark.parametrize(("method", "path"), _ADMIN_ROUTES)
def test_without_an_admin_token_set_the_queue_is_off(method: str, path: str) -> None:
    with TestClient(create_app(settings=_settings(ADMIN_TOKEN=""))) as off:
        response = off.request(method, path, json={"action": "approve"}, headers=_ADMIN)

    assert response.status_code == 503
    assert response.json()["reason"] == "notConfigured"


def test_every_queue_route_is_guarded_by_require_admin() -> None:
    """A route added to the queue's router later cannot skip the guard."""
    from fastapi.routing import APIRoute

    from app.routers import moderation_admin
    from app.routers.admin import require_admin

    guarded = {depends.dependency for depends in moderation_admin.router.dependencies}
    routes = [r for r in moderation_admin.router.routes if isinstance(r, APIRoute)]

    assert require_admin in guarded
    assert {route.path for route in routes} == {
        "/admin/queue",
        "/admin/contributions/{contribution_id}",
        "/admin/contributions/{contribution_id}/review",
        "/admin/log",
        "/admin/contributions/{contribution_id}/author-trust",
        "/admin/trusted",
        "/admin/trusted/{handle}",
    }


# --- the operator's actions -------------------------------------------------------


def _review(client: TestClient, contribution_id: str, **body: Any) -> Any:
    return client.post(
        f"/v1/admin/contributions/{contribution_id}/review",
        json=body,
        headers=_ADMIN,
    )


def test_upholding_a_restaurant_report_takes_it_off_the_map(
    client: TestClient,
) -> None:
    _put_restaurant(client)
    cell = geohash.encode(*TEL_AVIV, geohash.TILE_PRECISION)
    # The tile is in the server's memory before the take-down.
    assert len(client.get(f"/v1/map/tiles/{cell}", headers=_PUBLIC).json()["pins"]) == 1
    _report(client, {"restaurant": _PLACE, "reason": "spam"})
    report_id = restaurant_report_id(Target(**_PLACE))

    response = _review(client, report_id, action="approve", note="a test pin")

    assert response.status_code == 200
    assert response.json()["status"] == "approved"
    assert client.get(f"/v1/map/tiles/{cell}", headers=_PUBLIC).json()["pins"] == []
    restaurant = client.get(
        f"/v1/restaurants/scan/{_PLACE['platform_id']}", headers=_PUBLIC
    )
    assert restaurant.status_code == 404
    assert client.get("/v1/admin/queue", headers=_ADMIN).json()["items"] == []


def test_dismissing_a_restaurant_report_keeps_the_restaurant(
    client: TestClient,
) -> None:
    _put_restaurant(client)
    _report(client, {"restaurant": _PLACE, "reason": "spam"})
    report_id = restaurant_report_id(Target(**_PLACE))

    response = _review(client, report_id, action="reject")

    assert response.json()["status"] == "rejected"
    restaurant = client.get(
        f"/v1/restaurants/scan/{_PLACE['platform_id']}", headers=_PUBLIC
    )
    assert restaurant.status_code == 200


def test_approve_reject_and_remove_a_contribution(client: TestClient) -> None:
    first = _add_contribution(client, approve=False)
    second = _add_contribution(client, approve=False)

    approved = _review(client, first, action="approve")
    rejected = _review(client, second, action="reject", note="not a waiter line")
    removed = _review(client, first, action="remove")

    assert approved.json()["status"] == "approved"
    assert rejected.json()["status"] == "rejected"
    assert removed.json()["status"] == "removed"


def test_an_action_that_does_not_apply_is_409(client: TestClient) -> None:
    contribution_id = _add_contribution(client)

    response = _review(client, contribution_id, action="reject")

    assert response.status_code == 409
    assert response.json()["reason"] == "invalidTransition"


def test_a_restaurant_report_cannot_be_edited(client: TestClient) -> None:
    _put_restaurant(client)
    _report(client, {"restaurant": _PLACE, "reason": "spam"})
    report_id = restaurant_report_id(Target(**_PLACE))

    response = _review(client, report_id, action="edit", content={"name": "x"})

    assert response.status_code == 422
    assert response.json()["reason"] == "notEditable"


def test_an_unknown_contribution_is_404(client: TestClient) -> None:
    assert _review(client, "nothing", action="approve").status_code == 404
    read = client.get("/v1/admin/contributions/nothing", headers=_ADMIN)
    assert read.status_code == 404
    assert read.json()["reason"] == "contributionNotFound"


@pytest.mark.parametrize(
    "body",
    [{}, {"action": "publish"}, {"action": "approve", "note": "x" * 301}, {"x": 1}],
)
def test_a_malformed_review_is_422(client: TestClient, body: dict[str, Any]) -> None:
    contribution_id = _add_contribution(client, approve=False)

    assert _review(client, contribution_id, **body).status_code == 422


def test_one_contribution_reads_in_any_status(client: TestClient) -> None:
    contribution_id = _add_contribution(client)

    response = client.get(f"/v1/admin/contributions/{contribution_id}", headers=_ADMIN)

    assert response.status_code == 200
    assert response.json()["status"] == "approved"
    assert response.headers["Cache-Control"] == "no-store"


def test_an_item_waiting_past_its_due_time_is_overdue(client: TestClient) -> None:
    long_ago = datetime.now(UTC) - timedelta(hours=49)
    _call(
        client,
        "contributions",
        "add",
        kind="waiterLine",
        author_uid=None,
        target=None,
        content={},
        now=long_ago,
    )
    _add_contribution(client, approve=False)

    items = client.get("/v1/admin/queue", headers=_ADMIN).json()["items"]

    assert [item["overdue"] for item in items] == [True, False]
    assert items[0]["restaurant"] is None


def test_the_queue_says_when_there_is_more(client: TestClient) -> None:
    for _ in range(3):
        _add_contribution(client, approve=False)

    page = client.get("/v1/admin/queue?limit=2", headers=_ADMIN).json()

    assert len(page["items"]) == 2
    assert page["more"] is True


def test_the_author_shows_only_as_they_chose(client: TestClient) -> None:
    now = datetime.now(UTC)
    _call(client, "users", "save_profile", "named", "Noa", False, now)
    _call(client, "users", "save_profile", "hidden", "Secret", True, now)
    for uid in ("named", "hidden", "gone"):
        _call(
            client,
            "contributions",
            "add",
            kind="waiterLine",
            author_uid=uid,
            target=None,
            content={},
            now=now,
        )

    items = client.get("/v1/admin/queue", headers=_ADMIN).json()["items"]

    assert sorted(str(item["author"]) for item in items) == ["Noa", "None", "None"]
    assert all(item["from_account"] for item in items)
    text = json.dumps(items)
    for uid in ("named", "hidden", "gone"):
        assert f'"{uid}"' not in text


def test_the_log_records_every_action(client: TestClient) -> None:
    contribution_id = _add_contribution(client)
    _review(client, contribution_id, action="remove", note="duplicate")

    whole = client.get("/v1/admin/log", headers=_ADMIN).json()["entries"]
    one = client.get(
        f"/v1/admin/log?contribution_id={contribution_id}", headers=_ADMIN
    ).json()["entries"]

    assert [entry["action"] for entry in one] == ["removed", "approved", "submitted"]
    assert one[0]["note"] == "duplicate"
    assert one[0]["from_status"] == "approved"
    assert whole == one
