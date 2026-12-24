"""The histories people sync (D104, #658): the rule that merges two devices,
and one contract over both stores (D47)."""

from collections.abc import AsyncIterator
from datetime import UTC, datetime, timedelta

import pytest

from app.history.items import (
    HISTORY_MAX_ITEMS,
    REMOVAL_KEPT_FOR,
    HistoryFullError,
    HistoryItem,
    HistoryValue,
    dump_items,
    load_items,
    merge,
)
from app.history.repository import (
    HistoryRepository,
    history_path,
    history_repository_for,
    kept_until,
    stopped,
    with_changes,
)
from tests.store_support import STORE_KINDS, open_store

_NOW = datetime(2026, 12, 24, 12, 0, tzinfo=UTC)
_HOUR = timedelta(hours=1)


def _item(
    at: datetime = _NOW,
    *,
    place: str = "https://grill.example",
    kind: str = "dish",
    key: str = "עיקריות\nסטייק",
    note: str | None = "בלי צ'יפס",
    removed: bool = False,
) -> HistoryItem:
    return HistoryItem.model_validate(
        {
            "source": "website",
            "platformId": place,
            "kind": kind,
            "key": key,
            "changedAt": at,
            "value": None if removed else HistoryValue(worked=True, note=note),
        }
    )


# --- the merge ----------------------------------------------------------------


def test_nothing_and_nothing_is_nothing() -> None:
    merged = merge((), (), _NOW)
    assert (merged.items, merged.changed) == ((), False)


def test_one_side_is_kept_as_it_is() -> None:
    mine = _item()
    assert merge((), (mine,), _NOW).items == (mine,)
    kept = merge((mine,), (), _NOW)
    assert (kept.items, kept.changed) == ((mine,), False)


def test_changes_to_different_things_are_both_kept() -> None:
    first, second = _item(key="a"), _item(key="b")
    assert set(merge((first,), (second,), _NOW).items) == {first, second}


def test_the_later_change_to_the_same_thing_wins_whichever_comes_first() -> None:
    early = _item(_NOW - _HOUR, note="early")
    late = _item(_NOW, note="late")
    assert merge((early,), (late,), _NOW).items == (late,)
    kept = merge((late,), (early,), _NOW)
    assert (kept.items, kept.changed) == ((late,), False)


def test_a_removal_beats_an_earlier_change_and_loses_to_a_later_one() -> None:
    kept = _item(_NOW - _HOUR)
    removal = _item(_NOW, removed=True)
    again = _item(_NOW + _HOUR)
    assert merge((kept,), (removal,), _NOW).items == (removal,)
    assert merge((removal,), (again,), _NOW + _HOUR).items == (again,)


def test_a_removal_keeps_no_name_of_the_place() -> None:
    removal = _item(removed=True).model_copy(
        update={"placeName": "גריל", "city": "חיפה"}
    )
    [item] = merge((), (removal,), _NOW).items
    assert item.placeName is None
    assert (item.city, item.value) == (None, None)


def test_a_time_in_the_future_is_read_as_now() -> None:
    wrong_clock = _item(_NOW + timedelta(days=400))
    [item] = merge((), (wrong_clock,), _NOW).items
    assert item.changedAt == _NOW


def test_the_same_change_sent_twice_changes_nothing() -> None:
    mine = _item()
    assert not merge((mine,), (mine,), _NOW + _HOUR).changed


def test_an_old_removal_is_dropped_at_the_next_change() -> None:
    removal = _item(_NOW - REMOVAL_KEPT_FOR - _HOUR, key="old", removed=True)
    assert merge((removal,), (), _NOW).items == (removal,)
    fresh = _item(key="new")
    assert merge((removal,), (fresh,), _NOW).items == (fresh,)


def test_items_are_read_back_as_written() -> None:
    items = (_item(), _item(key="b", removed=True))
    assert load_items(dump_items(items)) == items


def test_too_many_items_or_too_much_text_is_full() -> None:
    with pytest.raises(HistoryFullError):
        dump_items(_item(key=str(n)) for n in range(HISTORY_MAX_ITEMS + 1))
    with pytest.raises(HistoryFullError):
        dump_items(_item(key=str(n), note="ש" * 1_000) for n in range(500))


# --- the stores -----------------------------------------------------------------


@pytest.fixture(params=STORE_KINDS)
async def history(request: pytest.FixtureRequest) -> AsyncIterator[HistoryRepository]:
    async with open_store(request.param) as store:
        yield history_repository_for(store)


async def _send(
    history: HistoryRepository,
    *items: HistoryItem,
    start: bool = False,
    keep_until: datetime | None = None,
    now: datetime = _NOW,
    uid: str = "noa",
) -> None:
    change = with_changes(items, start=start, keep_until=keep_until, now=now)
    await history.update(uid, change, now)


async def test_a_stranger_has_no_copy(history: HistoryRepository) -> None:
    assert await history.get("noa", _NOW) is None


async def test_a_copy_is_made_merged_and_kept_apart(
    history: HistoryRepository,
) -> None:
    first, second = _item(key="a"), _item(key="b")
    await _send(history, first)
    made = await history.get("noa", _NOW)
    await _send(history, second)
    after = await history.get("noa", _NOW)

    assert made is not None and after is not None
    assert made.items == (first,)
    assert set(after.items) == {first, second}
    assert after.copy_id == made.copy_id
    assert await history.get("someone else", _NOW) is None


async def test_an_empty_history_still_makes_a_copy(
    history: HistoryRepository,
) -> None:
    await _send(history, start=True)
    record = await history.get("noa", _NOW)
    assert record is not None
    assert (record.items, record.stopped) == ((), False)


async def test_deleting_the_copy_tells_the_other_devices(
    history: HistoryRepository,
) -> None:
    await _send(history, _item())
    await history.update("noa", stopped, _NOW)
    # Another device still sends what it has.
    await _send(history, _item(key="b"))
    record = await history.get("noa", _NOW)
    assert record is not None
    assert (record.items, record.stopped) == ((), True)

    await _send(history, _item(key="c"), start=True)
    again = await history.get("noa", _NOW)
    assert again is not None
    assert (again.items, again.stopped) == ((_item(key="c"),), False)


async def test_stopping_with_no_copy_leaves_nothing(
    history: HistoryRepository,
) -> None:
    await history.update("noa", stopped, _NOW)
    assert await history.get("noa", _NOW) is None


async def test_a_copy_runs_out_and_the_next_one_is_new(
    history: HistoryRepository,
) -> None:
    await _send(history, _item(), keep_until=_NOW + _HOUR)
    first = await history.get("noa", _NOW)
    later = _NOW + 2 * _HOUR
    assert await history.get("noa", later) is None

    await _send(history, _item(key="b"), now=later)
    second = await history.get("noa", later)
    assert first is not None and second is not None
    assert second.items == (_item(key="b"),)
    assert second.copy_id != first.copy_id


async def test_a_renewed_pass_moves_the_day(history: HistoryRepository) -> None:
    await _send(history, _item(), keep_until=_NOW + _HOUR)
    await history.update("noa", kept_until(_NOW + 9 * _HOUR), _NOW)
    record = await history.get("noa", _NOW + 2 * _HOUR)
    assert record is not None
    assert record.expires_at == _NOW + 9 * _HOUR
    assert kept_until(record.expires_at)(record) is None


async def test_deleting_the_account_leaves_nothing(
    history: HistoryRepository,
) -> None:
    await _send(history, _item())
    await history.delete("noa")
    await history.delete("noa")
    assert await history.get("noa", _NOW) is None


async def test_too_much_is_refused_and_the_copy_stays(
    history: HistoryRepository,
) -> None:
    await _send(history, _item())
    with pytest.raises(HistoryFullError):
        await _send(history, *(_item(key=str(n), note="ש" * 1_000) for n in range(500)))
    record = await history.get("noa", _NOW)
    assert record is not None and record.items == (_item(),)


async def test_sql_deletes_what_ran_out() -> None:
    async with open_store("sql") as store:
        history = history_repository_for(store)
        await _send(history, _item(), keep_until=_NOW + _HOUR)
        await _send(history, _item(), uid="stays")
        assert await history.purge_expired(_NOW) == 0
        assert await history.purge_expired(_NOW + 2 * _HOUR) == 1
        assert await history.get("stays", _NOW) is not None


def test_a_uid_names_no_other_collection() -> None:
    assert history_path("a/b") == "user_history/a%2Fb"
