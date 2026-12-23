"""Tesseract 5 through its command line, its TSV read back as words (#506).

#505 chose Tesseract with the ``heb`` and ``eng`` models, page segmentation
mode 3, and small pictures scaled up: no Python binding, one subprocess per
page. The picture goes in on standard input and the TSV comes back on
standard output, so no page is written to disk. ``OMP_THREAD_LIMIT=1`` keeps
one page to one core; the reader bounds how many pages run at once.

Tesseract is optional: with no ``TESSERACT_CMD`` configured a photographed
page cannot be read (``/v1/scan`` answers 503 ``notConfigured``), while a PDF
with a text layer still can. Its models are ``tessdata_best`` by default
(#571, :mod:`app.reading.tessdata`).
"""

import logging
import os
import shutil
import subprocess
from collections.abc import Callable
from dataclasses import dataclass
from pathlib import Path
from typing import Final, Protocol

from app.reading.tessdata import DEFAULT_DIR, holds_models
from app.reading.words import Word, without_bidi_marks

logger = logging.getLogger("ketoclub.reading")

LANGUAGES: Final = "heb+eng"
"""The models every page is read with (#505)."""

PAGE_SEGMENTATION: Final = "3"
"""Fully automatic page segmentation (#505)."""

MIN_CONFIDENCE: Final = 10.0
"""A word Tesseract is less sure of than this (0-100) is dropped: mostly
specks, borders and drawings read as letters."""


class _Completed(Protocol):
    """What :func:`subprocess.run` returns, as far as this module reads."""

    returncode: int
    stdout: bytes


Runner = Callable[..., _Completed]
"""Runs a command: :func:`subprocess.run`, or a fake in tests."""


@dataclass(frozen=True, slots=True)
class Tesseract:
    """How to run Tesseract: its executable, its models' directory (empty
    for its own default), and how long one page may take."""

    command: str
    tessdata_dir: str = ""
    timeout_seconds: float = 30.0

    def arguments(self) -> list[str]:
        """The command line that reads standard input and writes TSV to
        standard output."""
        arguments = [self.command, "stdin", "stdout"]
        if self.tessdata_dir:
            arguments += ["--tessdata-dir", self.tessdata_dir]
        return arguments + [
            "-l",
            LANGUAGES,
            "--psm",
            PAGE_SEGMENTATION,
            "-c",
            "tessedit_create_tsv=1",
            "-c",
            "tessedit_create_txt=0",
        ]


def read_words(
    image: bytes, tesseract: Tesseract, *, runner: Runner = subprocess.run
) -> list[Word] | None:
    """The words Tesseract reads in ``image`` (a PGM, PNG, JPEG or WebP), in
    the image's pixels; ``None`` when Tesseract fails, times out or cannot
    be started. Never raises."""
    environment = {**os.environ, "OMP_THREAD_LIMIT": "1"}
    try:
        completed = runner(
            tesseract.arguments(),
            input=image,
            capture_output=True,
            timeout=tesseract.timeout_seconds,
            env=environment,
            check=False,
        )
    except subprocess.TimeoutExpired:
        logger.warning("tesseract outcome=timeout")
        return None
    except (OSError, ValueError):
        logger.warning("tesseract outcome=notStarted")
        return None
    if completed.returncode != 0:
        logger.warning("tesseract outcome=failed code=%d", completed.returncode)
        return None
    return parse_tsv(completed.stdout.decode("utf-8", "replace"))


_COLUMNS: Final = (
    "level",
    "page_num",
    "block_num",
    "par_num",
    "line_num",
    "word_num",
    "left",
    "top",
    "width",
    "height",
    "conf",
    "text",
)


def parse_tsv(tsv: str) -> list[Word]:
    """The words (level 5 rows) of Tesseract's TSV, in the order Tesseract
    gives them. A row that does not parse, an empty word, and a word under
    :data:`MIN_CONFIDENCE` are dropped. Each word carries its Tesseract
    line (page, block, paragraph and line numbered in order of first
    appearance). Never raises."""
    words: list[Word] = []
    lines: dict[tuple[str, ...], int] = {}
    for row in tsv.replace("\r\n", "\n").split("\n"):
        cells = row.split("\t")
        if len(cells) < len(_COLUMNS) or cells[0] != "5":
            continue
        text = without_bidi_marks("\t".join(cells[11:])).strip()
        if not text:
            continue
        try:
            left, top, width, height = (int(cell) for cell in cells[6:10])
            confidence = float(cells[10])
        except ValueError:
            continue
        if confidence < MIN_CONFIDENCE or width <= 0 or height <= 0:
            continue
        words.append(
            Word(
                text=text,
                x0=float(left),
                y0=float(top),
                x1=float(left + width),
                y1=float(top + height),
                size=float(height),
                bold=None,
                line=lines.setdefault(tuple(cells[1:5]), len(lines)),
                confidence=confidence,
            )
        )
    return words


OCR_PAGE_TIMEOUT_SECONDS: Final = 60.0
"""How long Tesseract may take over one page. A page past it adds nothing to
the menu. The slowest measured took 19 s on a desktop core (#571); a hosted
core is slower and shared."""


def configured(
    command: str, tessdata_dir: str, timeout: float = OCR_PAGE_TIMEOUT_SECONDS
) -> Tesseract | None:
    """The :class:`Tesseract` the settings name, or ``None`` when
    ``command`` is empty or names nothing that can be run (logged once):
    photographed pages then cannot be read. Its models' folder is
    :func:`models_folder`'s."""
    command = command.strip()
    if not command:
        return None
    found = shutil.which(command)
    if found is None:
        logger.warning("tesseract not found: TESSERACT_CMD names nothing runnable")
        return None
    return Tesseract(found, models_folder(tessdata_dir), timeout)


def models_folder(tessdata_dir: str, default: Path | None = None) -> str:
    """The folder Tesseract reads its models from: ``tessdata_dir`` when it
    is set; else ``default`` (:data:`~app.reading.tessdata.DEFAULT_DIR`, the
    ``tessdata_best`` folder) when it holds both models (#571); else empty,
    which is Tesseract's own models, logged once (the line names no folder:
    its path may hold a user's name)."""
    chosen = tessdata_dir.strip()
    if chosen:
        return chosen
    folder = DEFAULT_DIR if default is None else default
    if holds_models(folder):
        return str(folder)
    logger.warning(
        "tesseract models=installed: TESSDATA_DIR is empty and the tessdata_best "
        "folder lacks heb or eng, so Tesseract's own models read photographs "
        "(tools/fetch_tessdata.py fetches tessdata_best)"
    )
    return ""
