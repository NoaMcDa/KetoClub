"""``GET /health``: liveness and configuration probe."""

from fastapi import APIRouter, Request

from app.model.runtime_state import ModelReady
from app.schemas import HealthResponse
from app.services.surya_server import server_answers

router = APIRouter()


@router.get("/health", response_model=HealthResponse, response_model_exclude_unset=True)
async def health(request: Request) -> HealthResponse:
    """Report service status, version and whether Keton answers (#527).

    ``model_configured`` is true and ``model_version`` set only when
    ``CLASSIFIER_ENGINE`` is ``keton`` and a bundle is loaded. Only the
    card's version is reported, never the bundle's path or a load error.

    With ``SCAN_PHOTO_READER=surya`` (#564) the body also carries
    ``photo_reader: "surya"`` and ``surya_server_answers``, from one short
    request to the Surya server's own health check; with the default the
    body is exactly what it was, and nothing is sent anywhere.
    """
    settings = request.app.state.settings
    state = request.app.state.keton
    model_version = (
        state.runtime.version
        if settings.keton_selected and isinstance(state, ModelReady)
        else None
    )
    surya: dict[str, object] = {}
    if settings.surya_selected:
        surya = {
            "photo_reader": "surya",
            "surya_server_answers": await server_answers(settings.SURYA_SERVER_URL),
        }
    return HealthResponse(
        status="ok",
        version=request.app.version,
        model_configured=model_version is not None,
        model_version=model_version,
        **surya,  # type: ignore[arg-type]
    )
