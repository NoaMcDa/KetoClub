"""How slowly and where the seed reads (D49, #674).

The ``read`` step runs the backend's own ``POST /v1/website-menu`` in this
process (:mod:`app.seed.reader`), so every rule of the website fetch
already applies: robots.txt for ``ketoclubbot`` (else ``*``), public hosts
only, the AI opt-out headers, size caps, one menu link followed at most.
:class:`PoliteClient` wraps that route's HTTP client and adds the seed's own
rules, checked before every request it sends, robots.txt included:

- **Never a platform, never a site that is not the restaurant's own.** A
  request to Wolt, 10bis, Tabit or Ontopo, or to one of
  ``NOT_OWN_HOSTS``, is refused before it leaves (a redirect from a
  restaurant's site to one of them included), and the refusal is
  remembered so the report can name it.
- **One request every ``delay_seconds`` per site** (default 3): a request
  to a host waits until that long after the last request to the same host
  started. Different sites do not wait for each other.
- **At most ``max_pages_per_site`` documents per site per run** (robots.txt
  not counted): past that, a request is refused as ``pageBudgetSpent``.
"""

import asyncio
import time
from collections.abc import Awaitable, Callable
from typing import Any, Final

import httpx

from app.seed.candidates import host_skip_reason

PAGE_BUDGET_SPENT: Final = "pageBudgetSpent"

Clock = Callable[[], float]
Sleep = Callable[[float], Awaitable[None]]


class SeedRefusal(httpx.TransportError):
    """A request the seed would not send; ``reason`` names why."""

    def __init__(self, reason: str, request: httpx.Request) -> None:
        super().__init__(f"seed refused a request: {reason}", request=request)
        self.reason = reason


class Pacer:
    """The seed's per-site bookkeeping: when each host was last asked, how
    many documents it has served, and the last refusal."""

    def __init__(
        self,
        *,
        delay_seconds: float = 3.0,
        max_pages_per_site: int = 3,
        clock: Clock = time.monotonic,
        sleep: Sleep = asyncio.sleep,
    ) -> None:
        self.delay_seconds = delay_seconds
        self.max_pages_per_site = max_pages_per_site
        self._clock = clock
        self._sleep = sleep
        self._last: dict[str, float] = {}
        self._pages: dict[str, int] = {}
        self.refusal: str | None = None
        self.requests: list[str] = []
        """Every URL sent, in order (for the run's own record and tests)."""

    def take_refusal(self) -> str | None:
        """The last refusal since the previous call, then forgotten."""
        refusal, self.refusal = self.refusal, None
        return refusal

    def pages_spent(self, host: str) -> int:
        """How many documents ``host`` has served this run."""
        return self._pages.get(host.lower(), 0)

    async def admit(self, request: httpx.Request) -> None:
        """Wait for ``request``'s turn, or raise :class:`SeedRefusal`."""
        host = request.url.host.lower()
        reason = host_skip_reason(host)
        is_robots = request.url.path == "/robots.txt"
        if reason is None and not is_robots:
            if self._pages.get(host, 0) >= self.max_pages_per_site:
                reason = PAGE_BUDGET_SPENT
        if reason is not None:
            self.refusal = reason
            raise SeedRefusal(reason, request)
        last = self._last.get(host)
        if last is not None:
            wait = last + self.delay_seconds - self._clock()
            if wait > 0:
                await self._sleep(wait)
        self._last[host] = self._clock()
        if not is_robots:
            self._pages[host] = self._pages.get(host, 0) + 1
        self.requests.append(str(request.url))


class PoliteClient:
    """The website route's HTTP client, with :class:`Pacer`'s rules before
    every ``send``. The route calls only ``build_request``, ``send`` and
    ``aclose``; anything else is passed through."""

    def __init__(self, inner: httpx.AsyncClient, pacer: Pacer) -> None:
        self._inner = inner
        self._pacer = pacer

    def build_request(self, *args: Any, **kwargs: Any) -> httpx.Request:
        return self._inner.build_request(*args, **kwargs)

    async def send(self, request: httpx.Request, **kwargs: Any) -> httpx.Response:
        await self._pacer.admit(request)
        return await self._inner.send(request, **kwargs)

    async def aclose(self) -> None:
        await self._inner.aclose()

    def __getattr__(self, name: str) -> Any:
        return getattr(self._inner, name)
