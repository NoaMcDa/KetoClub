"""The map's tiles and clusters kept in memory, per cell (D47).

One answer per cell (``("tile", "sv8wr")``, ``("clusters", "sv8w")``): the
JSON body as sent and its ETag, kept for ``MAP_TILES_CACHE_SECONDS`` (10
minutes). Cloud Run runs at most one instance (#666), so a cached tile is
the tile; an upload through this instance forgets the cells it changed at
once (:meth:`TileCache.forget`), so its uploader sees the pin. A cell being
read while it is forgotten is not kept either, and readers of one cold cell
share one read (#770).

The ETag is the SHA-256 of the body, quoted, so the same pins give the same
ETag after a restart, and a client asking again with it gets a 304 whether
the answer came from memory or the store.

At most :data:`MAX_ENTRIES` cells are kept; the oldest goes first.
"""

import asyncio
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


MAP_TILES_CACHE_SECONDS: Final = 600
"""How long one instance keeps a cell's answer. Every reader of the map
together costs the store one read a cell in that time."""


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
        self._loading: dict[Key, asyncio.Task[CachedAnswer]] = {}

    async def answer(
        self, key: Key, load: Callable[[], Awaitable[bytes]]
    ) -> CachedAnswer:
        """The cell's answer: from memory while fresh, else ``load``ed,
        kept and returned. Everyone who asks while it is loading gets that
        one load's answer (or its error, which is not kept)."""
        held = self._entries.get(key)
        if held is not None and self._clock() < held[0]:
            return held[1]
        loading = self._loading.get(key)
        if loading is None:
            loading = asyncio.create_task(self._load(key, load))
            self._loading[key] = loading
            loading.add_done_callback(lambda task: self._done(key, task))
        # A reader who gives up does not end the load the others wait for.
        return await asyncio.shield(loading)

    async def _load(
        self, key: Key, load: Callable[[], Awaitable[bytes]]
    ) -> CachedAnswer:
        started = self._clock()
        body = await load()
        answer = CachedAnswer(body=body, etag=etag_of(body))
        # Forgotten while it was read: what it read may be the old content.
        current = self._loading.get(key) is asyncio.current_task()
        if self._ttl > 0 and current:
            self._entries[key] = (started + self._ttl, answer)
            self._entries.move_to_end(key)
            while len(self._entries) > self._max:
                self._entries.popitem(last=False)
        return answer

    def _done(self, key: Key, task: asyncio.Task[CachedAnswer]) -> None:
        if self._loading.get(key) is task:
            del self._loading[key]
        if not task.cancelled():
            task.exception()  # read, so a load nobody waits for logs nothing

    def forget(self, cells: Iterable[str]) -> None:
        """Drop every answer about ``cells`` (tiles and cluster cells), and
        keep none that is being read right now: whoever asks next reads
        again."""
        for cell in cells:
            for key in (("tile", cell), ("clusters", cell)):
                self._entries.pop(key, None)
                self._loading.pop(key, None)

    def __len__(self) -> int:
        return len(self._entries)
