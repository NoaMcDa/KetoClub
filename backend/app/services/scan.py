"""Server-side menu scanning: photographed or PDF pages of one menu (D15, D22,
D25; #334, #557).

:func:`scan` is the one path ``POST /v1/scan`` and a website's PDF menu
(``POST /v1/website-menu``) take. Gemini read the pages until #557 removed
it, and the reader that replaces it needs no tokens and is not built yet
(#505, #506, #507). Until it lands, every scan answers 503
``notConfigured``, exactly as a server with no Gemini key answered before:

1. No page is 422 ``noDishesFound``.
2. Anything else is 503 ``notConfigured``, with nothing spent, stored or
   sent anywhere. There is **no rules fallback** (D15): the rule engine
   needs text a photograph does not have.

:class:`Scanned` is what a reader will return: the menu read from the pages,
addressed ``scan/<fingerprint hex>`` (D18, D23) with every dish's ``page``
(D22), and its analysis, carrying the request's options snapshot and
``schemaVersion`` 1.

Pages are dropped: nothing here stores or logs them beyond their count.
"""

import logging
from collections.abc import Sequence
from dataclasses import dataclass
from datetime import datetime

from app.errors import BackendError
from app.keto.models import AnalysisOptionsSnapshot, Menu, MenuAnalysed
from app.schemas import ScanPage
from app.services.classify import ClassifyContext

logger = logging.getLogger("ketoclub.scan")


@dataclass(frozen=True, slots=True)
class Scanned:
    """The menu read from the pages, and its analysis."""

    menu: Menu
    analysis: MenuAnalysed


async def scan(
    pages: Sequence[ScanPage],
    options: AnalysisOptionsSnapshot,
    context: ClassifyContext,
    *,
    now: datetime | None = None,
) -> Scanned:
    """``pages`` read and classified under ``options``; until a reader that
    needs no tokens lands (#505-#507), always a ``BackendError`` (see the
    module docstring). The caller bounds the pages (``VISION_MAX_IMAGES``,
    ``VISION_MAX_IMAGE_BYTES``)."""
    page_count = len(pages)
    if page_count == 0:
        raise BackendError(422, "noDishesFound")
    logger.info("scan pages=%d outcome=notConfigured", page_count)
    raise BackendError(503, "notConfigured")
