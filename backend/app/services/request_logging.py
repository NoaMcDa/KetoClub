"""Structured per-request logging middleware.

Emits exactly one log line per request: request id, route, method, status
code and latency. Never a key, an ``Authorization`` header, an upstream body
or menu text (backend_plan.md §3.5) — the middleware never reads headers or
bodies at all, only the request's method and path and the response's status.

A path that carries a secret is logged with the secret replaced
(:func:`redacted_path`): a second pass's job id (D38) is the only key
to its result for ``KETON_TAIL_RESULT_TTL_SECONDS``, so
``/v1/scan/improvements/<id>`` is logged as ``/v1/scan/improvements/{id}``,
here and in uvicorn's own access log (:class:`_AccessLogRedactor`), which
also drops the client's address (D52) and the query: ``GET /v1/restaurants``
names in it the area somebody is looking at.
"""

import logging
import time
import uuid
from typing import Final

from starlette.datastructures import MutableHeaders
from starlette.types import ASGIApp, Message, Receive, Scope, Send

# Printed through the ``ketoclub`` parent's handler (``app.logs``, #467); the
# fields are in the message as well as on the record, since that handler's
# format has no per-field placeholders.
logger = logging.getLogger("ketoclub.request")

SECRET_PATH_PREFIXES: Final = ("/v1/scan/improvements/",)
"""Paths whose last part is a secret: a second pass's job id (D38)."""

REDACTED: Final = "{id}"


def redacted_path(path: str) -> str:
    """``path`` with the secret after any of :data:`SECRET_PATH_PREFIXES`
    replaced by ``{id}`` (a query string with it), else ``path``."""
    for prefix in SECRET_PATH_PREFIXES:
        if path.startswith(prefix) and len(path) > len(prefix):
            return prefix + REDACTED
    return path


CLIENT_REDACTED: Final = "-"
"""What uvicorn's access line shows in place of the client's address."""


class _AccessLogRedactor(logging.Filter):
    """Redacts uvicorn's access log line, whose arguments are ``(client,
    method, path, http version, status)``: the path, which loses its query,
    and the client's ``address:port`` (D52: no address in any log line)."""

    def filter(self, record: logging.LogRecord) -> bool:
        if isinstance(record.args, tuple):
            args = [
                redacted_path(arg.partition("?")[0]) if isinstance(arg, str) else arg
                for arg in record.args
            ]
            if args:
                args[0] = CLIENT_REDACTED
            record.args = tuple(args)
        return True


_ACCESS_REDACTOR: Final = _AccessLogRedactor()
logging.getLogger("uvicorn.access").addFilter(_ACCESS_REDACTOR)


class RequestLoggingMiddleware:
    """Logs one structured line per request, when its response starts, and
    stamps ``X-Request-Id``.

    A plain ASGI middleware, not Starlette's ``BaseHTTPMiddleware``: behind
    that one a route's ``request.is_disconnected()`` is never true, so a
    scan would be read to its end for a client long gone (#764)."""

    def __init__(self, app: ASGIApp) -> None:
        self.app = app

    async def __call__(self, scope: Scope, receive: Receive, send: Send) -> None:
        if scope["type"] != "http":
            await self.app(scope, receive, send)
            return
        request_id = uuid.uuid4().hex
        started_at = time.perf_counter()

        async def logged_send(message: Message) -> None:
            if message["type"] == "http.response.start":
                latency_ms = round((time.perf_counter() - started_at) * 1000, 2)
                MutableHeaders(scope=message)["X-Request-Id"] = request_id
                _log(request_id, scope, message["status"], latency_ms)
            await send(message)

        await self.app(scope, receive, logged_send)


def _log(request_id: str, scope: Scope, status: int, latency_ms: float) -> None:
    route = redacted_path(scope["path"])
    logger.info(
        "request request_id=%s method=%s route=%s status=%s latency_ms=%s",
        request_id,
        scope["method"],
        route,
        status,
        latency_ms,
        extra={
            "request_id": request_id,
            "route": route,
            "method": scope["method"],
            "status": status,
            "latency_ms": latency_ms,
        },
    )
