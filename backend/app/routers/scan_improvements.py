"""``GET /scan/improvements/{id}``: where the second pass over a long menu's
dishes is (D38).

``id`` is the one an analysing route answered as ``improvement.id``, when its
Keton answer left dishes past ``KETON_MAX_DISHES`` to the rule engine. The
answer is ``ScanImprovementStatus``: ``{state, pagesDone, pagesTotal}``,
``state`` one of ``queued``, ``running``, ``done`` or ``failed``; a ``done``
job adds ``keptFirst``. When that is false, ``result`` is the same menu with
every dish judged; when it is true the job could not judge them, and the
rules verdicts stand. An id that is unknown, expired
(``KETON_TAIL_RESULT_TTL_SECONDS`` after the job ended) or lost to a restart
is 404 ``notFound``.

The route is named for the photo reader it first served (D36, deleted by
D68). ``pagesDone`` and ``pagesTotal`` are left from it and are always 0.

The install id is required as on ``/v1/scan``, and spends only this
route's own minute bucket (``SCAN_IMPROVE_STATUS_RATE_LIMIT_PER_MINUTE``,
no daily cap; past it 429 ``rateLimited``); it never reaches the job store.
"""

from typing import Annotated

from fastapi import APIRouter, Depends, Request

from app.errors import BackendError
from app.schemas import ErrorResponse, ScanImprovementStatus, ScannedMenuResponse
from app.services.auth import reject_authorization
from app.services.install_id import require_install_id
from app.services.rate_limit import RateLimiter
from app.services.scan_improve import MenuImprovementQueue

router = APIRouter()


@router.get(
    "/scan/improvements/{job_id}",
    response_model=ScanImprovementStatus,
    dependencies=[Depends(reject_authorization)],
    responses={status: {"model": ErrorResponse} for status in (400, 404, 429)},
)
async def scan_improvement(
    job_id: str,
    request: Request,
    install_id: Annotated[str, Depends(require_install_id)],
) -> ScanImprovementStatus:
    """Where the job ``job_id`` is, and its result once it is done."""
    limiter: RateLimiter = request.app.state.scan_improve_limiter
    if not limiter.allow(install_id):
        raise BackendError(429, "rateLimited")
    menus: MenuImprovementQueue = request.app.state.menu_improvements
    status = menus.status(job_id)
    if status is None:
        raise BackendError(404, "notFound")
    result = status.result
    return ScanImprovementStatus(
        state=status.state,
        kept_first=status.kept_first,
        result=None
        if result is None
        else ScannedMenuResponse(menu=result.menu, analysis=result.analysis),
    )
