"""``GET /map/config``: where the map's background tiles come from (D63).

The owner's decision of 2026-12-17: the tile provider can be switched
without an app update. The app asks this route once a launch, uses what it
answers, keeps the last good answer on the device, and falls back to its
built-in source (OpenStreetMap's own tiles, or the build's tile define)
when the route answers nothing or cannot be reached::

    {"tile_url_template": "https://tiles.example/{z}/{x}/{y}.png",
     "attribution": "© Example, © OpenStreetMap contributors"}

Both are null while ``MAP_TILE_URL_TEMPLATE`` is empty (the default): the
app then uses its own source and forgets any it kept. The settings are
checked when the server starts (``app.config``): an ``https`` template
with ``{z}``, ``{x}`` and ``{y}`` and a non-empty attribution, so a typo
stops the deploy rather than blanking every map.

No body, no install id, no account: the answer is the same for everyone
and costs nothing to make, so the route is in the light per-address bucket
(``ROUTE_BUCKETS``) and answers ``Cache-Control: public, max-age=3600``.
An ``Authorization`` header is refused, as on every public route.

On the web build the Content-Security-Policy must also allow a new tile
host (``KETOCLUB_MAP_TILE_ALT_URLS``, ``deploy/firebase-hosting``), so a
switch there needs the web build's headers redeployed first.
"""

from typing import Any

from fastapi import APIRouter, Depends, Request, Response
from pydantic import BaseModel

from app.schemas import ErrorResponse
from app.services.auth import reject_authorization

router = APIRouter(dependencies=[Depends(reject_authorization)])

MAP_CONFIG_MAX_AGE_SECONDS = 3600
"""How long a browser or the app may reuse an answer."""

_ERRORS: dict[int | str, dict[str, Any]] = {
    status_code: {"model": ErrorResponse} for status_code in (400, 429)
}


class MapConfigResponse(BaseModel):
    """``GET /map/config``: the tile source, or nulls for the app's own."""

    tile_url_template: str | None
    attribution: str | None


@router.get("/map/config", responses=_ERRORS)
async def map_config(request: Request, response: Response) -> MapConfigResponse:
    """The tile source the app should use (module docstring)."""
    settings = request.app.state.settings
    response.headers["Cache-Control"] = f"public, max-age={MAP_CONFIG_MAX_AGE_SECONDS}"
    template = settings.MAP_TILE_URL_TEMPLATE.strip()
    if not template:
        return MapConfigResponse(tile_url_template=None, attribution=None)
    return MapConfigResponse(
        tile_url_template=template,
        attribution=settings.MAP_TILE_ATTRIBUTION.strip(),
    )
