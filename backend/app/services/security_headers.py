"""The security headers on every backend reply (D52, control 1).

One pure ASGI middleware, added last in ``create_app`` so it is the
outermost layer: every reply carries the headers, whatever answered it (a
route, an error handler, the 500 of ``UnhandledErrorMiddleware``, the 429
of the per-address limit, CORS's preflight answer, or the 400
``invalidHost`` of ``AllowedHostsMiddleware``).

The backend serves JSON only, so the policy is the strictest there is:
nothing may be loaded from a reply (``default-src 'none'``), no page may
frame one (``frame-ancestors 'none'``, ``X-Frame-Options: DENY``), a reply
is never sniffed as another type, no referrer leaves, and a browser that
reached the server over HTTPS keeps to HTTPS for a year. A browser ignores
``Strict-Transport-Security`` on a plain-HTTP reply, so a local run over
``http://localhost`` is unaffected. The web build's own CSP waits for its
hosting (D52's open list).
"""

from typing import Final

from starlette.datastructures import MutableHeaders
from starlette.types import ASGIApp, Message, Receive, Scope, Send

SECURITY_HEADERS: Final[dict[str, str]] = {
    "X-Content-Type-Options": "nosniff",
    "Strict-Transport-Security": "max-age=31536000",
    "X-Frame-Options": "DENY",
    "Referrer-Policy": "no-referrer",
    "Content-Security-Policy": "default-src 'none'; frame-ancestors 'none'",
}
"""Every header and its value, set on every reply."""


class SecurityHeadersMiddleware:
    """Sets :data:`SECURITY_HEADERS` on every HTTP reply, replacing any
    value an inner layer set."""

    def __init__(self, app: ASGIApp) -> None:
        self.app = app

    async def __call__(self, scope: Scope, receive: Receive, send: Send) -> None:
        if scope["type"] != "http":
            await self.app(scope, receive, send)
            return

        async def send_with_headers(message: Message) -> None:
            if message["type"] == "http.response.start":
                headers = MutableHeaders(scope=message)
                for name, value in SECURITY_HEADERS.items():
                    headers[name] = value
            await send(message)

        await self.app(scope, receive, send_with_headers)
