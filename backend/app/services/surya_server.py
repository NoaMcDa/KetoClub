"""The HTTP side of the Surya reader (#564): a ``llama-server`` serving Surya
2.5 at ``SURYA_SERVER_URL``.

:mod:`app.reading.surya` builds the request and reads the reply; nothing
under ``app.reading`` reaches the network (D33), so the one request it
sends goes through :class:`HttpSuryaServer` here. The backend never starts
the server, and depends on no part of ``surya-ocr``: the request is the
OpenAI-style chat completion ``llama-server`` serves, which ``httpx`` (already
a dependency) sends.

:func:`surya_reader` is what ``create_app`` calls: ``None`` unless
``SCAN_PHOTO_READER=surya``, so with the default no Surya object exists.
:func:`server_answers` is ``GET /v1/health``'s probe.
"""

import logging
from typing import Any, Final

import httpx

from app.config import Settings
from app.reading.surya import (
    Completion,
    Rejected,
    ServerReply,
    SuryaReader,
    TimedOut,
)
from app.reading.tesseract import Tesseract

logger = logging.getLogger("ketoclub.reading")

COMPLETIONS_PATH: Final = "/v1/chat/completions"
HEALTH_PATH: Final = "/health"
"""llama-server's routes: the chat completion, and its own health check
(200 once the model is loaded, 503 while it loads)."""

PROBE_TIMEOUT_SECONDS: Final = 2.0
"""How long ``GET /v1/health`` waits for the Surya server."""


def server_root(url: str) -> str:
    """``SURYA_SERVER_URL`` as the server's root: trimmed, without a
    trailing ``/`` or ``/v1``."""
    root = url.strip().rstrip("/")
    if root.lower().endswith("/v1"):
        root = root[: -len("/v1")].rstrip("/")
    return root


class HttpSuryaServer:
    """Posts Surya's requests to the server at ``url`` (its root); see
    :class:`app.reading.surya.SuryaServer`. One short-lived client a
    request: a page takes minutes, so nothing is gained by keeping one."""

    def __init__(self, url: str) -> None:
        self.root = server_root(url)

    def complete(self, payload: dict[str, Any], timeout: float) -> ServerReply:
        """``payload`` posted; never raises. A status other than 200, no
        connection, or a body that is not a chat completion is
        :class:`Rejected`; no answer within ``timeout`` (connecting or
        reading) is :class:`TimedOut`."""
        try:
            with httpx.Client(timeout=timeout) as client:
                response = client.post(self.root + COMPLETIONS_PATH, json=payload)
        except httpx.TimeoutException:
            return TimedOut()
        except httpx.HTTPError:
            return Rejected(None)
        if response.status_code != 200:
            return Rejected(response.status_code)
        try:
            choice = response.json()["choices"][0]
            content = choice["message"]["content"]
            finish = choice.get("finish_reason")
        except (ValueError, LookupError, TypeError, AttributeError):
            return Rejected(None)
        if content is not None and not isinstance(content, str):
            return Rejected(None)
        return Completion(content or "", finish if isinstance(finish, str) else None)


async def server_answers(url: str, *, timeout: float = PROBE_TIMEOUT_SECONDS) -> bool:
    """Whether the Surya server at ``url`` answers its health check with
    200 within ``timeout``. Never raises."""
    try:
        async with httpx.AsyncClient(timeout=timeout) as client:
            response = await client.get(server_root(url) + HEALTH_PATH)
    except httpx.HTTPError:
        return False
    return response.status_code == 200


def surya_reader(settings: Settings, tesseract: Tesseract | None) -> SuryaReader | None:
    """The Surya reader the settings name, or ``None`` with
    ``SCAN_PHOTO_READER=tesseract`` (the default). Starts nothing and sends
    nothing."""
    if not settings.surya_selected:
        return None
    return SuryaReader(
        HttpSuryaServer(settings.SURYA_SERVER_URL),
        timeout_seconds=settings.SURYA_PAGE_TIMEOUT_SECONDS,
        tesseract=tesseract,
    )
