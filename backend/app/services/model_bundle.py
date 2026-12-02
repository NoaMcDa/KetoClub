"""Making sure the pinned Keton bundle is on disk (#520).

:func:`ensure_bundle` puts the bundle that ``MODEL_BUNDLE_VERSION`` and
``MODEL_BUNDLE_SHA256`` pin (see :mod:`app.model.bundle_pin`) at
``MODEL_BUNDLE_PATH``, downloading it from ``MODEL_BUNDLE_URL`` when the
folder does not already hold it. It returns one of five results and never
raises. ``tools/fetch_model_bundle.py`` runs it from the command line; the
server never does: it only verifies what is on disk, at startup.

The three files are fetched one by one as ``<MODEL_BUNDLE_URL>/<file>``,
the card first: its bytes must match the pin before anything else is
requested, and then each other file is hashed while it streams and compared
with the digest the pinned card records. Everything lands in a temporary
folder beside the target and moves into place only when all three match; a
mismatch or a failed download deletes the temporary folder and leaves the
target as it was. A target folder holding anything but bundle members is
never replaced.

Where the bundle is published, under which licence and whether as one
archive are open points of #520: no address is written anywhere in the code.
A reason never names a path or the URL.
"""

import hashlib
import shutil
import tempfile
import uuid
from dataclasses import dataclass
from pathlib import Path
from typing import Final, Literal

import httpx

from app.config import Settings
from app.model.bundle_pin import (
    BUNDLE_MEMBERS,
    CARD_FILE,
    BundlePin,
    BundleRejection,
    bundle_pin,
    check_card,
    member_problem,
    pin_problem,
    verify_bundle,
)

DOWNLOAD_TIMEOUT: Final = httpx.Timeout(30.0)
"""Connect, read, write and pool bound per request; a read is one chunk."""

CARD_LIMIT_BYTES: Final = 1 << 20
"""The most a card may weigh; a bigger reply is not a card."""

_STREAM_CHUNK: Final = 1 << 20


@dataclass(frozen=True)
class BundleReady:
    """The pinned bundle is at ``MODEL_BUNDLE_PATH``."""

    downloaded: bool
    """True when this call fetched it; False when it was already there."""

    @property
    def status(self) -> Literal["ready"]:
        """``"ready"``."""
        return "ready"


@dataclass(frozen=True)
class BundleNotConfigured:
    """The settings do not describe a bundle to fetch; nothing was sent."""

    reason: str
    """Which setting is missing or refused."""

    @property
    def status(self) -> Literal["notConfigured"]:
        """``"notConfigured"``."""
        return "notConfigured"


@dataclass(frozen=True)
class BundleDownloadFailed:
    """A request failed: no answer, a timeout or a non-2xx status."""

    reason: str
    """Which file and why."""

    @property
    def status(self) -> Literal["downloadFailed"]:
        """``"downloadFailed"``."""
        return "downloadFailed"


@dataclass(frozen=True)
class BundleChecksumMismatch:
    """A file, or the card's name, version or precision, is not as pinned."""

    reason: str
    """Which file or field."""

    @property
    def status(self) -> Literal["checksumMismatch"]:
        """``"checksumMismatch"``."""
        return "checksumMismatch"


@dataclass(frozen=True)
class BundleMalformed:
    """Not a bundle: a member missing or unexpected, or an unusable card."""

    reason: str
    """What is wrong."""

    @property
    def status(self) -> Literal["malformedBundle"]:
        """``"malformedBundle"``."""
        return "malformedBundle"


BundleResult = (
    BundleReady
    | BundleNotConfigured
    | BundleDownloadFailed
    | BundleChecksumMismatch
    | BundleMalformed
)
"""What :func:`ensure_bundle` returns."""


class _Failed(Exception):
    """Internal: stop the download with this result."""

    def __init__(self, result: BundleResult) -> None:
        super().__init__(result)
        self.result = result


def _from_rejection(rejection: BundleRejection) -> BundleResult:
    if rejection.kind == "mismatch":
        return BundleChecksumMismatch(rejection.reason)
    return BundleMalformed(rejection.reason)


def _configuration(settings: Settings) -> tuple[Path, BundlePin, str] | BundleResult:
    """The target, the pin and the URL, or why the settings fall short."""
    path = settings.MODEL_BUNDLE_PATH.strip()
    url = settings.MODEL_BUNDLE_URL.strip()
    pin = bundle_pin(settings.MODEL_BUNDLE_SHA256, settings.MODEL_BUNDLE_VERSION)
    if not path and not url and pin is None:
        return BundleNotConfigured("no bundle is configured")
    if pin is None:
        return BundleNotConfigured(
            "MODEL_BUNDLE_SHA256 and MODEL_BUNDLE_VERSION are not set"
        )
    problem = pin_problem(pin)
    if problem is not None:
        return BundleNotConfigured(problem)
    if not path:
        return BundleNotConfigured("MODEL_BUNDLE_PATH is not set")
    if url and httpx.URL(url).scheme != "https":
        return BundleNotConfigured("MODEL_BUNDLE_URL must be an https address")
    return Path(path), pin, url


async def ensure_bundle(settings: Settings, client: httpx.AsyncClient) -> BundleResult:
    """Make sure the pinned bundle is at ``MODEL_BUNDLE_PATH``. Never raises.

    * No setting at all, no pin, a half pin, no path or a URL that is not
      ``https``: :class:`BundleNotConfigured`, before any request.
    * The folder already holds the pinned bundle: :class:`BundleReady`
      with ``downloaded=False``, and no request.
    * Otherwise, with no URL: the reason the folder fails its pin.
    * Otherwise the bundle is downloaded, verified and moved into place.
    """
    configuration = _configuration(settings)
    if not isinstance(configuration, tuple):
        return configuration
    target, pin, url = configuration
    present = target.exists() or target.is_symlink()
    rejection = verify_bundle(target, pin) if present else None
    if present and rejection is None:
        return BundleReady(downloaded=False)
    if not url:
        if rejection is None:
            return BundleNotConfigured(
                "no bundle at MODEL_BUNDLE_PATH and MODEL_BUNDLE_URL is not set"
            )
        return _from_rejection(rejection)
    if present and not _replaceable(target):
        return BundleMalformed(
            "MODEL_BUNDLE_PATH holds files that are not bundle members; "
            "it is not replaced"
        )
    try:
        return await _download(target, pin, url, client)
    except Exception as error:  # noqa: BLE001 - the helper never raises
        return BundleDownloadFailed(f"unexpected {type(error).__name__}")


def _replaceable(target: Path) -> bool:
    """True when ``target`` is a folder holding only bundle member names
    (a stale or broken bundle), so replacing it loses nothing else."""
    if target.is_symlink() or not target.is_dir():
        return False
    return all(entry.name in BUNDLE_MEMBERS for entry in target.iterdir())


async def _download(
    target: Path, pin: BundlePin, url: str, client: httpx.AsyncClient
) -> BundleResult:
    try:
        target.parent.mkdir(parents=True, exist_ok=True)
        staging = Path(tempfile.mkdtemp(prefix=".keton-download-", dir=target.parent))
    except OSError as error:
        return BundleDownloadFailed(
            f"no temporary folder beside MODEL_BUNDLE_PATH: {type(error).__name__}"
        )
    try:
        base = url.rstrip("/")
        card_bytes = await _fetch_card(client, f"{base}/{CARD_FILE}")
        card = check_card(card_bytes, pin)
        if isinstance(card, BundleRejection):
            return _from_rejection(card)
        (staging / CARD_FILE).write_bytes(card_bytes)
        await _fetch_member(
            client,
            f"{base}/tokenizer.json",
            staging / "tokenizer.json",
            card.tokenizer_sha256,
            None,
        )
        await _fetch_member(
            client,
            f"{base}/model.onnx",
            staging / "model.onnx",
            card.onnx_sha256,
            card.onnx_bytes,
        )
        problem = member_problem(staging)
        if problem is not None:  # pragma: no cover - the staging folder is ours
            return BundleMalformed(problem)
        _move_into_place(staging, target)
        return BundleReady(downloaded=True)
    except _Failed as failed:
        return failed.result
    except OSError as error:
        return BundleDownloadFailed(
            f"could not write the bundle: {type(error).__name__}"
        )
    finally:
        shutil.rmtree(staging, ignore_errors=True)


def _request_failure(name: str, error: httpx.HTTPError) -> _Failed:
    if isinstance(error, httpx.TimeoutException):
        return _Failed(BundleDownloadFailed(f"{name}: the request timed out"))
    return _Failed(BundleDownloadFailed(f"{name}: {type(error).__name__}"))


def _check_reply(name: str, response: httpx.Response) -> None:
    if not response.is_success:
        raise _Failed(
            BundleDownloadFailed(f"{name}: the host answered {response.status_code}")
        )
    if response.url.scheme != "https":
        raise _Failed(BundleDownloadFailed(f"{name}: redirected away from https"))


async def _fetch_card(client: httpx.AsyncClient, url: str) -> bytes:
    """The card's bytes, at most :data:`CARD_LIMIT_BYTES`."""
    data = bytearray()
    try:
        async with client.stream(
            "GET", url, timeout=DOWNLOAD_TIMEOUT, follow_redirects=True
        ) as response:
            _check_reply(CARD_FILE, response)
            async for chunk in response.aiter_bytes(_STREAM_CHUNK):
                data += chunk
                if len(data) > CARD_LIMIT_BYTES:
                    raise _Failed(BundleMalformed(f"{CARD_FILE} is too large"))
    except httpx.HTTPError as error:
        raise _request_failure(CARD_FILE, error) from error
    return bytes(data)


async def _fetch_member(
    client: httpx.AsyncClient,
    url: str,
    destination: Path,
    sha256: str,
    size: int | None,
) -> None:
    """Stream one member to ``destination``, hashing as it is written.

    Stops as soon as the file outgrows the ``size`` the card records.
    """
    name = destination.name
    digest = hashlib.sha256()
    written = 0
    try:
        async with client.stream(
            "GET", url, timeout=DOWNLOAD_TIMEOUT, follow_redirects=True
        ) as response:
            _check_reply(name, response)
            with destination.open("wb") as handle:
                async for chunk in response.aiter_bytes(_STREAM_CHUNK):
                    written += len(chunk)
                    if size is not None and written > size:
                        raise _Failed(
                            BundleChecksumMismatch(
                                f"{name} is larger than its card records"
                            )
                        )
                    digest.update(chunk)
                    handle.write(chunk)
    except httpx.HTTPError as error:
        raise _request_failure(name, error) from error
    if digest.hexdigest() != sha256:
        raise _Failed(
            BundleChecksumMismatch(f"{name} does not match the checksum in its card")
        )


def _move_into_place(staging: Path, target: Path) -> None:
    """Swap ``staging`` in as ``target``; an old folder is kept aside until
    the swap succeeds and put back if it does not."""
    if not target.exists():
        staging.rename(target)
        return
    aside = target.with_name(f".{target.name}.old-{uuid.uuid4().hex[:8]}")
    target.rename(aside)
    try:
        staging.rename(target)
    except OSError:
        aside.rename(target)
        raise
    shutil.rmtree(aside, ignore_errors=True)
