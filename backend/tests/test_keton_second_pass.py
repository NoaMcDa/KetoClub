"""Tests for the second pass over a Keton answer's dishes past
``KETON_MAX_DISHES`` (D38): :class:`app.services.keton_classify.KetonTail`
and :func:`app.services.keton_classify.finish_tail`, over the fake runtime of
``test_classify_keton``. No bundle, no network; every dish is invented.
"""

import asyncio
import dataclasses
from collections.abc import Iterator

import pytest
from sqlalchemy import Engine

from app.config import Settings
from app.db import build_engine
from app.keto.models import ANALYSIS_SCHEMA_VERSION, Menu, MenuAnalysed, to_json
from app.models import Base
from app.services import analysis_cache, keton_classify
from app.services.classify import Classified, ClassifyContext, classify
from app.services.keton_classify import KetonTail, cache_model, finish_tail
from tests.test_classify_keton import (
    _KETON_04,
    _NOW,
    _OPTIONS,
    FakeRuntime,
    _context,
    _menu_of,
    _settings,
)

# These menus are English and their subject is not the menu's language:
# served as if an engine answered English (D40, ``conftest.english_served``).
pytestmark = pytest.mark.usefixtures("english_served")

_CAP = 3


@pytest.fixture
def db() -> Iterator[Engine]:
    built = build_engine(Settings(DATABASE_URL="sqlite:///:memory:"))
    Base.metadata.create_all(built)
    yield built
    built.dispose()


def _seven() -> Menu:
    """Seven dishes: three under the cap, four past it (one a napkin, which
    Keton calls not a dish)."""
    return _menu_of(
        "website",
        [
            ("Mains", [("d1", "Steak"), ("d2", "Pasta"), ("d3", "Fish")]),
            (
                "More",
                [
                    ("d4", "Pasta salad"),
                    ("d5", "Napkin"),
                    ("d6", "Salmon"),
                    ("d7", "Pasta bake"),
                ],
            ),
        ],
    )


def _capped(**overrides: object) -> Settings:
    return _settings(KETON_MAX_DISHES=_CAP, **overrides)


def _classified(menu: Menu, context: ClassifyContext) -> Classified:
    result = asyncio.run(classify(menu, _OPTIONS, context, now=_NOW))
    assert result is not None
    return result


def _key(menu: Menu) -> str:
    return analysis_cache.cache_key(
        menu,
        model=cache_model("0.4"),
        schema_version=ANALYSIS_SCHEMA_VERSION,
        options=None,
    )


def _keton_ids(analysis: MenuAnalysed) -> list[str]:
    return [dish.dish_id for dish in analysis.dishes if dish.confidence is not None]


# --- the ticket -------------------------------------------------------------


def test_an_answer_past_the_cap_carries_its_tail(db: Engine) -> None:
    runtime = FakeRuntime()
    menu = _seven()

    result = _classified(menu, _context(db, keton=runtime, settings=_capped()))

    assert result.cache == "miss"
    assert _keton_ids(result.analysis) == ["d1", "d2", "d3"]
    tail = result.tail
    assert isinstance(tail, KetonTail)
    assert tail.indexes == (3, 4, 5, 6)
    assert tail.key == _key(menu)
    assert tail.version == "0.4"
    assert len(runtime.calls) == 1  # the live answer read only the first three


def test_a_menu_at_the_cap_has_no_tail(db: Engine) -> None:
    menu = _menu_of("website", [("Mains", [("d1", "Steak"), ("d2", "Fish")])])

    result = _classified(menu, _context(db, keton=FakeRuntime(), settings=_capped()))

    assert result.tail is None


def test_off_answers_exactly_as_before(db: Engine) -> None:
    on = _classified(_seven(), _context(db, keton=FakeRuntime(), settings=_capped()))
    other = build_engine(Settings(DATABASE_URL="sqlite:///:memory:"))
    Base.metadata.create_all(other)
    off_context = _context(
        other, keton=FakeRuntime(), settings=_capped(KETON_BACKGROUND_TAIL=False)
    )

    off = _classified(_seven(), off_context)
    other.dispose()

    assert off.tail is None
    assert to_json(off.analysis) == to_json(on.analysis)


def test_the_setting_defaults_on() -> None:
    assert Settings().KETON_BACKGROUND_TAIL is True


def test_a_cached_answer_still_holding_rules_dishes_carries_its_tail(
    db: Engine,
) -> None:
    runtime = FakeRuntime()
    # Written with the second pass off: the row holds the capped answer.
    _classified(
        _seven(),
        _context(db, keton=runtime, settings=_capped(KETON_BACKGROUND_TAIL=False)),
    )

    hit = _classified(_seven(), _context(db, keton=runtime, settings=_capped()))

    assert hit.cache == "hit"
    assert hit.tail is not None and hit.tail.indexes == (3, 4, 5, 6)
    assert len(runtime.calls) == 1  # a hit runs no inference


# --- the second pass --------------------------------------------------------


def test_the_tail_is_judged_by_keton_and_the_cache_holds_the_whole_menu(
    db: Engine,
) -> None:
    runtime = FakeRuntime()
    context = _context(db, keton=runtime, settings=_capped())
    first = _classified(_seven(), context)
    assert first.tail is not None

    finished = asyncio.run(finish_tail(first.tail, context, now=_NOW))

    assert finished is not None
    assert finished.engine == _KETON_04
    # d5 (a napkin) is not a dish; every other dish is Keton's now.
    assert [dish.dish_id for dish in finished.dishes] == [
        "d1",
        "d2",
        "d3",
        "d4",
        "d6",
        "d7",
    ]
    assert _keton_ids(finished) == ["d1", "d2", "d3", "d4", "d6", "d7"]
    by_id = {dish.dish_id: dish for dish in finished.dishes}
    assert [by_id[d].rule_code for d in ("d4", "d6", "d7")] == ["R1", "Y1", "R1"]
    # The first three are the live answer's, untouched.
    assert [to_json(d) for d in finished.dishes[:3]] == [
        to_json(d) for d in first.analysis.dishes[:3]
    ]
    # Only the four tail dishes ran, at most KETON_MAX_DISHES at a time.
    assert [len(call) for call in runtime.calls] == [3, 3, 1]
    cached = analysis_cache.read_cached(db, _key(_seven()), 3600, _NOW)
    assert cached is not None and to_json(cached) == to_json(finished)
    keton = context.metrics.snapshot()["keton"]
    assert keton["dishes"] == 3 + 3  # live three, then d4, d6, d7
    assert keton["not_a_dish"] == 1


_LONG_CAP = 100
"""The cap the long menu below is cut at, written here so the test does not
follow the default (D59 moved it)."""

_TAIL_BASES = ("סלמון על הגריל", "פסטה ברוטב", "מפית", "סלט ירוק", "אנטריקוט")


def _long_hebrew_menu() -> Menu:
    """150 invented Hebrew dishes, the first ``KETON_MAX_DISHES`` (set to
    100 here, :data:`_LONG_CAP`) of them Keton's in the live answer. The
    head holds a napkin (not a dish, so the analysis has one dish fewer
    than the menu before the tail) and a
    dish whose input does not validate (a heading of one space, so the rule
    engine decides it); the tail mixes dishes whose rule-engine verdict
    differs from Keton's, and napkins. Names are unique, so a verdict on
    the wrong dish shows by its name."""

    def head_name(i: int) -> str:
        if i == 7:
            return "מפית"
        return f"פסטה {i}" if i % 3 == 0 else f"סטייק {i}"

    return _menu_of(
        "scan",
        [
            ("עיקריות", [(f"d{i}", head_name(i)) for i in range(50)]),
            (" ", [("d50", "סטייק 50")]),
            ("מהגריל", [(f"d{i}", head_name(i)) for i in range(51, 100)]),
            (
                "תוספות",
                [
                    (f"d{i}", f"{_TAIL_BASES[i % len(_TAIL_BASES)]} {i}")
                    for i in range(100, 150)
                ],
            ),
        ],
    )


def _own_keton_verdict(name: str) -> str | None:
    """What the fake runtime says about a dish named ``name``: its verdict,
    or None for a napkin (not a dish)."""
    if "פסטה" in name:
        return "nonKeto"
    if "מפית" in name:
        return None
    return "modifiable"


def test_after_the_second_pass_the_head_keeps_its_verdicts_and_each_tail_dish_its_own(
    db: Engine,
) -> None:
    # Issue #578: dishes 1-100 keep their verdicts, and each verdict Keton
    # gave the tail sits on its own dish id (merged by id, not position).
    context = _context(
        db, keton=FakeRuntime(), settings=_settings(KETON_MAX_DISHES=_LONG_CAP)
    )
    menu = _long_hebrew_menu()
    all_dishes = menu.all_dishes()
    first = _classified(menu, context)
    assert first.tail is not None
    assert first.tail.indexes == tuple(range(100, 150))

    finished = asyncio.run(finish_tail(first.tail, context, now=_NOW))

    assert finished is not None
    before = {dish.dish_id: to_json(dish) for dish in first.analysis.dishes}
    after = {dish.dish_id: dish for dish in finished.dishes}
    head = [dish.id for dish in all_dishes[:100]]
    # The head, byte for byte: Keton's verdicts, the rule engine's for the
    # dish whose input did not validate, and still no verdict for the napkin.
    assert {i: to_json(after[i]) for i in head if i in after} == {
        i: before[i] for i in head if i in before
    }
    assert set(head) - set(after) == {"d7"}
    assert after["d50"].confidence is None
    # The tail: each dish carries what Keton says about its own name.
    for dish in all_dishes[100:]:
        wanted = _own_keton_verdict(dish.name)
        judged = after.get(dish.id)
        if wanted is None:
            assert judged is None  # a napkin left the list
            continue
        assert judged is not None, dish.id
        assert (judged.name, judged.verdict) == (dish.name, wanted)
        assert judged.confidence is not None
    # In menu order, one verdict per dish that has one.
    assert [dish.dish_id for dish in finished.dishes] == [
        dish.id for dish in all_dishes if dish.id in after
    ]
    # Some tail verdicts did change: the rule engine's were not Keton's.
    changed = [
        dish.id
        for dish in all_dishes[100:]
        if dish.id in after
        and dish.id in before
        and before[dish.id]["verdict"] != after[dish.id].verdict
    ]
    assert changed


def test_the_next_open_is_complete_at_once(db: Engine) -> None:
    runtime = FakeRuntime()
    context = _context(db, keton=runtime, settings=_capped())
    first = _classified(_seven(), context)
    assert first.tail is not None
    finished = asyncio.run(finish_tail(first.tail, context, now=_NOW))
    assert finished is not None
    calls = len(runtime.calls)

    again = _classified(_seven(), context)

    assert again.cache == "hit"
    assert again.tail is None
    assert _keton_ids(again.analysis) == _keton_ids(finished)
    assert len(runtime.calls) == calls


def test_a_tail_dish_the_rules_do_not_know_is_judged_by_keton_once(
    db: Engine,
) -> None:
    # D91: past the cap the rules give "Chef surprise" no verdict. It is
    # listed as not read until Keton judges it, and then no longer.
    names = ["Steak", "Fish", "Salmon", "Chef surprise", "Napkin", "Tuna"]
    menu = _menu_of(
        "website", [("Mains", [(f"d{i}", name) for i, name in enumerate(names, 1)])]
    )
    runtime = FakeRuntime()
    context = _context(db, keton=runtime, settings=_capped())
    first = _classified(menu, context)
    assert first.analysis.unclassified == ["Chef surprise"]
    assert first.tail is not None and first.tail.indexes == (3, 4, 5)
    # Asked again before the second pass ran: the same dishes wait.
    waiting = _classified(menu, context)
    assert waiting.cache == "hit"
    assert waiting.tail is not None and waiting.tail.indexes == (3, 4, 5)

    finished = asyncio.run(finish_tail(first.tail, context, now=_NOW))

    assert finished is not None
    assert _keton_ids(finished) == ["d1", "d2", "d3", "d4", "d6"]
    assert finished.unclassified == []
    assert _classified(menu, context).tail is None


def test_a_bundle_changed_since_judges_nothing(db: Engine) -> None:
    context = _context(db, keton=FakeRuntime(), settings=_capped())
    first = _classified(_seven(), context)
    assert first.tail is not None
    newer = _context(db, keton=FakeRuntime(version="0.5"), settings=_capped())

    assert asyncio.run(finish_tail(first.tail, newer, now=_NOW)) is None


def test_a_failed_inference_judges_nothing_and_writes_nothing(db: Engine) -> None:
    context = _context(db, keton=FakeRuntime(), settings=_capped())
    first = _classified(_seven(), context)
    assert first.tail is not None
    broken = _context(
        db, keton=FakeRuntime(error=RuntimeError("boom")), settings=_capped()
    )

    assert asyncio.run(finish_tail(first.tail, broken, now=_NOW)) is None
    cached = analysis_cache.read_cached(db, _key(_seven()), 3600, _NOW)
    assert cached is not None and to_json(cached) == to_json(first.analysis)
    assert broken.metrics.snapshot()["keton"]["fallbacks"]["inference_error"] == 1


def test_a_live_request_never_waits_behind_the_second_pass(db: Engine) -> None:
    runtime = FakeRuntime()
    first = _classified(_seven(), _context(db, keton=runtime, settings=_capped()))
    tail = first.tail
    assert tail is not None

    async def scenario() -> MenuAnalysed | None:
        context = _context(db, keton=runtime, settings=_capped())
        slots = context.keton_slots
        await slots.acquire()  # a live inference is running
        finishing = asyncio.create_task(finish_tail(tail, context, now=_NOW))
        await asyncio.sleep(0.2)
        live = asyncio.create_task(slots.acquire())  # a live request queues
        await asyncio.sleep(0)
        slots.release()  # the live inference ends
        # The waiting live request has the slot, not the background job.
        await asyncio.wait_for(live, 1)
        assert len(runtime.calls) == 1
        await asyncio.sleep(0.2)
        assert len(runtime.calls) == 1
        slots.release()  # the live request ends; now the job may run
        return await asyncio.wait_for(finishing, 5)

    finished = asyncio.run(scenario())

    assert finished is not None
    assert [len(call) for call in runtime.calls] == [3, 3, 1]


def test_a_cancelled_second_pass_gives_its_slot_back(db: Engine) -> None:
    runtime = FakeRuntime(delay=0.3)
    first = _classified(_seven(), _context(db, keton=runtime, settings=_capped()))
    tail = first.tail
    assert tail is not None

    async def scenario() -> bool:
        context = _context(db, keton=runtime, settings=_capped())
        finishing = asyncio.create_task(finish_tail(tail, context, now=_NOW))
        await asyncio.sleep(0.1)  # inside its first batch
        finishing.cancel()
        with pytest.raises(asyncio.CancelledError):
            await finishing
        return context.keton_slots.locked()

    assert asyncio.run(scenario()) is False


def test_keton_tail_holds_no_install_id(db: Engine) -> None:
    first = _classified(_seven(), _context(db, keton=FakeRuntime(), settings=_capped()))
    assert first.tail is not None
    assert "0123456789abcdef" not in repr(first.tail)
    assert {field.name for field in dataclasses.fields(KetonTail)} == {
        "menu",
        "analysis",
        "indexes",
        "inputs",
        "key",
        "version",
        # A bilingual menu's whole menu and withheld dish names (#725).
        "shown",
        "withheld",
    }
    assert keton_classify.KetonTail is KetonTail
