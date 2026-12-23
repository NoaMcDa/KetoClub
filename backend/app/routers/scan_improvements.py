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
"""

from fastapi import APIRouter, Depends, Request

from app.errors import BackendError
from app.schemas import ErrorResponse, ScanImprovementStatus, ScannedMenuResponse
from app.services.auth import reject_authorization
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
) -> ScanImprovementStatus:
    """Where the job ``job_id`` is, and its result once it is done."""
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
