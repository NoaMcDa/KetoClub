"""Fetch the ``tessdata_best`` models the photo reader uses (#571).

Photographs are read with Tesseract's ``tessdata_best`` models for Hebrew
and English (the owner's decision of 2026-12-16, ``architecture.md`` D36).
This tool puts the two files, pinned by sha256 in
:mod:`app.reading.tessdata`, in the folder the server reads when
``TESSDATA_DIR`` is empty (``backend/tessdata_best``), or in ``--dest``::

    cd backend
    uv run python tools/fetch_tessdata.py [--dest <folder>]

A file already there with the pinned sha256 is kept and not downloaded
again. A download whose sha256 is not the pin is never written. One line a
file; the exit status is 0 only when both are in place. The container image
does not run this tool: ``backend/Dockerfile`` fetches the same files with
``ADD --checksum``.
"""

import argparse
import hashlib
import sys
from collections.abc import Callable, Mapping, Sequence
from pathlib import Path
from typing import Final, TextIO

import httpx

from app.reading.tessdata import BEST_MODELS, DEFAULT_DIR, model_url

Fetch = Callable[[str], bytes]
"""Downloads one address: :func:`download`, or a fake in tests."""

TIMEOUT_SECONDS: Final = 120.0
"""How long one file's download may take (the larger is 15 MB)."""


def download(url: str) -> bytes:
    """The bytes at ``url``, redirects followed. Raises
    :class:`httpx.HTTPError` on any failure."""
    response = httpx.get(url, follow_redirects=True, timeout=TIMEOUT_SECONDS)
    response.raise_for_status()
    return response.content


def _sha256(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def ensure_models(
    dest: Path,
    *,
    models: Mapping[str, str] = BEST_MODELS,
    fetch: Fetch = download,
) -> list[tuple[bool, str]]:
    """Puts every file of ``models`` (name to sha256) in ``dest``, fetched
    from :func:`~app.reading.tessdata.model_url`. One ``(in place, line)``
    a file, in order."""
    results: list[tuple[bool, str]] = []
    for name, expected in models.items():
        target = dest / name
        if target.is_file() and _sha256(target.read_bytes()) == expected:
            results.append((True, f"ready: {name} is already in place"))
            continue
        try:
            data = fetch(model_url(name))
        except httpx.HTTPError as error:
            results.append((False, f"downloadFailed: {name}: {type(error).__name__}"))
            continue
        actual = _sha256(data)
        if actual != expected:
            results.append(
                (
                    False,
                    f"checksumMismatch: {name} was not written "
                    f"(expected sha256 {expected}, actual {actual})",
                )
            )
            continue
        dest.mkdir(parents=True, exist_ok=True)
        partial = dest / f".{name}.part"
        partial.write_bytes(data)
        partial.replace(target)
        results.append((True, f"ready: {name} downloaded and verified"))
    return results


def main(
    argv: Sequence[str] | None = None,
    *,
    fetch: Fetch = download,
    models: Mapping[str, str] = BEST_MODELS,
    stdout: TextIO | None = None,
) -> int:
    """Run the tool; returns the exit status, 0 only when every file is in
    place."""
    parser = argparse.ArgumentParser(
        description="Fetch the tessdata_best models the photo reader uses (#571)."
    )
    parser.add_argument(
        "--dest",
        type=Path,
        default=DEFAULT_DIR,
        help="the folder to fill (default: backend/tessdata_best, which the "
        "server reads when TESSDATA_DIR is empty)",
    )
    a = parser.parse_args(argv)
    out = stdout or sys.stdout
    results = ensure_models(a.dest, models=models, fetch=fetch)
    for _, line in results:
        print(line, file=out)
    if not all(ready for ready, _ in results):
        return 1
    if a.dest.resolve() != DEFAULT_DIR.resolve():
        print(f"set TESSDATA_DIR={a.dest.resolve()} to read with them", file=out)
    return 0


if __name__ == "__main__":
    sys.exit(main())
