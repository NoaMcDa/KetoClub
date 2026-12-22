"""How long one request's read may go on (#760, #764).

The reader (:mod:`app.reading.reader`) runs in a worker thread, which
nothing can interrupt from outside. A :class:`ReadBudget` is what it asks
instead: before each page, and several times a second while it waits for a
page's own process (:mod:`app.reading.process`). It says stop once the
deadline has passed, or once :meth:`ReadBudget.stop` was called because the
person who sent the pages has gone.
"""

import threading
import time
from collections.abc import Callable


class ReadBudget:
    """The time one read has: until ``deadline`` (a reading of ``clock``;
    ``None``: as long as it takes) or until :meth:`stop`. Safe to use from
    several threads."""

    def __init__(
        self,
        deadline: float | None = None,
        clock: Callable[[], float] = time.monotonic,
    ) -> None:
        self._deadline = deadline
        self._clock = clock
        self._stopped = threading.Event()

    def stop(self) -> None:
        """Ask the read to stop: at once, not at its next page."""
        self._stopped.set()

    def spent(self) -> bool:
        """Whether the read must stop now."""
        if self._stopped.is_set():
            return True
        return self._deadline is not None and self._clock() >= self._deadline

    def at_most(self, seconds: float) -> float:
        """``seconds``, or what is left before the deadline when that is
        less; never negative."""
        if self._deadline is None:
            return seconds
        return max(0.0, min(seconds, self._deadline - self._clock()))
