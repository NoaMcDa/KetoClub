"""The request that asks a model to copy menu photographs (#836, #850).

Used by ``tools/photo_bakeoff.py`` only. The server never sends a photograph
to a model provider.

Image parts follow https://ai.google.dev/gemini-api/docs/image-understanding
(``inlineData``) and
https://platform.claude.com/docs/en/build-with-claude/vision (a base64
``image`` block). Pure: no I/O.
"""

import base64
from collections.abc import Sequence
from typing import Any

from app.facts_model.prices import ModelEntry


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
    if entry.provider == "gemini":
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
    if entry.provider == "anthropic":
        blocks: list[dict[str, Any]] = [
            {
                "type": "image",
                "source": {"type": "base64", "media_type": kind, "data": data},
            }
            for kind, data in encoded
        ]
        body: dict[str, Any] = {
            "model": entry.model,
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
