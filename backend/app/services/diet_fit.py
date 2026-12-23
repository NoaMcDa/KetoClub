"""Keeping a stored menu's fit beside it (D64): what the map's pins need to
say "60% fit you" under any choice of preferences.

The tally (:mod:`app.facts.fit`) is made only from facts the server read
itself, never from anything a client sends, and only from facts that are
already paid for: storing it asks the model nothing. There are two moments:

* **a menu is stored** (:func:`fit_from_cache`): its facts may have been
  read when the person opened it;
* **facts are read** (:func:`keep_fit`): the menu may be on the map already.

:func:`keep_fit` writes only when the stored menu has the very dishes the
facts were read from, so a request that names someone else's restaurant
cannot change its pin.
"""

import logging
from collections.abc import Mapping
from datetime import UTC, datetime
from typing import get_args

from fastapi import Request

from app.facts.fit import menu_fit
from app.facts.record import parse
from app.facts.repair import answer_errors
from app.keto.dish_kind import DishKind, dish_kinds_of
from app.keto.language import served_part
from app.keto.models import Menu, to_json
from app.schemas import MenuStoreSource
from app.services.facts import FACTS_MAX_DISHES, facts_key, menu_dishes
from app.services.facts_extract import FactsRecord
from app.services.write_cap import StoreWriteCap
from app.store.base import (
    FACTS_CACHE_TTL_SECONDS,
    PLACE_KEY_PREFIX,
    Store,
    StoredMenuRecord,
    same_dishes,
)

logger = logging.getLogger("ketoclub.facts")


async def keep_fit(
    request: Request, menu: Menu, records: Mapping[str, FactsRecord]
) -> None:
    """Puts the tally of ``records`` on the stored menu of ``menu``'s venue,
    when there is one with these dishes and another tally. Never raises:
    the map can wait, the answer that was paid for cannot."""
    try:
        await _keep(request, menu, records)
    except Exception as error:  # noqa: BLE001 - never fails the answer
        logger.warning("facts fit not kept error=%s", type(error).__name__)


async def _keep(
    request: Request, menu: Menu, records: Mapping[str, FactsRecord]
) -> None:
    kinds = dish_kinds_of(menu)
    fit = menu_fit(
        parse(record)
        for dish_id, record in records.items()
        if kinds.get(dish_id, DishKind.FOOD).counts_toward_score
    )
    if fit is None:
        return
    store: Store = request.app.state.store
    sent = to_json(menu)
    stored = await _stored(store, menu.venue_ref.source, menu.venue_ref.platform_id)
    if stored is None or stored.fit == fit or not same_dishes(stored.menu_json, sent):
        return
    # Every store write spends the server-wide cap (D56); this one needed no
    # account.
    cap: StoreWriteCap = request.app.state.store_write_cap
    if not cap.spend(anonymous=True).allowed:
        return
    cells = await store.menus.set_fit(
        stored.source, stored.platform_id, menu=sent, fit=fit
    )
    request.app.state.map_tile_cache.forget(cells)
    logger.info("facts fit kept cells=%d", len(cells))


async def _stored(
    store: Store, source: str, platform_id: str
) -> StoredMenuRecord | None:
    """The stored menu a request's venue names. A menu keyed by its place
    may be stored under the other source than the map opened it by."""
    others = (
        [other for other in get_args(MenuStoreSource) if other != source]
        if platform_id.startswith(PLACE_KEY_PREFIX)
        else []
    )
    for candidate in (source, *others):
        found = await store.menus.get(candidate, platform_id)
        if found is not None:
            return found
    return None


async def fit_from_cache(request: Request, menu: Menu) -> None:
    """:func:`keep_fit` for a menu just stored, from the facts cache alone:
    nothing when the engine is off or its facts were never read."""
    state = request.app.state
    if state.facts_extractor is None:
        return
    try:
        dishes = menu_dishes(served_part(menu).menu, FACTS_MAX_DISHES)
        payload = await state.store.facts_cache.read(
            facts_key(dishes, state.facts_extractor),
            FACTS_CACHE_TTL_SECONDS,
            datetime.now(UTC),
        )
    except Exception as error:  # noqa: BLE001 - never fails the upload
        logger.warning("facts fit not read error=%s", type(error).__name__)
        return
    records = None if payload is None else payload.get("dishes")
    if isinstance(records, dict):
        asked = {dish_id for dish_id, _ in dishes}
        await keep_fit(
            request,
            menu,
            {i: r for i, r in records.items() if i in asked and not answer_errors(r)},
        )
