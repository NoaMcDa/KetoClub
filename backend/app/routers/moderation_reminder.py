"""``POST /moderation/overdue-check``: the owner's 48-hour reminder (D63).

The owner reviews the queue within ``MODERATION_REVIEW_HOURS`` (48, #649).
Nothing on a server that scales to zero runs by itself, so a Cloud
Scheduler job (``deploy/cloud-run/alerts_setup.sh``, one of the three jobs
Cloud Scheduler gives each billing account free) calls this route once a
day. When anything in the queue waits past its due time the route logs
one ``WARNING`` line, :data:`OVERDUE_ALERT_TEXT` with how many and how
long the oldest has waited, and the log-match alert emails the owner. With
nothing overdue it logs an ``INFO`` line the alert does not match.

Anyone may call it: it takes no body and no credential, answers ``204``
whatever it found (so it tells a caller nothing), and reads the queue at
most once each ``MODERATION_REMINDER_MIN_INTERVAL_SECONDS`` (an hour) in
each instance; a call inside that window does nothing. Reading the queue
is a few store reads, so the worst a caller can spend is that, once an
hour. It is in the heavy per-address bucket (``ROUTE_BUCKETS``). An
``Authorization`` header is refused. The line names no contribution, words, author
or restaurant.
"""

import asyncio
import logging
import time
from datetime import UTC, datetime
from typing import Any, Final

from fastapi import APIRouter, Depends, Request, Response, status

from app.moderation.contributions import REVIEW_HOURS, ContributionRepository
from app.schemas import ErrorResponse
from app.services.auth import reject_authorization

router = APIRouter(dependencies=[Depends(reject_authorization)])

logger = logging.getLogger("ketoclub.moderation")

OVERDUE_ALERT_TEXT: Final = "moderation overdue items"
"""The start of the line the owner's reminder alert matches
(``ALERT_OVERDUE_TEXT`` in ``deploy/cloud-run/config.sh`` must stay equal;
a test pins it)."""

MODERATION_REMINDER_MIN_INTERVAL_SECONDS: Final = 3600
"""How often, at most, one instance reads the queue for the reminder."""

_QUEUE_READ: Final = 500
"""The most queue items one check reads (the store's own query cap)."""

_ERRORS: dict[int | str, dict[str, Any]] = {
    status_code: {"model": ErrorResponse} for status_code in (400, 429)
}


class ReminderClock:
    """When this instance last read the queue for the reminder, so a check
    runs at most once each interval. In memory: a new instance checks at
    its first call."""

    def __init__(self) -> None:
        self._last: float | None = None
        self._lock = asyncio.Lock()

    async def due(self, interval_seconds: int, now: float) -> bool:
        """Whether a check may run now; if so, it is counted as run."""
        async with self._lock:
            if self._last is not None and now - self._last < interval_seconds:
                return False
            self._last = now
            return True


async def check_overdue(
    contributions: ContributionRepository, review_hours: int, now: datetime
) -> tuple[int, float]:
    """How many queue items wait past their due time, and how many hours
    the oldest of them has waited (0 with none)."""
    waiting = await contributions.pending(limit=_QUEUE_READ)
    late = [item for item in waiting if now > item.due_at(review_hours)]
    if not late:
        return 0, 0.0
    oldest = min(item.queued_at for item in late)
    return len(late), (now - oldest).total_seconds() / 3600


@router.post(
    "/moderation/overdue-check",
    status_code=status.HTTP_204_NO_CONTENT,
    responses=_ERRORS,
)
async def overdue_check(request: Request) -> Response:
    """Logs the reminder line when anything is overdue (module docstring)."""
    clock: ReminderClock = request.app.state.moderation_reminder_clock
    if await clock.due(MODERATION_REMINDER_MIN_INTERVAL_SECONDS, time.monotonic()):
        count, oldest_hours = await check_overdue(
            request.app.state.contributions,
            REVIEW_HOURS,
            datetime.now(UTC),
        )
        if count:
            logger.warning(
                "%s count=%d oldest_hours=%d",
                OVERDUE_ALERT_TEXT,
                count,
                int(oldest_hours),
            )
        else:
            logger.info("moderation reminder checked overdue=0")
    return Response(status_code=status.HTTP_204_NO_CONTENT)
