"""Structured per-request logging middleware.

Emits exactly one log line per request: request id, route, method, status
code and latency. Never a key, an ``Authorization`` header, an upstream body
or menu text (backend_plan.md §3.5) — the middleware never reads headers or
bodies at all, only the request's method and path and the response's status.

A path that carries a secret is logged with the secret replaced
(:func:`redacted_path`): a scan improvement's job id (#561) is the only key
to its result for ``SCAN_IMPROVE_RESULT_TTL_SECONDS``, so
``/v1/scan/improvements/<id>`` is logged as ``/v1/scan/improvements/{id}``,
here and in uvicorn's own access log (:class:`_AccessLogRedactor`), which
also drops the client's address (D52).
"""

import logging
import time
import uuid
from collections.abc import Awaitable, Callable
from typing import Final

from starlette.middleware.base import BaseHTTPMiddleware
from starlette.requests import Request
from starlette.responses import Response

# Printed through the ``ketoclub`` parent's handler (``app.logs``, #467); the
# fields are in the message as well as on the record, since that handler's
# format has no per-field placeholders.
logger = logging.getLogger("ketoclub.request")

SECRET_PATH_PREFIXES: Final = ("/v1/scan/improvements/",)
"""Paths whose last part is a secret: a scan improvement's job id (#561)."""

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
    method, path, http version, status)``: the path, and the client's
    ``address:port`` (D52: no address in any log line)."""

    def filter(self, record: logging.LogRecord) -> bool:
        if isinstance(record.args, tuple):
            args = [
                redacted_path(arg) if isinstance(arg, str) else arg
                for arg in record.args
            ]
            if args:
                args[0] = CLIENT_REDACTED
            record.args = tuple(args)
        return True


_ACCESS_REDACTOR: Final = _AccessLogRedactor()
logging.getLogger("uvicorn.access").addFilter(_ACCESS_REDACTOR)


class RequestLoggingMiddleware(BaseHTTPMiddleware):
    """Logs one structured line per request and stamps ``X-Request-Id``."""

    async def dispatch(
        self,
        request: Request,
        call_next: Callable[[Request], Awaitable[Response]],
    ) -> Response:
        request_id = uuid.uuid4().hex
        started_at = time.perf_counter()
        response = await call_next(request)
        latency_ms = round((time.perf_counter() - started_at) * 1000, 2)

        response.headers["X-Request-Id"] = request_id
        route = redacted_path(request.url.path)
        logger.info(
            "request request_id=%s method=%s route=%s status=%s latency_ms=%s",
            request_id,
            request.method,
            route,
            response.status_code,
            latency_ms,
            extra={
                "request_id": request_id,
                "route": route,
                "method": request.method,
                "status": response.status_code,
                "latency_ms": latency_ms,
            },
        )
        return response
