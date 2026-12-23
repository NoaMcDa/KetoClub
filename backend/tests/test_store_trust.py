"""Store trust (D62): an upload that would replace a restaurant's menu on
the map waits in the review queue unless its sender is trusted; uploads
need an account; the owner marks trusted contributors by hand."""

from collections.abc import Iterator
from datetime import UTC, datetime
from typing import Any

import pytest
from fastapi.testclient import TestClient

from app.accounts.users import DocumentUserRepository, account_handle
from app.config import Settings
from app.main import create_app
from app.routers import menus
from app.store import geohash
from app.store.documents import InMemoryDocuments
from app.store.firestore_store import FirestoreStore
from app.store.sql import SqlStore
from tests.server_engine import (
    UPLOADER_UID,
    judge_honestly,
    sign_in,
    stand_in_engine,
    trust_uploader,
)
from tests.store_support import dish

_INSTALL_ID = "0123456789abcdef0123456789abcdef"
_ADMIN_TOKEN = "an-operator-token-only-the-operator-knows"
_ADMIN = {"Authorization": f"Bearer {_ADMIN_TOKEN}"}
_PLACE_ID = "place/osm:node/42"
_TEL_AVIV = (32.08, 34.78)


def _settings() -> Settings:
    return Settings(
        DATABASE_URL="sqlite:///:memory:",
        ADMIN_TOKEN=_ADMIN_TOKEN,
        FIREBASE_PROJECT_ID="ketoclub-test",
        RATE_LIMIT_PER_MINUTE=100,
        RATE_LIMIT_PER_DAY=1000,
    )


@pytest.fixture(params=["sql", "firestore-memory"])
def client(request: pytest.FixtureRequest) -> Iterator[TestClient]:
    """The app over each store the tests can open."""
    settings = _settings()
    app = create_app(settings=settings)
    if request.param != "sql":
        app.state.store = FirestoreStore(InMemoryDocuments(), settings)
    with TestClient(app) as test_client:
        stand_in_engine(test_client)
        yield test_client


def _menu(*names: str, source: str = "scan") -> dict[str, Any]:
    return {
        "venueRef": {"source": source, "platformId": _PLACE_ID},
        "currency": "ILS",
        "fetchedAt": "2026-12-16T10:00:00.000Z",
        "categories": [
            {
                "id": "c1",
                "name": "עיקריות",
                "dishes": [dish(f"d{index}", name) for index, name in enumerate(names)],
            }
        ],
    }


def _upload(
    client: TestClient, *names: str, judged: dict[str, Any] | None = None, **extra: Any
) -> Any:
    """An upload; ``judged`` is the server's own analysis of it when the
    body carries none."""
    body: dict[str, Any] = {
        "source": "scan",
        "platform_id": _PLACE_ID,
        "venue_name": "Hamosad",
        "city": "Tel Aviv",
        "menu": _menu(*names),
        "analysis": None,
        "latitude": _TEL_AVIV[0],
        "longitude": _TEL_AVIV[1],
        **extra,
    }
    judge_honestly(client, body)
    if judged is not None:
        judge_honestly(client, {**body, "analysis": judged})
    headers = {"X-KetoClub-Install-Id": _INSTALL_ID, **sign_in(client)}
    return client.post("/v1/menus", json=body, headers=headers)


def _stored_dishes(client: TestClient) -> list[str]:
    stored = client.get(f"/v1/menus/scan/{_PLACE_ID}").json()
    return [
        dish["name"]
        for category in stored["menu"]["categories"]
        for dish in category["dishes"]
    ]


def _seed(client: TestClient, *names: str) -> None:
    """The restaurant as KetoClub's own seed puts it on the map (D49)."""
    response = client.post(
        "/v1/admin/seed-menus",
        json={
            "source": "website",
            "platform_id": _PLACE_ID,
            "venue_name": "Hamosad",
            "city": "Tel Aviv",
            "menu": _menu(*names, source="website"),
            "analysis": _analysis(*names),
            "latitude": _TEL_AVIV[0],
            "longitude": _TEL_AVIV[1],
        },
        headers=_ADMIN,
    )
    assert response.status_code == 201, response.text


def _analysis(*names: str) -> dict[str, Any]:
    """Keton's analysis of ``_menu(*names)``: every dish green."""
    return {
        "dishes": [
            {
                "dishId": f"d{index}",
                "name": name,
                "verdict": "orderAsIs",
                "why": "סיבה",
                "modification": None,
                "hiddenCarbs": [],
            }
            for index, name in enumerate(names)
        ],
        "unclassified": [],
        "engine": {"kind": "model", "model": "keton", "version": "0.5.1"},
        "analysedAt": "2026-12-16T10:00:00.000Z",
        "schemaVersion": 1,
    }


def _pins(client: TestClient) -> list[dict[str, Any]]:
    cell = geohash.encode(*_TEL_AVIV, geohash.TILE_PRECISION)
    answer = client.get(
        f"/v1/map/tiles/{cell}", headers={"X-KetoClub-Install-Id": _INSTALL_ID}
    )
    pins: list[dict[str, Any]] = answer.json()["pins"]
    return pins


def _approve(client: TestClient, item: dict[str, Any]) -> None:
    approved = client.post(
        f"/v1/admin/contributions/{item['id']}/review",
        json={"action": "approve"},
        headers=_ADMIN,
    )
    assert approved.status_code == 200, approved.text
    assert approved.json()["status"] == "approved"


def _queue(client: TestClient) -> list[dict[str, Any]]:
    items: list[dict[str, Any]] = client.get("/v1/admin/queue", headers=_ADMIN).json()[
        "items"
    ]
    return items


def test_a_first_menu_of_a_place_goes_live(client: TestClient) -> None:
    response = _upload(client, "סטייק אנטריקוט")

    assert response.status_code == 201
    assert response.json()["queued"] is False
    assert _stored_dishes(client) == ["סטייק אנטריקוט"]
    assert _queue(client) == []


def test_a_replacement_waits_and_the_current_menu_stays(client: TestClient) -> None:
    _upload(client, "סטייק אנטריקוט")

    response = _upload(client, "פסטה ברוטב שמנת")

    assert response.status_code == 202
    assert response.json() == {"created": False, "submission_count": 1, "queued": True}
    assert _stored_dishes(client) == ["סטייק אנטריקוט"]
    [item] = _queue(client)
    assert item["kind"] == "menuReplacement"
    assert item["restaurant"]["platform_id"] == _PLACE_ID
    assert item["content"]["dish_count"] == 1
    assert item["content"]["venue_name"] == "Hamosad"
    assert item["from_account"] is True
    assert item["author_trusted"] is False
    assert UPLOADER_UID not in str(item)


def test_a_scan_of_a_seeded_restaurant_waits_too(client: TestClient) -> None:
    """#759: a place under any source is one restaurant, so a stranger's
    scan of it is a replacement of the seeded website menu."""
    _seed(client, "סטייק אנטריקוט")
    before = _pins(client)

    response = _upload(client, "פסטה", venue_name="STRANGER", latitude=32.2)

    assert response.status_code == 202
    assert response.json()["queued"] is True
    assert _pins(client) == before
    assert before[0]["name"] == "Hamosad"
    assert len(_queue(client)) == 1

    _approve(client, _queue(client)[0])

    assert _pins(client) == []  # it said the place is elsewhere, and it moved


def test_the_same_dishes_under_another_city_wait(client: TestClient) -> None:
    """#775."""
    _upload(client, "סטייק אנטריקוט")

    response = _upload(client, "סטייק אנטריקוט", city="visit evil.example")

    assert response.status_code == 202
    stored = client.get(f"/v1/menus/scan/{_PLACE_ID}").json()
    assert stored["city"] == "Tel Aviv"


def test_the_same_menu_read_later_is_a_sighting(client: TestClient) -> None:
    """#767."""
    _upload(client, "סטייק אנטריקוט")
    again = {**_menu("סטייק אנטריקוט"), "fetchedAt": "2026-12-20T10:00:00.000Z"}

    response = _upload(client, "סטייק אנטריקוט", menu=again)

    assert response.status_code == 200
    assert response.json()["queued"] is False
    assert _queue(client) == []


def test_an_approved_menu_with_no_analysis_replaces_an_analysed_one(
    client: TestClient,
) -> None:
    """#766: the server had no analysis of the replacement, neither when it
    arrived nor at the approval; the owner still published it."""
    _seed(client, "סטייק אנטריקוט")
    _upload(client, "סלט חסה", venue_name="NEW NAME")

    _approve(client, _queue(client)[0])

    [pin] = _pins(client)
    assert (pin["name"], pin["score"], pin["source"]) == ("NEW NAME", None, "scan")
    assert _stored_dishes(client) == ["סלט חסה"]


def test_an_approval_asks_again_for_a_missing_analysis(client: TestClient) -> None:
    _seed(client, "סטייק אנטריקוט")
    _upload(client, "סלט חסה")  # no analysis when it arrives
    engine = client.app.state.store_analysis  # type: ignore[attr-defined]
    engine.judges(_menu("סלט חסה"), _analysis("סלט חסה"))

    _approve(client, _queue(client)[0])

    [pin] = _pins(client)
    assert (pin["green"], pin["score"]) == (1, 10.0)


def test_a_trusted_menu_with_no_analysis_replaces_too(client: TestClient) -> None:
    """#766, the other half: a trusted upload answered 200 and kept the old
    menu."""
    _seed(client, "סטייק אנטריקוט")
    trust_uploader(client)

    assert _upload(client, "סלט חסה").status_code == 201

    [pin] = _pins(client)
    assert pin["score"] is None
    assert _stored_dishes(client) == ["סלט חסה"]


def test_the_queue_lists_a_summary_and_one_item_shows_the_menu(
    client: TestClient,
) -> None:
    """#771: a queue of large menus must still open."""
    _upload(client, "סטייק אנטריקוט")
    _upload(client, "פסטה ברוטב שמנת")

    [item] = _queue(client)
    assert item["content"] == {"venue_name": "Hamosad", "dish_count": 1}

    whole = client.get(f"/v1/admin/contributions/{item['id']}", headers=_ADMIN).json()
    upload = whole["content"]["upload"]
    assert upload["menu"]["categories"][0]["dishes"][0]["name"] == "פסטה ברוטב שמנת"
    assert whole["content"]["dish_count"] == 1


def test_one_person_has_only_so_many_replacements_waiting(
    client: TestClient, monkeypatch: pytest.MonkeyPatch
) -> None:
    monkeypatch.setattr(menus, "MAX_WAITING_REPLACEMENTS", 2)
    _upload(client, "סטייק אנטריקוט")
    assert [_upload(client, name).status_code for name in ("א", "ב")] == [202, 202]

    refused = _upload(client, "ג")

    assert refused.status_code == 429
    assert refused.json()["reason"] == "rateLimited"
    assert len(_queue(client)) == 2
    client.post(
        f"/v1/admin/contributions/{_queue(client)[0]['id']}/review",
        json={"action": "reject"},
        headers=_ADMIN,
    )
    assert _upload(client, "ג").status_code == 202


def test_a_replacement_too_big_for_the_store_is_413(client: TestClient) -> None:
    """#768: Firestore refuses the document; it was a 500."""
    _upload(client, "סטייק אנטריקוט")
    names = [f"מנה {index} " + "א" * 200 for index in range(1200)]
    analysis = _analysis(*names)
    for judged in analysis["dishes"]:
        judged["why"] = "א" * 200  # the server's own words count too

    refused = _upload(client, *names, judged=analysis)

    if isinstance(client.app.state.store, SqlStore):  # type: ignore[attr-defined]
        assert refused.status_code == 202  # SQL has no document limit
        return
    assert refused.status_code == 413
    assert refused.json()["reason"] == "payloadTooLarge"
    assert _queue(client) == []


def test_approving_a_replacement_puts_it_on_the_map(client: TestClient) -> None:
    _upload(client, "סטייק אנטריקוט")
    _upload(client, "פסטה ברוטב שמנת")
    [item] = _queue(client)

    approved = client.post(
        f"/v1/admin/contributions/{item['id']}/review",
        json={"action": "approve"},
        headers=_ADMIN,
    )

    assert approved.status_code == 200
    assert approved.json()["status"] == "approved"
    assert _stored_dishes(client) == ["פסטה ברוטב שמנת"]


def test_rejecting_a_replacement_keeps_the_current_menu(client: TestClient) -> None:
    _upload(client, "סטייק אנטריקוט")
    _upload(client, "פסטה ברוטב שמנת")
    [item] = _queue(client)

    client.post(
        f"/v1/admin/contributions/{item['id']}/review",
        json={"action": "reject"},
        headers=_ADMIN,
    )

    assert _stored_dishes(client) == ["סטייק אנטריקוט"]


def test_a_replacement_cannot_be_edited(client: TestClient) -> None:
    _upload(client, "סטייק אנטריקוט")
    _upload(client, "פסטה ברוטב שמנת")
    [item] = _queue(client)

    edited = client.post(
        f"/v1/admin/contributions/{item['id']}/review",
        json={"action": "edit", "content": {"venue_name": "x"}},
        headers=_ADMIN,
    )

    assert edited.status_code == 422
    assert edited.json()["reason"] == "notEditable"


def test_the_same_menu_again_is_a_sighting(client: TestClient) -> None:
    _upload(client, "סטייק אנטריקוט")

    again = _upload(client, "סטייק אנטריקוט")

    assert again.status_code == 200
    assert again.json()["submission_count"] == 2
    assert _queue(client) == []


def test_a_trusted_uploader_replaces_at_once(client: TestClient) -> None:
    _upload(client, "סטייק אנטריקוט")
    trust_uploader(client)

    response = _upload(client, "פסטה ברוטב שמנת")

    assert response.status_code == 200
    assert _stored_dishes(client) == ["פסטה ברוטב שמנת"]
    assert _queue(client) == []


def test_the_owner_marks_and_unmarks_a_contributor_by_hand(client: TestClient) -> None:
    _upload(client, "סטייק אנטריקוט")
    _upload(client, "פסטה ברוטב שמנת")
    [item] = _queue(client)

    marked = client.post(
        f"/v1/admin/contributions/{item['id']}/author-trust",
        json={"trusted": True},
        headers=_ADMIN,
    )

    assert marked.status_code == 200
    handle = marked.json()["handle"]
    assert handle == account_handle(UPLOADER_UID)
    assert marked.json()["trusted"] is True
    assert _queue(client)[0]["author_trusted"] is True
    listed = client.get("/v1/admin/trusted", headers=_ADMIN).json()["accounts"]
    assert [account["handle"] for account in listed] == [handle]
    assert UPLOADER_UID not in str(listed)
    # Trusted now: the next replacement goes live.
    assert _upload(client, "סלט ירוק").status_code == 200

    unmarked = client.delete(f"/v1/admin/trusted/{handle}", headers=_ADMIN)

    assert unmarked.status_code == 200
    assert unmarked.json()["trusted"] is False
    assert client.get("/v1/admin/trusted", headers=_ADMIN).json()["accounts"] == []
    assert _upload(client, "חביתה").status_code == 202


def test_unmarking_an_unknown_handle_is_404(client: TestClient) -> None:
    response = client.delete(f"/v1/admin/trusted/{'0' * 32}", headers=_ADMIN)

    assert response.status_code == 404
    assert response.json()["reason"] == "accountNotFound"


def test_the_trust_routes_need_the_admin_token(client: TestClient) -> None:
    assert client.get("/v1/admin/trusted").status_code == 401
    assert client.delete(f"/v1/admin/trusted/{'0' * 32}").status_code == 401


def test_a_report_has_no_account_to_trust(client: TestClient) -> None:
    _upload(client, "סטייק אנטריקוט")
    client.post(
        "/v1/reports",
        json={
            "restaurant": {"source": "scan", "platform_id": _PLACE_ID},
            "reason": "spam",
        },
        headers={"X-KetoClub-Install-Id": _INSTALL_ID},
    )
    reports = [item for item in _queue(client) if item["kind"] == "restaurantReport"]

    response = client.post(
        f"/v1/admin/contributions/{reports[0]['id']}/author-trust",
        json={"trusted": True},
        headers=_ADMIN,
    )

    assert response.status_code == 422
    assert response.json()["reason"] == "noAccount"


def test_a_trusted_suggestion_skips_the_queue(client: TestClient) -> None:
    _upload(client, "סטייק אנטריקוט")
    trust_uploader(client)
    headers = {"X-KetoClub-Install-Id": _INSTALL_ID, **sign_in(client)}

    sent = client.post(
        "/v1/suggestions",
        json={
            "kind": "placeCorrection",
            "restaurant": {"source": "scan", "platform_id": _PLACE_ID},
            "content": {"name": "Hamosad Bar"},
        },
        headers=headers,
    )

    assert sent.status_code == 201
    assert sent.json()["status"] == "approved"
    assert _queue(client) == []
    stored = client.get(f"/v1/menus/scan/{_PLACE_ID}").json()
    assert stored["venue_name"] == "Hamosad Bar"
    log = client.get("/v1/admin/log", headers=_ADMIN).json()["entries"]
    assert log[0]["action"] == "approved"
    assert log[0]["note"] == "trusted contributor"


def test_an_untrusted_suggestion_still_waits(client: TestClient) -> None:
    _upload(client, "סטייק אנטריקוט")
    headers = {"X-KetoClub-Install-Id": _INSTALL_ID, **sign_in(client)}

    sent = client.post(
        "/v1/suggestions",
        json={"kind": "newRestaurant", "content": {"name": "Cafe Keto"}},
        headers=headers,
    )

    assert sent.json()["status"] == "pending"


def test_my_queued_replacement_shows_its_summary_only(client: TestClient) -> None:
    _upload(client, "סטייק אנטריקוט")
    _upload(client, "פסטה ברוטב שמנת")
    headers = {"X-KetoClub-Install-Id": _INSTALL_ID, **sign_in(client)}

    mine = client.get("/v1/suggestions/mine", headers=headers).json()["suggestions"]

    assert [each["kind"] for each in mine] == ["menuReplacement"]
    assert mine[0]["content"] == {"venue_name": "Hamosad", "dish_count": 1}


async def test_the_document_store_keeps_and_lists_trust() -> None:
    users = DocumentUserRepository(InMemoryDocuments())
    now = datetime(2026, 12, 16, 9, tzinfo=UTC)
    assert await users.set_trusted("u1", True, now) is None
    await users.get_or_create("u1", now)
    await users.get_or_create("u2", now)
    await users.save_profile("u1", "Noa", False, now)

    marked = await users.set_trusted("u1", True, now)
    # A profile change keeps the mark.
    await users.save_profile("u1", "Noa K", False, now)

    assert marked is not None and marked.trusted
    assert [record.uid for record in await users.trusted_accounts()] == ["u1"]
    record = await users.get("u1")
    assert record is not None and record.trusted and record.nickname == "Noa K"
    await users.set_trusted("u1", False, now)
    assert await users.trusted_accounts() == []
