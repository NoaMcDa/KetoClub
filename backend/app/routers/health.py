"""``GET /health``: liveness and configuration probe."""

from typing import Annotated

from fastapi import APIRouter, Query, Request

from app.model.runtime_state import ModelLoading, ModelReady, settled
from app.schemas import HealthResponse
from app.services.classify import KETON_DEADLINE_SECONDS

router = APIRouter()


@router.get("/health", response_model=HealthResponse)
async def health(
    request: Request,
    wait_for_model: Annotated[
        bool, Query(description="Answer once Keton's load is over")
    ] = False,
) -> HealthResponse:
    """Report service status, version and whether Keton answers (#527).

    ``model_configured`` is true and ``model_version`` set only when
    ``CLASSIFIER_ENGINE`` is ``keton`` and a bundle is loaded. Only the
    card's version is reported, never the bundle's path or a load error.

    It answers at once, also while the bundle is loading (D88):
    ``model_loading`` is then true. With ``wait_for_model`` it answers when
    the load is over, as long after as a menu would wait: a host that gives
    the server CPU only while a request is open loads during this one.
    """
    settings = request.app.state.settings
    state = request.app.state.keton
    if wait_for_model:
        state = await settled(state, KETON_DEADLINE_SECONDS)
    model_version = (
        state.runtime.version
        if settings.keton_selected and isinstance(state, ModelReady)
        else None
    )
    return HealthResponse(
        status="ok",
        version=request.app.version,
        model_configured=model_version is not None,
        model_version=model_version,
        model_loading=isinstance(state, ModelLoading),
    )
