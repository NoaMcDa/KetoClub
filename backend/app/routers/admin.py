"""``GET /admin/metrics``: the classification counters, for the operator
(#539).

The first ``/v1/admin/*`` route. It is guarded by :func:`require_admin`
alone, which reads the ``ADMIN_TOKEN`` setting:

* ``ADMIN_TOKEN`` empty or blank (the default): **503 ``notConfigured``**
  for every caller, whatever it sends. The route is off until an operator
  sets a token.
* No ``Authorization: Bearer <token>`` header, another scheme, or a token
  that is not ``ADMIN_TOKEN``: **401 ``unauthorized``**. The comparison is
  ``hmac.compare_digest`` over the UTF-8 bytes, so its time does not depend
  on how much of the token matched.
* The right token: 200 with :class:`AdminMetricsResponse`.
* 429 ``rateLimited`` (D52): the sender's address gave 5 wrong tokens in
  15 minutes and is blocked from every ``/v1/admin/*`` route for 15
  minutes, the right token included (``app.services.admin_guard``). The
  server refuses to start with an ``ADMIN_TOKEN`` under 32 characters.

Public routes refuse any ``Authorization`` header (``reject_authorization``);
this one requires it, so it does not use that check. CORS lists
``Authorization`` as an allowed header since D50, for the account routes'
Firebase ID token, but only for the app's own origins
(``CORS_ORIGIN_REGEX``): a web page on another origin still cannot send a
token from a visitor's browser, and the app never holds this one. The
request log never reads headers, so the token is never logged.

The body holds the counters (``app.services.metrics``), which carry only
names from closed sets and numbers: no install id, venue, dish or
fingerprint. Their ``prediction_log`` block (#553) says whether Keton's
prediction log is configured and what became of its writes, never the
URI. ``started_at`` says since when they count: they are in process
memory and reset on every restart. ``bundle_version`` is the loaded Keton
bundle's card version, or ``null`` with none (the same rule as
``/v1/health``). ``facts`` (D64) is the paid model's month: its name, the
budget and what is billed and held of it, read from the store, so unlike the
counters it outlives a restart. The reply is ``Cache-Control: no-store``.
"""

import hmac
import logging
from typing import Annotated, Any

from fastapi import APIRouter, Depends, Header, Request, Response
from pydantic import BaseModel

from app.errors import BackendError
from app.model.runtime_state import ModelReady
from app.schemas import ErrorResponse
from app.services.admin_guard import AdminGuard
from app.services.client_ip import request_client_key
from app.services.facts_budget import MICRO, SpendCap
from app.services.facts_extract import FactsExtractor
from app.services.metrics import Metrics
from app.services.photo_copy import PhotoCopier
from app.store.base import MonthSpend

logger = logging.getLogger("ketoclub.facts")

router = APIRouter()

_BEARER = "bearer"


def require_admin(
    request: Request,
    authorization: Annotated[str | None, Header()] = None,
) -> None:
    """503 ``notConfigured`` with no ``ADMIN_TOKEN``; 429 ``rateLimited``
    for a blocked sender; 401 ``unauthorized`` unless ``authorization`` is
    ``Bearer <ADMIN_TOKEN>``. See the module docstring."""
    settings = request.app.state.settings
    expected = settings.ADMIN_TOKEN
    if not expected.strip():
        raise BackendError(503, "notConfigured")
    guard: AdminGuard = request.app.state.admin_guard
    sender = request_client_key(request.scope, settings.FORWARDED_FOR_CLIENT_POSITION)
    if guard.is_blocked(sender):
        raise BackendError(429, "rateLimited")
    scheme, _, presented = (authorization or "").partition(" ")
    matches = hmac.compare_digest(
        presented.strip().encode("utf-8"), expected.encode("utf-8")
    )
    if scheme.lower() != _BEARER or not matches:
        guard.wrong_try(sender)
        raise BackendError(401, "unauthorized")
    guard.right_token(sender)


class FactsSpend(BaseModel):
    """The paid model's calendar month so far (D64). The money is ``None``
    when the store could not be read."""

    engine: str
    """``FACTS_ENGINE``."""
    model: str | None
    """The price table's name for the model, or ``None`` when off. With dishes
    and photographs both on, the two names with `` + `` between."""
    month: str | None
    """The UTC month, ``YYYY-MM``."""
    budget_usd: float
    """``FACTS_MONTHLY_BUDGET_USD``."""
    billed_usd: float | None
    """What the answered requests cost, by the price table."""
    held_usd: float | None
    """What is held for requests in flight, and for those whose bill never
    became known. ``billed_usd`` and this together are what the budget is
    compared with."""
    requests: int | None
    """How many requests the budget let through."""


class AdminMetricsResponse(BaseModel):
    """The counters, since when they count, and the Keton bundle."""

    started_at: str
    """When this process began counting (UTC, ISO 8601). Every counter
    restarts from zero with the process."""
    bundle_version: str | None
    """The loaded Keton bundle's version, or ``None`` with none."""
    metrics: dict[str, Any]
    """``Metrics.snapshot()``."""
    facts: FactsSpend
    """The paid model's month (D64)."""


async def _facts_spend(request: Request) -> FactsSpend:
    state = request.app.state
    extractor: FactsExtractor | None = state.facts_extractor
    copier: PhotoCopier | None = state.photo_copier
    readers = [reader.name for reader in (extractor, copier) if reader is not None]
    cap: SpendCap = state.facts_spend
    spend: MonthSpend | None
    try:
        spend = await cap.month()
    except Exception as error:  # noqa: BLE001 - the counters are still an answer
        logger.warning("facts spend read failed error=%s", type(error).__name__)
        spend = None
    return FactsSpend(
        engine=state.settings.FACTS_ENGINE,
        model=" + ".join(readers) or None,
        month=None if spend is None else spend.month,
        budget_usd=cap.limit_usd,
        billed_usd=None if spend is None else spend.billed / MICRO,
        held_usd=None if spend is None else spend.reserved / MICRO,
        requests=None if spend is None else spend.requests,
    )


@router.get(
    "/admin/metrics",
    response_model=AdminMetricsResponse,
    dependencies=[Depends(require_admin)],
    responses={status: {"model": ErrorResponse} for status in (401, 429, 503)},
)
async def admin_metrics(request: Request, response: Response) -> AdminMetricsResponse:
    """The counters' snapshot. ``async`` on purpose: it reads the counters
    on the event loop, where every increment happens, so no lock is
    needed."""
    metrics: Metrics = request.app.state.metrics
    state = request.app.state.keton
    settings = request.app.state.settings
    bundle_version = (
        state.runtime.version
        if settings.keton_selected and isinstance(state, ModelReady)
        else None
    )
    response.headers["Cache-Control"] = "no-store"
    snapshot = metrics.snapshot()
    return AdminMetricsResponse(
        started_at=snapshot.pop("started_at"),
        bundle_version=bundle_version,
        metrics=snapshot,
        facts=await _facts_spend(request),
    )
