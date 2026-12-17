"""Suggestions: a signed-in diner proposes a change to the map (#662).

* ``POST /suggestions`` (signed in, ``require_user``; App Check as a
  write): ``{"kind", "restaurant": {"source", "platform_id"} | null,
  "content": {...}}``. ``kind`` is one of ``app.moderation.kinds``'s
  ``SUGGESTION_KINDS``, whose rule checks ``content`` (422 with the rule's
  reason). A ``waiterLine``, ``outdatedMenu`` or ``placeCorrection`` names a
  restaurant on the map (422 ``restaurantRequired``; 404
  ``restaurantNotFound``), and a waiter line one of its stored menu's
  dishes (422 ``dishNotFound``); a ``newRestaurant`` names none (422
  ``restaurantNotExpected``). The suggestion waits in the review queue
  (#660) and the answer, 201, is the person's own view of it. The install
  id spends ``SUGGESTION_RATE_LIMIT_PER_MINUTE`` and ``_PER_DAY`` and is
  then dropped.
* ``GET /suggestions/mine`` (signed in): the person's own suggestions,
  newest first, with where each stands.
* ``GET /suggestions?source=&platform_id=`` (public, like
  ``/v1/restaurants``): what approved suggestions show everyone about one
  restaurant: its waiter lines (each with its author's nickname, or none)
  and whether diners say its menu is out of date (an approved
  ``outdatedMenu`` sent after the menu was last uploaded).

An answer never names a uid. Only the two signed-in routes accept
``Authorization``; the public read refuses it, like every other public
route. ``create_app`` mounts this router only when ``MODERATION_ENABLED``
and ``ACCOUNTS_ENABLED`` are both true.
"""

import json
import logging
from datetime import UTC, datetime
from typing import Annotated, Any, Literal

from fastapi import APIRouter, Depends, Query, Request, Response, status
from pydantic import BaseModel, ConfigDict

from app.accounts.dependencies import SignedInUser, require_user
from app.accounts.users import UserRepository
from app.errors import BackendError
from app.moderation.contributions import (
    MENU_REPLACEMENT,
    Contribution,
    ContributionRepository,
    Target,
)
from app.moderation.kinds import (
    NEEDS_RESTAURANT,
    OUTDATED_MENU,
    WAITER_LINE,
    ContentProblem,
    clean_content,
)
from app.routers.moderation_admin import approve_now
from app.routers.reports import ReportedRestaurant
from app.schemas import ErrorResponse, MenuStoreSource, PlatformId
from app.services.app_check import check_app_check
from app.services.auth import reject_authorization
from app.services.install_id import require_install_id
from app.services.rate_limit import RateLimiter
from app.services.request_body import json_body_openapi, parse_body, read_capped_body
from app.store.base import Store, StoredMenuRecord

router = APIRouter()

logger = logging.getLogger("ketoclub.moderation")

SuggestionKind = Literal[
    "waiterLine", "outdatedMenu", "placeCorrection", "newRestaurant"
]

MINE_LIMIT = 100
"""The most of a person's own suggestions ``/suggestions/mine`` lists."""

SHOWN_LIMIT = 50
"""The most approved waiter lines one restaurant's read lists."""

_ERRORS: dict[int | str, dict[str, Any]] = {
    code: {"model": ErrorResponse} for code in (400, 401, 404, 413, 422, 429, 503)
}


class SuggestionRequest(BaseModel):
    """The body of ``POST /v1/suggestions``."""

    model_config = ConfigDict(extra="forbid")

    kind: SuggestionKind
    restaurant: ReportedRestaurant | None = None
    content: dict[str, Any]


class SuggestionTarget(BaseModel):
    """The restaurant a suggestion is about."""

    source: str
    platform_id: str


class MySuggestion(BaseModel):
    """One of the person's own suggestions, as they see it."""

    id: str
    kind: str
    status: str
    restaurant: SuggestionTarget | None
    content: dict[str, Any]
    created_at: datetime
    reviewed_at: datetime | None


class MySuggestions(BaseModel):
    """The answer of ``GET /v1/suggestions/mine``."""

    suggestions: list[MySuggestion]


class ShownWaiterLine(BaseModel):
    """An approved waiter line, as everyone sees it."""

    id: str
    dish_id: str
    dish_name: str
    text: str
    author: str | None


class OutdatedFlag(BaseModel):
    """Diners say the menu is out of date: how many, and since when."""

    count: int
    since: datetime


class RestaurantSuggestions(BaseModel):
    """The answer of ``GET /v1/suggestions``: what everyone sees."""

    waiter_lines: list[ShownWaiterLine]
    outdated: OutdatedFlag | None


def _contributions(request: Request) -> ContributionRepository:
    contributions: ContributionRepository = request.app.state.contributions
    return contributions


def _mine(contribution: Contribution) -> MySuggestion:
    target = contribution.target
    return MySuggestion(
        id=contribution.id,
        kind=contribution.kind,
        status=contribution.status,
        restaurant=None
        if target is None
        else SuggestionTarget(source=target.source, platform_id=target.platform_id),
        # A queued menu replacement (D62) shows its summary, not the menu.
        content={
            key: contribution.content.get(key) for key in ("venue_name", "dish_count")
        }
        if contribution.kind == MENU_REPLACEMENT
        else dict(contribution.content),
        created_at=contribution.created_at,
        reviewed_at=contribution.reviewed_at,
    )


def _has_dish(record: StoredMenuRecord, dish_id: str) -> bool:
    """Whether the stored menu has a dish with ``dish_id``."""
    try:
        menu = json.loads(record.menu_json)
    except ValueError:
        return False
    categories = menu.get("categories") if isinstance(menu, dict) else None
    for category in categories if isinstance(categories, list) else []:
        dishes = category.get("dishes") if isinstance(category, dict) else None
        for dish in dishes if isinstance(dishes, list) else []:
            if isinstance(dish, dict) and dish.get("id") == dish_id:
                return True
    return False


@router.post(
    "/suggestions",
    status_code=status.HTTP_201_CREATED,
    dependencies=[Depends(check_app_check)],
    responses=_ERRORS,
    openapi_extra=json_body_openapi(SuggestionRequest),
)
async def suggest(
    request: Request,
    response: Response,
    install_id: Annotated[str, Depends(require_install_id)],
    user: Annotated[SignedInUser, Depends(require_user)],
) -> MySuggestion:
    """Puts one suggestion in the review queue (module docstring)."""
    response.headers["Cache-Control"] = "no-store"
    settings = request.app.state.settings
    raw = await read_capped_body(request, settings.QUERY_MAX_BODY_BYTES)
    body = parse_body(SuggestionRequest, raw)
    limiter: RateLimiter = request.app.state.suggestion_rate_limiter
    if not limiter.allow(install_id):
        logger.info("suggestion rate limited")
        raise BackendError(429, "rateLimited")
    del install_id

    try:
        content = clean_content(body.kind, body.content)
    except ContentProblem as problem:
        raise BackendError(422, problem.reason) from None
    target: Target | None = None
    if body.kind in NEEDS_RESTAURANT:
        if body.restaurant is None:
            raise BackendError(422, "restaurantRequired")
        target = Target(
            source=body.restaurant.source, platform_id=body.restaurant.platform_id
        )
        store: Store = request.app.state.store
        shown = await store.menus.restaurant(target.source, target.platform_id)
        if shown is None:
            raise BackendError(404, "restaurantNotFound")
        if body.kind == WAITER_LINE and not _has_dish(shown, content["dish_id"]):
            raise BackendError(422, "dishNotFound")
    elif body.restaurant is not None:
        raise BackendError(422, "restaurantNotExpected")

    made = await _contributions(request).add(
        kind=body.kind,
        author_uid=user.uid,
        target=target,
        content=content,
        now=datetime.now(UTC),
    )
    logger.info("suggestion submitted kind=%s", body.kind)
    # D62: a trusted account's suggestion skips the queue.
    account = await request.app.state.users.get(user.uid)
    if account is not None and account.trusted:
        made = await approve_now(request, made)
    return _mine(made)


@router.get("/suggestions/mine", responses=_ERRORS)
async def mine(
    request: Request,
    response: Response,
    user: Annotated[SignedInUser, Depends(require_user)],
) -> MySuggestions:
    """The person's own suggestions, newest first."""
    response.headers["Cache-Control"] = "no-store"
    found = await _contributions(request).by_author(user.uid, limit=MINE_LIMIT)
    return MySuggestions(suggestions=[_mine(each) for each in found])


@router.get(
    "/suggestions",
    responses=_ERRORS,
    dependencies=[Depends(reject_authorization)],
)
async def shown(
    request: Request,
    install_id: Annotated[str, Depends(require_install_id)],
    source: Annotated[MenuStoreSource, Query()],
    platform_id: Annotated[PlatformId, Query()],
) -> RestaurantSuggestions:
    """What approved suggestions show everyone about one restaurant."""
    limiter: RateLimiter = request.app.state.restaurants_rate_limiter
    if not limiter.allow(install_id):
        raise BackendError(429, "rateLimited")
    del install_id

    target = Target(source=source, platform_id=platform_id)
    approved = await _contributions(request).approved_for(
        target.restaurant_id, limit=SHOWN_LIMIT * 2
    )
    users: UserRepository = request.app.state.users
    lines: list[ShownWaiterLine] = []
    for contribution in approved:
        if contribution.kind != WAITER_LINE or len(lines) >= SHOWN_LIMIT:
            continue
        author: str | None = None
        if contribution.author_uid is not None:
            profile = await users.get(contribution.author_uid)
            if profile is not None and not profile.anonymous:
                author = profile.nickname
        content = contribution.content
        lines.append(
            ShownWaiterLine(
                id=contribution.id,
                dish_id=str(content.get("dish_id", "")),
                dish_name=str(content.get("dish_name", "")),
                text=str(content.get("text", "")),
                author=author,
            )
        )

    store: Store = request.app.state.store
    record = await store.menus.restaurant(source, platform_id)
    outdated: OutdatedFlag | None = None
    if record is not None:
        since = [
            contribution.created_at
            for contribution in approved
            if contribution.kind == OUTDATED_MENU
            and contribution.created_at > record.last_seen_at
        ]
        if since:
            outdated = OutdatedFlag(count=len(since), since=min(since))
    return RestaurantSuggestions(waiter_lines=lines, outdated=outdated)
