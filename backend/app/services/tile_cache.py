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

Beside the cells, :attr:`TileCache.names` holds every pin of the map with its
name ready to compare, for the search by name (D101). It is read from the store
at the first search, kept as long as a cell, and forgotten with any cell, so
a search finds what the tiles show.
"""

import asyncio
import hashlib
import time
from collections import OrderedDict
from collections.abc import Awaitable, Callable, Iterable
from dataclasses import dataclass
from typing import Final

from app.services.map_search import NamedPin
from app.store.base import Pin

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


class _Kept[K, V]:
    """Values by key, each for ``ttl_seconds``, one load a key at a time.
    ``clock`` is monotonic and injectable, so tests move time without
    sleeping."""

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
        self._entries: OrderedDict[K, tuple[float, V]] = OrderedDict()
        self._loading: dict[K, asyncio.Task[V]] = {}

    async def get(self, key: K, load: Callable[[], Awaitable[V]]) -> V:
        """The value of ``key``: from memory while fresh, else ``load``ed,
        kept and returned. Everyone who asks while it is loading gets that
        one load's value (or its error, which is not kept)."""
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

    async def _load(self, key: K, load: Callable[[], Awaitable[V]]) -> V:
        started = self._clock()
        value = await load()
        # Forgotten while it was read: what it read may be the old content.
        current = self._loading.get(key) is asyncio.current_task()
        if self._ttl > 0 and current:
            self._entries[key] = (started + self._ttl, value)
            self._entries.move_to_end(key)
            while len(self._entries) > self._max:
                self._entries.popitem(last=False)
        return value

    def _done(self, key: K, task: asyncio.Task[V]) -> None:
        if self._loading.get(key) is task:
            del self._loading[key]
        if not task.cancelled():
            task.exception()  # read, so a load nobody waits for logs nothing

    def drop(self, key: K) -> None:
        """Drop ``key``, and keep no value of it that is being read now."""
        self._entries.pop(key, None)
        self._loading.pop(key, None)

    def __len__(self) -> int:
        return len(self._entries)


class NameList(_Kept[None, tuple[NamedPin, ...]]):
    """Every pin of the map, for the search by name (D101): one value."""

    async def pins(
        self, every_pin: Callable[[], Awaitable[list[Pin]]]
    ) -> tuple[NamedPin, ...]:
        """The pins: from memory while fresh, else read by ``every_pin``."""

        async def load() -> tuple[NamedPin, ...]:
            return tuple(NamedPin.of(pin) for pin in await every_pin())

        return await self.get(None, load)


class TileCache(_Kept[Key, CachedAnswer]):
    """Answers by cell, and the list of names that the search reads."""

    def __init__(
        self,
        ttl_seconds: float,
        *,
        clock: Callable[[], float] = time.monotonic,
        max_entries: int = MAX_ENTRIES,
    ) -> None:
        super().__init__(ttl_seconds, clock=clock, max_entries=max_entries)
        self.names = NameList(ttl_seconds, clock=clock)

    async def answer(
        self, key: Key, load: Callable[[], Awaitable[bytes]]
    ) -> CachedAnswer:
        """The cell's answer, as :meth:`get` keeps it, with its ETag."""

        async def answered() -> CachedAnswer:
            body = await load()
            return CachedAnswer(body=body, etag=etag_of(body))

        return await self.get(key, answered)

    def forget(self, cells: Iterable[str]) -> None:
        """Drop every answer about ``cells`` (tiles and cluster cells) and,
        with any of them, the list of names. None that is being read right now
        is kept: whoever asks next reads again."""
        for cell in cells:
            self.drop(("tile", cell))
            self.drop(("clusters", cell))
            self.names.drop(None)
