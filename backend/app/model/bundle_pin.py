"""Checking a Keton bundle against its pin before it is loaded (#520).

A bundle is pinned by two settings: ``MODEL_BUNDLE_VERSION`` (the card's
``version``, e.g. ``"0.4"``) and ``MODEL_BUNDLE_SHA256``, the sha256 of the
bundle's ``model_card.json``. The card itself records the sha256 of the
other two members (``onnx.sha256`` and ``tokenizer.sha256``, written by
#515's export), so one pinned digest covers all three files as a chain:

* the card's bytes must hash to the pin, so a card that was edited, even to
  record the digest of a different graph, is refused before it is read;
* the card, now trusted, must be named ``keton``, carry the pinned
  ``version`` and precision ``fp32``;
* ``model.onnx`` and ``tokenizer.json`` must hash to the digests that card
  records (and match its ``onnx.bytes`` first, when the card has it, so a
  file of the wrong size is refused without hashing 563 MB).

A tampered graph therefore needs a tampered card to vouch for it, and a
tampered card no longer matches the pin. The folder must hold exactly the
three members as plain files: nothing extra, no folder, no link.

:func:`verify_bundle` never raises and its reasons never name a path, so a
reason can go into the one log line the server writes. Hashing reads files
in 1 MiB chunks; the caller runs it off the event loop. Pure of web, HTTP
and database code (``tests/test_model_purity.py``).
"""

import hashlib
import json
import re
from dataclasses import dataclass
from pathlib import Path
from typing import Any, Final, Literal

BUNDLE_MEMBERS: Final[tuple[str, ...]] = (
    "model.onnx",
    "tokenizer.json",
    "model_card.json",
)
"""The three members of a bundle, and the only names a folder may hold."""

CARD_FILE: Final = "model_card.json"
"""The member whose own sha256 is pinned."""

PINNED_NAME: Final = "keton"
"""The card ``name`` every bundle must carry."""

PINNED_PRECISION: Final = "fp32"
"""The card ``precision`` every bundle must carry: only fp32 is served."""

CHUNK_BYTES: Final = 1 << 20
"""How much of a file is read per hash update."""

_DIGEST = re.compile(r"[0-9a-f]{64}")

RejectionKind = Literal["mismatch", "malformed"]
"""``mismatch``: a checksum, name, version or precision differs from the
pin. ``malformed``: the folder or the card is not a bundle at all."""


@dataclass(frozen=True)
class BundlePin:
    """What a bundle must be: the card's sha256 and its version."""

    card_sha256: str
    """The sha256 of ``model_card.json``, lower-case hex."""

    version: str
    """The card's ``version``; the bundle is ``keton-<version>``."""


@dataclass(frozen=True)
class BundleRejection:
    """Why a bundle does not match its pin. The reason names no path."""

    kind: RejectionKind
    """A mismatch with the pin, or a malformed bundle."""

    reason: str
    """One line for the log."""


@dataclass(frozen=True)
class PinnedCard:
    """A card whose bytes matched the pin, and the digests it records."""

    onnx_sha256: str
    """The recorded sha256 of ``model.onnx``."""

    tokenizer_sha256: str
    """The recorded sha256 of ``tokenizer.json``."""

    onnx_bytes: int | None
    """The recorded size of ``model.onnx``, when the card has one."""


def bundle_pin(card_sha256: str, version: str) -> BundlePin | None:
    """The pin the two settings describe, or ``None`` when both are empty.

    Surrounding spaces are dropped and the digest is lower-cased. A pin with
    only one of the two set is still returned, so that :func:`verify_bundle`
    refuses it with a reason instead of the bundle loading unchecked.
    """
    digest = card_sha256.strip().lower()
    wanted = version.strip()
    if not digest and not wanted:
        return None
    return BundlePin(card_sha256=digest, version=wanted)


def sha256_file(path: Path) -> str:
    """The sha256 of the file at ``path``, read in chunks."""
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        while chunk := handle.read(CHUNK_BYTES):
            digest.update(chunk)
    return digest.hexdigest()


def pin_problem(pin: BundlePin) -> str | None:
    """Why ``pin`` cannot pin anything, or ``None`` when it can."""
    if not pin.card_sha256:
        return "MODEL_BUNDLE_VERSION is set but MODEL_BUNDLE_SHA256 is not"
    if not pin.version:
        return "MODEL_BUNDLE_SHA256 is set but MODEL_BUNDLE_VERSION is not"
    if not _DIGEST.fullmatch(pin.card_sha256):
        return "MODEL_BUNDLE_SHA256 is not a sha256 (64 hex digits)"
    return None


def check_card(card_bytes: bytes, pin: BundlePin) -> PinnedCard | BundleRejection:
    """The card's bytes against the pin, then its name, version, precision
    and the digests it records. Never raises."""
    problem = pin_problem(pin)
    if problem is not None:
        return BundleRejection("malformed", problem)
    if hashlib.sha256(card_bytes).hexdigest() != pin.card_sha256:
        return BundleRejection(
            "mismatch", f"{CARD_FILE} does not match MODEL_BUNDLE_SHA256"
        )
    try:
        card = json.loads(card_bytes.decode("utf-8"))
    except (UnicodeDecodeError, json.JSONDecodeError):
        return BundleRejection("malformed", f"{CARD_FILE} is not JSON")
    if not isinstance(card, dict):
        return BundleRejection("malformed", f"{CARD_FILE} is not a JSON object")
    for key, wanted in (
        ("name", PINNED_NAME),
        ("version", pin.version),
        ("precision", PINNED_PRECISION),
    ):
        if card.get(key) != wanted:
            return BundleRejection(
                "mismatch",
                f"the card's {key} is {card.get(key)!r}, the pin wants {wanted!r}",
            )
    onnx = _recorded(card, "onnx", "model.onnx")
    if isinstance(onnx, BundleRejection):
        return onnx
    tokenizer = _recorded(card, "tokenizer", "tokenizer.json")
    if isinstance(tokenizer, BundleRejection):
        return tokenizer
    size = card["onnx"].get("bytes")
    if size is not None and (
        isinstance(size, bool) or not isinstance(size, int) or size < 0
    ):
        return BundleRejection("malformed", "the card's onnx.bytes is not a size")
    return PinnedCard(onnx_sha256=onnx, tokenizer_sha256=tokenizer, onnx_bytes=size)


def _recorded(card: dict[str, Any], key: str, file: str) -> str | BundleRejection:
    entry = card.get(key)
    if not isinstance(entry, dict):
        return BundleRejection("malformed", f"the card has no {key} entry")
    if entry.get("file") != file:
        return BundleRejection(
            "malformed", f"the card's {key}.file is {entry.get('file')!r}, not {file!r}"
        )
    digest = entry.get("sha256")
    if not isinstance(digest, str) or not _DIGEST.fullmatch(digest):
        return BundleRejection(
            "malformed", f"the card's {key}.sha256 is not a sha256 (64 hex digits)"
        )
    return digest


def member_problem(folder: Path) -> str | None:
    """Why ``folder`` is not exactly the three members as plain files, or
    ``None``. The reason names members, never the folder."""
    if not folder.is_dir():
        return "MODEL_BUNDLE_PATH is not a folder"
    names = sorted(entry.name for entry in folder.iterdir())
    extra = [name for name in names if name not in BUNDLE_MEMBERS]
    if extra:
        return f"the bundle holds files that are not members: {extra}"
    missing = [name for name in BUNDLE_MEMBERS if name not in names]
    if missing:
        return f"the bundle lacks {missing}"
    for name in BUNDLE_MEMBERS:
        member = folder / name
        if member.is_symlink() or not member.is_file():
            return f"{name} is not a plain file"
    return None


def verify_bundle(folder: str | Path, pin: BundlePin) -> BundleRejection | None:
    """``None`` when the bundle in ``folder`` matches ``pin``, else why not.

    Reads the card, then hashes ``tokenizer.json`` and ``model.onnx``; the
    graph is hashed last, and only once everything cheaper has passed.
    Never raises; the reason names no path.
    """
    path = Path(folder)
    try:
        problem = member_problem(path)
        if problem is not None:
            return BundleRejection("malformed", problem)
        card = check_card((path / CARD_FILE).read_bytes(), pin)
        if isinstance(card, BundleRejection):
            return card
        graph = path / "model.onnx"
        if card.onnx_bytes is not None and graph.stat().st_size != card.onnx_bytes:
            return BundleRejection(
                "mismatch", "model.onnx is not the size its card records"
            )
        if sha256_file(path / "tokenizer.json") != card.tokenizer_sha256:
            return BundleRejection(
                "mismatch", "tokenizer.json does not match the checksum in its card"
            )
        if sha256_file(graph) != card.onnx_sha256:
            return BundleRejection(
                "mismatch", "model.onnx does not match the checksum in its card"
            )
    except OSError as error:
        return BundleRejection(
            "malformed", f"the bundle could not be read: {type(error).__name__}"
        )
    return None
