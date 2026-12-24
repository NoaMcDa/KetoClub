"""``/admin/map-facts``: the dish facts of the restaurants already on the map
(#840), for the operator.

A pin says how a place suits thirteen preferences from a tally that exists
once somebody opened its menu with the facts on. The restaurants the owner
approves for the launch are stored by the seed, which reads no facts, so
before the launch each is read once:

* ``GET`` lists the pins with no tally, how many dishes the model would be
  asked about and what that can cost. It asks the model nothing.
* ``POST`` reads the facts of one of them. **It costs money.** It goes the way
  ``POST /v1/facts`` does: the same cache, the same monthly budget
  (``budgetSpent`` when it is used up) and the same failures.

One menu a request, so a run can stop anywhere and go on later: what has a
tally is no longer listed, and what is in the facts cache is not paid for
again. ``tools/read_map_facts.py`` walks the list and keeps to a maximum of
its own. Both take ``ADMIN_TOKEN`` (:func:`~app.routers.admin.require_admin`)
and answer 503 ``notConfigured`` while ``FACTS_ENGINE`` is off. No line logged
here holds a restaurant or a dish.
"""

import logging
from typing import Annotated, Any

from fastapi import APIRouter, Depends, Request, Response
from pydantic import BaseModel, Field

from app.errors import BackendError
from app.keto.models import Menu
from app.routers.admin import require_admin
from app.schemas import MENU_STORE_MAX_PLATFORM_ID, ErrorResponse, MenuStoreSource
from app.services.diet_fit import keep_fit
from app.services.facts import FactsContext, asked_dishes, read_facts
from app.services.facts_budget import MICRO, SpendCap
from app.services.menu_store import from_json
from app.services.request_body import json_body_openapi, parse_body, read_query_body
from app.store.base import Pin, Store, StoredMenuRecord, menu_key

logger = logging.getLogger("ketoclub.facts")

router = APIRouter()


class WaitingMenu(BaseModel):
    """A restaurant on the map with no tally."""

    source: str | None
    platform_id: str | None
    """Its menu's key, for ``POST``; both null when it cannot be read back."""
    name: str
    """As its pin says it."""
    dishes: int = 0
    """How many dishes the model would be asked about."""
    requests: int = 0
    """How many requests that is, when each is answered well."""
    expected_usd: float = 0.0
    """A rough guess."""
    most_usd: float = 0.0
    """The most it can cost, a retry included."""
    reason: str | None = None
    """Why it cannot be read; null when it can."""


class MapFactsResponse(BaseModel):
    """What is left to read."""

    model: str
    """The price table's name for the model."""
    with_tally: int
    """How many restaurants on the map have one."""
    waiting: list[WaitingMenu]
    """Those that have none."""
    month_usd: float
    """Billed and held this month, by everyone."""
    budget_usd: float
    """``FACTS_MONTHLY_BUDGET_USD``."""


class MapFactsRequest(BaseModel):
    """One restaurant of :attr:`MapFactsResponse.waiting`."""

    source: MenuStoreSource
    platform_id: Annotated[
        str, Field(min_length=1, max_length=MENU_STORE_MAX_PLATFORM_ID)
    ]


class MapFactsRead(BaseModel):
    """What reading one restaurant did."""

    read: int
    unread: int
    """Dishes with no valid facts."""
    tally: bool
    """Whether its pin now has one."""
    month_usd: float
    """Billed and held this month, by everyone, after it."""


_ERRORS: dict[int | str, dict[str, Any]] = {
    code: {"model": ErrorResponse} for code in (401, 404, 422, 429, 502, 503, 504)
}


def _menu(stored: StoredMenuRecord) -> Menu:
    return Menu.model_validate(from_json(stored.menu_json))


async def _month_usd(request: Request) -> float:
    cap: SpendCap = request.app.state.facts_spend
    return (await cap.month()).committed / MICRO


async def _waiting(pin: Pin, store: Store, context: FactsContext) -> WaitingMenu:
    key = menu_key(pin)
    stored = None if key is None else await store.menus.get(*key)
    if key is None or stored is None:
        return WaitingMenu(
            source=None, platform_id=None, name=pin.name, reason="notFound"
        )
    waiting = WaitingMenu(source=key[0], platform_id=key[1], name=pin.name)
    try:
        dishes = await asked_dishes(_menu(stored), context.max_dishes)
    except BackendError as error:
        return waiting.model_copy(update={"reason": error.reason})
    if not dishes:
        return waiting.model_copy(update={"reason": "noDishesFound"})
    plan = context.extractor.plan(dishes)
    return waiting.model_copy(
        update={
            "dishes": len(dishes),
            "requests": plan.requests,
            "expected_usd": plan.expected_usd,
            "most_usd": plan.most_usd,
        }
    )


@router.get(
    "/admin/map-facts",
    response_model=MapFactsResponse,
    dependencies=[Depends(require_admin)],
    responses=_ERRORS,
)
async def map_facts(request: Request, response: Response) -> MapFactsResponse:
    """The restaurants with no tally and what reading them can cost."""
    context = FactsContext.of(request)
    store: Store = request.app.state.store
    response.headers["Cache-Control"] = "no-store"
    pins = await store.tiles.every_pin()
    bare = sorted((pin for pin in pins if pin.fit is None), key=lambda pin: pin.id)
    return MapFactsResponse(
        model=context.extractor.name,
        with_tally=len(pins) - len(bare),
        waiting=[await _waiting(pin, store, context) for pin in bare],
        month_usd=await _month_usd(request),
        budget_usd=request.app.state.facts_spend.limit_usd,
    )


@router.post(
    "/admin/map-facts",
    response_model=MapFactsRead,
    dependencies=[Depends(require_admin)],
    responses=_ERRORS,
    openapi_extra=json_body_openapi(MapFactsRequest),
)
async def read_map_facts(request: Request) -> MapFactsRead:
    """Reads one restaurant's facts and puts the tally on its pin."""
    body = parse_body(MapFactsRequest, await read_query_body(request))
    context = FactsContext.of(request)
    store: Store = request.app.state.store
    stored = await store.menus.restaurant(body.source, body.platform_id)
    if stored is None:
        raise BackendError(404, "notFound")
    menu = _menu(stored)
    found = await read_facts(menu, context)
    await keep_fit(request, menu, found.dishes)
    after = await store.menus.get(body.source, body.platform_id)
    tally = after is not None and after.fit is not None
    logger.info("map facts read=%d tally=%s", len(found.dishes), tally)
    return MapFactsRead(
        read=len(found.dishes),
        unread=len(found.unread),
        tally=tally,
        month_usd=await _month_usd(request),
    )
