"""``GET /health``: liveness and configuration probe."""

from fastapi import APIRouter, Request

from app.model.runtime_state import ModelReady
from app.schemas import HealthResponse

router = APIRouter()


@router.get("/health", response_model=HealthResponse)
def health(request: Request) -> HealthResponse:
    """Report service status, version, whether an LLM key is configured and
    whether Keton answers (#527).

    ``model_configured`` is true and ``model_version`` set only when
    ``CLASSIFIER_ENGINE`` is ``keton`` and a bundle is loaded. Only the
    card's version is reported, never the bundle's path or a load error.
    """
    settings = request.app.state.settings
    state = request.app.state.keton
    model_version = (
        state.runtime.version
        if settings.keton_selected and isinstance(state, ModelReady)
        else None
    )
    return HealthResponse(
        status="ok",
        version=request.app.version,
        llm_configured=settings.llm_configured,
        model_configured=model_version is not None,
        model_version=model_version,
    )
