"""Requests per address: the one limit on how much one client may ask
(D52, control 2; two buckets since D59, no per-install ones since D74).

A client cannot choose its network address freely, as it could an install
id. Every request that reaches the routes spends one hit of one of its
address's two buckets, the same for every user:

- **light**, ``IP_LIGHT_RATE_LIMIT_PER_MINUTE`` in any 60 s (600): the cheap
  reads a person browsing the map makes many of, the map's tiles, clusters
  and search by name, a restaurant or a stored menu, a scan's status, the health check
  (:data:`ROUTE_BUCKETS`);
- **heavy**, ``IP_RATE_LIMIT_PER_MINUTE`` (120): everything
  else, which is an analysis, a scan, a website read, a
  street search, an area's list of restaurants (it reads the store many
  times), a restaurant's suggestions (likewise), a write or one of the
  operator's ``/v1/admin`` routes,
  and any request no route answers.

Each route's bucket is written down once, in :data:`ROUTE_BUCKETS`, by
method and path template; ``tests/test_security_hardening.py`` fails when
a mounted route is missing from it, so a new route is put in a bucket on
purpose, never by default. Over a bucket the request is answered ``429
{"reason": "rateLimited"}``.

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

import re
from collections.abc import Mapping
from typing import Final, Literal

from starlette.responses import JSONResponse
from starlette.routing import compile_path
from starlette.types import ASGIApp, Receive, Scope, Send

from app.services.client_ip import request_client_key
from app.services.rate_limit import WindowLimiter

IP_LIGHT_RATE_LIMIT_PER_MINUTE: Final = 600
"""Light requests from one address in any 60 s: a screen of the map asks for
up to 12 cells. Many phones behind one carrier NAT share an address, so both
numbers are well above one person's use."""

IP_RATE_LIMIT_PER_MINUTE: Final = 120
"""Every other request from one address in any 60 s."""

Bucket = Literal["light", "heavy"]
"""Which per-address bucket a request spends."""

ROUTE_BUCKETS: Final[Mapping[tuple[str, str], Bucket]] = {
    # Light: cheap reads, IP_LIGHT_RATE_LIMIT_PER_MINUTE (600).
    ("GET", "/v1/health"): "light",
    ("GET", "/v1/map/tiles/{cell}"): "light",
    ("GET", "/v1/map/clusters/{cell4}"): "light",
    # A name among the map's restaurants (D101): from a list in memory.
    ("GET", "/v1/map/search"): "light",
    # The map's tile source (D63): a constant answer from the settings.
    ("GET", "/v1/map/config"): "light",
    ("GET", "/v1/restaurants/{source}/{platform_id:path}"): "light",
    ("GET", "/v1/menus/{source}/{platform_id:path}"): "light",
    ("GET", "/v1/scan/improvements/{job_id}"): "light",
    ("GET", "/v1/me"): "light",
    ("GET", "/v1/confirmations/{source}/{platform_id:path}"): "light",
    ("GET", "/openapi.json"): "light",
    ("GET", "/docs"): "light",
    ("GET", "/docs/oauth2-redirect"): "light",
    ("GET", "/redoc"): "light",
    # Heavy: analysis, scans, website reading, the street
    # search (each one a request to Photon) and every write,
    # IP_RATE_LIMIT_PER_MINUTE (120).
    ("POST", "/v1/classify"): "heavy",
    # A menu's dish facts (D64): a paid model may read them.
    ("POST", "/v1/facts"): "heavy",
    ("POST", "/v1/scan"): "heavy",
    ("POST", "/v1/website/fetch"): "heavy",
    ("POST", "/v1/website-menu"): "heavy",
    ("POST", "/v1/places/search"): "heavy",
    ("POST", "/v1/menus"): "heavy",
    # An area's list: up to a few hundred store reads (#763).
    ("GET", "/v1/restaurants"): "heavy",
    # What everyone sees of a restaurant's suggestions, and a person's own:
    # up to 100 documents and their authors.
    ("GET", "/v1/suggestions"): "heavy",
    ("GET", "/v1/suggestions/mine"): "heavy",
    ("POST", "/v1/reports"): "heavy",
    # The owner's daily reminder (D63): reads the queue, at most hourly.
    ("POST", "/v1/moderation/overdue-check"): "heavy",
    ("POST", "/v1/suggestions"): "heavy",
    ("POST", "/v1/confirmations"): "heavy",
    ("PUT", "/v1/me"): "heavy",
    ("DELETE", "/v1/me"): "heavy",
    ("POST", "/v1/me/pass"): "heavy",
    # A person's own history (D104): one document, up to 700 KB of it.
    ("GET", "/v1/me/history"): "heavy",
    ("POST", "/v1/me/history"): "heavy",
    ("DELETE", "/v1/me/history"): "heavy",
    # Heavy too: the operator's routes, reads included. One person uses
    # them, and each request is a try at ADMIN_TOKEN, so a guess spends
    # the tighter bucket (beside require_admin's own lock-out).
    ("GET", "/v1/admin/metrics"): "heavy",
    ("POST", "/v1/admin/seed-menus"): "heavy",
    ("POST", "/v1/admin/deletions"): "heavy",
    ("GET", "/v1/admin/map-facts"): "heavy",
    ("POST", "/v1/admin/map-facts"): "heavy",
    ("GET", "/v1/admin/queue"): "heavy",
    ("GET", "/v1/admin/contributions/{contribution_id}"): "heavy",
    ("POST", "/v1/admin/contributions/{contribution_id}/review"): "heavy",
    ("GET", "/v1/admin/log"): "heavy",
    ("POST", "/v1/admin/pass-codes"): "heavy",
    ("POST", "/v1/admin/contributions/{contribution_id}/author-trust"): "heavy",
    ("GET", "/v1/admin/trusted"): "heavy",
    ("DELETE", "/v1/admin/trusted/{handle}"): "heavy",
}
"""Every route's per-address bucket, by method and path template exactly
as the route is mounted (``/v1`` included). A ``HEAD`` is looked up as
the ``GET`` it mirrors. A request matching no entry (an unknown path, a
method a route does not take) spends the heavy bucket."""

_PATTERNS: Final[tuple[tuple[str, re.Pattern[str], Bucket], ...]] = tuple(
    (method, compile_path(template)[0], bucket)
    for (method, template), bucket in ROUTE_BUCKETS.items()
)


def bucket_for(method: str, path: str) -> Bucket:
    """The bucket a ``method`` request for ``path`` spends: its route's in
    :data:`ROUTE_BUCKETS`, else ``heavy``."""
    wanted = "GET" if method.upper() == "HEAD" else method.upper()
    for route_method, pattern, bucket in _PATTERNS:
        if route_method == wanted and pattern.match(path):
            return bucket
    return "heavy"


class IpRateLimitMiddleware:
    """Refuses a request past its address's bucket: ``light`` for the
    routes :data:`ROUTE_BUCKETS` names light, ``heavy`` for every other."""

    def __init__(
        self,
        app: ASGIApp,
        light: WindowLimiter,
        heavy: WindowLimiter,
        position: int,
    ) -> None:
        self.app = app
        self.limiters: dict[Bucket, WindowLimiter] = {"light": light, "heavy": heavy}
        self.position = position

    async def __call__(self, scope: Scope, receive: Receive, send: Send) -> None:
        if scope["type"] != "http":
            await self.app(scope, receive, send)
            return
        limiter = self.limiters[bucket_for(scope["method"], scope["path"])]
        if limiter.allow(request_client_key(scope, self.position)):
            await self.app(scope, receive, send)
            return
        response = JSONResponse(
            {"reason": "rateLimited", "status_code": 429}, status_code=429
        )
        await response(scope, receive, send)
