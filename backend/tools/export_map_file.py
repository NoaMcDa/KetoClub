"""Write the map's restaurants to a small file for the web app (#823, D72).

The file ships beside the web app, so the map shows its restaurants before
the server answers, and when it does not. It holds only what
``GET /v1/map/tiles/{cell}`` answers anyone, and when it was made::

    {"version": 1, "made_at": "2026-12-23T10:00:00Z", "pins": [{"id": ...,
      "name": ..., "lat": ..., "lng": ..., "score": ..., "green": ...,
      "source": ...}]}

Run it as part of a deploy the owner approved (``deploy.yml``)::

    cd backend
    uv run python tools/export_map_file.py --out ../build/map_restaurants.json

It reads the store the server's settings name (``STORE_BACKEND``, and
``FIRESTORE_PROJECT`` or ``DATABASE_URL``) and writes nothing to it. The
file names real restaurants, so it is never committed.
"""

import argparse
import asyncio
import json
import os
import sys
from collections.abc import Sequence
from datetime import UTC, datetime
from pathlib import Path
from typing import Any, Final, TextIO

from app.config import Settings
from app.store.base import Pin
from app.store.factory import build_store
from app.store.sql import SqlStore

VERSION: Final = 1
"""The file's format; ``MapFileTileService.version`` in the app is the same
number, and the app takes a file of any other for no file."""


async def _every_pin(settings: Settings) -> list[Pin]:
    store = build_store(settings)
    try:
        if isinstance(store, SqlStore):
            await store.open_read_only()
        return await store.tiles.every_pin()
    finally:
        await store.aclose()


def map_file(pins: Sequence[Pin], now: datetime) -> dict[str, Any]:
    """The file's content: each pin exactly as the tiles route answers it."""
    return {
        "version": VERSION,
        "made_at": now.astimezone(UTC).strftime("%Y-%m-%dT%H:%M:%SZ"),
        "pins": [pin.as_json() for pin in pins],
    }


def main(
    argv: Sequence[str] | None = None,
    *,
    settings: Settings | None = None,
    now: datetime | None = None,
    stdout: TextIO | None = None,
) -> int:
    """Run the tool; returns the exit status."""
    parser = argparse.ArgumentParser(
        description="Write the map's public restaurants to a file for the web app."
    )
    parser.add_argument("--out", required=True, type=Path, help="the file to write")
    args = parser.parse_args(argv)
    out: Path = args.out
    pins = asyncio.run(_every_pin(settings or Settings()))
    text = json.dumps(
        map_file(pins, now or datetime.now(UTC)),
        ensure_ascii=False,
        separators=(",", ":"),
    )
    # Whole or not at all: a half-written file never ships.
    out.parent.mkdir(parents=True, exist_ok=True)
    part = out.with_name(out.name + ".part")
    part.write_text(text, encoding="utf-8", newline="\n")
    os.replace(part, out)
    (stdout or sys.stdout).write(f"wrote {len(pins)} restaurants to {out}\n")
    return 0


if __name__ == "__main__":
    sys.exit(main())
