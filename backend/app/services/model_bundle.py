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

The bundle is published as three files at the root of a private Hugging
Face model repository, one git tag per version (``keton-<version>``), so
``MODEL_BUNDLE_URL`` is ``https://huggingface.co/<account>/keton/resolve/
keton-<version>`` (the owner's decision on #520; no address is written in
the code). ``MODEL_BUNDLE_TOKEN``, when set, goes with a request as
``Authorization: Bearer <token>``, and only to the origin (scheme, host and
port) of ``MODEL_BUNDLE_URL``. Redirects are followed here, one hop at a
time, never by httpx: Hugging Face answers ``/resolve/`` for a large file
with a redirect to a storage host, and each hop's headers are built afresh
for that hop's URL, so the token never reaches another host whatever
httpx's own redirect rule is. Every hop must be https. A reason never names
a path, the URL or the token.
"""

import hashlib
import shutil
import tempfile
import uuid
from collections.abc import AsyncIterator
from contextlib import asynccontextmanager
from dataclasses import dataclass, field
from pathlib import Path
from typing import Final, Literal

import httpx
from pydantic import SecretStr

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

MAX_REDIRECTS: Final = 10
"""The most redirects one file may take before its download fails."""

_STREAM_CHUNK: Final = 1 << 20

DownloadCause = Literal["request", "accessDenied", "notFound"]
"""Why a download failed: ``accessDenied`` is a 401 or 403 and
``notFound`` a 404 from the origin of ``MODEL_BUNDLE_URL``; ``request`` is
everything else (no answer, a timeout, another status, a bad redirect, any
status from a storage host it redirected to)."""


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

    cause: DownloadCause = "request"
    """The kind of failure, so the tool can exit with a code of its own."""

    @property
    def status(self) -> Literal["downloadFailed"]:
        """``"downloadFailed"``."""
        return "downloadFailed"


@dataclass(frozen=True)
class BundleChecksumMismatch:
    """A file, or the card's name, version or precision, is not as pinned."""

    reason: str
    """Which file or field."""

    expected: str = field(default="", compare=False)
    """The sha256 the file had to have (the pin for the card, the card's
    record for the others), when a digest was compared; else empty. Not a
    secret: the tool prints it, so a failed image build names it (#540)."""

    actual: str = field(default="", compare=False)
    """The sha256 the downloaded bytes had, when they were hashed whole;
    else empty (a field mismatch, or a file cut short as too large)."""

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


def _origin(url: httpx.URL) -> tuple[str, str, int | None]:
    """Scheme, host and port: what a hop must share with ``MODEL_BUNDLE_URL``
    for the token to go with it."""
    return url.scheme, url.host, url.port


@dataclass(frozen=True)
class _Source:
    """Where the files come from: the base address and its token."""

    base: str
    """``MODEL_BUNDLE_URL`` without a trailing slash."""

    token: SecretStr
    """``MODEL_BUNDLE_TOKEN``, stripped; empty for none. A ``SecretStr``,
    so a repr of this object shows no token."""

    def url(self, name: str) -> httpx.URL:
        """The address of one member: ``<base>/<name>``."""
        return httpx.URL(f"{self.base}/{name}")

    def is_home(self, url: httpx.URL) -> bool:
        """True when ``url`` is on the origin of ``MODEL_BUNDLE_URL``."""
        return _origin(url) == _origin(httpx.URL(self.base))

    def headers_for(self, url: httpx.URL) -> dict[str, str]:
        """The headers of one hop: the token on the home origin only."""
        token = self.token.get_secret_value()
        if token and self.is_home(url):
            return {"Authorization": f"Bearer {token}"}
        return {}


def _token_problem(token: str) -> str | None:
    """Why ``token`` cannot go in a header, or ``None``. The reason quotes no
    character of it."""
    if any(not ("!" <= char <= "~") for char in token):
        return "MODEL_BUNDLE_TOKEN holds a space or a character a header cannot carry"
    return None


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
    * Otherwise a ``MODEL_BUNDLE_TOKEN`` that no header can carry is
      :class:`BundleNotConfigured`, before any request, and else the bundle
      is downloaded, verified and moved into place.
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
    token = settings.MODEL_BUNDLE_TOKEN.get_secret_value().strip()
    problem = _token_problem(token)
    if problem is not None:
        return BundleNotConfigured(problem)
    source = _Source(base=url.rstrip("/"), token=SecretStr(token))
    try:
        return await _download(target, pin, source, client)
    except Exception as error:  # noqa: BLE001 - the helper never raises
        return BundleDownloadFailed(f"unexpected {type(error).__name__}")


def _replaceable(target: Path) -> bool:
    """True when ``target`` is a folder holding only bundle member names
    (a stale or broken bundle), so replacing it loses nothing else."""
    if target.is_symlink() or not target.is_dir():
        return False
    return all(entry.name in BUNDLE_MEMBERS for entry in target.iterdir())


async def _download(
    target: Path, pin: BundlePin, source: _Source, client: httpx.AsyncClient
) -> BundleResult:
    try:
        target.parent.mkdir(parents=True, exist_ok=True)
        staging = Path(tempfile.mkdtemp(prefix=".keton-download-", dir=target.parent))
    except OSError as error:
        return BundleDownloadFailed(
            f"no temporary folder beside MODEL_BUNDLE_PATH: {type(error).__name__}"
        )
    try:
        card_bytes = await _fetch_card(client, source)
        card = check_card(card_bytes, pin)
        if isinstance(card, BundleRejection):
            actual = hashlib.sha256(card_bytes).hexdigest()
            if card.kind == "mismatch" and actual != pin.card_sha256:
                return BundleChecksumMismatch(
                    card.reason, expected=pin.card_sha256, actual=actual
                )
            return _from_rejection(card)
        (staging / CARD_FILE).write_bytes(card_bytes)
        await _fetch_member(
            client,
            source,
            staging / "tokenizer.json",
            card.tokenizer_sha256,
            None,
        )
        await _fetch_member(
            client,
            source,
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


def _refused(name: str, code: int, source: _Source) -> BundleDownloadFailed:
    """A 401 or 403 from the origin of ``MODEL_BUNDLE_URL``."""
    if source.token.get_secret_value():
        why = (
            "MODEL_BUNDLE_TOKEN was refused: it is wrong, expired or has no "
            "read access to the repository"
        )
    else:
        why = "the repository is private and MODEL_BUNDLE_TOKEN is not set"
    return BundleDownloadFailed(
        f"{name}: the host answered {code}: {why}", cause="accessDenied"
    )


def _not_found(name: str, source: _Source) -> BundleDownloadFailed:
    """A 404 from the origin of ``MODEL_BUNDLE_URL``."""
    why = "no such repository, tag or file at MODEL_BUNDLE_URL"
    if source.token.get_secret_value():
        why += ", or MODEL_BUNDLE_TOKEN has no access to the repository"
    else:
        why += (
            "; a private repository answers 404 to a caller with no token, "
            "so MODEL_BUNDLE_TOKEN may be missing"
        )
    return BundleDownloadFailed(
        f"{name}: the host answered 404: {why}", cause="notFound"
    )


def _check_reply(name: str, response: httpx.Response, source: _Source) -> None:
    """Raise :class:`_Failed` unless ``response`` is a 2xx.

    Only the origin of ``MODEL_BUNDLE_URL`` speaks for the repository: a
    401, 403 or 404 from a storage host it redirected to is a plain failed
    request, not a word about the token.
    """
    if response.is_success:
        return
    code = response.status_code
    if not source.is_home(response.url):
        raise _Failed(
            BundleDownloadFailed(
                f"{name}: the storage host it was redirected to answered {code}"
            )
        )
    if code in (401, 403):
        raise _Failed(_refused(name, code, source))
    if code == 404:
        raise _Failed(_not_found(name, source))
    raise _Failed(BundleDownloadFailed(f"{name}: the host answered {code}"))


@asynccontextmanager
async def _get(
    client: httpx.AsyncClient, source: _Source, name: str
) -> AsyncIterator[httpx.Response]:
    """The streamed reply for one member, its redirects followed here.

    httpx is never asked to follow a redirect (``follow_redirects=False``)
    nor to add the client's own auth (``auth=None``): each hop is a request
    of its own whose headers :meth:`_Source.headers_for` builds for that
    hop's URL, so ``Authorization`` goes to the origin of
    ``MODEL_BUNDLE_URL`` and to no other host. A hop that is not https is
    refused before it is requested; more than :data:`MAX_REDIRECTS` fails.
    """
    url = source.url(name)
    for _ in range(MAX_REDIRECTS + 1):
        request = client.build_request(
            "GET", url, headers=source.headers_for(url), timeout=DOWNLOAD_TIMEOUT
        )
        if not source.is_home(url):
            # A client's own default headers never follow us off home.
            request.headers.pop("Authorization", None)
        response = await client.send(
            request, stream=True, follow_redirects=False, auth=None
        )
        if not response.has_redirect_location:
            try:
                yield response
            finally:
                await response.aclose()
            return
        await response.aclose()
        url = url.join(response.headers["Location"])
        if url.scheme != "https":
            raise _Failed(BundleDownloadFailed(f"{name}: redirected away from https"))
    raise _Failed(BundleDownloadFailed(f"{name}: too many redirects"))


async def _fetch_card(client: httpx.AsyncClient, source: _Source) -> bytes:
    """The card's bytes, at most :data:`CARD_LIMIT_BYTES`."""
    data = bytearray()
    try:
        async with _get(client, source, CARD_FILE) as response:
            _check_reply(CARD_FILE, response, source)
            async for chunk in response.aiter_bytes(_STREAM_CHUNK):
                data += chunk
                if len(data) > CARD_LIMIT_BYTES:
                    raise _Failed(BundleMalformed(f"{CARD_FILE} is too large"))
    except httpx.HTTPError as error:
        raise _request_failure(CARD_FILE, error) from error
    return bytes(data)


async def _fetch_member(
    client: httpx.AsyncClient,
    source: _Source,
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
        async with _get(client, source, name) as response:
            _check_reply(name, response, source)
            with destination.open("wb") as handle:
                async for chunk in response.aiter_bytes(_STREAM_CHUNK):
                    written += len(chunk)
                    if size is not None and written > size:
                        raise _Failed(
                            BundleChecksumMismatch(
                                f"{name} is larger than its card records",
                                expected=sha256,
                            )
                        )
                    digest.update(chunk)
                    handle.write(chunk)
    except httpx.HTTPError as error:
        raise _request_failure(name, error) from error
    if digest.hexdigest() != sha256:
        raise _Failed(
            BundleChecksumMismatch(
                f"{name} does not match the checksum in its card",
                expected=sha256,
                actual=digest.hexdigest(),
            )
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
