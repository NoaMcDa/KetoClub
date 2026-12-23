"""``/restaurants``: the shared menu store's restaurants, for a map (#652).

``GET /restaurants?bbox=...`` answers the stored menus inside a box that
have coordinates, each with its name, place, food-only keto score and
verdict counts (D21) and source, best score first, paged.
``GET /restaurants/{source}/{platform_id}`` answers one of them with its
stored menu and analysis. A stored menu with no coordinates is never
answered by either route: it is not on the map.

The score and the counts are the server's own, kept with the menu at every
write by the store (``app.store``, D47) through ``VerdictCounts.of``;
nothing here computes one. A place's menus under two sources are one
restaurant, listed once, by the menu the map shows. The box is cut to
Israel's, outside which nothing is stored, and on Firestore a box wider
than a region is answered for its middle: a request reads a bounded set of
map cells and one document for each restaurant it answers (#763,
``app.store.firestore_store``). The restaurant reads two documents. The map
itself reads tiles (``app.routers.map_tiles``).

Both routes require ``X-KetoClub-Install-Id`` to spend their own minute
limiter (``RESTAURANTS_RATE_LIMIT_PER_MINUTE``) and then drop it: it is
never logged, not even truncated, never passed to the store and
never part of a response. No response carries anything that names who
uploaded a menu. ``create_app`` mounts this router only when
``RESTAURANTS_ENABLED`` is true; otherwise both routes are a plain 404.
"""

import logging
import math
from typing import Annotated, Any

from fastapi import APIRouter, Depends, Path, Query, Request
from fastapi.exceptions import RequestValidationError

from app.errors import BackendError
from app.facts.fit import readable_fit
from app.schemas import (
    ISRAEL_MAX_LATITUDE,
    ISRAEL_MAX_LONGITUDE,
    ISRAEL_MIN_LATITUDE,
    ISRAEL_MIN_LONGITUDE,
    MENU_STORE_MAX_PLATFORM_ID,
    RESTAURANTS_DEFAULT_LIMIT,
    RESTAURANTS_MAX_LIMIT,
    RESTAURANTS_MAX_OFFSET,
    ErrorResponse,
    MenuStoreSource,
    RestaurantCounts,
    RestaurantResponse,
    RestaurantsResponse,
    RestaurantSummary,
    VerdictFilter,
)
from app.services import menu_store
from app.services.auth import reject_authorization
from app.services.install_id import require_install_id
from app.services.rate_limit import RateLimiter
from app.store.base import Area, MenuSummary, Store

router = APIRouter(dependencies=[Depends(reject_authorization)])

logger = logging.getLogger("ketoclub.restaurants")

_ERRORS: dict[int | str, dict[str, Any]] = {
    status_code: {"model": ErrorResponse} for status_code in (400, 422, 429)
}

_BBOX_DESCRIPTION = (
    "west,south,east,north in degrees (min longitude, min latitude, max"
    " longitude, max latitude: GeoJSON's and Photon's order)"
)


def _bbox_error(msg: str) -> RequestValidationError:
    return RequestValidationError(
        [{"type": "value_error", "loc": ("query", "bbox"), "msg": msg, "input": None}]
    )


def parse_bbox(text: str) -> Area:
    """``west,south,east,north`` as an :class:`Area`, or FastAPI's 422 shape.

    Four finite numbers, longitudes within -180..180 and latitudes within
    -90..90, west not past east and south not past north. A box across the
    antimeridian is refused rather than split: no restaurant here is near
    it.
    """
    parts = text.split(",")
    if len(parts) != 4:
        raise _bbox_error("bbox is four numbers: west,south,east,north")
    try:
        west, south, east, north = (float(part) for part in parts)
    except ValueError:
        raise _bbox_error("bbox is four numbers: west,south,east,north") from None
    if not all(math.isfinite(value) for value in (west, south, east, north)):
        raise _bbox_error("bbox numbers are finite")
    if not (-180 <= west <= east <= 180):
        raise _bbox_error("longitudes lie in -180..180, west <= east")
    if not (-90 <= south <= north <= 90):
        raise _bbox_error("latitudes lie in -90..90, south <= north")
    return Area(west=west, south=south, east=east, north=north)


def in_israel(area: Area) -> Area | None:
    """The part of ``area`` inside the box an upload's place must lie in
    (``app.schemas``), or None when they do not meet."""
    west = max(area.west, ISRAEL_MIN_LONGITUDE)
    east = min(area.east, ISRAEL_MAX_LONGITUDE)
    south = max(area.south, ISRAEL_MIN_LATITUDE)
    north = min(area.north, ISRAEL_MAX_LATITUDE)
    if west > east or south > north:
        return None
    return Area(west=west, south=south, east=east, north=north)


def _spend(request: Request, install_id: str) -> None:
    """Spend one unit of the install's restaurants quota, or 429."""
    limiter: RateLimiter = request.app.state.restaurants_rate_limiter
    if not limiter.allow(install_id):
        logger.info("restaurants rate limited")
        raise BackendError(429, "rateLimited")


def _summary_fields(row: MenuSummary) -> dict[str, Any]:
    """The :class:`RestaurantSummary` fields of a menu that has coordinates."""
    assert row.latitude is not None and row.longitude is not None
    counts = row.counts
    return {
        "source": row.source,
        "platform_id": row.platform_id,
        "name": row.venue_name,
        "city": row.city,
        "address": row.address,
        "place_id": row.place_id,
        "latitude": row.latitude,
        "longitude": row.longitude,
        "score": None if counts is None else row.food_score,
        "counts": None
        if counts is None
        else RestaurantCounts(
            green=counts.green,
            yellow=counts.yellow,
            hidden_carb_yellow=counts.hidden_carb_yellow,
            red=counts.red,
        ),
        "dish_count": row.dish_count,
        "last_seen_at": row.last_seen_at,
        "fit": readable_fit(row.fit),
    }


@router.get("/restaurants", responses=_ERRORS)
async def list_restaurants(
    request: Request,
    install_id: Annotated[str, Depends(require_install_id)],
    bbox: Annotated[str, Query(max_length=200, description=_BBOX_DESCRIPTION)],
    min_score: Annotated[float | None, Query(ge=0, le=10)] = None,
    verdict: VerdictFilter | None = None,
    source: Annotated[list[MenuStoreSource] | None, Query()] = None,
    limit: Annotated[int, Query(ge=1, le=RESTAURANTS_MAX_LIMIT)] = (
        RESTAURANTS_DEFAULT_LIMIT
    ),
    offset: Annotated[int, Query(ge=0, le=RESTAURANTS_MAX_OFFSET)] = 0,
) -> RestaurantsResponse:
    """The stored restaurants inside ``bbox`` that have coordinates.

    ``min_score`` (0 to 10) keeps a food-only score at least that high;
    ``verdict`` keeps a restaurant with at least one food dish of that
    verdict; ``source`` (repeatable) keeps those sources. One page of at
    most ``limit``; ``next_offset`` asks for the next.
    """
    area = in_israel(parse_bbox(bbox))
    _spend(request, install_id)
    # From here on the install id is out of scope: nothing below can store,
    # log or answer it.
    del install_id

    if area is None:
        return RestaurantsResponse(restaurants=[], next_offset=None)
    store: Store = request.app.state.store
    rows = await store.menus.in_area(
        area,
        min_score=min_score,
        verdict=verdict,
        sources=source or (),
        limit=limit + 1,
        offset=offset,
    )
    more = len(rows) > limit
    page = rows[:limit]
    logger.info("restaurants area count=%d more=%s", len(page), more)
    return RestaurantsResponse(
        restaurants=[RestaurantSummary(**_summary_fields(row)) for row in page],
        next_offset=offset + limit if more else None,
    )


@router.get(
    "/restaurants/{source}/{platform_id:path}",
    responses={**_ERRORS, 404: {"model": ErrorResponse}},
)
async def read_restaurant(
    request: Request,
    install_id: Annotated[str, Depends(require_install_id)],
    source: MenuStoreSource,
    platform_id: Annotated[
        str, Path(min_length=1, max_length=MENU_STORE_MAX_PLATFORM_ID)
    ],
) -> RestaurantResponse:
    """One restaurant on the map with its stored menu and analysis, or 404
    ``restaurantNotFound`` (no such row, or a row with no coordinates)."""
    _spend(request, install_id)
    del install_id

    store: Store = request.app.state.store
    row = await store.menus.restaurant(source, platform_id)
    if row is None:
        logger.info("restaurants read found=False")
        raise BackendError(404, "restaurantNotFound")
    logger.info("restaurants read found=True")
    return RestaurantResponse(
        **_summary_fields(row),
        menu=menu_store.from_json(row.menu_json),
        analysis=menu_store.served_analysis(row.analysis_json),
        first_seen_at=row.first_seen_at,
        submission_count=row.submission_count,
    )
