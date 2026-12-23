"""Fetch the pinned Keton bundle into ``MODEL_BUNDLE_PATH`` (#520).

Runs :func:`app.services.model_bundle.ensure_bundle` once with the backend's
settings (environment and ``.env``) and prints one line: the result and its
reason. Exits 0 only when the pinned bundle is in place; every other result
has an exit status of its own (:data:`EXIT_CODES`)::

    cd backend
    uv run python tools/fetch_model_bundle.py

It needs ``MODEL_BUNDLE_PATH``, ``MODEL_BUNDLE_VERSION`` and
``MODEL_BUNDLE_SHA256``, and ``MODEL_BUNDLE_URL`` (https) when the folder
does not already hold the bundle. The bundle lives in a private Hugging Face
repository, so a download also needs ``MODEL_BUNDLE_TOKEN``, a read token
sent only to the host of ``MODEL_BUNDLE_URL``. A bundle already in place is
verified and nothing is downloaded. The line names neither the folder, the
URL nor the token.
"""

import asyncio
import sys
from typing import Final, TextIO

import httpx

from app.config import Settings
from app.services.model_bundle import (
    BundleChecksumMismatch,
    BundleDownloadFailed,
    BundleReady,
    BundleResult,
    ensure_bundle,
)

EXIT_CODES: Final[dict[str, int]] = {
    "ready": 0,
    "notConfigured": 1,
    "downloadFailed": 2,
    "accessDenied": 3,
    "notFound": 4,
    "checksumMismatch": 5,
    "malformedBundle": 6,
}
"""The exit status per printed label: ``accessDenied`` is a 401 or 403 from
the repository's host (the token missing, wrong or without access),
``notFound`` a 404 there (a wrong repository, tag or file, or no token for a
private repository), ``downloadFailed`` any other failed request."""


async def fetch(settings: Settings) -> BundleResult:
    """:func:`ensure_bundle` with a client of its own."""
    async with httpx.AsyncClient() as client:
        return await ensure_bundle(settings, client)


def label(result: BundleResult) -> str:
    """The first word of the line: the result's status, or for a failed
    download whose host refused it or found nothing, that cause."""
    if isinstance(result, BundleDownloadFailed) and result.cause != "request":
        return result.cause
    return result.status


def describe(result: BundleResult) -> str:
    """The one line the tool prints. A checksum mismatch also names the
    sha256 that was expected and the one the bytes had, when known, so a
    failed image build says both (#540)."""
    if isinstance(result, BundleReady):
        how = "downloaded and verified" if result.downloaded else "already in place"
        return f"ready: the pinned bundle is {how}"
    line = f"{label(result)}: {result.reason}"
    if isinstance(result, BundleChecksumMismatch) and result.expected:
        actual = result.actual or "not hashed, the download was cut short"
        line += f" (expected sha256 {result.expected}, actual {actual})"
    return line


def main(settings: Settings | None = None, *, stdout: TextIO | None = None) -> int:
    """Run the tool; returns the exit status, 0 only for ready."""
    out = stdout or sys.stdout
    result = asyncio.run(fetch(settings or Settings()))
    out.write(describe(result) + "\n")
    return EXIT_CODES[label(result)]


if __name__ == "__main__":  # pragma: no cover - the person-run entry point
    sys.exit(main())
