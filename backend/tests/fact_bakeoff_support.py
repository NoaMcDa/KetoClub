"""Stand-ins for the fact bake-off's tests: invented dishes, fact records
and the three providers' reply shapes. Nothing here is a real menu, a real
answer or a real key."""

import json
from pathlib import Path
from typing import Any

from app.facts_bakeoff.prices import ModelEntry, load_prices
from app.facts_bakeoff.schema import group_names, load_schema

SCHEMA = load_schema()
GROUPS = group_names(SCHEMA)

ANTHROPIC_URL = "https://api.anthropic.com/v1/messages"
OPENAI_URL = "https://api.openai.com/v1/chat/completions"
DEEPSEEK_URL = "https://api.deepseek.com/chat/completions"
CLOUDFLARE_URL = (
    "https://api.cloudflare.com/client/v4/accounts/acct-for-tests/ai/v1"
    "/chat/completions"
)


def gemini_url(model: str) -> str:
    """Google's ``generateContent`` address for ``model``."""
    return (
        "https://generativelanguage.googleapis.com/v1beta/models/"
        f"{model}:generateContent"
    )


ENV = {
    "ANTHROPIC_API_KEY": "not-a-real-key-anthropic",
    "OPENAI_API_KEY": "not-a-real-key-openai",
    "GEMINI_API_KEY": "not-a-real-key-google",
    "DEEPSEEK_API_KEY": "not-a-real-key-deepseek",
    "CLOUDFLARE_API_TOKEN": "not-a-real-token-cloudflare",
    "CLOUDFLARE_ACCOUNT_ID": "acct-for-tests",
}
"""A stand-in environment: every key the seeded table names."""

SECRETS = tuple(value for name, value in ENV.items() if name != "CLOUDFLARE_ACCOUNT_ID")


def entry(name: str) -> ModelEntry:
    """The seeded price table's entry ``name``."""
    return load_prices()[name]


def facts(**changes: Any) -> dict[str, Any]:
    """A valid fact record: every group ``none`` unless ``changes`` names a
    group (its role) or another key of the record (its value)."""
    record: dict[str, Any] = {
        "item_type": "dish",
        "groups": dict.fromkeys(GROUPS, "none"),
        "protein_level": "low",
        "carb_load": "trace",
        "carb_facts": [],
        "carb_flags": [],
    }
    for key, value in changes.items():
        if key in GROUPS:
            record["groups"][key] = value
        else:
            record[key] = value
    return record


def dish_row(dish_id: str, menu_id: str, name: str = "Steak") -> dict[str, Any]:
    """One line of a dishes file."""
    return {
        "id": dish_id,
        "menu_id": menu_id,
        "category": "Mains",
        "name": name,
        "description": "",
        "options": [],
    }


def write_jsonl(path: Path, rows: list[dict[str, Any]]) -> Path:
    """``rows`` as a JSONL file at ``path``."""
    text = "\n".join(json.dumps(row, ensure_ascii=False) for row in rows) + "\n"
    path.write_text(text, encoding="utf-8")
    return path


def answer_text(records: dict[str, Any]) -> str:
    """The reply a model should give: ``records`` by request id."""
    return json.dumps(
        {"dishes": [{"id": i, "facts": f} for i, f in records.items()]},
        ensure_ascii=False,
    )


def anthropic_reply(
    text: str, tokens_in: int = 1000, tokens_out: int = 200, stop: str = "end_turn"
) -> dict[str, Any]:
    """A Messages API reply that opens with a thinking block."""
    return {
        "id": "msg_test",
        "type": "message",
        "role": "assistant",
        "content": [
            {"type": "thinking", "thinking": "", "signature": "sig"},
            {"type": "text", "text": text},
        ],
        "stop_reason": stop,
        "usage": {"input_tokens": tokens_in, "output_tokens": tokens_out},
    }


def gemini_reply(
    text: str,
    tokens_in: int = 1000,
    tokens_out: int = 200,
    thoughts: int = 50,
    finish: str = "STOP",
) -> dict[str, Any]:
    """A ``generateContent`` reply with a thought part before the answer."""
    return {
        "candidates": [
            {
                "content": {
                    "role": "model",
                    "parts": [
                        {"text": "thinking aloud", "thought": True},
                        {"text": text},
                    ],
                },
                "finishReason": finish,
            }
        ],
        "usageMetadata": {
            "promptTokenCount": tokens_in,
            "candidatesTokenCount": tokens_out,
            "thoughtsTokenCount": thoughts,
            "totalTokenCount": tokens_in + tokens_out + thoughts,
        },
    }


def openai_reply(
    text: str,
    tokens_in: int = 1000,
    tokens_out: int = 200,
    reasoning: int | None = 0,
    finish: str = "stop",
) -> dict[str, Any]:
    """A chat-completions reply."""
    usage: dict[str, Any] = {
        "prompt_tokens": tokens_in,
        "completion_tokens": tokens_out,
        "total_tokens": tokens_in + tokens_out,
    }
    if reasoning is not None:
        usage["completion_tokens_details"] = {"reasoning_tokens": reasoning}
    return {
        "id": "chatcmpl-test",
        "choices": [
            {
                "index": 0,
                "message": {"role": "assistant", "content": text},
                "finish_reason": finish,
            }
        ],
        "usage": usage,
    }
