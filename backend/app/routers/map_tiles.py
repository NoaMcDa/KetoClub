"""``/map``: the restaurant map, read a cell at a time (D47).

``GET /map/tiles/{cell}`` answers the pins of one geohash5 cell (about 5 by
5 km)::

    {"cell": "sv8wr", "pins": [{"id": "place_osm:node%2F123", "name": "...",
      "lat": 32.08, "lng": 34.78, "score": 7.5, "green": 12,
      "source": "scan"}]}

``score`` may be null; ``green`` counts the green food dishes; ``source``
is ``scan``, ``paste``, ``website``, ``pdf`` or ``seed`` (added by
KetoClub's script). ``id`` is the restaurant's
(``app.store.base.restaurant_id``): ``place_`` and the URL-encoded place id
of a menu keyed ``place/<id>`` (D46). An empty cell is ``"pins": []``.

``GET /map/clusters/{cell4}`` answers, for a geohash4 cell (a city and
wider), one entry per non-empty geohash5 child: its pin count and the
mean of its pins' places::

    {"cell": "sv8w", "clusters": [{"cell": "sv8wr", "count": 14,
      "lat": 32.08, "lng": 34.78}]}

Both answer ``ETag`` and ``Cache-Control: no-cache``; a request whose
``If-None-Match`` names the current ETag is a 304 with no body. Each cell's
answer is kept in memory for ``MAP_TILES_CACHE_SECONDS``
(``app.services.tile_cache``), so a screen of cells costs the store one
read a cell at most every 10 minutes. A cell that is not a lower-case
geohash of the right length is 400 ``badResponse``.

Both require ``X-KetoClub-Install-Id`` to spend their own minute limiter
(``MAP_TILES_RATE_LIMIT_PER_MINUTE``) and then drop it, as
``app.routers.restaurants`` does; an ``Authorization`` header is refused.
Mounted with that router (``RESTAURANTS_ENABLED``).
"""

import json
import logging
from typing import Annotated, Any

from fastapi import APIRouter, Depends, Request, Response

from app.errors import BackendError
from app.schemas import ErrorResponse
from app.services.auth import reject_authorization
from app.services.install_id import require_install_id
from app.services.rate_limit import RateLimiter
from app.services.tile_cache import CachedAnswer, TileCache
from app.store import geohash
from app.store.base import Store

router = APIRouter(dependencies=[Depends(reject_authorization)])

logger = logging.getLogger("ketoclub.map")

_ERRORS: dict[int | str, dict[str, Any]] = {
    status_code: {"model": ErrorResponse} for status_code in (400, 429)
}
_RESPONSES: dict[int | str, dict[str, Any]] = {
    **_ERRORS,
    304: {"description": "Not modified: the ETag named is still current"},
}


def _body(value: dict[str, Any]) -> bytes:
    return json.dumps(value, ensure_ascii=False, separators=(",", ":")).encode()


def _spend(request: Request, install_id: str) -> None:
    limiter: RateLimiter = request.app.state.map_tiles_rate_limiter
    if not limiter.allow(install_id):
        logger.info("map rate limited")
        raise BackendError(429, "rateLimited")


def _matches(header: str | None, etag: str) -> bool:
    """Whether an ``If-None-Match`` header names ``etag`` (or ``*``); a weak
    ``W/`` prefix compares equal, as RFC 9110 has it for this header."""
    if header is None:
        return False
    for candidate in header.split(","):
        tag = candidate.strip()
        if tag == "*" or tag.removeprefix("W/") == etag:
            return True
    return False


def _answer(request: Request, answer: CachedAnswer) -> Response:
    headers = {"ETag": answer.etag, "Cache-Control": "no-cache"}
    if _matches(request.headers.get("if-none-match"), answer.etag):
        return Response(status_code=304, headers=headers)
    return Response(content=answer.body, media_type="application/json", headers=headers)


@router.get("/map/tiles/{cell}", responses=_RESPONSES)
async def read_tile(
    request: Request,
    install_id: Annotated[str, Depends(require_install_id)],
    cell: str,
) -> Response:
    """The pins of one geohash5 cell (module docstring)."""
    if not geohash.is_cell(cell, geohash.TILE_PRECISION):
        raise BackendError(400, "badResponse")
    _spend(request, install_id)
    del install_id
    store: Store = request.app.state.store
    cache: TileCache = request.app.state.map_tile_cache

    async def load() -> bytes:
        pins = await store.tiles.tile(cell)
        logger.info("map tile pins=%d", len(pins))
        return _body({"cell": cell, "pins": [pin.as_json() for pin in pins]})

    return _answer(request, await cache.answer(("tile", cell), load))


@router.get("/map/clusters/{cell4}", responses=_RESPONSES)
async def read_clusters(
    request: Request,
    install_id: Annotated[str, Depends(require_install_id)],
    cell4: str,
) -> Response:
    """The non-empty geohash5 children of one geohash4 cell."""
    if not geohash.is_cell(cell4, geohash.CLUSTER_PRECISION):
        raise BackendError(400, "badResponse")
    _spend(request, install_id)
    del install_id
    store: Store = request.app.state.store
    cache: TileCache = request.app.state.map_tile_cache

    async def load() -> bytes:
        clusters = await store.tiles.clusters(cell4)
        logger.info("map clusters cells=%d", len(clusters))
        return _body(
            {"cell": cell4, "clusters": [entry.as_json() for entry in clusters]}
        )

    return _answer(request, await cache.answer(("clusters", cell4), load))
