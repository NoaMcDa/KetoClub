"""What Surya read on one page, as the rest of the reader sees it (#564, #569).

Surya answers a page as blocks of text, each with a box, not as words. The
Surya reader (:mod:`app.reading.surya`, #564) produces these values; the
structurer (:mod:`app.reading.surya_structure`, #569) turns them into dishes.
Pure data: no I/O, no model, no HTTP.
"""

from dataclasses import dataclass


@dataclass(frozen=True, slots=True)
class SuryaBlock:
    """One block of a page, in Surya's reading order.

    ``lines`` is the block's text as plain lines, HTML already removed.
    The box is in pixels of the picture as it was sent to Surya (after any
    scale-up); all four are 0.0 when Surya gave no box. ``label`` is Surya's
    own name for the kind of block, lower-cased, or "" when it gave none.
    ``from_tesseract`` marks a block Surya's server rejected twice and
    Tesseract read instead.
    """

    lines: tuple[str, ...]
    x0: float = 0.0
    y0: float = 0.0
    x1: float = 0.0
    y1: float = 0.0
    label: str = ""
    from_tesseract: bool = False


@dataclass(frozen=True, slots=True)
class SuryaPage:
    """One page as Surya read it.

    ``page`` is the scan page number, from 1. ``width`` and ``height`` are
    the size in pixels of the picture sent to Surya. ``partly_read`` is true
    when at least one block was filled in by Tesseract or lost.
    """

    page: int
    width: float
    height: float
    blocks: tuple[SuryaBlock, ...]
    partly_read: bool = False

    def lines(self) -> list[str]:
        """Every line of the page, in reading order."""
        return [line for block in self.blocks for line in block.lines]
