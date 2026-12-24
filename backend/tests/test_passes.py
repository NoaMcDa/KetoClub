"""How many new menus an account may open, and the codes that raise it (D105):
the rules, then one contract over both stores (D47)."""

import asyncio
from collections.abc import AsyncIterator
from dataclasses import replace
from datetime import UTC, date, datetime, timedelta

import pytest

from app.accounts.passes import (
    CODE_DAYS,
    HOLD_SECONDS,
    PASS_MENUS,
    TASTE_MENUS,
    Allowance,
    PassKind,
    PassRepository,
    Refused,
    Taken,
    code_mark,
    new_code,
    pass_repository_for,
)
from tests.store_support import STORE_KINDS, open_store

NOW = datetime(2026, 12, 24, 12, 0, tzinfo=UTC)
MARK = "a" * 64


@pytest.fixture(params=STORE_KINDS)
async def passes(request: pytest.FixtureRequest) -> AsyncIterator[PassRepository]:
    async with open_store(request.param) as store:
        yield pass_repository_for(store)


def _with_pass(kind: PassKind = "days30", at: datetime = NOW) -> Allowance:
    return Allowance().opened(kind, MARK, at)


async def _open(passes: PassRepository, uid: str, now: datetime = NOW) -> None:
    mark = code_mark(await passes.make_code("days30", now))
    assert mark is not None
    assert isinstance(await passes.open_pass(uid, mark, now), Allowance)


async def _read_menus(
    passes: PassRepository, uid: str, count: int, now: datetime = NOW
) -> None:
    for _ in range(count):
        taken = await passes.take(uid, now)
        assert isinstance(taken, Taken)
        await passes.finish(uid, taken, counted=True)


# --- the rules -------------------------------------------------------------------


def test_the_owners_taste_is_two_menus() -> None:
    assert TASTE_MENUS == 2


def test_a_pass_ends_on_its_date_in_israel() -> None:
    # 23:30 UTC is already the 25th in Israel.
    opened = _with_pass(at=datetime(2026, 12, 24, 23, 30, tzinfo=UTC))

    assert opened.pass_from == date(2026, 12, 25)
    last_evening = datetime(2027, 1, 23, 21, 59, tzinfo=UTC)
    assert opened.left(last_evening).pass_until == date(2027, 1, 23)
    after = opened.left(last_evening + timedelta(minutes=1))
    assert (after.limit, after.pass_until) == (TASTE_MENUS, None)


def test_a_year_has_twelve_periods_from_the_day_it_was_opened() -> None:
    year = _with_pass("year")
    start = date(2026, 12, 24)

    periods = [year.period_on(start + timedelta(days=n)) for n in range(366)]

    assert periods[29:31] == [0, 1]
    assert periods[364] == 11
    assert periods[365] is None
    assert year.left(NOW).again_on == date(2027, 1, 23)
    assert year.left(NOW + timedelta(days=350)).again_on is None


def test_a_new_period_starts_the_count_again() -> None:
    used = replace(_with_pass("year"), period_used=PASS_MENUS)

    assert used.taken("h", NOW) == "passSpent"
    assert used.left(NOW + timedelta(days=30)).left == PASS_MENUS


def test_a_second_code_adds_to_the_pass_that_is_open() -> None:
    twice = replace(_with_pass(), period_used=3).opened("year", MARK, NOW)

    assert twice.pass_days == 395
    assert twice.left(NOW).left == PASS_MENUS - 3


def test_a_code_after_the_last_menu_of_a_pass_begins_a_new_one_today() -> None:
    later = NOW + timedelta(days=10)
    worn = replace(_with_pass(), period_used=PASS_MENUS)

    renewed = worn.opened("days30", MARK, later)

    assert renewed.pass_from == later.date()
    assert renewed.left(later).left == PASS_MENUS


def test_a_menu_finished_after_its_period_is_not_charged_to_the_next() -> None:
    year = _with_pass("year")
    before = year.taken("old", NOW + timedelta(days=29))
    assert isinstance(before, Allowance)
    moved = replace(before, period=1, period_used=4)

    assert moved.finished(before.holds[0], counted=True).period_used == 4


@pytest.mark.parametrize("typed", ["", "ABCD", "ABCD-EFGH-JKM0", "אבגד-EFGH-JKMN"])
def test_what_cannot_be_a_code_has_no_mark(typed: str) -> None:
    assert code_mark(typed) is None


def test_a_code_is_read_however_it_is_typed() -> None:
    code = new_code()

    assert len(code) == 14
    assert code_mark(f" {code.lower().replace('-', ' ')}\n") == code_mark(code)
    assert code not in (code_mark(code) or "")


# --- the stores ------------------------------------------------------------------


async def test_the_taste_is_counted_and_then_refused(passes: PassRepository) -> None:
    await _read_menus(passes, "u1", TASTE_MENUS)

    refused = await passes.take("u1", NOW + timedelta(days=400))

    assert isinstance(refused, Refused)
    assert refused.reason == "tasteSpent"
    assert (await passes.read("u1")).holds == ()
    assert isinstance(await passes.take("u2", NOW), Taken)


async def test_a_menu_that_failed_is_not_counted(passes: PassRepository) -> None:
    for _ in range(TASTE_MENUS + 1):
        taken = await passes.take("u1", NOW)
        assert isinstance(taken, Taken)
        await passes.finish("u1", taken, counted=False)

    assert (await passes.read("u1")).left(NOW).left == TASTE_MENUS


async def test_requests_at_once_cannot_pass_the_limit(passes: PassRepository) -> None:
    results = await asyncio.gather(*(passes.take("u1", NOW) for _ in range(6)))

    assert sum(isinstance(result, Taken) for result in results) == TASTE_MENUS


async def test_a_place_whose_request_died_is_free_again(
    passes: PassRepository,
) -> None:
    for _ in range(TASTE_MENUS):
        await passes.take("u1", NOW)

    assert isinstance(await passes.take("u1", NOW), Refused)
    later = NOW + timedelta(seconds=HOLD_SECONDS + 1)
    assert isinstance(await passes.take("u1", later), Taken)


async def test_a_pass_has_a_limit_of_its_own_and_an_end(
    passes: PassRepository,
) -> None:
    assert await passes.pass_ends_at("u1") is None
    await _read_menus(passes, "u1", 1)
    await _open(passes, "u1")
    await _read_menus(passes, "u1", PASS_MENUS)

    refused = await passes.take("u1", NOW)

    assert isinstance(refused, Refused)
    assert refused.reason == "passSpent"
    # Midnight in Israel, two hours before UTC's.
    assert await passes.pass_ends_at("u1") == datetime(2027, 1, 22, 22, 0, tzinfo=UTC)
    after = (await passes.read("u1")).left(NOW + timedelta(days=30))
    assert (after.limit, after.left) == (TASTE_MENUS, TASTE_MENUS - 1)


async def test_a_code_works_once(passes: PassRepository) -> None:
    mark = code_mark(await passes.make_code("year", NOW))
    assert mark is not None
    assert await passes.check_code(mark, NOW) is None

    opened = await passes.open_pass("u1", mark, NOW)

    assert isinstance(opened, Allowance)
    assert await passes.open_pass("u1", mark, NOW) == opened
    assert await passes.open_pass("u2", mark, NOW) == "passCodeUsed"
    assert await passes.check_code(mark, NOW) == "passCodeUsed"
    assert await passes.read("u2") == Allowance()


async def test_two_people_cannot_use_one_code_at_once(passes: PassRepository) -> None:
    mark = code_mark(await passes.make_code("year", NOW))
    assert mark is not None

    results = await asyncio.gather(
        *(passes.open_pass(f"u{n}", mark, NOW) for n in range(4))
    )

    assert sum(isinstance(result, Allowance) for result in results) == 1


async def test_a_code_that_ended_or_never_was_opens_nothing(
    passes: PassRepository,
) -> None:
    mark = code_mark(await passes.make_code("year", NOW))
    assert mark is not None
    late = NOW + timedelta(days=CODE_DAYS)

    assert await passes.open_pass("u1", mark, late) == "passCodeEnded"
    assert await passes.open_pass("u1", MARK, NOW) == "passCodeUnknown"
    assert await passes.check_code(MARK, NOW) == "passCodeUnknown"
    assert await passes.read("u1") == Allowance()


async def test_deleting_forgets_the_count_and_the_pass(
    passes: PassRepository,
) -> None:
    await _open(passes, "u1")
    taken = await passes.take("u1", NOW)
    assert isinstance(taken, Taken)

    assert await passes.delete("u1") is True
    await passes.finish("u1", taken, counted=True)

    assert await passes.read("u1") == Allowance()
    assert await passes.delete("u1") is False
