"""The loop guard: a model reader's repetition loops cut out of its lines (#566).

A greedy decoder can fall into a loop and write the same words, line or dish
again and again until its token limit; every copy then reaches the paste
parser as a dish. The photo bake-off (December 2026) measured this guard
behind every model reader: it cut a loopy reader's fake dishes from 541 to
166 and never moved a real score by more than a point. Surya loops rarely,
but the guard costs nothing, so it runs on every Surya page
(:mod:`app.reading.surya`) before its lines become dishes.

Two rules, using nothing but the reader's own output:

1. **Inside a line**, a run of the same 2 to 40 characters three or more
   times running (spaces between the copies allowed) is kept once.
2. **On a page**, a line of four letters or more is kept at most
   :data:`MAX_COPIES` times; later copies are removed. A short line (a
   price, a dash, "1/2") is never removed: a menu repeats those honestly.

Pure: no I/O, and nothing here raises on any input.
"""

import re
from collections import Counter
from collections.abc import Iterable
from dataclasses import dataclass
from typing import Final

from app.reading.surya_blocks import SuryaBlock, SuryaPage

MAX_COPIES: Final = 3
"""The most times one line (of :data:`MIN_LETTERS` letters or more) is kept
on a page."""

MIN_LETTERS: Final = 4
"""A line with fewer letters than this is never removed."""

_RUN: Final = re.compile(r"(.{2,40}?)(?:\s*\1){2,}", re.S)
_LETTER: Final = re.compile(r"[^\W\d_]")


@dataclass(frozen=True, slots=True)
class GuardResult:
    """One page's lines after the guard: ``lines`` kept, in order (some
    shortened by rule 1), ``removed`` how many rule 2 dropped and
    ``shortened`` how many rule 1 changed."""

    lines: tuple[str, ...]
    removed: int = 0
    shortened: int = 0


class _Guard:
    """The guard's state over one page: how often each line was kept."""

    def __init__(self) -> None:
        self.seen: Counter[str] = Counter()
        self.removed = 0
        self.shortened = 0

    def keep(self, line: str) -> str | None:
        """``line`` with its runs squeezed, or ``None`` when it is one copy
        too many."""
        squeezed = squeeze(line)
        if squeezed != line:
            self.shortened += 1
        key = squeezed.strip()
        if len(_LETTER.findall(key)) >= MIN_LETTERS:
            self.seen[key] += 1
            if self.seen[key] > MAX_COPIES:
                self.removed += 1
                return None
        return squeezed


def squeeze(text: str) -> str:
    """``text`` with every run of the same 2 to 40 characters, three or
    more times running, kept once (rule 1)."""
    return _RUN.sub(r"\1", text)


def guard(lines: Iterable[str]) -> GuardResult:
    """One page's ``lines``, in reading order, through both rules."""
    state = _Guard()
    kept = [line for line in map(state.keep, lines) if line is not None]
    return GuardResult(tuple(kept), state.removed, state.shortened)


def guard_page(page: SuryaPage) -> tuple[SuryaPage, GuardResult]:
    """``page`` through :func:`guard`, its blocks kept: rule 2 counts copies
    across the whole page, and a block left with no line is dropped. The
    result's ``lines`` are the guarded page's lines."""
    state = _Guard()
    blocks: list[SuryaBlock] = []
    for block in page.blocks:
        kept = tuple(line for line in map(state.keep, block.lines) if line is not None)
        if not kept:
            continue
        blocks.append(
            block
            if kept == block.lines
            else SuryaBlock(
                kept,
                block.x0,
                block.y0,
                block.x1,
                block.y1,
                block.label,
                block.from_tesseract,
            )
        )
    guarded = SuryaPage(
        page.page, page.width, page.height, tuple(blocks), page.partly_read
    )
    return guarded, GuardResult(tuple(guarded.lines()), state.removed, state.shortened)
