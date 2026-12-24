"""``MENU_PASS`` end to end (D97, D103): new menus counted on ``POST
/v1/facts``, a code made by the owner and opened on ``POST /v1/me/pass``."""

import logging
from collections.abc import Iterator
from datetime import UTC, datetime
from typing import Any

import httpx
import pytest
import respx
from fastapi.testclient import TestClient

from app.accounts.passes import PASS_MENUS, TASTE_MENUS
from app.config import Settings
from app.keto.models import Menu, to_json
from app.main import create_app
from app.services.facts_budget import SpendCap
from app.store.sql import SqlStore
from tests.fact_bakeoff_support import ENV
from tests.facts_support import (
    PROVIDER,
    URL,
    FakeModel,
    dish,
    facts_settings,
    menu,
)
from tests.store_support import open_store
from tests.test_accounts import FakeIdentity

ADMIN = {"Authorization": "Bearer a-test-admin-token-of-at-least-32-characters"}
NOA = {"Authorization": "Bearer noa.token.x"}
DANA = {"Authorization": "Bearer dana.token.x"}


@pytest.fixture(autouse=True)
def keys(monkeypatch: pytest.MonkeyPatch) -> None:
    for name, value in ENV.items():
        monkeypatch.setenv(name, value)


@pytest.fixture
def model() -> Iterator[FakeModel]:
    fake = FakeModel()
    with respx.mock(assert_all_called=False) as router:
        router.post(URL).mock(side_effect=fake)
        yield fake


def _settings(**overrides: Any) -> Settings:
    return facts_settings(
        **{
            "MENU_PASS": True,
            "FIREBASE_PROJECT_ID": "ketoclub-test",
            "ADMIN_TOKEN": ADMIN["Authorization"].removeprefix("Bearer "),
            **overrides,
        }
    )


def _serve(settings: Settings) -> Iterator[TestClient]:
    app = create_app(settings=settings)
    identity = FakeIdentity()
    identity.tokens = {"noa.token.x": "uid-noa", "dana.token.x": "uid-dana"}
    app.state.identity = identity
    with TestClient(app) as client:
        yield client


@pytest.fixture
def server() -> Iterator[TestClient]:
    yield from _serve(_settings())


@pytest.fixture
def off() -> Iterator[TestClient]:
    yield from _serve(_settings(MENU_PASS=False))


def _open(
    client: TestClient, name: str, headers: dict[str, str] | None = None
) -> httpx.Response:
    return client.post(
        "/v1/facts",
        json={"menu": menu(dish("a", name)), "provider": PROVIDER},
        headers=headers,
    )


def _left(client: TestClient, headers: dict[str, str] = NOA) -> dict[str, Any]:
    answer: dict[str, Any] = client.get("/v1/me", headers=headers).json()["menus"]
    return answer


def _code(client: TestClient, kind: str = "days30") -> str:
    made = client.post("/v1/admin/pass-codes", json={"kind": kind}, headers=ADMIN)
    assert made.status_code == 200
    code: str = made.json()["code"]
    return code


def _use(
    client: TestClient, code: str, headers: dict[str, str] = NOA
) -> httpx.Response:
    return client.post("/v1/me/pass", json={"code": code}, headers=headers)


# --- switched off ------------------------------------------------------------------


def test_off_changes_nothing_for_anyone(off: TestClient, model: FakeModel) -> None:
    for n in range(TASTE_MENUS + 1):
        assert _open(off, f"סטייק {n}").status_code == 200

    refused = _open(off, "סטייק אחר", NOA)

    assert (refused.status_code, refused.json()["reason"]) == (400, "badResponse")
    assert _left(off) is None
    assert _use(off, "ABCD-EFGH-JKMN").status_code == 503
    made = off.post("/v1/admin/pass-codes", json={"kind": "year"}, headers=ADMIN)
    assert made.status_code == 503


def test_it_does_not_start_without_accounts() -> None:
    with pytest.raises(ValueError, match="FIREBASE_PROJECT_ID"):
        _settings(FIREBASE_PROJECT_ID="")


# --- the taste ---------------------------------------------------------------------


def test_a_new_menu_needs_an_account_and_a_known_one_does_not(
    server: TestClient, model: FakeModel
) -> None:
    stranger = _open(server, "סטייק")
    assert (stranger.status_code, stranger.json()["reason"]) == (401, "signInRequired")
    assert model.requests == []

    assert _open(server, "סטייק", NOA).headers["X-KetoClub-Cache"] == "miss"

    assert _open(server, "סטייק").headers["X-KetoClub-Cache"] == "hit"
    assert _open(server, "סטייק", DANA).status_code == 200
    assert _left(server)["left"] == TASTE_MENUS - 1
    assert _left(server, DANA)["left"] == TASTE_MENUS


def test_past_the_taste_nothing_is_sent_and_known_menus_still_open(
    server: TestClient, model: FakeModel
) -> None:
    for n in range(TASTE_MENUS):
        assert _open(server, f"סטייק {n}", NOA).status_code == 200
    sent = len(model.requests)

    refused = _open(server, "סטייק אחר", NOA)

    assert refused.status_code == 403
    assert refused.json() == {"reason": "tasteSpent", "status_code": 403}
    assert len(model.requests) == sent
    assert _open(server, "סטייק 0", NOA).status_code == 200


def test_a_menu_on_the_map_needs_no_account(
    server: TestClient, model: FakeModel
) -> None:
    on_map = menu(
        dish("a", "סטייק"), venueRef={"source": "scan", "platformId": "place/osm:1"}
    )
    server.portal.call(  # type: ignore[union-attr]
        lambda: server.app.state.store.menus.upsert(  # type: ignore[attr-defined]
            source="scan",
            platform_id="place/osm:1",
            venue_name="Hamosad",
            city=None,
            menu=to_json(Menu.model_validate(on_map)),
            analysis=None,
            now=datetime.now(UTC),
            latitude=32.0,
            longitude=34.8,
            address=None,
            place_id=None,
            origin=None,
            mode="merge",
        )
    )

    def ask(body: dict[str, Any]) -> int:
        sent = {"menu": body, "provider": PROVIDER}
        return server.post("/v1/facts", json=sent).status_code

    # Naming the restaurant is not enough: the dishes must be the map's.
    assert ask({**menu(dish("a", "דג")), "venueRef": on_map["venueRef"]}) == 401
    assert ask(on_map) == 200


def test_a_menu_that_was_not_read_is_not_counted(server: TestClient) -> None:
    with respx.mock() as router:
        router.post(URL).respond(500)
        assert _open(server, "סטייק", NOA).status_code == 502

    assert _left(server)["left"] == TASTE_MENUS


def test_a_token_that_is_no_good_opens_no_new_menu(
    server: TestClient, model: FakeModel
) -> None:
    refused = _open(server, "סטייק", {"Authorization": "Bearer nobody"})

    assert (refused.status_code, refused.json()["reason"]) == (401, "unauthorized")
    assert model.requests == []


# --- the pass ----------------------------------------------------------------------


def test_a_code_opens_more_menus_once(server: TestClient, model: FakeModel) -> None:
    for n in range(TASTE_MENUS):
        _open(server, f"סטייק {n}", NOA)
    code = _code(server)

    opened = _use(server, code.lower())

    assert opened.status_code == 200
    assert opened.json()["menus"]["left"] == PASS_MENUS
    assert opened.json()["menus"]["pass_until"] is not None
    assert _open(server, "סטייק אחר", NOA).status_code == 200
    assert _left(server)["left"] == PASS_MENUS - 1
    assert _use(server, code).status_code == 200  # the same person, again
    used = _use(server, code, DANA)
    assert (used.status_code, used.json()["reason"]) == (409, "passCodeUsed")


def test_past_a_pass_the_answer_names_the_day_menus_come_again(
    server: TestClient, model: FakeModel, monkeypatch: pytest.MonkeyPatch
) -> None:
    monkeypatch.setattr("app.accounts.passes.PASS_MENUS", 1)
    again_on = _use(server, _code(server, "year")).json()["menus"]["again_on"]
    _open(server, "סטייק", NOA)

    refused = _open(server, "סטייק אחר", NOA)

    assert refused.status_code == 403
    assert refused.json() == {
        "reason": "passSpent",
        "status_code": 403,
        "againOn": again_on,
    }


@pytest.mark.parametrize("code", ["ABCD-EFGH-JKMN", "nonsense"])
def test_an_unknown_code_is_refused_and_costs_no_write(
    server: TestClient, code: str
) -> None:
    cap = server.app.state.store_write_cap  # type: ignore[attr-defined]
    refused = _use(server, code)

    assert (refused.status_code, refused.json()["reason"]) == (404, "passCodeUnknown")
    assert cap.used("hour") == 0


def test_only_the_owner_makes_codes(server: TestClient) -> None:
    for headers in ({}, NOA):
        made = server.post(
            "/v1/admin/pass-codes", json={"kind": "year"}, headers=headers
        )
        assert made.status_code == 401


def test_deleting_the_account_deletes_the_count_and_the_pass(
    server: TestClient, model: FakeModel
) -> None:
    _use(server, _code(server))
    _open(server, "סטייק", NOA)

    assert server.delete("/v1/me", headers=NOA).status_code == 204

    assert _left(server) == {
        "limit": TASTE_MENUS,
        "left": TASTE_MENUS,
        "pass_until": None,
        "again_on": None,
    }


def test_the_operator_can_delete_it_too(server: TestClient) -> None:
    _use(server, _code(server))
    body = {"what": {"kind": "account", "uid": "uid-noa"}}

    found = server.post("/v1/admin/deletions", json=body, headers=ADMIN).json()
    gone = server.post(
        "/v1/admin/deletions", json={**body, "delete": True}, headers=ADMIN
    ).json()

    assert (found["passes"], gone["passes"]) == (1, 1)
    assert _left(server)["pass_until"] is None


def test_no_log_line_holds_the_account_or_the_code(
    server: TestClient, model: FakeModel, caplog: pytest.LogCaptureFixture
) -> None:
    with caplog.at_level(logging.DEBUG):
        code = _code(server)
        _use(server, code)
        _open(server, "סטייק", NOA)

    for secret in ("uid-noa", "noa.token.x", code, code.replace("-", "")):
        assert secret not in caplog.text


# --- the money kept for passes -----------------------------------------------------


async def test_a_part_of_the_money_is_kept_for_passes() -> None:
    async with open_store("sql") as store:
        assert isinstance(store, SqlStore)
        cap = SpendCap(1.0, lambda: store.spend, kept_share=0.5)

        assert await cap.hold(0.5) is not None
        assert await cap.hold(0.1) is None
        assert await cap.hold(0.5, may_use_kept=True) is not None
        assert await cap.hold(0.1, may_use_kept=True) is None


async def test_a_refusal_that_leaves_kept_money_is_not_the_near_cap_warning(
    caplog: pytest.LogCaptureFixture,
) -> None:
    async with open_store("sql") as store:
        assert isinstance(store, SqlStore)
        cap = SpendCap(1.0, lambda: store.spend, kept_share=0.5)
        with caplog.at_level(logging.WARNING):
            assert await cap.hold(0.6) is None

    assert "near cap" not in caplog.text


@pytest.mark.parametrize(("on", "kept"), [(True, 0.5), (False, 0.0)])
def test_the_money_is_kept_only_while_the_switch_is_on(on: bool, kept: float) -> None:
    cap = create_app(settings=_settings(MENU_PASS=on)).state.facts_spend

    assert cap._kept == round(cap._limit * kept)
