"""``POST /admin/pass-codes``: the owner makes a code that opens a pass
(D105).

``{"kind": "days30" | "year"}`` answers the code, once: the store keeps only
its mark, so a lost code cannot be shown again, only replaced. The owner sends
it to the person who paid. Nothing here takes a payment or knows who it is
for. Guarded like every ``/v1/admin/*`` route (``require_admin``); 503
``notConfigured`` while ``MENU_PASS`` is off, so that no code is sent out that
opens nothing.
"""

import logging
from datetime import UTC, datetime
from typing import Any

from fastapi import APIRouter, Depends, Request, Response
from pydantic import BaseModel, ConfigDict

from app.accounts.passes import PASS_DAYS, PassKind, PassRepository
from app.errors import BackendError
from app.routers.admin import require_admin
from app.schemas import ErrorResponse
from app.services.request_body import json_body_openapi, parse_body, read_query_body

router = APIRouter(dependencies=[Depends(require_admin)])

logger = logging.getLogger("ketoclub.moderation")

_ERRORS: dict[int | str, dict[str, Any]] = {
    code: {"model": ErrorResponse} for code in (401, 413, 422, 429, 503)
}


class PassCodeRequest(BaseModel):
    """The body: which pass."""

    model_config = ConfigDict(extra="forbid")

    kind: PassKind


class PassCodeResponse(BaseModel):
    """The code, told once."""

    code: str
    days: int
    """How long its pass lasts."""


@router.post(
    "/admin/pass-codes",
    responses=_ERRORS,
    openapi_extra=json_body_openapi(PassCodeRequest),
)
async def make_pass_code(request: Request, response: Response) -> PassCodeResponse:
    """Makes one code (module docstring)."""
    response.headers["Cache-Control"] = "no-store"
    if not request.app.state.settings.MENU_PASS:
        raise BackendError(503, "notConfigured")
    body = parse_body(PassCodeRequest, await read_query_body(request))
    passes: PassRepository = request.app.state.passes
    code = await passes.make_code(body.kind, datetime.now(UTC))
    logger.info("pass code made kind=%s", body.kind)
    return PassCodeResponse(code=code, days=PASS_DAYS[body.kind])
