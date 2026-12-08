"""``GET /scan/improvements/{id}``: where a scan's background reading is
(#567).

``id`` is the one ``POST /v1/scan`` answered as ``improvement.id``. The
answer is ``ScanImprovementStatus``: ``{state, pagesDone, pagesTotal}``,
``state`` one of ``queued``, ``running``, ``done`` or ``failed``; a ``done``
job adds ``keptFirst``, and when that is false ``result``, the improved
menu and analysis in ``POST /v1/scan``'s shape (with no ``improvement``).
An id that is unknown, expired (``SCAN_IMPROVE_RESULT_TTL_SECONDS`` after
the job ended) or lost to a restart is 404 ``notFound``: the app then keeps
the first reading.

The same route answers the second pass over a Keton answer's dishes past
``KETON_MAX_DISHES`` (D38), whose ticket any analysing route may carry with
``kind: "dishes"``: ``pagesDone`` and ``pagesTotal`` are then 0, and a
``done`` job with ``keptFirst`` false carries the same menu with every dish
judged; ``keptFirst`` true means it could not judge them, and the rules
verdicts stand. Named for the scans it first served.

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
from app.services.scan_improve import ImprovementQueue, MenuImprovementQueue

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
    scans: ImprovementQueue = request.app.state.scan_improvements
    menus: MenuImprovementQueue = request.app.state.menu_improvements
    # Both kinds of job answer here: ids are random, so one names at most
    # one job in either queue.
    status = scans.status(job_id) or menus.status(job_id)
    if status is None:
        raise BackendError(404, "notFound")
    result = status.result
    return ScanImprovementStatus(
        state=status.state,
        pages_done=status.pages_done,
        pages_total=status.pages_total,
        kept_first=status.kept_first,
        result=None
        if result is None
        else ScannedMenuResponse(menu=result.menu, analysis=result.analysis),
    )
