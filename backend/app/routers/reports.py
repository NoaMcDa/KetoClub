"""``POST /reports``: a diner reports what the map shows them (#660).

The body names exactly one thing, and why:

* ``{"restaurant": {"source", "platform_id"}, "reason"}``: a restaurant on
  the map, as ``/v1/restaurants`` names it. Its report joins the review
  queue (one queue item per restaurant, ``app.moderation.contributions``),
  with the name and place the map showed. The restaurant stays on the map
  until the operator upholds the report: one diner's report never hides
  one (a newly named scan shows at once, #649).
* ``{"contribution_id", "reason"}``: a contribution others can see (an
  approved one). It goes back to the queue. **Who reported it decides
  whether it stays on show** (D63, the owner's decision of 2026-12-17):
  from a contributor the owner marked trusted (D62) it is hidden at once
  until she decides; from anyone else it stays shown, flagged in the
  queue, until she keeps it or takes it down.

* ``{"dish": {"name", "description", "category", "restaurant", "shown",
  "contains"}, "reason"}``: a dish that was marked wrong (#543, D103).
  ``shown`` is what the app showed, ``contains`` what an ``unsuitable`` dish
  holds. ``restaurant`` is given only for a menu on the map: the words kept
  are then the stored menu's own, and a dish it does not list is 404
  ``dishNotFound``. Without it the dish's name and description are kept as
  sent, with no restaurant. One queue item per dish; nothing a diner sees
  changes (``app.moderation.dish_reports``).

``reason`` is one of ``incorrect``, ``closed``, ``offensive``, ``spam`` and
``other``, and for a dish one of ``unsuitable``, ``suitable``,
``waiterLine``, ``misread`` and ``other``. The answer is 202 ``{"received": true}``; 404
``restaurantNotFound`` or ``contributionNotFound`` when there is nothing
shown to report (a pending, rejected or removed contribution is as if it
did not exist).

No account is needed: app stores require that anyone can report what an app
shows. A signed-in diner's app may send ``Authorization: Bearer <Firebase ID
token>`` with a contribution's report; it is checked only to ask whether the
account is trusted, and a missing, bad or uncheckable token is an anonymous
report, never a refusal. The uid is not stored with the report, logged or
answered.

**The owner is told of every report** (D63): one ``WARNING`` line,
:data:`REPORT_ALERT_TEXT` with the target, its kind, the reason and whether
it was hidden, which the Cloud Monitoring log-match alert of
``deploy/cloud-run/alerts_setup.sh`` emails her (at most one email in five
minutes). It names no restaurant, words, author or sender.

A report that reaches the store spends the server-wide write cap, as a write
with no account (429 ``storeRateLimited``, D74). The body is read under
``QUERY_MAX_BODY_BYTES`` (#689). A report is a write: under
``APP_CHECK_MODE=enforce-writes`` it needs a valid App Check token (D52).
"""

import logging
from collections.abc import Mapping
from datetime import UTC, datetime
from typing import Annotated, Any, Self, get_args

from fastapi import APIRouter, Depends, Request, status
from pydantic import (
    BaseModel,
    ConfigDict,
    Field,
    StringConstraints,
    ValidationInfo,
    field_validator,
    model_validator,
)

from app.accounts.dependencies import optional_authorization, optional_user
from app.accounts.users import UserRepository
from app.errors import BackendError
from app.keto.normaliser import normalise
from app.moderation.contributions import (
    REPORT_KINDS,
    ContributionRepository,
    ReportReason,
    Target,
)
from app.moderation.dish_reports import (
    CONTAINS,
    Contained,
    DishReportReason,
    ShownVerdict,
    dish_report_content,
    dish_report_id,
)
from app.moderation.kinds import (
    DISH_NAME_MAX_LENGTH,
    TEXT_MAX_LENGTH,
    ContentProblem,
    clean_text,
)
from app.schemas import ErrorResponse, MenuStoreSource, PlatformId
from app.services import menu_store
from app.services.app_check import check_app_check
from app.services.request_body import json_body_openapi, parse_body, read_query_body
from app.services.write_cap import StoreWriteCap
from app.store.base import Store

router = APIRouter()

logger = logging.getLogger("ketoclub.moderation")

REPORT_ALERT_TEXT = "moderation report received"
"""The start of the line every accepted report logs, which the owner's
email alert matches (``ALERT_REPORT_TEXT`` in ``deploy/cloud-run/config.sh``
must stay equal; a test pins it)."""

CONTRIBUTION_ID_PATTERN = r"^[A-Za-z0-9_]{1,64}$"
"""A contribution id as the server makes them: hex, or ``report_<hex>``."""


class ReportedRestaurant(BaseModel):
    """A restaurant on the map, as ``/v1/restaurants`` names it."""

    model_config = ConfigDict(extra="forbid")

    source: MenuStoreSource
    platform_id: PlatformId


DishName = Annotated[
    str, StringConstraints(min_length=1, max_length=DISH_NAME_MAX_LENGTH)
]


class ReportedDish(BaseModel):
    """A dish as the menu prints it, and what the app showed for it."""

    model_config = ConfigDict(extra="forbid")

    name: DishName
    description: str = Field(default="", max_length=TEXT_MAX_LENGTH)
    category: str = Field(default="", max_length=TEXT_MAX_LENGTH)
    restaurant: ReportedRestaurant | None = None
    shown: ShownVerdict
    contains: list[Contained] = Field(default_factory=list, max_length=len(CONTAINS))

    @field_validator("name", "description", "category")
    @classmethod
    def _clean(cls, value: str, info: ValidationInfo) -> str:
        try:
            cleaned = clean_text(value)
        except ContentProblem as problem:
            raise ValueError(problem.reason) from None
        if info.field_name == "name" and not cleaned:
            raise ValueError("a dish has a name")
        return cleaned

    @field_validator("contains")
    @classmethod
    def _each_once(cls, value: list[Contained]) -> list[Contained]:
        if len(set(value)) != len(value):
            raise ValueError("name each ingredient once")
        return value


class ReportRequest(BaseModel):
    """The body of ``POST /v1/reports``: one target and a reason."""

    model_config = ConfigDict(extra="forbid")

    restaurant: ReportedRestaurant | None = None
    contribution_id: str | None = Field(default=None, pattern=CONTRIBUTION_ID_PATTERN)
    dish: ReportedDish | None = None
    reason: ReportReason | DishReportReason

    @model_validator(mode="after")
    def _one_target(self) -> Self:
        targets = (self.restaurant, self.contribution_id, self.dish)
        if sum(target is not None for target in targets) != 1:
            raise ValueError("name one restaurant, contribution_id or dish")
        reasons = get_args(ReportReason if self.dish is None else DishReportReason)
        if self.reason not in reasons:
            raise ValueError("the reason does not fit what is reported")
        if self.dish is not None and self.dish.contains and self.reason != "unsuitable":
            raise ValueError("only an unsuitable dish says what it contains")
        return self


class ReportReceived(BaseModel):
    """The answer: the report is in the queue."""

    received: bool = True


_ERRORS: dict[int | str, dict[str, Any]] = {
    code: {"model": ErrorResponse} for code in (400, 401, 404, 413, 422, 429, 503)
}


@router.post(
    "/reports",
    status_code=status.HTTP_202_ACCEPTED,
    dependencies=[Depends(check_app_check)],
    responses=_ERRORS,
    openapi_extra=json_body_openapi(ReportRequest),
)
async def report(
    request: Request,
    authorization: Annotated[str | None, Depends(optional_authorization)],
) -> ReportReceived:
    """Puts one report in the review queue (module docstring)."""
    raw = await read_query_body(request)
    body = parse_body(ReportRequest, raw)
    cap: StoreWriteCap = request.app.state.store_write_cap
    contributions: ContributionRepository = request.app.state.contributions
    now = datetime.now(UTC)
    if body.dish is not None:
        await _report_dish(request, body.dish, body.reason, now)
        return ReportReceived()
    if body.restaurant is not None:
        store: Store = request.app.state.store
        target = Target(
            source=body.restaurant.source, platform_id=body.restaurant.platform_id
        )
        shown = await store.menus.restaurant(target.source, target.platform_id)
        if shown is None:
            logger.info("report target=restaurant found=False")
            raise BackendError(404, "restaurantNotFound")
        cap.spend_or_refuse(anonymous=True)
        await contributions.report_restaurant(
            target,
            body.reason,
            {
                "name": shown.venue_name,
                "address": shown.address,
                "city": shown.city,
            },
            now,
        )
        logger.warning(
            "%s target=restaurant reason=%s hidden=False",
            REPORT_ALERT_TEXT,
            body.reason,
        )
        return ReportReceived()

    assert body.contribution_id is not None  # the validator's rule
    current = await contributions.get(body.contribution_id)
    if current is None or current.kind in REPORT_KINDS or current.status != "approved":
        logger.info("report target=contribution found=False")
        raise BackendError(404, "contributionNotFound")
    cap.spend_or_refuse(anonymous=True)
    hide = await _reporter_trusted(request, authorization)
    del authorization
    await contributions.report(current.id, body.reason, now, hide=hide)
    logger.warning(
        "%s target=contribution kind=%s reason=%s hidden=%s",
        REPORT_ALERT_TEXT,
        current.kind,
        body.reason,
        hide,
    )
    return ReportReceived()


async def _report_dish(
    request: Request, dish: ReportedDish, reason: str, now: datetime
) -> None:
    """Adds one report of ``dish`` to its queue item (module docstring)."""
    target: Target | None = None
    content: dict[str, Any] = {
        "dish_name": dish.name,
        "description": dish.description,
        "category": dish.category,
    }
    if dish.restaurant is not None:
        store: Store = request.app.state.store
        target = Target(
            source=dish.restaurant.source, platform_id=dish.restaurant.platform_id
        )
        record = await store.menus.restaurant(target.source, target.platform_id)
        if record is None:
            logger.info("report target=dish found=False")
            raise BackendError(404, "restaurantNotFound")
        printed = _printed(menu_store.from_json(record.menu_json), dish)
        if printed is None:
            logger.info("report target=dish found=False")
            raise BackendError(404, "dishNotFound")
        content = {
            **printed,
            "name": record.venue_name,
            "address": record.address,
            "city": record.city,
        }
    cap: StoreWriteCap = request.app.state.store_write_cap
    cap.spend_or_refuse(anonymous=True)
    contributions: ContributionRepository = request.app.state.contributions
    await contributions.report_dish(
        dish_report_id(
            target,
            category=dish.category,
            name=dish.name,
            description=dish.description,
        ),
        target,
        reason,
        lambda before: dish_report_content(
            before, content, shown=dish.shown, contains=dish.contains
        ),
        now,
    )
    logger.warning("%s target=dish reason=%s hidden=False", REPORT_ALERT_TEXT, reason)


def _printed(menu: Mapping[str, Any], dish: ReportedDish) -> dict[str, Any] | None:
    """The stored ``menu``'s own words for ``dish``, found by its heading and
    name, normalised; None when the menu does not list it. Read leniently,
    as a confirmation reads it (``app.routers.confirmations.dish_keys``)."""
    wanted = (normalise(dish.category), normalise(dish.name))
    categories = menu.get("categories")
    for category in categories if isinstance(categories, list) else []:
        if not isinstance(category, dict):
            continue
        heading, dishes = category.get("name"), category.get("dishes")
        if not isinstance(heading, str) or not isinstance(dishes, list):
            continue
        for entry in dishes:
            name = entry.get("name") if isinstance(entry, dict) else None
            if isinstance(name, str) and wanted == (
                normalise(heading),
                normalise(name),
            ):
                description = entry.get("description")
                return {
                    "dish_name": name,
                    "description": description if isinstance(description, str) else "",
                    "category": heading,
                }
    return None


async def _reporter_trusted(request: Request, authorization: str | None) -> bool:
    """Whether the report comes from an account the owner marked trusted
    (D62): only such a report hides a contribution at once (D63)."""
    uid = await optional_user(request, authorization)
    if uid is None:
        return False
    users: UserRepository = request.app.state.users
    account = await users.get(uid)
    return account is not None and account.trusted
