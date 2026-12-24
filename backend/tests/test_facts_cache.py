"""The instructions a provider keeps between requests: the body, the price, the
request that has them kept, and what happens when that fails. No real request."""

import asyncio
import json
from collections.abc import Iterator
from pathlib import Path
from typing import Any

import httpx
import pytest
import respx

from app.facts_model.cost import ceiling_usd, request_usd
from app.facts_model.prices import PRICES_PATH, PriceTableError, load_prices
from app.facts_model.providers import RequestSettings, build_body, read_reply
from app.services.facts_budget import SpendCap
from app.services.facts_extract import (
    FACTS_BATCH_DISHES,
    FACTS_CACHE_INSTRUCTIONS,
    WARM_UP_TEXT,
    ModelExtractor,
)
from tests.fact_bakeoff_support import ENV, SCHEMA, anthropic_reply, entry
from tests.facts_support import MODEL, URL, FakeModel, asked, sent_user
from tests.store_support import open_store
from tests.test_facts_extract import _input

ENTRY = entry(MODEL)


@pytest.fixture
def upstream() -> Iterator[respx.MockRouter]:
    with respx.mock(assert_all_called=False) as router:
        yield router


class Caching(FakeModel):
    """A model whose provider keeps what it is asked to keep."""

    keeps = True

    def __call__(self, request: httpx.Request) -> httpx.Response:
        answer = super().__call__(request)
        payload = answer.json()
        marked = isinstance(json.loads(request.content)["system"], list)
        if marked and self.keeps:
            payload["usage"]["cache_read_input_tokens"] = 9000
        return httpx.Response(200, json=payload)

    @property
    def warm_ups(self) -> int:
        return sum(sent_user(r) == WARM_UP_TEXT for r in self.requests)


async def _read(
    counts: list[int], *, cache: bool = True, budget: float = 10.0, name: str = MODEL
) -> tuple[list[Any], SpendCap]:
    """Menus of ``counts`` dishes read one after another, ten in a request."""
    async with open_store("sql") as store, httpx.AsyncClient() as client:
        cap = SpendCap(budget, lambda: store.spend)
        extractor = ModelExtractor(
            entry(name),
            cap,
            lambda: client,
            batch_dishes=10,
            max_output_tokens=2000,
            max_concurrent=6,
            cache_instructions=cache,
            env=ENV,
        )
        found = [
            await extractor.extract(
                [(f"id-{n}", _input(f"מנה {n}")) for n in range(count)],
                deadline=asyncio.get_running_loop().time() + 30,
            )
            for count in counts
        ]
        month = await cap.month()
        assert month.reserved == 0
        return [*found, month], cap


def test_it_is_off_and_the_batch_is_what_it_was() -> None:
    assert FACTS_CACHE_INSTRUCTIONS is False
    assert FACTS_BATCH_DISHES == 25


@pytest.mark.parametrize("name", ["claude-haiku-5-5", "claude-haiku-5-5-cloud"])
def test_only_the_instructions_are_marked(name: str) -> None:
    def body(cache: bool) -> dict[str, Any]:
        ask = RequestSettings("low", 100, cache_system=cache)
        return build_body(entry(name), "SYSTEM", "USER", SCHEMA, ask)

    marked, plain = body(True), body(False)
    assert plain.pop("system") == "SYSTEM"
    assert marked.pop("system") == [
        {"type": "text", "text": "SYSTEM", "cache_control": {"type": "ephemeral"}}
    ]
    assert marked == plain


def test_cached_tokens_have_their_own_price() -> None:
    # 1,000 plain at $0.10, 10,000 kept at $0.125, 20,000 read at $0.01.
    cost = request_usd(
        ENTRY, 31_000, 0, cache_write_tokens=10_000, cache_read_tokens=20_000
    )
    assert cost == pytest.approx((100 + 1250 + 200) / 1e6)
    # Five times that for a long prompt, as Google lists it.
    long = request_usd(ENTRY, 100_000, 0, cache_write_tokens=100_000)
    assert long == pytest.approx(0.0625)


def test_a_model_with_no_cache_prices_pays_the_full_price_for_them() -> None:
    other = entry("gpt-6-luna")
    assert not other.caches
    assert request_usd(other, 1000, 10, cache_read_tokens=900) == request_usd(
        other, 1000, 10
    )


def test_the_held_amount_covers_keeping_all_of_it() -> None:
    body = {"content": "סטייק " * 100}
    size = len(json.dumps(body, ensure_ascii=False).encode())
    held = ceiling_usd(ENTRY, body, 10, cached=True)
    assert held >= request_usd(ENTRY, size, 10, cache_write_tokens=size)
    assert held > ceiling_usd(ENTRY, body, 10)


def test_a_reply_says_what_was_kept_and_read() -> None:
    payload = anthropic_reply("x", 10, 5)
    payload["usage"] |= {
        "cache_creation_input_tokens": 200,
        "cache_read_input_tokens": 3000,
    }
    reply = read_reply(ENTRY, payload)
    assert reply.input_tokens == 3210
    assert (reply.cache_write_tokens, reply.cache_read_tokens) == (200, 3000)


@pytest.mark.parametrize(
    ("name", "change", "message"),
    [
        (MODEL, {"cache_read_usd_per_mtok": None}, "both cache prices"),
        (
            "gpt-6-luna",
            {"cache_write_usd_per_mtok": 1, "cache_read_usd_per_mtok": 1},
            "to cache",
        ),
    ],
)
def test_the_price_table_refuses_half_a_cache(
    tmp_path: Path, name: str, change: dict[str, Any], message: str
) -> None:
    table = json.loads(PRICES_PATH.read_text(encoding="utf-8"))
    raw = next(m for m in table["models"] if m["name"] == name)
    path = tmp_path / "prices.json"
    path.write_text(json.dumps({"models": [raw | change]}), encoding="utf-8")
    with pytest.raises(PriceTableError, match=message):
        load_prices(path)


async def test_a_menu_of_several_requests_has_them_kept_first(
    upstream: respx.MockRouter,
) -> None:
    model = Caching()
    upstream.post(URL).mock(side_effect=model)

    (first, second, month), _ = await _read([25, 25])

    assert len(first.records) == len(second.records) == 25
    # One request with no dish, first; the second menu finds them kept.
    assert sent_user(model.requests[0]) == WARM_UP_TEXT
    assert json.loads(model.requests[0].content)["max_tokens"] == 1
    assert model.warm_ups == 1
    assert len(model.requests) == 7
    assert all(
        isinstance(json.loads(r.content)["system"], list) for r in model.requests
    )
    one = request_usd(ENTRY, 10_000, 200, cache_read_tokens=9000)
    assert month.billed == pytest.approx(7 * one * 1e6, abs=7)


async def test_a_menu_of_one_request_keeps_nothing(upstream: respx.MockRouter) -> None:
    model = Caching()
    upstream.post(URL).mock(side_effect=model)
    await _read([5])
    assert len(model.requests) == 1
    assert isinstance(json.loads(model.requests[0].content)["system"], str)


async def test_off_sends_what_it_always_sent(upstream: respx.MockRouter) -> None:
    model = Caching()
    upstream.post(URL).mock(side_effect=model)
    await _read([25], cache=False)
    assert [len(asked(r)) for r in model.requests] == [10, 10, 5]
    assert all(isinstance(json.loads(r.content)["system"], str) for r in model.requests)


async def test_a_provider_that_keeps_nothing_is_not_asked_again(
    upstream: respx.MockRouter,
) -> None:
    model = Caching()
    model.keeps = False
    upstream.post(URL).mock(side_effect=model)
    (first, second, _), _ = await _read([25, 25])
    assert len(first.records) == len(second.records) == 25
    assert model.warm_ups == 1
    assert isinstance(json.loads(model.requests[-1].content)["system"], str)


@pytest.mark.parametrize(("status", "asked_for"), [(400, 1), (529, 2)])
async def test_a_menu_is_read_all_the_same_when_keeping_fails(
    upstream: respx.MockRouter, status: int, asked_for: int
) -> None:
    model = Caching()

    def answer(request: httpx.Request) -> httpx.Response:
        reply = model(request)
        return httpx.Response(status) if sent_user(request) == WARM_UP_TEXT else reply

    upstream.post(URL).mock(side_effect=answer)
    (first, second, _), _ = await _read([25, 25])
    assert len(first.records) == len(second.records) == 25
    # A refusal is final; a busy provider is asked at the next menu.
    assert model.warm_ups == asked_for
