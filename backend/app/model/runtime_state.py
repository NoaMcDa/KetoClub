"""Whether the server holds a loaded Keton bundle (#522).

``app.state.keton`` is one of the two values below. This module imports
nothing heavy, so a server with no bundle configured can report
``notConfigured`` without importing numpy, ONNX Runtime or the tokenizer.
"""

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


ModelState = ModelReady | ModelNotConfigured
"""What ``app.state.keton`` holds."""

NO_BUNDLE = ModelNotConfigured("MODEL_BUNDLE_PATH is not set")
"""The state of a server with no bundle configured."""

KETON_OFF = ModelNotConfigured("CLASSIFIER_ENGINE is off")
"""The state of a server with Keton switched off (#536): no bundle is
loaded, whatever ``MODEL_BUNDLE_PATH`` says."""
