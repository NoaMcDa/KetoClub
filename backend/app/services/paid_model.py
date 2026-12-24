"""One paid request to the model ``FACTS_MODEL`` names (D64).

Every request the server makes to a model provider goes through
:class:`PaidModel`: the dishes (:mod:`app.services.facts_extract`) and the
photographs (:mod:`app.services.photo_copy`, D107).

**It is paid for first.** The most it can cost is held from the month's budget
(:class:`app.services.facts_budget.SpendCap`) before it is sent and settled to
the bill after. A request that may have been billed and says nothing of it
keeps its hold.

**What is not logged.** A log line holds counts, a status number and error
type names. A provider's own error text can quote the request, so it is
dropped, and a key reaches one header and nothing else. A price-table
address may carry an account's id in its path, so httpx's own request line
is cut to the host (:class:`_HostOnly`).
"""

import asyncio
import logging
import os
import time
from collections.abc import Callable, Mapping
from typing import Any, Final, Literal

import httpx

from app.facts_model.cost import request_usd
from app.facts_model.prices import ModelEntry
from app.facts_model.providers import (
    BUSY_STATUSES,
    MissingSecret,
    Outcome,
    can_sign,
    send_once,
)
from app.services.facts_budget import SpendCap
from app.services.metrics import FactsRequestOutcome, Metrics

logger = logging.getLogger("ketoclub.facts")

MIN_REQUEST_SECONDS: Final = 5.0
"""A request is not started with less time than this left: it would be paid
for and thrown away."""

FactsFailure = Literal["budgetSpent", "timeout", "badResponse", "internalError"]
"""Why no dish at all was read."""


class _HostOnly(logging.Filter):
    """Leaves only the host of the addresses it holds in httpx's request
    line."""

    def __init__(self) -> None:
        super().__init__()
        self.hosts: set[str] = set()

    def filter(self, record: logging.LogRecord) -> bool:
        if isinstance(record.args, tuple):
            record.args = tuple(
                arg.copy_with(path="/", query=None)
                if isinstance(arg, httpx.URL) and arg.host in self.hosts
                else arg
                for arg in record.args
            )
        return True


HOST_ONLY: Final = _HostOnly()
logging.getLogger("httpx").addFilter(HOST_ONLY)


class PaidModel:
    """One entry of the price table, asked within the month's budget."""

    def __init__(
        self,
        entry: ModelEntry,
        cap: SpendCap,
        client: Callable[[], httpx.AsyncClient],
        *,
        metrics: Metrics | None = None,
        env: Mapping[str, str] | None = None,
    ) -> None:
        """``client`` finds the app's HTTP client, which its lifespan makes;
        ``env`` (the process's environment by default) is read for the key
        at each request."""
        self._entry = entry
        self._cap = cap
        self._client = client
        self._metrics = metrics if metrics is not None else Metrics()
        self._env = os.environ if env is None else env
        HOST_ONLY.hosts.add(httpx.URL(entry.base_url).host)

    @property
    def ready(self) -> bool:
        """Whether it has what it needs to be asked (a key, or none)."""
        return can_sign(self._entry, self._env)

    async def ask(
        self,
        body: dict[str, Any],
        most_usd: float,
        *,
        deadline: float,
        may_use_kept: bool = False,
        leave_share: float = 0.0,
    ) -> Outcome | FactsFailure:
        """Sends ``body``, which can cost ``most_usd`` and no more: the hold,
        the request, the bill. A failure means that nothing was sent."""
        try:
            hold = await self._cap.hold(
                most_usd, may_use_kept=may_use_kept, leave_share=leave_share
            )
        except Exception as error:  # noqa: BLE001 - not counted, so not sent
            logger.warning("facts hold failed error=%s", type(error).__name__)
            return "internalError"
        if hold is None:
            return "budgetSpent"
        started = time.monotonic()
        if deadline - started < MIN_REQUEST_SECONDS / 2:
            await self._cap.settle(hold, 0.0)
            return "timeout"
        try:
            outcome = await send_once(
                self._client(),
                self._entry,
                body,
                self._env,
                timeout=deadline - started,
            )
        except MissingSecret:
            await self._cap.settle(hold, 0.0)
            return "badResponse"
        if not outcome.bill_unknown:
            await self._cap.settle(hold, self._bill(outcome))
        kind = kind_of(outcome)
        self._metrics.count_facts_request(kind)
        if outcome.reply is None:
            logger.warning(
                "facts request failed kind=%s status=%s", kind, outcome.status
            )
        return outcome

    def _bill(self, outcome: Outcome) -> float:
        reply = outcome.reply
        if reply is None:
            return 0.0
        return request_usd(
            self._entry,
            reply.input_tokens,
            reply.output_tokens,
            cache_write_tokens=reply.cache_write_tokens,
            cache_read_tokens=reply.cache_read_tokens,
        )


def loop_time(moment: float) -> float:
    """A ``time.monotonic`` moment on the running loop's own clock."""
    return asyncio.get_running_loop().time() + (moment - time.monotonic())


def kind_of(outcome: Outcome) -> FactsRequestOutcome:
    """What became of one request, as the counters name it."""
    if outcome.reply is not None:
        return "answered"
    if outcome.timed_out:
        return "timeout"
    if outcome.status in BUSY_STATUSES:
        return "busy"
    if outcome.status is not None and 300 <= outcome.status < 500:
        # A wrong key, model id or request: the same again would fail again.
        return "refused"
    return "failed"
