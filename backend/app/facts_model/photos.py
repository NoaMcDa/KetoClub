"""Asking a model to copy the dishes off menu photographs, and reading its
copy (#836, #850, D107).

``tools/photo_bakeoff.py`` and the server (:mod:`app.services.photo_copy`)
share this file and ``photo_prompt.md`` beside it, so the server sends the
instructions that were measured, byte for byte. The server sends a photograph
only while ``FACTS_ENGINE`` says so. It is off.

Image parts follow https://ai.google.dev/gemini-api/docs/image-understanding
(``inlineData``) and
https://platform.claude.com/docs/en/build-with-claude/vision (a base64
``image`` block; read again on 2026-12-24). That page allows JPEG, PNG, GIF and
WebP of at most 8,000 pixels a side and 10 MB in base64, and says that the
model is told nothing of a picture's metadata: one that is only marked as
turned is read lying on its side. Pure: no network.
"""

import base64
from collections.abc import Sequence
from dataclasses import dataclass
from pathlib import Path
from typing import Any, Final

from app.facts_model.cost import ceiling_usd
from app.facts_model.parse import load_json
from app.facts_model.prices import ModelEntry
from app.facts_model.providers import ANTHROPIC_VERSION

PHOTO_PROMPT_PATH: Final = Path(__file__).with_name("photo_prompt.md")
"""The instructions, sent as they are. A changed word is a new thing to
measure."""

PATCH_PIXELS: Final = 28
"""A picture costs one token for each square of this many pixels, a part of one
counted whole (the vision page, "Calculate image costs")."""

MAX_IMAGE_TOKENS: Final = 4_784
"""The most tokens one picture can cost: a larger one is made smaller by the
provider first (the same page, for the models that read high resolution). It
is a safe maximum for Gemini 3.1 Flash-Lite too, whose own counter gave 1,064
to 1,088 for blank pictures from 600x800 to 4000x3000 (2026-12-25)."""

MAX_IMAGE_SIDE: Final = 2_576
"""The longest side, in pixels, Claude's models look at. Google names none that
could be read, so its pictures are kept within the same."""


def photo_prompt() -> str:
    """The measured instructions."""
    return PHOTO_PROMPT_PATH.read_text(encoding="utf-8")


def image_tokens(width: int, height: int) -> int:
    """The tokens of a picture that is not made smaller first."""
    return -(-width // PATCH_PIXELS) * -(-height // PATCH_PIXELS)


def images_body(
    entry: ModelEntry,
    system: str,
    images: Sequence[tuple[str, bytes]],
    max_output_tokens: int,
) -> dict[str, Any]:
    """The JSON body that asks ``entry`` to copy ``images`` (each a media type
    and its bytes). Raises ``ValueError`` for a provider with no image form
    here."""
    encoded = [(kind, base64.b64encode(data).decode("ascii")) for kind, data in images]
    ask = f"Copy the dishes from these {len(encoded)} photographs."
    if entry.provider in ("gemini", "google-cloud"):
        config: dict[str, Any] = {
            "maxOutputTokens": max_output_tokens,
            "responseMimeType": "application/json",
        }
        if entry.effort is not None:
            config["thinkingConfig"] = {"thinkingLevel": entry.effort}
        parts: list[dict[str, Any]] = [
            {"inlineData": {"mimeType": kind, "data": data}} for kind, data in encoded
        ]
        return {
            "systemInstruction": {"parts": [{"text": system}]},
            "contents": [{"role": "user", "parts": [*parts, {"text": ask}]}],
            "generationConfig": config,
        }
    if entry.provider in ("anthropic", "google-cloud-anthropic"):
        blocks: list[dict[str, Any]] = [
            {
                "type": "image",
                "source": {"type": "base64", "media_type": kind, "data": data},
            }
            for kind, data in encoded
        ]
        # Through Google Cloud the address names the model, and the version is
        # in the body (as in app.facts_model.providers).
        first: dict[str, Any] = (
            {"model": entry.model}
            if entry.provider == "anthropic"
            else {"anthropic_version": ANTHROPIC_VERSION}
        )
        body: dict[str, Any] = {
            **first,
            "max_tokens": max_output_tokens,
            "system": system,
            "messages": [
                {"role": "user", "content": [*blocks, {"type": "text", "text": ask}]}
            ],
        }
        if entry.effort is not None:
            body["output_config"] = {"effort": entry.effort}
        return body
    raise ValueError(f"{entry.name}: photographs are not built for {entry.provider}")


def photos_ceiling_usd(
    entry: ModelEntry, system: str, count: int, max_output_tokens: int
) -> float:
    """The most a request with ``count`` photographs can cost: each one at
    :data:`MAX_IMAGE_TOKENS`, whatever its size, a token for every byte of the
    rest, and the whole output cap."""
    body = images_body(entry, system, [("image/jpeg", b"")] * count, max_output_tokens)
    return ceiling_usd(
        entry, body, max_output_tokens, image_tokens=count * MAX_IMAGE_TOKENS
    )


# --- the reply ------------------------------------------------------------------

MAX_DISHES: Final = 300
"""The most dishes one photograph's copy may hold; a longer one is no menu's."""

MAX_NAME_CHARS: Final = 200
MAX_TEXT_CHARS: Final = 1_000
MAX_OPTIONS: Final = 40
"""The longest name, heading or option, the longest description, and the most
options of one dish."""

MAX_THROWN_SHARE: Final = 0.25
"""With more of its entries than this thrown away, a copy is not used at
all."""


@dataclass(frozen=True, slots=True)
class CopiedDish:
    """One dish as the model copied it: a scan's dish has no price (D106), so
    the copied one is not kept. ``unclear`` is the model's own doubt, and true
    when it did not say."""

    category: str
    name: str
    description: str
    options: tuple[str, ...]
    unclear: bool = False


@dataclass(frozen=True, slots=True)
class PhotoCopy:
    """What a model copied off one photograph."""

    dishes: tuple[CopiedDish, ...]

    complete: bool
    """Whether nothing says that a dish is missing: no entry was thrown away,
    and the model named none as ``missed``."""


def read_photo_copy(text: str | None) -> PhotoCopy | None:
    """The copy in a reply about **one** photograph; ``None`` when the reply is
    not the JSON object that was asked for, or holds too few usable dishes
    (:data:`MAX_THROWN_SHARE`). Never raises. An entry that breaks the asked
    shape, or names another page than the only one there is, is thrown away, and
    the copy is then not complete."""
    value, parsed, _ = load_json(text or "")
    rows = value.get("dishes") if parsed and isinstance(value, dict) else None
    if not isinstance(value, dict) or not isinstance(rows, list):
        return None
    if len(rows) > MAX_DISHES:
        return None
    dishes = [_copied(row) for row in rows]
    kept = tuple(dish for dish in dishes if dish is not None)
    if not kept or len(rows) - len(kept) > MAX_THROWN_SHARE * len(rows):
        return None
    missed = value.get("missed")
    return PhotoCopy(
        dishes=kept,
        complete=len(kept) == len(rows) and type(missed) is int and missed == 0,
    )


def _copied(row: object) -> CopiedDish | None:
    if not isinstance(row, dict):
        return None
    page = row.get("page")
    if type(page) is not int or page != 1:
        return None
    category = _text(row.get("category"), MAX_NAME_CHARS)
    name = _text(row.get("name"), MAX_NAME_CHARS)
    description = _text(row.get("description"), MAX_TEXT_CHARS)
    printed = row.get("options") or []
    if not name or category is None or description is None:
        return None
    if not isinstance(printed, list) or len(printed) > MAX_OPTIONS:
        return None
    options: list[str] = []
    for each in printed:
        option = _text(each, MAX_NAME_CHARS)
        if option is None:
            return None
        if option:
            options.append(option)
    unclear = row.get("unclear") is not False
    return CopiedDish(category, name, description, tuple(options), unclear)


def _text(value: object, most: int) -> str | None:
    """``value`` on one line; ``""`` for null or nothing, ``None`` when it is no
    text or is too long."""
    if value is None:
        return ""
    if not isinstance(value, str):
        return None
    line = " ".join("".join(c if c.isprintable() else " " for c in value).split())
    return line if len(line) <= most else None
