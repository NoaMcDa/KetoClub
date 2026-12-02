"""Fetch the pinned Keton bundle into ``MODEL_BUNDLE_PATH`` (#520).

Runs :func:`app.services.model_bundle.ensure_bundle` once with the backend's
settings (environment and ``.env``) and prints one line: the result and its
reason. Exits 0 only when the pinned bundle is in place, 1 otherwise::

    cd backend
    uv run python tools/fetch_model_bundle.py

It needs ``MODEL_BUNDLE_PATH``, ``MODEL_BUNDLE_VERSION`` and
``MODEL_BUNDLE_SHA256``, and ``MODEL_BUNDLE_URL`` (https) when the folder
does not already hold the bundle. A bundle already in place is verified and
nothing is downloaded. The line names neither the folder nor the URL.
"""

import asyncio
import sys
from typing import TextIO

import httpx

from app.config import Settings
from app.services.model_bundle import BundleReady, BundleResult, ensure_bundle


async def fetch(settings: Settings) -> BundleResult:
    """:func:`ensure_bundle` with a client of its own."""
    async with httpx.AsyncClient() as client:
        return await ensure_bundle(settings, client)


def describe(result: BundleResult) -> str:
    """The one line the tool prints."""
    if isinstance(result, BundleReady):
        how = "downloaded and verified" if result.downloaded else "already in place"
        return f"ready: the pinned bundle is {how}"
    return f"{result.status}: {result.reason}"


def main(settings: Settings | None = None, *, stdout: TextIO | None = None) -> int:
    """Run the tool; returns the exit status, 0 only for ready."""
    out = stdout or sys.stdout
    result = asyncio.run(fetch(settings or Settings()))
    out.write(describe(result) + "\n")
    return 0 if isinstance(result, BundleReady) else 1


if __name__ == "__main__":  # pragma: no cover - the person-run entry point
    sys.exit(main())
