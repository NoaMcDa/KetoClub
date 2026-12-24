"""Whether the server holds a loaded Keton bundle (#522).

``app.state.keton`` is one of the three values below: a server with a bundle
starts with :class:`ModelLoading` and answers requests while a worker thread
checks and loads it (D88). This module imports nothing heavy, so a server
with no bundle configured can report ``notConfigured`` without importing
numpy, ONNX Runtime or the tokenizer.
"""

import asyncio
from collections.abc import Awaitable
from dataclasses import dataclass
from typing import TYPE_CHECKING, Literal

if TYPE_CHECKING:
    from app.model.runtime import KetonRuntime


@dataclass(frozen=True)
class ModelReady:
    """A bundle was loaded; :attr:`runtime` runs it."""

    runtime: "KetonRuntime"
    """The loaded runtime."""

    @property
    def status(self) -> Literal["ready"]:
        """``"ready"``."""
        return "ready"


@dataclass(frozen=True)
class ModelNotConfigured:
    """No bundle is loaded: none is configured, or loading it failed."""

    reason: str
    """Why, for the one log line; never shown to a client."""

    @property
    def status(self) -> Literal["notConfigured"]:
        """``"notConfigured"``, the existing failure name."""
        return "notConfigured"


class ModelLoading:
    """The bundle is still being checked and loaded (D88). Nothing reads
    Keton in this state: a request that needs it waits with :func:`settled`.
    """

    def __init__(self, load: Awaitable[ModelReady | ModelNotConfigured]) -> None:
        """Start ``load``, which must not raise, on the running event loop."""
        self._task = asyncio.ensure_future(load)

    @property
    def status(self) -> Literal["loading"]:
        """``"loading"``."""
        return "loading"

    async def wait(self, seconds: float) -> "ModelState":
        """What the load ended in, or this state again when it is not over
        within ``seconds``. The load goes on whoever stops waiting."""
        done, _ = await asyncio.wait({self._task}, timeout=max(0.0, seconds))
        return self._task.result() if done else self

    def abandon(self) -> None:
        """Stop following the load: the server is stopping."""
        self._task.cancel()


ModelState = ModelReady | ModelNotConfigured | ModelLoading
"""What ``app.state.keton`` holds."""

NO_BUNDLE = ModelNotConfigured("MODEL_BUNDLE_PATH is not set")
"""The state of a server with no bundle configured."""

KETON_OFF = ModelNotConfigured("CLASSIFIER_ENGINE is off")
"""The state of a server with Keton switched off (#536): no bundle is
loaded, whatever ``MODEL_BUNDLE_PATH`` says."""


async def settled(state: ModelState, seconds: float) -> ModelState:
    """``state``, waited for at most ``seconds`` while it is loading."""
    return await state.wait(seconds) if isinstance(state, ModelLoading) else state


def may_answer(state: ModelState) -> bool:
    """Whether Keton answers now or may once its load ends: false only when
    no bundle is loaded and none is on its way."""
    return not isinstance(state, ModelNotConfigured)
