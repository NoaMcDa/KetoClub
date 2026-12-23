"""An in-memory sliding-window limiter.

One process, one dict: Cloud Run runs at most one instance (#666), so a
limit is the whole server's, and a restart starts it from zero (#172).
"""

import time
from collections import deque
from collections.abc import Callable
from typing import Final

_MINUTE: Final = 60.0

MAX_KEYS: Final = 100_000
"""The most keys one limiter holds hits for at once."""


class WindowLimiter:
    """At most ``limit`` hits in any ``window`` seconds per key, and
    nothing kept about a key once its window has passed (D52).

    A key is kept only while it has a hit inside the window, so one that is
    a client's network address (``app.services.client_ip``) lives in memory
    for at most one window. Every check drops the key's
    stale hits, a sweep (at most once a window, and from
    :meth:`forget_expired` on a timer) drops idle keys, a refused key with
    no hit is never stored, and past ``max_keys`` the keys least recently
    let through are dropped first.
    """

    def __init__(
        self,
        limit: int,
        window: float = _MINUTE,
        clock: Callable[[], float] = time.monotonic,
        max_keys: int = MAX_KEYS,
    ) -> None:
        self.limit = limit
        self.window = window
        self.clock = clock
        self._max_keys = max_keys
        self._last_sweep = clock()
        self._hits: dict[str, deque[float]] = {}

    def allow(self, key: str, limit: int | None = None) -> bool:
        """Record a hit for ``key`` and return True, or return False (the
        refused hit is not recorded). ``limit`` is this key's own, when it
        is not the limiter's."""
        now = self.clock()
        if now - self._last_sweep >= self.window:
            self.forget_expired()
        hits = self._hits.pop(key, None) or deque()
        while hits and now - hits[0] >= self.window:
            hits.popleft()
        if len(hits) >= (self.limit if limit is None else limit):
            self._hits[key] = hits
            return False
        hits.append(now)
        self._hits[key] = hits
        while len(self._hits) > self._max_keys:
            del self._hits[next(iter(self._hits))]
        return True

    def forget_expired(self) -> None:
        """Drop every key with no hit inside the window."""
        now = self.clock()
        self._last_sweep = now
        for stale in [
            key
            for key, hits in self._hits.items()
            if not hits or now - hits[-1] >= self.window
        ]:
            del self._hits[stale]

    def keys(self) -> list[str]:
        """The keys held now (for tests: never an address)."""
        return list(self._hits)

    def __len__(self) -> int:
        """How many keys the limiter holds hits for."""
        return len(self._hits)
