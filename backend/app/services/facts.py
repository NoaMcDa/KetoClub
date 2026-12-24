"""A menu's dish facts for ``POST /v1/facts`` (D64): the cache, then the
paid model.

:func:`read_facts` answers in this order, and spends nothing before the last:

1. ``FACTS_ENGINE=off``: 503 ``notConfigured``, whatever the menu.
2. A menu with no dish: 422 ``noDishesFound``. A menu in a language no engine
   answers: :class:`~app.services.classify.UnsupportedLanguage`, by the rule
   of ``/v1/classify`` (D40).
3. **The facts cache** (``store.facts_cache``): answers with no key and
   no budget.
4. No key: 503 ``notConfigured``.
5. The extractor (:mod:`app.services.facts_extract`), which holds the month's
   money before each request. When it reads no dish at all: 503
   ``budgetSpent``, 504 ``timeout`` or 502 ``badResponse``.

**A new menu may need an account** (``MENU_PASS``, D105): just before step 5,
:mod:`app.services.menu_allowance` holds one of the person's places, and it is
counted only when a dish was read. A menu that is kept in part is not new, so
the rest of it is read for whoever opens it, and nobody is counted.

**The cache key** (:func:`facts_key`) is what the model is sent and how: the
dishes' ids and text, the record's schema version, the model, and the
extractor's fingerprint (its settings, instructions and schema). A changed
dish, prompt or model is another key; the venue, prices, language setting
and who asked are not in it, and nothing of them is kept beside the facts.

**A menu read in part is kept in part.** Reading costs money, so what was
read is never thrown away: dishes worth asking about another time
(:class:`~app.services.facts_extract.Extraction`) are asked for, alone, when
the menu is opened again. If that cannot be done now, the part that is
kept is the answer. A dish the model answered badly twice is given up and not
asked about again. When that is every dish it was asked about, there is no
part to keep, but it is remembered all the same, for
:data:`NOTHING_READ_SECONDS` (#765): the menu answers ``nothingRead``, so
that the app offers no other try, and costs nothing until then.

**What the model was not sure of** is kept beside the records, under ``unsure``
(D90), for counting. It is in no answer: where a doubt changes one, the record
itself already asks. An older entry has none.

**One menu at a time.** Two requests for one menu at once would pay for it
twice, so the second waits for the first and reads what it kept.
"""

import asyncio
import hashlib
import json
import logging
import time
from collections.abc import AsyncIterator, Mapping
from contextlib import asynccontextmanager
from dataclasses import dataclass, field
from datetime import UTC, datetime
from typing import Final, Literal
from weakref import WeakValueDictionary

from fastapi import Request
from starlette.concurrency import run_in_threadpool

from app.errors import BackendError
from app.facts.doubts import readable_doubts
from app.facts.repair import answer_errors
from app.facts_model.schema import FACTS_SCHEMA_VERSION
from app.keto.language import menu_language, served_part
from app.keto.models import Menu
from app.model.dish_input import InvalidDishInput, KetonDishInput
from app.model.dish_text import dish_text
from app.model.sources import converter_for
from app.model.sources.text import dish_inputs as text_dish_inputs
from app.services.classify import UnsupportedLanguage, serves_language
from app.services.facts_extract import (
    Extraction,
    FactsExtractor,
    FactsRecord,
)
from app.services.menu_allowance import Diner, Place
from app.services.metrics import FactsRefusal, Metrics
from app.store.base import FACTS_CACHE_TTL_SECONDS, FactsCacheRepository

logger = logging.getLogger("ketoclub.facts")

FACTS_MAX_DISHES: Final = 300
"""The most dishes of one menu the model reads, in menu order; the rest are
"unread". It bounds what one menu can cost."""

FACTS_DEADLINE_SECONDS: Final = 100.0
"""The longest one answer may take, under the app's 120 s wait. What is not
read by then is "unread" and asked for when the menu is opened again."""

MAX_DISH_CHARS: Final = 8_000
"""The longest dish text the model is sent. A longer one is "unread" rather
than cut: what was cut off could be the ingredient somebody avoids."""

NOTHING_READ_SECONDS: Final = 24 * 60 * 60
"""How long a menu of which nothing could be read is not paid for again. Much
shorter than facts are kept: it may have been the model's bad day."""

_STATUS: Final[Mapping[FactsRefusal, int]] = {
    "notConfigured": 503,
    "budgetSpent": 503,
    "timeout": 504,
    "badResponse": 502,
    "nothingRead": 502,
    "internalError": 500,
}

Dishes = list[tuple[str, KetonDishInput]]


class MenuLocks:
    """One lock a menu being read, gone with its last reader."""

    def __init__(self) -> None:
        self._locks: WeakValueDictionary[str, asyncio.Lock] = WeakValueDictionary()

    def of(self, key: str) -> asyncio.Lock:
        """The lock of the menu ``key``."""
        return self._locks.setdefault(key, asyncio.Lock())


@dataclass(frozen=True, slots=True)
class FactsContext:
    """Everything :func:`read_facts` reads from the app, for one request."""

    extractor: FactsExtractor
    cache: FactsCacheRepository
    locks: MenuLocks
    metrics: Metrics
    max_dishes: int
    ttl_seconds: int
    deadline_seconds: float
    diner: Diner | None = None
    """Whose new menus are counted; None when nobody's are."""

    @classmethod
    def of(cls, request: Request, diner: Diner | None = None) -> "FactsContext":
        """The context of one request. 503 ``notConfigured`` while the engine
        is off, so a route builds it before it reads the body."""
        state = request.app.state
        if state.facts_extractor is None:
            state.metrics.count_facts_refusal("notConfigured")
            raise BackendError(503, "notConfigured")
        return cls(
            extractor=state.facts_extractor,
            cache=state.store.facts_cache,
            locks=state.facts_locks,
            metrics=state.metrics,
            max_dishes=FACTS_MAX_DISHES,
            ttl_seconds=FACTS_CACHE_TTL_SECONDS,
            deadline_seconds=FACTS_DEADLINE_SECONDS,
            diner=diner,
        )

    @asynccontextmanager
    async def new_menu(self, menu: Menu) -> AsyncIterator[Place]:
        """A place for one new ``menu``, or the refusal of
        :mod:`app.services.menu_allowance`."""
        if self.diner is None:
            yield Place(with_pass=False)
            return
        async with self.diner.new_menu(menu) as place:
            yield place


@dataclass(frozen=True, slots=True)
class MenuFacts:
    """A menu's facts: every dish of it is in :attr:`dishes` or
    :attr:`unread`, never in both."""

    model: str
    dishes: dict[str, FactsRecord]
    unread: list[str]
    cache: Literal["hit", "miss"]
    """``hit`` when the cache alone answered; ``miss`` when the model read
    something of it just now."""


@dataclass(frozen=True, slots=True)
class _Kept:
    """What the cache holds of a menu."""

    records: dict[str, FactsRecord]
    given_up: frozenset[str] = frozenset()
    unsure: dict[str, tuple[str, ...]] = field(default_factory=dict)
    """The doubts of :attr:`records`, by dish id (D90)."""


def menu_dishes(menu: Menu, max_dishes: int) -> Dishes:
    """The dishes the model may be asked about, each id once (its first
    listing), in menu order: at most ``max_dishes``, with an input that
    validates (the converter Keton reads the menu's source through, else the
    pasted text's) and no longer than :data:`MAX_DISH_CHARS`."""
    convert = converter_for(menu.venue_ref.source) or text_dish_inputs
    first: dict[str, KetonDishInput | InvalidDishInput] = {}
    for dish_id, dish in convert(menu):
        first.setdefault(dish_id, dish)
    readable = [
        (dish_id, dish)
        for dish_id, dish in first.items()
        if isinstance(dish, KetonDishInput) and len(dish_text(dish)) <= MAX_DISH_CHARS
    ]
    return readable[:max_dishes]


def facts_key(dishes: Dishes, extractor: FactsExtractor) -> str:
    """The cache key: a sha256 of ``dishes``' ids and text, the schema
    version, the model and the extractor's fingerprint."""
    material = [
        [[dish_id, dish_text(dish)] for dish_id, dish in dishes],
        FACTS_SCHEMA_VERSION,
        extractor.name,
        extractor.fingerprint,
    ]
    text = json.dumps(material, ensure_ascii=False, separators=(",", ":"))
    return hashlib.sha256(text.encode("utf-8")).hexdigest()


async def asked_dishes(menu: Menu, max_dishes: int) -> Dishes:
    """What of ``menu`` the model would be asked about. Raises
    :class:`~app.errors.BackendError` for a menu it never reads."""
    if not menu.all_dishes():
        raise BackendError(422, "noDishesFound")
    # The Hebrew part of a menu printed twice (#725), as /v1/classify.
    # Both read every word: off the event loop, as the rules are (#761).
    part = (await run_in_threadpool(served_part, menu)).menu
    language = await run_in_threadpool(menu_language, part)
    if not serves_language(language):
        raise UnsupportedLanguage(language)
    return menu_dishes(part, max_dishes)


async def read_facts(menu: Menu, context: FactsContext) -> MenuFacts:
    """The facts of ``menu`` (module docstring). Raises
    :class:`~app.errors.BackendError` for every answer that is not 200."""
    extractor = context.extractor
    dishes = await asked_dishes(menu, context.max_dishes)
    deadline = time.monotonic() + context.deadline_seconds
    key = facts_key(dishes, extractor)
    lock = context.locks.of(key)
    try:
        async with asyncio.timeout(context.deadline_seconds):
            await lock.acquire()
    except TimeoutError:
        raise _refused(context, "timeout") from None
    try:
        records, cache = await _records(menu, dishes, key, context, deadline)
    finally:
        lock.release()

    ids = dict.fromkeys(dish.id for dish in menu.all_dishes())
    unread = [dish_id for dish_id in ids if dish_id not in records]
    context.metrics.count_facts_answer(cache, read=len(records), unread=len(unread))
    logger.info("facts cache=%s read=%d unread=%d", cache, len(records), len(unread))
    return MenuFacts(
        model=extractor.name,
        dishes={dish_id: records[dish_id] for dish_id in ids if dish_id in records},
        unread=unread,
        cache=cache,
    )


async def _records(
    menu: Menu,
    dishes: Dishes,
    key: str,
    context: FactsContext,
    deadline: float,
) -> tuple[dict[str, FactsRecord], Literal["hit", "miss"]]:
    """The records of ``menu``'s ``dishes``: the kept ones, and the model's for the
    rest."""
    kept = await _read_cache(context, key, dishes)
    pending = [
        (dish_id, dish)
        for dish_id, dish in dishes
        if dish_id not in kept.records and dish_id not in kept.given_up
    ]
    if not pending:
        if kept.records:
            return kept.records, "hit"
        # Every dish is given up, or unreadable (blank, or too long).
        raise _refused(context, "nothingRead")

    reason: FactsRefusal
    if not context.extractor.ready:
        reason = "notConfigured"
    else:
        found = await _extracted(
            menu if not kept.records else None, pending, context, deadline
        )
        if found.failure is None:
            return await _merged(context, key, kept, found), "miss"
        if found.given_up:
            # Remembered, so the same dishes are not paid for at every opening.
            await _merged(context, key, kept, found)
        # With every dish given up, asking again reads this cache for a day.
        gone = found.given_up.issuperset(dish_id for dish_id, _ in pending)
        reason = "nothingRead" if gone else found.failure
    if kept.records:
        return kept.records, "hit"
    raise _refused(context, reason)


async def _extracted(
    new: Menu | None, dishes: Dishes, context: FactsContext, deadline: float
) -> Extraction:
    """What the model reads of ``dishes``; for a ``new`` menu, in a place that
    is counted when it read any."""
    if new is None:
        return await context.extractor.extract(dishes, deadline=deadline)
    async with context.new_menu(new) as place:
        found = await context.extractor.extract(
            dishes, deadline=deadline, may_use_kept=place.with_pass
        )
        place.counted = found.failure is None
    return found


async def _merged(
    context: FactsContext, key: str, kept: _Kept, found: Extraction
) -> dict[str, FactsRecord]:
    """``kept`` with what was just read, kept for the next opening. A cache
    that cannot be written never fails an answer that was paid for."""
    records = {**kept.records, **found.records}
    now = datetime.now(UTC)
    payload: dict[str, object] = {
        "dishes": records,
        "given_up": sorted(kept.given_up | found.given_up),
        "unsure": {
            i: list(said) for i, said in {**kept.unsure, **found.unsure}.items()
        },
    }
    if not records:
        payload["until"] = now.timestamp() + NOTHING_READ_SECONDS
    try:
        await context.cache.write(key, payload, now)
    except Exception as error:  # noqa: BLE001 - the answer goes out anyway
        logger.warning("facts_cache write failed error=%s", type(error).__name__)
    return records


async def _read_cache(context: FactsContext, key: str, dishes: Dishes) -> _Kept:
    """What the cache holds for ``key``. Each record is validated again, so
    a rule that got stricter is asked about again rather than broken; a read
    that fails is a miss. So is a menu of which nothing was read, once its
    ``until`` has passed."""
    now = datetime.now(UTC)
    try:
        payload = await context.cache.read(key, context.ttl_seconds, now)
    except Exception as error:  # noqa: BLE001 - a miss, never a failure
        logger.warning("facts_cache read failed error=%s", type(error).__name__)
        payload = None
    if payload is None:
        return _Kept({})
    records = payload.get("dishes")
    given_up = payload.get("given_up")
    if not isinstance(records, dict) or not isinstance(given_up, list):
        return _Kept({})
    asked = {dish_id for dish_id, _ in dishes}
    valid = {i: r for i, r in records.items() if i in asked and not answer_errors(r)}
    until = payload.get("until")
    if not valid and not (isinstance(until, int | float) and now.timestamp() < until):
        return _Kept({})
    said = payload.get("unsure")
    unsure = {
        i: doubts
        for i, value in (said if isinstance(said, dict) else {}).items()
        if i in valid and (doubts := readable_doubts(value))
    }
    return _Kept(valid, frozenset(i for i in given_up if isinstance(i, str)), unsure)


def _refused(context: FactsContext, reason: FactsRefusal) -> BackendError:
    context.metrics.count_facts_refusal(reason)
    return BackendError(_STATUS[reason], reason)
