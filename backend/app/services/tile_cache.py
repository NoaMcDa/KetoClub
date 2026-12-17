"""The map's tiles and clusters kept in memory, per cell (D47).

One answer per cell (``("tile", "sv8wr")``, ``("clusters", "sv8w")``): the
JSON body as sent and its ETag, kept for ``MAP_TILES_CACHE_SECONDS`` (10
minutes). Cloud Run runs at most one instance (#666), so a cached tile is
the tile; an upload through this instance forgets the cells it changed at
once (:meth:`TileCache.forget`), so its uploader sees the pin.

The ETag is the SHA-256 of the body, quoted, so the same pins give the same
ETag after a restart, and a client asking again with it gets a 304 whether
the answer came from memory or the store.

At most :data:`MAX_ENTRIES` cells are kept; the oldest goes first.
"""

import hashlib
import time
from collections import OrderedDict
from collections.abc import Awaitable, Callable, Iterable
from dataclasses import dataclass
from typing import Final

MAX_ENTRIES: Final = 4096
"""Cells kept at once: every tile of Israel is about 2,600."""

Key = tuple[str, str]


@dataclass(frozen=True, slots=True)
class CachedAnswer:
    """One cell's answer: the body as sent and its ETag."""

    body: bytes
    etag: str


def etag_of(body: bytes) -> str:
    """The quoted ETag of a body: its SHA-256, cut to 32 hex characters."""
    return '"' + hashlib.sha256(body).hexdigest()[:32] + '"'


class TileCache:
    """Answers by cell, each for ``ttl_seconds``. ``clock`` is monotonic and
    injectable, so tests move time without sleeping."""

    def __init__(
        self,
        ttl_seconds: float,
        *,
        clock: Callable[[], float] = time.monotonic,
        max_entries: int = MAX_ENTRIES,
    ) -> None:
        self._ttl = ttl_seconds
        self._clock = clock
        self._max = max_entries
        self._entries: OrderedDict[Key, tuple[float, CachedAnswer]] = OrderedDict()

    async def answer(
        self, key: Key, load: Callable[[], Awaitable[bytes]]
    ) -> CachedAnswer:
        """The cell's answer: from memory while fresh, else ``load``ed,
        kept and returned."""
        now = self._clock()
        held = self._entries.get(key)
        if held is not None and now < held[0]:
            return held[1]
        body = await load()
        answer = CachedAnswer(body=body, etag=etag_of(body))
        if self._ttl > 0:
            self._entries[key] = (now + self._ttl, answer)
            self._entries.move_to_end(key)
            while len(self._entries) > self._max:
                self._entries.popitem(last=False)
        return answer

    def forget(self, cells: Iterable[str]) -> None:
        """Drop every answer about ``cells`` (tiles and cluster cells)."""
        for cell in cells:
            self._entries.pop(("tile", cell), None)
            self._entries.pop(("clusters", cell), None)

    def __len__(self) -> int:
        return len(self._entries)
