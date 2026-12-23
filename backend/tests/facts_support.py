"""Stand-ins for the ``POST /v1/facts`` tests (D64): a Hebrew menu of
invented dishes, and a model that answers a request by reading which dishes
are in it. No real key, no real request."""

import json
import re
from collections.abc import Callable
from typing import Any

import httpx

from app.config import Settings
from tests.fact_bakeoff_support import (
    ANTHROPIC_URL,
    ENV,
    answer_text,
    anthropic_reply,
    facts,
)

MODEL = "claude-haiku-5-5"
"""The price-table entry most of these tests configure; any would do."""

PROVIDER = "Anthropic"
"""The company that serves :data:`MODEL`, which a request must name (#812)."""

KEY = ENV["ANTHROPIC_API_KEY"]
URL = ANTHROPIC_URL

_BLOCK = re.compile(r"^\[(d\d+)\]\n", re.MULTILINE)


def facts_settings(**overrides: object) -> Settings:
    """Settings with the facts engine on and a roomy bucket."""
    fields: dict[str, object] = {
        "DATABASE_URL": "sqlite:///:memory:",
        "FACTS_ENGINE": "model",
        "FACTS_MODEL": MODEL,
        "FACTS_RATE_LIMIT_PER_MINUTE": 100,
        "FACTS_RATE_LIMIT_PER_DAY": 1000,
    }
    fields.update(overrides)
    return Settings(**fields)  # type: ignore[arg-type]


def dish(dish_id: str, name: str, description: str = "") -> dict[str, Any]:
    return {
        "id": dish_id,
        "name": name,
        "description": description,
        "price": 50,
        "options": [],
    }


def menu(*dishes: dict[str, Any], **changes: Any) -> dict[str, Any]:
    """A pasted Hebrew menu of ``dishes``."""
    return {
        "venueRef": {"source": "scan", "platformId": "scan/secret-venue"},
        "venueName": "Secret Bistro",
        "currency": "ILS",
        "fetchedAt": "2026-12-01T12:00:00.000Z",
        "categories": [{"id": "c1", "name": "עיקריות", "dishes": list(dishes)}],
        **changes,
    }


def numbered_menu(count: int) -> dict[str, Any]:
    """``count`` dishes, ``dish-1`` up, each with a name of its own."""
    return menu(*(dish(f"dish-{n}", f"סטייק מספר {n}") for n in range(1, count + 1)))


def sent_user(request: httpx.Request) -> str:
    """The user message of one Messages API request."""
    text: str = json.loads(request.content)["messages"][0]["content"]
    return text


def asked(request: httpx.Request) -> list[str]:
    """The short ids a request asks about."""
    return _BLOCK.findall(sent_user(request))


Answer = Callable[[str, str], dict[str, Any] | None]
"""A short id and its dish's text to a record; None leaves the dish out."""


class FakeModel:
    """A respx side effect: answers every dish asked about through
    ``answer`` (a valid record by default) and keeps every request."""

    def __init__(
        self,
        answer: Answer = lambda _id, _text: facts(),
        *,
        tokens_in: int = 1000,
        tokens_out: int = 200,
    ) -> None:
        self.answer = answer
        self.tokens = (tokens_in, tokens_out)
        self.requests: list[httpx.Request] = []

    def __call__(self, request: httpx.Request) -> httpx.Response:
        self.requests.append(request)
        parts = _BLOCK.split(sent_user(request))
        records = {
            short: record
            for short, text in zip(parts[1::2], parts[2::2], strict=True)
            if (record := self.answer(short, text)) is not None
        }
        return httpx.Response(
            200, json=anthropic_reply(answer_text(records), *self.tokens)
        )
