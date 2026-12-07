"""A fake :class:`PageImprover` that can be held open, and menus to compare
(#567). Every dish is invented."""

import threading
from collections.abc import Sequence
from datetime import UTC, datetime

from app.keto.models import AnalysisOptionsSnapshot, Menu
from app.reading.structure import ReadDish, to_menu
from app.services.classify import rules_analysis
from app.services.scan_improve import ImprovedScan, ImproveProgress, ScanPageInput

NOW = datetime(2026, 12, 7, 12, 0, tzinfo=UTC)
OPTIONS = AnalysisOptionsSnapshot(net_carb_limit_grams=6)


def menu_of(*dishes: tuple[str, str]) -> Menu:
    """A scan menu of ``(name, description)`` dishes, all on page 1."""
    menu = to_menu(
        [ReadDish(None, name, description, 1) for name, description in dishes],
        now=NOW,
    )
    assert menu is not None
    return menu


def improved_of(*dishes: tuple[str, str]) -> ImprovedScan:
    """:func:`menu_of` and its rules analysis."""
    menu = menu_of(*dishes)
    return ImprovedScan(menu, rules_analysis(menu, OPTIONS, "notConfigured", now=NOW))


class HeldImprover:
    """An improver that reads each page only once the test releases it.

    ``answer`` is what it returns (or raises) after its last page. Each
    call records the pages it was given; ``started`` is set when a call
    begins, and every :meth:`release_page` lets one page finish.
    """

    def __init__(self, answer: ImprovedScan | BaseException | None) -> None:
        self.answer = answer
        self.calls: list[tuple[ScanPageInput, ...]] = []
        self.options: list[AnalysisOptionsSnapshot] = []
        self.started = threading.Event()
        self.stopped = threading.Event()
        self._pages = threading.Semaphore(0)

    def release_page(self, count: int = 1) -> None:
        """Lets ``count`` more pages finish."""
        for _ in range(count):
            self._pages.release()

    def improve(
        self,
        pages: Sequence[ScanPageInput],
        options: AnalysisOptionsSnapshot,
        progress: ImproveProgress,
    ) -> ImprovedScan | None:
        self.calls.append(tuple(pages))
        self.options.append(options)
        self.started.set()
        for page in pages:
            if not page.improve:
                continue
            while not self._pages.acquire(timeout=0.01):
                if progress.stop_requested:
                    self.stopped.set()
                    return None
            progress.page_done()
        if isinstance(self.answer, BaseException):
            raise self.answer
        return self.answer
