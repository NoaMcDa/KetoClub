"""Deleting stored records for good (D102): what both stores find and erase, the
operator's route, and the tool that calls it."""

import logging
from collections.abc import AsyncIterator, Iterator
from contextlib import contextmanager
from datetime import UTC, datetime, timedelta
from typing import Any

import httpx
import pytest
from fastapi.testclient import TestClient

from app.moderation.contributions import (
    _DELETE_PAGE,
    ContributionRepository,
    Target,
    contribution_repository_for,
)
from app.routers.deletions import KEPT_DAYS, MAX_PER_REQUEST
from tests.store_support import STORE_KINDS, open_store
from tests.test_moderation_routes import (
    _ADMIN,
    _ADMIN_TOKEN,
    _PLACE,
    _call,
    _put_restaurant,
    client,
)
from tools.delete_records import ROUTE, TOKEN_VARIABLE, main

__all__ = ["client"]

NOW = datetime.now(UTC)
OLD = NOW - timedelta(days=KEPT_DAYS + 1)
RECENT = NOW - timedelta(days=KEPT_DAYS - 1)
YEAR_AGO = NOW - timedelta(days=KEPT_DAYS)
PLACE = Target(**_PLACE)
SECRET = "Call me at the office, says Dana"


@pytest.fixture(params=STORE_KINDS)
async def contributions(
    request: pytest.FixtureRequest,
) -> AsyncIterator[ContributionRepository]:
    async with open_store(request.param) as store:
        yield contribution_repository_for(store)


async def _sent(
    repository: ContributionRepository, *, author: str = "u1", payload: bool = False
) -> str:
    made = await repository.add(
        kind="waiterLine",
        author_uid=author,
        target=PLACE,
        content={"text": SECRET},
        now=OLD,
        payload={"upload": 1} if payload else None,
    )
    return made.id


# --- the stores -------------------------------------------------------------------


async def test_only_what_was_settled_before_the_day_is_found(
    contributions: ContributionRepository,
) -> None:
    rejected, late, approved, removed, waiting = [
        await _sent(contributions) for _ in range(5)
    ]
    await contributions.review(rejected, "reject", OLD)
    await contributions.review(late, "reject", RECENT)
    await contributions.review(approved, "approve", OLD)
    await contributions.review(removed, "remove", OLD)
    handled = [
        await contributions.report_restaurant(
            Target("scan", f"place/{n}"), "closed", {}, OLD
        )
        for n in range(3)
    ]
    await contributions.review(handled[0].id, "approve", OLD)
    await contributions.review(handled[1].id, "reject", OLD)

    found = await contributions.settled_before(YEAR_AGO)

    assert found == sorted([rejected, handled[0].id, handled[1].id])
    assert waiting not in found


async def test_a_handled_report_of_a_dish_is_found_and_erased(
    contributions: ContributionRepository,
) -> None:
    for item_id in ("report_handled", "report_waiting"):
        await contributions.report_dish(
            item_id, PLACE, "unsuitable", lambda _: {"dish_name": "Salad"}, OLD
        )
    await contributions.review("report_handled", "approve", OLD)

    assert await contributions.settled_before(YEAR_AGO) == ["report_handled"]
    assert await contributions.erase("report_handled", settled_before=YEAR_AGO)
    assert await contributions.get("report_handled") is None
    assert await contributions.get("report_waiting") is not None


async def test_erasing_takes_the_payload_and_the_log_with_it(
    contributions: ContributionRepository,
) -> None:
    gone, kept = [await _sent(contributions, payload=True) for _ in range(2)]
    for contribution_id in (gone, kept):
        await contributions.review(contribution_id, "reject", OLD, note="no")

    assert await contributions.erase(gone, settled_before=YEAR_AGO) is True
    assert await contributions.erase(gone) is False

    assert await contributions.get(gone) is None
    assert await contributions.payload(gone) is None
    assert await contributions.payload(kept) is not None
    assert {entry.contribution_id for entry in await contributions.log(limit=50)} == {
        kept
    }


async def test_a_long_log_goes_too(contributions: ContributionRepository) -> None:
    for _ in range(_DELETE_PAGE + 1):
        report = await contributions.report_restaurant(PLACE, "spam", {}, OLD)

    assert await contributions.erase(report.id) is True
    assert await contributions.log(limit=500) == []


async def test_what_was_opened_again_is_not_erased(
    contributions: ContributionRepository,
) -> None:
    report = await contributions.report_restaurant(PLACE, "spam", {}, OLD)
    await contributions.review(report.id, "reject", OLD)
    [found] = await contributions.settled_before(YEAR_AGO)
    await contributions.report_restaurant(PLACE, "closed", {}, NOW)

    assert await contributions.erase(found, settled_before=YEAR_AGO) is False
    assert await contributions.get(found) is not None
    assert len(await contributions.log(limit=10)) == 3


async def test_a_persons_contributions_are_found_in_every_status(
    contributions: ContributionRepository,
) -> None:
    mine = [await _sent(contributions) for _ in range(3)]
    await _sent(contributions, author="u2")
    await contributions.review(mine[0], "approve", NOW)
    await contributions.review(mine[1], "reject", NOW)

    assert await contributions.written_by("u1") == sorted(mine)
    assert await contributions.written_by("nobody") == []


# --- the route --------------------------------------------------------------------


def _ask(client: TestClient, what: dict[str, Any], *, delete: bool = False) -> Any:
    response = client.post(ROUTE, json={"what": what, "delete": delete}, headers=_ADMIN)
    assert response.status_code == 200, response.text
    assert response.headers["Cache-Control"] == "no-store"
    return response.json()


def _add(client: TestClient, *, author: str = "u1", rejected: datetime | None) -> str:
    made = _call(
        client,
        "contributions",
        "add",
        kind="waiterLine",
        author_uid=author,
        target=PLACE,
        content={"text": SECRET},
        now=OLD,
    )
    if rejected is not None:
        _call(client, "contributions", "review", made.id, "reject", rejected)
    return str(made.id)


def _counts(**given: Any) -> dict[str, Any]:
    empty = {
        "deleted": False,
        "profiles": 0,
        "passes": 0,
        "contributions": 0,
        "menus": 0,
        "left": 0,
    }
    return {**empty, **given}


def test_it_only_counts_unless_told_to_delete(
    client: TestClient, caplog: pytest.LogCaptureFixture
) -> None:
    caplog.set_level(logging.INFO)
    old = _add(client, rejected=OLD)
    recent = _add(client, rejected=RECENT)

    assert _ask(client, {"kind": "old"}) == _counts(contributions=1)
    assert _call(client, "contributions", "get", old) is not None
    assert _ask(client, {"kind": "old"}, delete=True) == _counts(
        deleted=True, contributions=1
    )
    assert _call(client, "contributions", "get", old) is None
    assert _call(client, "contributions", "get", recent) is not None
    assert _ask(client, {"kind": "old"}) == _counts()
    assert SECRET not in caplog.text


def test_an_account_goes_with_everything_it_sent(
    client: TestClient, caplog: pytest.LogCaptureFixture
) -> None:
    caplog.set_level(logging.INFO)
    _call(client, "users", "get_or_create", "u1", NOW)
    _add(client, rejected=None)
    others = _add(client, author="u2", rejected=None)
    what = {"kind": "account", "uid": "u1"}

    assert _ask(client, what) == _counts(profiles=1, contributions=1)
    assert _ask(client, what, delete=True) == _counts(
        deleted=True, profiles=1, contributions=1
    )
    assert _ask(client, what) == _counts()
    assert _call(client, "contributions", "get", others) is not None
    assert "u1" not in caplog.text


@pytest.mark.parametrize("on_the_map", [True, False])
def test_a_restaurants_menu_goes_on_the_map_or_not(
    client: TestClient, on_the_map: bool
) -> None:
    _put_restaurant(client, **({} if on_the_map else {"at": None}))
    what = {"kind": "restaurant", **_PLACE}

    assert _ask(client, what) == _counts(menus=1)
    assert _ask(client, what, delete=True) == _counts(deleted=True, menus=1)
    assert _ask(client, what) == _counts()


def test_it_needs_the_password_and_a_body_it_knows(client: TestClient) -> None:
    body = {"what": {"kind": "old"}, "delete": True}
    assert client.post(ROUTE, json=body).status_code == 401
    for wrong in ({}, {"what": {"kind": "all"}}, {"what": {"kind": "account"}}):
        assert client.post(ROUTE, json=wrong, headers=_ADMIN).status_code == 422


# --- the tool ---------------------------------------------------------------------


def _run(client: TestClient, *args: str) -> int:
    @contextmanager
    def factory(**given: Any) -> Iterator[Any]:
        class Through:
            def post(self, url: str, json: Any, timeout: float) -> httpx.Response:
                return client.post(url, json=json, headers=given["headers"])

        yield Through()

    return main(
        ["--server", "https://server.example", *args],
        env={TOKEN_VARIABLE: _ADMIN_TOKEN},
        client_factory=factory,
    )


def test_by_itself_the_tool_only_counts(
    client: TestClient, capsys: pytest.CaptureFixture[str]
) -> None:
    kept = _add(client, rejected=OLD)

    assert _run(client, "--old") == 0

    said = capsys.readouterr().out
    assert "Found: 1 suggestions and reports, 0 profiles, " in said
    assert "Nothing was deleted" in said
    assert SECRET not in said
    assert _call(client, "contributions", "get", kept) is not None


def test_the_tool_goes_on_until_nothing_is_left(
    client: TestClient, capsys: pytest.CaptureFixture[str]
) -> None:
    many = MAX_PER_REQUEST + 2
    for _ in range(many):
        _add(client, rejected=None)

    assert _run(client, "--account", "u1", "--delete") == 0

    assert f"Deleted: {many} suggestions and reports" in capsys.readouterr().out
    assert _call(client, "contributions", "written_by", "u1") == []


def test_the_tool_deletes_a_restaurant(
    client: TestClient, capsys: pytest.CaptureFixture[str]
) -> None:
    _put_restaurant(client)
    args = ("--restaurant", _PLACE["source"], _PLACE["platform_id"], "--delete")

    assert _run(client, *args) == 0

    assert "0 menu counts and passes, 1 menus" in capsys.readouterr().out


def test_the_tool_says_when_it_could_not_start_or_finish(
    capsys: pytest.CaptureFixture[str],
) -> None:
    def factory(**given: Any) -> httpx.Client:
        def answer(request: httpx.Request) -> httpx.Response:
            if b'"delete":true' in request.content.replace(b" ", b""):
                raise httpx.ReadTimeout("slow")
            return httpx.Response(200, json=_counts(contributions=3))

        return httpx.Client(transport=httpx.MockTransport(answer), **given)

    env = {TOKEN_VARIABLE: _ADMIN_TOKEN}
    there = ["--server", "https://server.example", "--old"]
    assert main([*there, "--delete"], env=env, client_factory=factory) == 1
    assert "It stopped: slow" in capsys.readouterr().err
    assert main(there, env={}) == 2
    assert main(["--server", "http://server.example", "--old"], env=env) == 2
    with pytest.raises(SystemExit):
        main(["--server", "https://server.example"], env=env)
