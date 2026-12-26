"""A request's PDFs and pictures read in a process of their own (#760).

The server's side of :mod:`app.reading.pdf_worker`, which says why. Each
function starts one process, gives it the file on its standard input, and
kills it when ``budget`` is spent or it has taken :data:`FILE_SECONDS`.
What it answers is JSON and grey pixels, never objects: the file it opened
came from outside. Nothing here raises for a file that cannot be read.
"""

import json
import logging
import os
import subprocess
import sys
from collections.abc import Iterator
from dataclasses import dataclass, field
from pathlib import Path
from typing import Any, Final

from app.reading import process
from app.reading.budget import ReadBudget
from app.reading.words import Word

logger = logging.getLogger("ketoclub.reading")

FILE_SECONDS: Final = 30.0
"""The longest one PDF's text, or one picture, may take. A menu's takes
well under a second on a desktop."""

_ROOT: Final = Path(__file__).resolve().parents[2]
"""The folder holding the ``app`` package."""

_KEPT_VARIABLES: Final = ("PATH", "LD_LIBRARY_PATH", "SYSTEMROOT", "TEMP", "TMP")
"""What the process's environment keeps of the server's: what it takes to
start, and no setting or secret."""


@dataclass(frozen=True, slots=True)
class TextLayer:
    """One PDF page's text layer. ``words`` is ``None`` when it is not worth
    reading and the page must be drawn for Tesseract."""

    index: int
    width: float
    height: float
    words: tuple[Word, ...] | None


@dataclass(slots=True)
class PdfText:
    """What one PDF's text layers gave: its pages, in order; how many could
    not be read (the whole PDF is one, when it is damaged), how many were
    past a cap, and how many were still to read when time ran out; and the
    characters read."""

    pages: list[TextLayer] = field(default_factory=list)
    unreadable: int = 0
    skipped: int = 0
    timed_out: int = 0
    chars: int = 0


@dataclass(frozen=True, slots=True)
class Picture:
    """A grey picture (a PGM) for Tesseract, and how much it was scaled up
    from the photograph sent."""

    pgm: bytes
    width: float
    height: float
    scale: float


class Unreadable(Exception):
    """The process died or took too long over the file: it is not to be
    given to another reader."""


def pdf_text(
    data: bytes,
    budget: ReadBudget,
    *,
    max_pages: int,
    max_page_chars: int,
    max_chars: int,
) -> PdfText:
    """The text layers of the PDF ``data``'s first ``max_pages`` pages, as
    many as hold ``max_chars`` characters together. A page over
    ``max_page_chars`` counts as unreadable."""
    output, ended = _run(
        data, budget, "text", str(max_pages), str(max_page_chars), str(max_chars)
    )
    rows = list(_rows(output))
    count = rows[0].get("count") if rows else None
    result = PdfText()
    if count is None:
        if ended or not budget.spent():
            result.unreadable = 1
        else:
            result.timed_out = 1
        return result
    wanted = min(count, max_pages)
    result.skipped = max(count - max_pages, 0)
    for index, row in enumerate(rows[1:]):
        if row.get("full"):
            result.skipped += wanted - index
            return result
        if row.get("failed"):
            result.unreadable += 1
            continue
        result.chars += row["chars"]
        words = row["words"]
        result.pages.append(
            TextLayer(
                index,
                row["width"],
                row["height"],
                None if words is None else tuple(Word(*word) for word in words),
            )
        )
    missing = wanted - (len(rows) - 1)
    if budget.spent():
        result.timed_out += missing
    else:  # The process died, or took too long, on the page after the last.
        result.unreadable += missing
    return result


def pdf_page(
    data: bytes, budget: ReadBudget, index: int, scale: float
) -> Picture | None:
    """Page ``index`` (0-based) of the PDF ``data`` drawn in grey at
    ``scale`` pixels a point; ``None`` when it cannot be."""
    try:
        return _picture(data, budget, "page", str(index), repr(scale))
    except Unreadable:
        return None


def photo(data: bytes, budget: ReadBudget) -> Picture | None:
    """The JPEG or PNG ``data`` decoded in grey and scaled up; ``None`` when
    it is neither, and Tesseract may try it as it is. Raises
    :class:`Unreadable` when it took more time or memory than a picture
    may."""
    return _picture(data, budget, "photo")


def upright(
    data: bytes, budget: ReadBudget, scale: float, turn: int = 0
) -> bytes | None:
    """The JPEG or PNG ``data`` turned the way it is to be seen, and ``turn``
    quarters more against the clock (D111), in grey, at ``scale`` (at most 1), as
    a PNG (D107); ``None`` when it cannot be."""
    if budget.spent():
        return None
    output, ended = _run(data, budget, "upright", repr(scale), str(turn))
    header, _, png = output.partition(b"\n")
    return png if ended and header == b"{}" else None


def _picture(data: bytes, budget: ReadBudget, *arguments: str) -> Picture | None:
    output, ended = _run(data, budget, *arguments)
    if not ended:  # What it wrote may stop anywhere, or be nothing at all.
        raise Unreadable
    header, newline, pgm = output.partition(b"\n")
    row = next(_rows(header + newline), None)
    if row is None:
        raise Unreadable
    if row.get("none"):
        return None
    return Picture(pgm, float(row["width"]), float(row["height"]), row["scale"])


def _run(data: bytes, budget: ReadBudget, *arguments: str) -> tuple[bytes, bool]:
    """What the process wrote, and whether it ended by itself and well."""
    try:
        completed = process.run(
            [sys.executable, "-m", "app.reading.pdf_worker", *arguments],
            input=data,
            timeout=budget.at_most(FILE_SECONDS),
            env=_environment(),
            spent=budget.spent,
        )
    except subprocess.TimeoutExpired as error:
        logger.warning("pdf process outcome=timeout command=%s", arguments[0])
        return error.output or b"", False
    except OSError:
        logger.warning("pdf process outcome=notStarted command=%s", arguments[0])
        return b"", False
    if completed.returncode != 0:
        logger.warning(
            "pdf process outcome=failed command=%s code=%d",
            arguments[0],
            completed.returncode,
        )
        return completed.stdout, False
    return completed.stdout, True


def _rows(output: bytes) -> Iterator[dict[str, Any]]:
    """The whole JSON lines of ``output``; a last one cut short is dropped."""
    for line in output.split(b"\n")[:-1]:
        yield json.loads(line)


def _environment() -> dict[str, str]:
    kept = {name: os.environ[name] for name in _KEPT_VARIABLES if name in os.environ}
    # One thread: PDFium uses no BLAS, and numpy's pool would take address
    # space from the limit for nothing.
    return {**kept, "PYTHONPATH": str(_ROOT), "OPENBLAS_NUM_THREADS": "1"}
