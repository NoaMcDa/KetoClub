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

``reason`` is one of ``incorrect``, ``closed``, ``offensive``, ``spam`` and
``other``. The answer is 202 ``{"received": true}``; 404
``restaurantNotFound`` or ``contributionNotFound`` when there is nothing
shown to report (a pending, rejected or removed contribution is as if it
did not exist).

No account is needed: app stores require that anyone can report what an
app shows. A signed-in diner's app may send ``Authorization: Bearer <Firebase
ID token>`` with a contribution's report; it is checked only after the rate
limit, only to ask whether the account is trusted, and a missing, bad or
uncheckable token is an anonymous report, never a refusal. The uid is not
stored with the report, logged or answered.

**The owner is told of every report** (D63): one ``WARNING`` line,
:data:`REPORT_ALERT_TEXT` with the target, its kind, the reason and whether
it was hidden, which the Cloud Monitoring log-match alert of
``deploy/cloud-run/alerts_setup.sh`` emails her (at most one email in five
minutes). It names no restaurant, words, author or sender.

``X-KetoClub-Install-Id`` spends the report limiter
(``REPORT_RATE_LIMIT_PER_MINUTE`` and ``_PER_DAY``) after the body
validates, and is then dropped: no report, queue item or log line holds it
(D24). The body is read under ``QUERY_MAX_BODY_BYTES`` (#689). A report is a
write: under ``APP_CHECK_MODE=enforce-writes`` it needs a valid App Check
token (D52). ``create_app`` mounts this router only when
``MODERATION_ENABLED`` is true.
"""

import logging
from datetime import UTC, datetime
from typing import Annotated, Any, Self

from fastapi import APIRouter, Depends, Request, status
from pydantic import BaseModel, ConfigDict, Field, model_validator

from app.accounts.dependencies import optional_authorization, optional_user
from app.accounts.users import UserRepository
from app.errors import BackendError
from app.moderation.contributions import (
    RESTAURANT_REPORT,
    ContributionRepository,
    ReportReason,
    Target,
)
from app.schemas import ErrorResponse, MenuStoreSource, PlatformId
from app.services.app_check import check_app_check
from app.services.install_id import require_install_id
from app.services.rate_limit import RateLimiter
from app.services.request_body import json_body_openapi, parse_body, read_capped_body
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


class ReportRequest(BaseModel):
    """The body of ``POST /v1/reports``: one target and a reason."""

    model_config = ConfigDict(extra="forbid")

    restaurant: ReportedRestaurant | None = None
    contribution_id: str | None = Field(default=None, pattern=CONTRIBUTION_ID_PATTERN)
    reason: ReportReason

    @model_validator(mode="after")
    def _one_target(self) -> Self:
        if (self.restaurant is None) == (self.contribution_id is None):
            raise ValueError("name a restaurant or a contribution_id, not both")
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
    install_id: Annotated[str, Depends(require_install_id)],
    authorization: Annotated[str | None, Depends(optional_authorization)],
) -> ReportReceived:
    """Puts one report in the review queue (module docstring)."""
    settings = request.app.state.settings
    raw = await read_capped_body(request, settings.QUERY_MAX_BODY_BYTES)
    body = parse_body(ReportRequest, raw)
    limiter: RateLimiter = request.app.state.report_rate_limiter
    if not limiter.allow(install_id):
        logger.info("report rate limited")
        raise BackendError(429, "rateLimited")
    # From here on the install id is out of scope: nothing below can store,
    # log or answer it.
    del install_id

    contributions: ContributionRepository = request.app.state.contributions
    now = datetime.now(UTC)
    if body.restaurant is not None:
        store: Store = request.app.state.store
        target = Target(
            source=body.restaurant.source, platform_id=body.restaurant.platform_id
        )
        shown = await store.menus.restaurant(target.source, target.platform_id)
        if shown is None:
            logger.info("report target=restaurant found=False")
            raise BackendError(404, "restaurantNotFound")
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
    if (
        current is None
        or current.kind == RESTAURANT_REPORT
        or current.status != "approved"
    ):
        logger.info("report target=contribution found=False")
        raise BackendError(404, "contributionNotFound")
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


async def _reporter_trusted(request: Request, authorization: str | None) -> bool:
    """Whether the report comes from an account the owner marked trusted
    (D62): only such a report hides a contribution at once (D63)."""
    uid = await optional_user(request, authorization)
    if uid is None:
        return False
    users: UserRepository = request.app.state.users
    account = await users.get(uid)
    return account is not None and account.trusted
