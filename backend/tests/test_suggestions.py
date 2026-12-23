"""Suggestions from signed-in diners (#662): ``/v1/suggestions``, the
content rules of ``app.moderation.kinds``, what approval changes, and the
deletion of a person's suggestions with their account."""

from collections.abc import Iterator
from datetime import UTC, datetime, timedelta
from typing import Any

import pytest
from fastapi.testclient import TestClient

from app.config import Settings
from app.main import create_app
from app.moderation.kinds import ContentProblem, clean_content
from app.store import geohash
from tests.store_support import MIXED, TEL_AVIV, menu
from tests.test_accounts import FakeIdentity

_INSTALL_ID = "0123456789abcdef0123456789abcdef"
_ADMIN_TOKEN = "an-operator-token-only-the-operator-knows"
_UID = "firebase-uid-123"
_SIGNED_IN = {
    "X-KetoClub-Install-Id": _INSTALL_ID,
    "Authorization": "Bearer header.payload.signature",
}
_PUBLIC = {"X-KetoClub-Install-Id": _INSTALL_ID}
_ADMIN = {"Authorization": f"Bearer {_ADMIN_TOKEN}"}
_PLACE = {"source": "scan", "platform_id": "place/osm:node/42"}
_LINE = {"dish_id": "d1", "dish_name": "Entrecote", "text": "Salad instead of fries"}


def _settings(**overrides: Any) -> Settings:
    values: dict[str, Any] = {
        "DATABASE_URL": "sqlite:///:memory:",
        "ADMIN_TOKEN": _ADMIN_TOKEN,
        "FIREBASE_PROJECT_ID": "ketoclub-test",
    }
    values.update(overrides)
    return Settings(**values)


def _open(settings: Settings | None = None) -> TestClient:
    app = create_app(settings=settings or _settings())
    if app.state.identity is not None:
        app.state.identity = FakeIdentity()
    return TestClient(app)


@pytest.fixture
def client() -> Iterator[TestClient]:
    with _open() as test_client:
        yield test_client


def _put_restaurant(client: TestClient, *, now: datetime | None = None) -> None:
    assert client.portal is not None
    store = client.app.state.store  # type: ignore[attr-defined]
    client.portal.call(
        lambda: store.menus.upsert(
            source="scan",
            platform_id=_PLACE["platform_id"],
            venue_name="Hamosad",
            city="Tel Aviv",
            menu=menu(),
            analysis=MIXED,
            now=now or datetime.now(UTC) - timedelta(days=2),
            latitude=TEL_AVIV[0],
            longitude=TEL_AVIV[1],
            address="Herzl 5",
        )
    )


def _suggest(client: TestClient, body: dict[str, Any], **headers: str) -> Any:
    return client.post("/v1/suggestions", json=body, headers={**_SIGNED_IN, **headers})


def _approve(client: TestClient, contribution_id: str, action: str = "approve") -> Any:
    return client.post(
        f"/v1/admin/contributions/{contribution_id}/review",
        json={"action": action},
        headers=_ADMIN,
    )


def _shown(client: TestClient) -> Any:
    return client.get("/v1/suggestions", params=_PLACE, headers=_PUBLIC).json()


# --- sending ---------------------------------------------------------------------


def test_a_waiter_line_waits_in_the_queue_and_in_my_list(client: TestClient) -> None:
    _put_restaurant(client)

    response = _suggest(
        client, {"kind": "waiterLine", "restaurant": _PLACE, "content": _LINE}
    )

    assert response.status_code == 201
    body = response.json()
    assert body["status"] == "pending"
    assert body["kind"] == "waiterLine"
    assert body["restaurant"] == _PLACE
    assert body["content"] == _LINE
    assert _UID not in response.text
    assert response.headers["Cache-Control"] == "no-store"
    [item] = client.get("/v1/admin/queue", headers=_ADMIN).json()["items"]
    assert item["id"] == body["id"]
    assert item["from_account"] is True
    mine = client.get("/v1/suggestions/mine", headers=_SIGNED_IN).json()
    assert [each["id"] for each in mine["suggestions"]] == [body["id"]]
    assert _shown(client)["waiter_lines"] == [], "pending is not shown"


def test_a_suggestion_needs_a_signed_in_person(client: TestClient) -> None:
    _put_restaurant(client)
    body = {"kind": "outdatedMenu", "restaurant": _PLACE, "content": {}}

    anonymous = client.post("/v1/suggestions", json=body, headers=_PUBLIC)
    mine = client.get("/v1/suggestions/mine", headers=_PUBLIC)

    assert anonymous.status_code == 401
    assert mine.status_code == 401
    assert client.get("/v1/admin/queue", headers=_ADMIN).json()["items"] == []


@pytest.mark.parametrize(
    ("body", "status", "reason"),
    [
        ({"kind": "waiterLine", "content": _LINE}, 422, "restaurantRequired"),
        (
            {"kind": "newRestaurant", "restaurant": _PLACE, "content": {"name": "X"}},
            422,
            "restaurantNotExpected",
        ),
        (
            {
                "kind": "waiterLine",
                "restaurant": _PLACE,
                "content": {**_LINE, "dish_id": "nope"},
            },
            422,
            "dishNotFound",
        ),
        (
            {
                "kind": "outdatedMenu",
                "restaurant": {**_PLACE, "platform_id": "place/osm:node/1"},
                "content": {},
            },
            404,
            "restaurantNotFound",
        ),
        (
            {
                "kind": "waiterLine",
                "restaurant": _PLACE,
                "content": {**_LINE, "text": "no"},
            },
            422,
            "textTooShort",
        ),
        (
            {"kind": "placeCorrection", "restaurant": _PLACE, "content": {}},
            422,
            "nothingToChange",
        ),
    ],
)
def test_a_suggestion_that_breaks_a_rule_is_refused(
    client: TestClient, body: dict[str, Any], status: int, reason: str
) -> None:
    _put_restaurant(client)

    response = _suggest(client, body)

    assert response.status_code == status
    assert response.json()["reason"] == reason
    assert client.get("/v1/admin/queue", headers=_ADMIN).json()["items"] == []


def test_an_unknown_kind_is_422(client: TestClient) -> None:
    response = _suggest(client, {"kind": "restaurantReport", "content": {}})

    assert response.status_code == 422


def test_suggestions_are_rate_limited_per_install() -> None:
    with _open(_settings(SUGGESTION_RATE_LIMIT_PER_MINUTE=2)) as client:
        body = {"kind": "newRestaurant", "content": {"name": "Cafe Keto"}}
        codes = [_suggest(client, body).status_code for _ in range(3)]

    assert codes == [201, 201, 429]


def test_without_accounts_there_are_no_suggestion_routes() -> None:
    with _open(_settings(ACCOUNTS_ENABLED=False)) as client:
        response = client.get("/v1/suggestions", params=_PLACE, headers=_PUBLIC)

    assert response.status_code == 404


# --- what approval changes ---------------------------------------------------------


def test_an_approved_waiter_line_is_shown_with_its_author(client: TestClient) -> None:
    _put_restaurant(client)
    client.put(
        "/v1/me", headers=_SIGNED_IN, json={"nickname": "Noa", "anonymous": False}
    )
    made = _suggest(
        client, {"kind": "waiterLine", "restaurant": _PLACE, "content": _LINE}
    ).json()

    _approve(client, made["id"])

    shown = _shown(client)
    assert shown["waiter_lines"] == [
        {
            "id": made["id"],
            "dish_id": "d1",
            "dish_name": "Entrecote",
            "text": "Salad instead of fries",
            "author": "Noa",
        }
    ]
    mine = client.get("/v1/suggestions/mine", headers=_SIGNED_IN).json()
    assert mine["suggestions"][0]["status"] == "approved"
    assert mine["suggestions"][0]["reviewed_at"]


def test_a_rejected_suggestion_changes_nothing(client: TestClient) -> None:
    _put_restaurant(client)
    made = _suggest(
        client,
        {"kind": "placeCorrection", "restaurant": _PLACE, "content": {"name": "X"}},
    ).json()

    _approve(client, made["id"], "reject")

    restaurant = client.get(
        f"/v1/restaurants/scan/{_PLACE['platform_id']}", headers=_PUBLIC
    ).json()
    assert restaurant["name"] == "Hamosad"
    mine = client.get("/v1/suggestions/mine", headers=_SIGNED_IN).json()
    assert mine["suggestions"][0]["status"] == "rejected"


def test_an_approved_correction_renames_the_restaurant_on_the_map(
    client: TestClient,
) -> None:
    _put_restaurant(client)
    cell = geohash.encode(*TEL_AVIV, geohash.TILE_PRECISION)
    before = client.get(f"/v1/map/tiles/{cell}", headers=_PUBLIC).json()
    assert before["pins"][0]["name"] == "Hamosad"
    made = _suggest(
        client,
        {
            "kind": "placeCorrection",
            "restaurant": _PLACE,
            "content": {"name": "Hamosad Bar", "city": "Jaffa"},
        },
    ).json()

    assert _approve(client, made["id"]).status_code == 200

    restaurant = client.get(
        f"/v1/restaurants/scan/{_PLACE['platform_id']}", headers=_PUBLIC
    ).json()
    assert restaurant["name"] == "Hamosad Bar"
    assert restaurant["city"] == "Jaffa"
    assert restaurant["address"] == "Herzl 5"
    after = client.get(f"/v1/map/tiles/{cell}", headers=_PUBLIC).json()
    assert after["pins"][0]["name"] == "Hamosad Bar"


def test_an_approved_outdated_flag_shows_until_a_newer_menu(client: TestClient) -> None:
    _put_restaurant(client)
    made = _suggest(
        client,
        {"kind": "outdatedMenu", "restaurant": _PLACE, "content": {"note": "new chef"}},
    ).json()
    assert _shown(client)["outdated"] is None

    _approve(client, made["id"])
    flag = _shown(client)["outdated"]
    assert flag["count"] == 1
    assert flag["since"]

    _put_restaurant(client, now=datetime.now(UTC) + timedelta(minutes=1))
    assert _shown(client)["outdated"] is None


def test_an_approved_new_restaurant_waits_for_its_menu(client: TestClient) -> None:
    made = _suggest(
        client,
        {
            "kind": "newRestaurant",
            "content": {"name": "Cafe Keto", "link": "https://cafe.example/menu"},
        },
    ).json()

    response = _approve(client, made["id"])

    assert response.status_code == 200
    assert response.json()["restaurant"] is None
    mine = client.get("/v1/suggestions/mine", headers=_SIGNED_IN).json()
    assert mine["suggestions"][0]["status"] == "approved"


def test_the_operator_can_edit_a_suggestion_by_its_rules(client: TestClient) -> None:
    _put_restaurant(client)
    made = _suggest(
        client, {"kind": "waiterLine", "restaurant": _PLACE, "content": _LINE}
    ).json()

    edited = client.post(
        f"/v1/admin/contributions/{made['id']}/review",
        json={"action": "edit", "content": {**_LINE, "text": "Salad, no fries"}},
        headers=_ADMIN,
    )
    broken = client.post(
        f"/v1/admin/contributions/{made['id']}/review",
        json={"action": "edit", "content": {**_LINE, "text": ""}},
        headers=_ADMIN,
    )

    assert edited.status_code == 200
    assert edited.json()["content"]["text"] == "Salad, no fries"
    assert edited.json()["status"] == "pending"
    assert broken.status_code == 422
    assert broken.json()["reason"] == "textTooShort"


def test_a_reported_waiter_line_stays_until_the_owner_decides(
    client: TestClient,
) -> None:
    """D63: a report from anyone the owner has not trusted queues the line
    and leaves it on show."""
    _put_restaurant(client)
    made = _suggest(
        client, {"kind": "waiterLine", "restaurant": _PLACE, "content": _LINE}
    ).json()
    _approve(client, made["id"])

    report = client.post(
        "/v1/reports",
        json={"contribution_id": made["id"], "reason": "offensive"},
        headers=_PUBLIC,
    )

    assert report.status_code == 202
    assert len(_shown(client)["waiter_lines"]) == 1
    [item] = client.get("/v1/admin/queue", headers=_ADMIN).json()["items"]
    assert item["flagged"] is True


def test_a_trusted_reporter_hides_a_waiter_line_at_once(client: TestClient) -> None:
    _put_restaurant(client)
    made = _suggest(
        client, {"kind": "waiterLine", "restaurant": _PLACE, "content": _LINE}
    ).json()
    _approve(client, made["id"])
    users = client.app.state.users  # type: ignore[attr-defined]
    now = datetime.now(UTC)
    assert client.portal is not None
    client.portal.call(users.get_or_create, _UID, now)
    client.portal.call(users.set_trusted, _UID, True, now)

    report = client.post(
        "/v1/reports",
        json={"contribution_id": made["id"], "reason": "offensive"},
        headers=_SIGNED_IN,
    )

    assert report.status_code == 202
    assert _shown(client)["waiter_lines"] == []


def test_the_public_read_refuses_authorization(client: TestClient) -> None:
    response = client.get("/v1/suggestions", params=_PLACE, headers=_SIGNED_IN)

    assert response.status_code == 400


# --- deleting the account -------------------------------------------------------


def test_deleting_the_account_keeps_its_suggestions_unnamed(
    client: TestClient,
) -> None:
    _put_restaurant(client)
    client.put(
        "/v1/me", headers=_SIGNED_IN, json={"nickname": "Noa", "anonymous": False}
    )
    made = _suggest(
        client, {"kind": "waiterLine", "restaurant": _PLACE, "content": _LINE}
    ).json()
    _approve(client, made["id"])

    assert client.delete("/v1/me", headers=_SIGNED_IN).status_code == 204

    [line] = _shown(client)["waiter_lines"]
    assert line["id"] == made["id"]
    assert line["text"] == "Salad instead of fries"
    assert line["author"] != "Noa"
    read = client.get(f"/v1/admin/contributions/{made['id']}", headers=_ADMIN)
    assert read.status_code == 200
    assert "Noa" not in read.text


# --- the content rules ---------------------------------------------------------


def test_text_is_tidied() -> None:
    cleaned = clean_content(
        "waiterLine",
        {
            "dish_id": " d1 ",
            "dish_name": "Steak  frites",
            "text": "  No   fries\n please ",
        },
    )

    assert cleaned == {
        "dish_id": "d1",
        "dish_name": "Steak frites",
        "text": "No fries please",
    }


@pytest.mark.parametrize(
    ("kind", "content", "reason"),
    [
        ("waiterLine", {**_LINE, "extra": "x"}, "unknownField"),
        ("waiterLine", {**_LINE, "text": 5}, "notText"),
        ("waiterLine", {**_LINE, "text": "Bad \u0007 bell"}, "controlCharacters"),
        ("waiterLine", {**_LINE, "dish_id": ""}, "dishRequired"),
        ("waiterLine", {**_LINE, "text": "x" * 301}, "textTooLong"),
        ("waiterLine", {**_LINE, "dish_name": "x" * 201}, "fieldTooLong"),
        ("outdatedMenu", {"note": "x" * 301}, "fieldTooLong"),
        ("placeCorrection", {"name": " ", "city": None}, "nothingToChange"),
        ("placeCorrection", {"city": "x" * 81}, "fieldTooLong"),
        ("newRestaurant", {"city": "Tel Aviv"}, "nameRequired"),
        ("newRestaurant", {"name": "A", "link": "http://cafe.example"}, "linkInvalid"),
        ("newRestaurant", {"name": "A", "link": "https://"}, "linkInvalid"),
        (
            "newRestaurant",
            {"name": "A", "link": "https://" + "a" * 500},
            "fieldTooLong",
        ),
        ("restaurantReport", {"name": "A"}, "notEditable"),
        ("somethingElse", {}, "notEditable"),
    ],
)
def test_content_that_breaks_its_rule(
    kind: str, content: dict[str, Any], reason: str
) -> None:
    with pytest.raises(ContentProblem) as problem:
        clean_content(kind, content)

    assert problem.value.reason == reason


def test_a_correction_keeps_only_the_fields_given() -> None:
    assert clean_content("placeCorrection", {"name": "", "city": "Jaffa"}) == {
        "city": "Jaffa"
    }


def test_a_new_restaurant_keeps_every_field() -> None:
    assert clean_content("newRestaurant", {"name": "Cafe"}) == {
        "name": "Cafe",
        "address": "",
        "city": "",
        "link": "",
        "note": "",
    }
