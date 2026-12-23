"""Keton's second pass, run from a worker thread (D38).

:class:`app.services.scan_improve.MenuImprovementQueue` runs a job in a
worker thread, but Keton's slots are an ``asyncio.Semaphore`` of the app's
loop, and its bucket is keyed by an install id the job must never hold
(D24). So :class:`BackgroundTail` schedules
:func:`app.services.keton_classify.finish_tail` on the loop
(``asyncio.run_coroutine_threadsafe``) with
:meth:`ClassifyContext.background`: no install id, so no bucket is spent,
and a Keton slot is taken only when one is free and no live request waits
(``app.services.keton_classify.slot_when_idle``). A live ``/v1/scan`` or
``/v1/classify`` request is therefore never queued behind a background one.

Nothing here logs a dish or a job id.
"""

import asyncio
from collections.abc import Callable, Coroutine
from typing import TYPE_CHECKING, Any, Final

from app.keto.models import MenuAnalysed
from app.services.classify import ClassifyContext
from app.services.scan_improve import ImproveProgress

if TYPE_CHECKING:
    from app.services.keton_classify import KetonTail

WAIT_POLL_SECONDS: Final = 0.1
"""How often the worker thread, waiting for Keton, looks whether it was asked
to stop."""


class BackgroundTail:
    """Judges a menu's dishes past ``KETON_MAX_DISHES`` on the app's event
    loop for a worker thread (D38).

    Built with ``app.state`` when the app is; :meth:`bind` gives it the
    loop the lifespan runs (before any job can start). The context is made
    on the loop at each call, from the state the lifespan filled (the
    database, Keton and its slots), with no install id.
    """

    def __init__(self, state: Any) -> None:
        self._state = state
        self._loop: asyncio.AbstractEventLoop | None = None

    def bind(self, loop: asyncio.AbstractEventLoop) -> None:
        """Judge on ``loop`` from now on."""
        self._loop = loop

    def finish_tail(
        self, tail: "KetonTail", progress: ImproveProgress
    ) -> MenuAnalysed | None:
        """``tail``'s dishes judged by
        :func:`app.services.keton_classify.finish_tail` on the bound loop,
        waiting in this (worker) thread; ``None`` too when ``progress`` asks
        to stop first (the judging is then cancelled). Raises
        ``RuntimeError`` when no loop is bound."""
        return self._wait(lambda: self._finish_tail(tail), progress)

    def _wait(
        self,
        coroutine: Callable[[], Coroutine[Any, Any, MenuAnalysed | None]],
        progress: ImproveProgress,
    ) -> MenuAnalysed | None:
        """The coroutine ``coroutine`` makes, run on the bound loop and
        waited for here; cancelled, and ``None``, once ``progress`` asks to
        stop."""
        loop = self._loop
        if loop is None or loop.is_closed():
            raise RuntimeError("no event loop to classify on")
        future = asyncio.run_coroutine_threadsafe(coroutine(), loop)
        while True:
            try:
                return future.result(timeout=WAIT_POLL_SECONDS)
            except TimeoutError:
                if progress.stop_requested:
                    future.cancel()
                    return None

    async def _finish_tail(self, tail: "KetonTail") -> MenuAnalysed | None:
        # Imported here: Keton's modules import numpy (#522).
        from app.services.keton_classify import finish_tail

        return await finish_tail(tail, ClassifyContext.background(self._state))
