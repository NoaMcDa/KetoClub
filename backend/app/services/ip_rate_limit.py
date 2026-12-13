"""The per-address rate limit (D52, control 2).

A second bucket beside the per-install ones: the install id is chosen by
the client, so a script can mint a new one for every request, while its
network address it cannot choose freely. Every request that reaches the
routes spends one hit of its address's bucket, ``IP_RATE_LIMIT_PER_MINUTE``
in any 60 s (120 by default), the same for every user. Over it the
request is answered ``429 {"reason": "rateLimited"}``, the body every
per-install bucket answers, which the app already handles.

The address is read by ``app.services.client_ip`` (``X-Forwarded-For`` as
Cloud Run passes it, else the socket peer) and kept only as a keyed digest,
in memory, for at most one minute (``WindowLimiter``); it is never logged
or stored.

Placement in ``create_app``: inside CORS, so a refused browser request
still carries ``Access-Control-Allow-Origin`` and the app sees the 429
instead of a CORS failure, and a preflight (answered by CORS) spends
nothing; inside the request log, so every refusal is one ``status=429``
request line, which the 429 alert counts.
"""

from starlette.responses import JSONResponse
from starlette.types import ASGIApp, Receive, Scope, Send

from app.services.client_ip import request_client_key
from app.services.rate_limit import WindowLimiter


class IpRateLimitMiddleware:
    """Refuses a request past its address's bucket in ``limiter``."""

    def __init__(self, app: ASGIApp, limiter: WindowLimiter, position: int) -> None:
        self.app = app
        self.limiter = limiter
        self.position = position

    async def __call__(self, scope: Scope, receive: Receive, send: Send) -> None:
        if scope["type"] != "http":
            await self.app(scope, receive, send)
            return
        if self.limiter.allow(request_client_key(scope, self.position)):
            await self.app(scope, receive, send)
            return
        response = JSONResponse(
            {"reason": "rateLimited", "status_code": 429}, status_code=429
        )
        await response(scope, receive, send)
