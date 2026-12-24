"""The paid model's monthly money cap (D64).

``FACTS_MONTHLY_BUDGET_USD`` in one UTC calendar month, for every caller
together: the only limit on what the model costs.

**Hold first, then settle.** Before a request is sent, the most it can cost
(:func:`app.facts_model.cost.ceiling_usd`) is held in the store in one
transaction, or refused when the month would pass its limit. After it, the
hold is exchanged for the bill. So requests running at once cannot pass the
cap together, and a server that dies between the two has counted too much,
never too little: a hold whose bill never became known stays all month.

**In the store**, SQL or Firestore (:class:`app.store.base.SpendRepository`),
because Cloud Run stops an idle instance and memory would start the month's
money again with each one.

**The alert line.** The month's first hold that reaches 80% of the limit, or
is refused by it, logs one warning, ``facts spend near cap month=<YYYY-MM>
used_usd=<n> cap_usd=<n>``. The store remembers it was given, so a restart
does not repeat it. It names no client and no menu.

Amounts are whole millionths of a dollar, rounded up. Imports no web or HTTP
code.
"""

import asyncio
import logging
import math
from collections.abc import Callable
from dataclasses import dataclass
from datetime import UTC, datetime
from typing import Final

from app.services.metrics import Metrics
from app.store.base import MonthSpend, SpendRepository

logger = logging.getLogger("ketoclub.facts")

MICRO: Final = 1_000_000
"""Millionths in one dollar."""


def micro_usd(usd: float) -> int:
    """``usd`` in whole millionths of a dollar, rounded up."""
    return math.ceil(usd * MICRO)


def month_of(moment: datetime) -> str:
    """The UTC calendar month of ``moment``, ``YYYY-MM``."""
    return moment.astimezone(UTC).strftime("%Y-%m")


@dataclass(frozen=True, slots=True)
class Hold:
    """Money held for one request: its month and amount."""

    month: str
    amount: int


class SpendCap:
    """At most ``limit_usd`` in a UTC calendar month (module docstring).

    ``spend`` finds the store's ledger when it is needed, since the store
    opens after this is built. A ledger that cannot be written raises from
    :meth:`hold`, so nothing is ever sent that was not counted.

    ``kept_share`` of the limit is only for holds that ask for it
    (``may_use_kept``): the menus of people with a pass (D105). A hold may also
    leave a part of what it could use to the others (``leave_share``):
    photographs do, so that they stop before the dishes (D107).
    """

    def __init__(
        self,
        limit_usd: float,
        spend: Callable[[], SpendRepository],
        *,
        kept_share: float = 0.0,
        metrics: Metrics | None = None,
        now: Callable[[], datetime] = lambda: datetime.now(UTC),
    ) -> None:
        self.limit_usd = limit_usd
        # Down, so the cap is never a millionth more than the setting.
        self._limit = math.floor(limit_usd * MICRO)
        self._kept = math.ceil(self._limit * kept_share)
        self._spend = spend
        self._metrics = metrics if metrics is not None else Metrics()
        self._now = now
        # One change at a time from this process: the store is safe without
        # it, but Firestore makes contending transactions retry.
        self._turn = asyncio.Lock()

    async def hold(
        self, usd: float, *, may_use_kept: bool = False, leave_share: float = 0.0
    ) -> Hold | None:
        """Holds ``usd`` of the month, or None when it does not fit."""
        kept = 0 if may_use_kept else self._kept
        kept += math.ceil((self._limit - kept) * leave_share)
        hold = Hold(month_of(self._now()), micro_usd(usd))
        async with self._turn:
            result = await self._spend().reserve(
                hold.month,
                hold.amount,
                limit=self._limit,
                kept=kept,
            )
        if result.near:
            self._metrics.count_facts_near_cap()
            logger.warning(
                "facts spend near cap month=%s used_usd=%.2f cap_usd=%.2f",
                hold.month,
                result.spend.committed / MICRO,
                self.limit_usd,
            )
        return hold if result.allowed else None

    async def settle(self, hold: Hold, usd: float) -> None:
        """Exchanges ``hold`` for the ``usd`` it really cost, 0 for a
        request that was not billed. Never raises: when the ledger cannot
        be written the hold simply stays."""
        try:
            async with self._turn:
                await self._spend().settle(
                    hold.month, reserved=hold.amount, billed=micro_usd(usd)
                )
        except Exception as error:  # noqa: BLE001 - counted too much, never too little
            logger.warning("facts settle failed error=%s", type(error).__name__)

    async def month(self) -> MonthSpend:
        """The current month so far."""
        return await self._spend().read(month_of(self._now()))
