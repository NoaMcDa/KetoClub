"""The pieces under ``POST /v1/facts`` (D64) that its route tests do not
reach: one request sent once, the high estimate, the batches, the
fingerprint, and the shared package's version pin."""

import asyncio
import json
from collections.abc import Iterator
from pathlib import Path
from typing import Any

import httpx
import pytest
import respx

from app.facts_model.cost import ceiling_usd, request_usd
from app.facts_model.prices import load_prices
from app.facts_model.providers import MissingSecret, Outcome, send_once
from app.facts_model.schema import FACTS_SCHEMA_VERSION
from app.model.dish_input import KetonDishInput
from app.services.facts_budget import SpendCap, micro_usd, month_of
from app.services.facts_extract import MAX_BATCH_CHARS, ModelExtractor, tidied
from app.store.sql import SqlStore
from tests.fact_bakeoff_support import (
    ENV,
    SCHEMA,
    anthropic_reply,
    entry,
    facts,
)
from tests.facts_support import KEY, MODEL, URL, FakeModel, asked
from tests.store_support import open_store

ENTRY = entry(MODEL)


@pytest.fixture
def upstream() -> Iterator[respx.MockRouter]:
    with respx.mock(assert_all_called=False) as router:
        yield router


async def _send(
    env: dict[str, str] | None = None, name: str = MODEL, timeout: float = 5
) -> Outcome:
    async with httpx.AsyncClient() as client:
        return await send_once(
            client, entry(name), {"x": 1}, ENV if env is None else env, timeout=timeout
        )


# --- one request ---------------------------------------------------------------


async def test_a_request_is_sent_once_with_the_key_in_a_header(
    upstream: respx.MockRouter,
) -> None:
    route = upstream.post(URL).respond(json=anthropic_reply("hello", 10, 2))

    outcome = await _send()

    assert outcome.reply is not None
    assert outcome.reply.text == "hello"
    assert not outcome.bill_unknown
    assert route.call_count == 1
    assert route.calls[0].request.headers["x-api-key"] == KEY


@pytest.mark.parametrize(
    ("status", "unknown"),
    [(400, False), (401, False), (429, False), (503, False), (529, False), (500, True)],
)
async def test_only_some_failures_may_have_been_billed(
    upstream: respx.MockRouter, status: int, unknown: bool
) -> None:
    route = upstream.post(URL).respond(status, headers={"retry-after": "7"})

    outcome = await _send()

    assert route.call_count == 1
    assert outcome.reply is None
    assert outcome.status == status
    assert outcome.retry_after == "7"
    assert outcome.bill_unknown is unknown


async def test_a_reply_with_no_token_count_has_an_unknown_bill(
    upstream: respx.MockRouter,
) -> None:
    upstream.post(URL).respond(json=anthropic_reply("hello", 0, 0))
    assert (await _send()).bill_unknown


async def test_the_time_given_is_for_the_whole_request(
    upstream: respx.MockRouter,
) -> None:
    async def slow(_request: httpx.Request) -> httpx.Response:
        await asyncio.sleep(30)
        raise AssertionError

    upstream.post(URL).mock(side_effect=slow)
    outcome = await _send(timeout=0.05)
    assert outcome.timed_out
    assert outcome.bill_unknown


async def test_a_redirect_is_not_followed(upstream: respx.MockRouter) -> None:
    upstream.post(URL).respond(302, headers={"location": "https://evil.example/"})
    evil = upstream.route(host="evil.example").respond(200)
    assert (await _send()).status == 302
    assert not evil.called


async def test_nothing_is_sent_without_the_key(upstream: respx.MockRouter) -> None:
    route = upstream.route().respond(200)
    with pytest.raises(MissingSecret):
        await _send(env={})
    # Half of what an address needs is not enough either.
    with pytest.raises(MissingSecret):
        await _send(env={"CLOUDFLARE_API_TOKEN": "x"}, name="gemma-4-26b-cloudflare")
    assert not route.called


# --- the estimate --------------------------------------------------------------


@pytest.mark.parametrize("text", ["steak " * 200, "סטייק " * 200, "🥩" * 500])
def test_the_held_amount_covers_any_bill(text: str) -> None:
    body = {"content": text}
    most = len(json.dumps(body, ensure_ascii=False).encode())
    assert ceiling_usd(ENTRY, body, 1000) >= request_usd(ENTRY, most, 1000)


def test_money_is_rounded_up() -> None:
    assert micro_usd(0.0000001) == 1
    assert micro_usd(0) == 0
    assert micro_usd(1.5) == 1_500_000


def test_the_month_is_utc() -> None:
    from datetime import datetime, timedelta, timezone

    jerusalem = timezone(timedelta(hours=2))
    assert month_of(datetime(2027, 1, 1, 1, 30, tzinfo=jerusalem)) == "2026-12"


# --- the extractor -------------------------------------------------------------


async def _extract(
    dishes: list[KetonDishInput],
    model: FakeModel,
    *,
    budget: float = 10.0,
    max_concurrent: int = 6,
    batch_dishes: int = 25,
) -> tuple[Any, SpendCap]:
    async with open_store("sql") as store, httpx.AsyncClient() as client:
        assert isinstance(store, SqlStore)
        cap = SpendCap(budget, lambda: store.spend)
        extractor = ModelExtractor(
            ENTRY,
            cap,
            lambda: client,
            batch_dishes=batch_dishes,
            max_output_tokens=2000,
            max_concurrent=max_concurrent,
            env=ENV,
        )
        found = await extractor.extract(
            [(f"id-{n}", dish) for n, dish in enumerate(dishes)],
            deadline=asyncio.get_running_loop().time() + 30,
        )
        assert (await cap.month()).reserved == 0
        return found, cap


def _input(name: str, description: str = "") -> KetonDishInput:
    return KetonDishInput(
        category="עיקריות", name=name, description=description, options=[]
    )


async def test_a_batch_is_cut_by_its_text_too(upstream: respx.MockRouter) -> None:
    model = FakeModel()
    upstream.post(URL).mock(side_effect=model)
    long = "מלח גס " * 1000

    found, _ = await _extract([_input(f"מנה {n}", long) for n in range(12)], model)

    assert len(found.records) == 12
    assert [len(asked(request)) for request in model.requests] == [5, 5, 2]
    assert 5 * len(long) <= MAX_BATCH_CHARS


async def test_no_more_requests_run_at_once_than_allowed(
    upstream: respx.MockRouter,
) -> None:
    model = FakeModel()
    running = most = 0

    async def slow(request: httpx.Request) -> httpx.Response:
        nonlocal running, most
        running += 1
        most = max(most, running)
        await asyncio.sleep(0.01)
        running -= 1
        return model(request)

    upstream.post(URL).mock(side_effect=slow)
    found, _ = await _extract(
        [_input(f"מנה {n}") for n in range(8)], model, max_concurrent=2, batch_dishes=1
    )
    assert len(found.records) == 8
    assert most == 2


async def test_a_record_is_mended_before_it_is_judged(
    upstream: respx.MockRouter,
) -> None:
    coated = facts(
        carb_load="moderate",
        carb_facts=["keto_core", "coated"],
        carb_flags=["check_coating"],
    )
    # Cabbage rolls: the rice is in no carb fact, so nobody is told it fits.
    stuffed = facts(grains="core", carb_facts=["keto_core"])
    model = FakeModel(lambda _id, text: coated if "פריך" in text else stuffed)
    upstream.post(URL).mock(side_effect=model)
    found, _ = await _extract([_input("עוף פריך"), _input("כרוב ממולא")], model)
    assert found.records == {"id-0": {**coated, "carb_flags": []}}
    assert found.given_up == {"id-1"}


async def test_a_record_gets_what_such_a_dish_usually_hides(
    upstream: respx.MockRouter,
) -> None:
    model = FakeModel()
    upstream.post(URL).mock(side_effect=model)
    found, _ = await _extract([_input("סלט ירוק"), _input("מוסקה")], model)
    assert found.records["id-0"] == facts()
    assert found.records["id-1"]["groups"]["dairy"] == "possible"
    assert found.records["id-1"]["dairy_kind"] == "other"


def test_only_blank_evidence_is_dropped_from_a_record() -> None:
    given = facts(meat="core", evidence={"meat": "סטייק\ud800", "dairy": "  "})
    assert tidied(given) == facts(meat="core", evidence={"meat": "סטייק\ufffd"})
    assert tidied(facts()) == facts()


def test_the_wire_version_is_the_schemas_own() -> None:
    assert f"Version {FACTS_SCHEMA_VERSION}" in SCHEMA["description"]


def test_no_code_or_default_names_a_model() -> None:
    """The bake-off chooses the model, so only the price table may name one."""
    backend = Path(__file__).resolve().parents[1]
    names = {name for e in load_prices().values() for name in (e.name, e.model)}
    named = [
        str(path.relative_to(backend))
        for path in [*(backend / "app").rglob("*.py"), backend / ".env.example"]
        if any(name in path.read_text(encoding="utf-8") for name in names)
    ]
    assert names
    assert named == []
