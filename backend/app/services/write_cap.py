"""The server-wide cap on what people write to the store (D56, #705, D74).

A menu written to the shared store costs Firestore 4 to 6 document writes
(``docs/DEPLOY_CLOUD_RUN.md``), any other contribution fewer, and what is
written stays until someone deletes it. The limit per address (D52) bounds
one sender; this one bounds all of them together: :class:`StoreWriteCap`
counts every write the store is asked for, whoever asked, at most
``MENU_STORE_WRITES_PER_HOUR`` in any hour and
``MENU_STORE_WRITES_PER_DAY`` in any day. Both windows slide, measured back
from the current reading of a monotonic clock, so a refused write is let
through again as soon as the oldest write in the full window is an hour
(or a day) old.

What spends it: an upload to ``POST /v1/menus`` (past either window: 429
``storeRateLimited``), the copy ``POST /v1/website-menu`` keeps of the
menu it read (past either: the menu is answered and not stored), a
suggestion, a report, a confirmation and a saved profile (429 too), and
keeping a fresh Keton answer in the analysis cache and the prediction log
(past either: the answer goes out and is not kept).
Deleting an account spends nothing and is never refused. The operator's
seed (``POST /v1/admin/seed-menus``) does not.

**A write that needs no account** (a report, a confirmation, a website's
copy, a kept answer) is refused once a window is at :data:`ANONYMOUS_SHARE`
of its cap, so a script with no account cannot use up what signed-in people share.

**The alert line.** When a write brings a window to
:data:`WARN_FRACTION` (80%) of its cap, one warning line is logged,
``menus store writes near cap window=<hour|day> used=<n> cap=<n>``, and
counted in ``app.state.metrics`` (``menu_store.near_cap``). It is logged once
per climb: again only after the window has fallen back below 80% and
climbed to it again. A refused write is counted under
``menu_store.refused``. Neither names a client: the cap holds timestamps
and nothing else.

**In memory, one process**, like every limiter here: Cloud Run runs at most
one instance (#666), so this is server-wide, and a restart starts it from
zero (#172 is the persistent limiter).
"""

import logging
import math
import time
from collections import deque
from collections.abc import Callable
from dataclasses import dataclass
from typing import Final

from app.errors import BackendError
from app.services.metrics import Metrics, StoreCapWindow

logger = logging.getLogger("ketoclub.menus")

WARN_FRACTION: Final = 0.8
"""The share of a window's cap at which :class:`StoreWriteCap` logs its
warning line."""

ANONYMOUS_SHARE: Final = 0.5
"""The share of a window's cap that writes needing no account may take it
to (D74)."""

_WINDOW_SECONDS: Final[dict[StoreCapWindow, float]] = {
    "hour": 3600.0,
    "day": 86400.0,
}


@dataclass(frozen=True, slots=True)
class CapCheck:
    """What :meth:`StoreWriteCap.spend` decided for one write.

    ``refused_by`` is the window that was full (the write was not counted),
    or ``None`` when it was let through. ``near`` names the windows this
    write brought to :data:`WARN_FRACTION` of their cap, in the order
    ``hour``, ``day``; empty on most writes.
    """

    refused_by: StoreCapWindow | None
    near: tuple[StoreCapWindow, ...] = ()

    @property
    def allowed(self) -> bool:
        """Whether the write may go ahead."""
        return self.refused_by is None


class StoreWriteCap:
    """At most ``per_hour`` writes in any hour and ``per_day`` in any day,
    across every caller (module docstring).

    ``metrics`` (the app's counters) counts each warning and each refusal;
    ``clock`` is injectable so tests move time without sleeping, and must
    be monotonic. Each window keeps one timestamp per write it counts, so
    the cap holds at most ``per_hour + per_day`` floats.
    """

    def __init__(
        self,
        per_hour: int,
        per_day: int,
        *,
        metrics: Metrics | None = None,
        clock: Callable[[], float] = time.monotonic,
    ) -> None:
        self._caps: dict[StoreCapWindow, int] = {"hour": per_hour, "day": per_day}
        self._metrics = metrics if metrics is not None else Metrics()
        self._clock = clock
        self._hits: dict[StoreCapWindow, deque[float]] = {
            window: deque() for window in _WINDOW_SECONDS
        }
        self._warned: dict[StoreCapWindow, bool] = dict.fromkeys(_WINDOW_SECONDS, False)

    def spend(self, *, anonymous: bool = False) -> CapCheck:
        """Count one write and let it through, or refuse it. ``anonymous``:
        the write needed no account (:data:`ANONYMOUS_SHARE`).

        A refused write is not counted, so a flood that keeps being refused
        does not push the window further out. A write let through that
        brings a window to 80% of its cap logs the warning line, once per
        climb (module docstring).
        """
        now = self._clock()
        for window in _WINDOW_SECONDS:
            self._expire(window, now)
        for window, hits in self._hits.items():
            cap = self._caps[window]
            if len(hits) >= (math.ceil(cap * ANONYMOUS_SHARE) if anonymous else cap):
                self._metrics.count_store_cap("refused", window)
                return CapCheck(refused_by=window)
        near: list[StoreCapWindow] = []
        for window, hits in self._hits.items():
            hits.append(now)
            if not self._warned[window] and len(hits) >= self._threshold(window):
                self._warned[window] = True
                near.append(window)
                self._metrics.count_store_cap("near_cap", window)
                logger.warning(
                    "menus store writes near cap window=%s used=%d cap=%d",
                    window,
                    len(hits),
                    self._caps[window],
                )
        return CapCheck(refused_by=None, near=tuple(near))

    def spend_or_refuse(self, *, anonymous: bool = False) -> None:
        """:meth:`spend`, or 429 ``storeRateLimited``."""
        check = self.spend(anonymous=anonymous)
        if not check.allowed:
            logger.info("store write refused window=%s", check.refused_by)
            raise BackendError(429, "storeRateLimited")

    def used(self, window: StoreCapWindow) -> int:
        """How many writes ``window`` holds now."""
        self._expire(window, self._clock())
        return len(self._hits[window])

    def _threshold(self, window: StoreCapWindow) -> int:
        """The count at which ``window`` is near its cap: 80% of it, rounded
        up, so a cap of 500 warns at 400 and a cap of 1 at 1."""
        return max(1, math.ceil(self._caps[window] * WARN_FRACTION))

    def _expire(self, window: StoreCapWindow, now: float) -> None:
        """Drop ``window``'s writes that have left it, and arm its warning
        again once it is back below 80%."""
        hits = self._hits[window]
        span = _WINDOW_SECONDS[window]
        while hits and now - hits[0] >= span:
            hits.popleft()
        if len(hits) < self._threshold(window):
            self._warned[window] = False
