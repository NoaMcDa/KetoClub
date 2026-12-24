"""``GET /map/search?name=``: a restaurant by name, anywhere on the map (D101).

Answers at most ``SEARCH_MAX_RESULTS`` pins, best match first, each exactly as
its tile answers it (``app.routers.map_tiles``), and whether there were more::

    {"pins": [{"id": "place_osm:node%2F123", "name": "...", "lat": 32.08,
      "lng": 34.78, "score": 7.5, "green": 12, "source": "scan"}],
     "more": false}

``app.services.map_search`` says what matches. The names come from a list in
memory (``app.services.tile_cache``), so a search reads nothing from the store
unless the list is new or was forgotten. A text with fewer than two letters, or
longer than 80 characters, is 400 ``badResponse``.

What was typed is in no log line and is not kept: the request log has the path
only, uvicorn's line loses its query (``app.services.request_logging``), Cloud
Run's own request log is not stored (D60), and ``no-store`` keeps the answer
out of a browser's cache. Refuses an ``Authorization`` header.
"""

import logging
from typing import Annotated, Any

from fastapi import APIRouter, Depends, Query, Request, Response

from app.errors import BackendError
from app.schemas import ErrorResponse
from app.services.auth import reject_authorization
from app.services.map_search import SEARCH_MAX_RESULTS, find, query_words
from app.services.tile_cache import TileCache
from app.store.base import Store

router = APIRouter(dependencies=[Depends(reject_authorization)])

logger = logging.getLogger("ketoclub.map")

_ERRORS: dict[int | str, dict[str, Any]] = {
    status_code: {"model": ErrorResponse} for status_code in (400, 429)
}


@router.get("/map/search", responses=_ERRORS)
async def search_map(
    request: Request,
    response: Response,
    name: Annotated[str, Query(description="What the person typed")] = "",
) -> dict[str, Any]:
    """The restaurants whose name holds every word of ``name``."""
    words = query_words(name)
    if words is None:
        raise BackendError(400, "badResponse")
    store: Store = request.app.state.store
    cache: TileCache = request.app.state.map_tile_cache
    pins = await cache.names.pins(store.tiles.every_pin)
    found = find(pins, words)
    logger.info("map search pins=%d found=%d", len(pins), len(found))
    response.headers["Cache-Control"] = "no-store"
    return {
        "pins": [pin.as_json() for pin in found[:SEARCH_MAX_RESULTS]],
        "more": len(found) > SEARCH_MAX_RESULTS,
    }
