"""The models asked through the server's own Google Cloud project (D75, #835;
Anthropic's, D81, #871): the request, the token, the money and the silence while
it is off.
Every address is a stand-in: no request here reaches Google or any model."""

import json
import logging
from collections.abc import Iterator
from pathlib import Path
from typing import Any

import httpx
import pytest
import respx

from app.facts_model.prices import PriceTableError, load_prices
from app.facts_model.providers import (
    MissingSecret,
    Outcome,
    RequestSettings,
    build_body,
    destination,
    send,
    send_once,
    url_template,
)
from app.services.paid_model import kind_of
from tests.analysis_support import client
from tests.fact_bakeoff_support import (
    SCHEMA,
    answer_text,
    anthropic_reply,
    entry,
    facts,
    gemini_reply,
)
from tests.facts_support import dish, facts_settings, menu
from tests.test_facts_route import post, spend

NAMES = ("gemini-3.1-flash-lite-cloud", "gemini-3.5-flash-lite-cloud")
NAME = NAMES[0]
HAIKU = "claude-haiku-5-5-cloud"
ANY = pytest.mark.parametrize("name", [NAME, HAIKU])
PROJECT = "stand-in-project"
TOKEN = "stand-in-token"  # noqa: S105 - invented
METADATA = "http://metadata.google.internal/computeMetadata/v1"
PROJECT_URL = f"{METADATA}/project/project-id"
TOKEN_URL = f"{METADATA}/instance/service-accounts/default/token"
MODEL_URL = (
    f"https://aiplatform.googleapis.com/v1/projects/{PROJECT}/locations/global"
    "/publishers/google/models/gemini-3.1-flash-lite:generateContent"
)
HAIKU_URL = (
    f"https://aiplatform.googleapis.com/v1/projects/{PROJECT}/locations/global"
    "/publishers/anthropic/models/claude-haiku-5-5:rawPredict"
)


class Cloud:
    """The instance's metadata server and the model service, stood in for."""

    def __init__(self, router: respx.MockRouter) -> None:
        self.order: list[str] = []
        self.project = router.get(PROJECT_URL).mock(
            side_effect=self._answer("project", httpx.Response(200, text=PROJECT))
        )
        self.token = router.get(TOKEN_URL).mock(
            side_effect=self._answer(
                "token",
                httpx.Response(
                    200,
                    json={
                        "access_token": TOKEN,
                        "expires_in": 3599,
                        "token_type": "Bearer",
                    },
                ),
            )
        )
        text = answer_text({"d1": facts(meat="core")})
        self.model = router.post(MODEL_URL).mock(
            side_effect=self._answer(
                "model", httpx.Response(200, json=gemini_reply(text, 1000, 200, 50))
            )
        )
        self.haiku = router.post(HAIKU_URL).mock(
            side_effect=self._answer(
                "haiku", httpx.Response(200, json=anthropic_reply(text, 1000, 250))
            )
        )

    def asked(self, name: str) -> respx.Route:
        """The address of the model ``name``."""
        return self.haiku if name == HAIKU else self.model

    def _answer(self, name: str, response: httpx.Response) -> Any:
        def answer(_request: httpx.Request) -> httpx.Response:
            self.order.append(name)
            return response

        return answer


@pytest.fixture
def cloud() -> Iterator[Cloud]:
    # Any address not named by Cloud fails the test: nothing passes through.
    with respx.mock(assert_all_called=False) as router:
        yield Cloud(router)


async def _send(name: str = NAME) -> Outcome:
    async with httpx.AsyncClient() as http:
        return await send_once(http, entry(name), {"x": 1}, {}, timeout=5)


# --- the request -----------------------------------------------------------------


@ANY
async def test_the_request_is_signed_with_the_servers_own_identity(
    cloud: Cloud, name: str
) -> None:
    outcome = await _send(name)

    assert outcome.reply is not None
    # Thinking is billed as output.
    assert (outcome.reply.input_tokens, outcome.reply.output_tokens) == (1000, 250)
    assert not outcome.bill_unknown
    assert len(cloud.order) == 3
    for route in (cloud.project, cloud.token):
        assert route.calls[0].request.headers["Metadata-Flavor"] == "Google"
    sent = cloud.asked(name).calls[0].request
    assert sent.headers["authorization"] == f"Bearer {TOKEN}"
    for header in ("x-goog-api-key", "x-api-key", "anthropic-version"):
        assert header not in sent.headers
    assert TOKEN not in str(sent.url)


def test_the_body_is_the_models_with_the_schema_and_the_least_thinking() -> None:
    ask = RequestSettings(effort=entry(NAME).effort, max_output_tokens=4000)
    body = build_body(entry(NAME), "SYSTEM", "USER", SCHEMA, ask)

    assert set(body) == {"systemInstruction", "contents", "generationConfig"}
    assert body["systemInstruction"] == {"parts": [{"text": "SYSTEM"}]}
    assert body["contents"] == [{"role": "user", "parts": [{"text": "USER"}]}]
    config = body["generationConfig"]
    assert config["maxOutputTokens"] == 4000
    assert config["responseMimeType"] == "application/json"
    assert config["responseJsonSchema"]["type"] == "object"
    assert config["thinkingConfig"] == {"thinkingLevel": "MINIMAL"}


def test_haikus_body_is_the_messages_api_with_the_model_left_to_the_address() -> None:
    ask = RequestSettings(effort=entry(HAIKU).effort, max_output_tokens=4000)
    body = build_body(entry(HAIKU), "SYSTEM", "USER", SCHEMA, ask)
    direct = build_body(entry("claude-haiku-5-5"), "SYSTEM", "USER", SCHEMA, ask)

    assert body.pop("anthropic_version") == "2026-10-21"
    assert direct.pop("model") == "claude-haiku-5-5"
    assert body == direct
    assert body["output_config"]["effort"] == "low"
    assert body["output_config"]["format"]["type"] == "json_schema"
    assert "thinking" not in body


@pytest.mark.parametrize(
    ("stop", "read"),
    [("max_tokens", "truncated"), ("refusal", "refused"), ("end_turn", "complete")],
)
async def test_haikus_stop_is_read_and_billed(
    cloud: Cloud, stop: str, read: str
) -> None:
    reply = anthropic_reply("{}", 1000, 250, stop=stop)
    cloud.haiku.mock(side_effect=[httpx.Response(200, json=reply)])

    outcome = await _send(HAIKU)

    assert outcome.reply is not None
    assert outcome.reply.stop == read
    assert not outcome.bill_unknown


@pytest.mark.parametrize(
    ("answer", "kind", "bill_unknown"),
    [
        (httpx.Response(400, json={"type": "error"}), "refused", False),
        (httpx.Response(404, json=[{"error": {"message": "x"}}]), "refused", False),
        (httpx.Response(429, headers={"retry-after": "7"}), "busy", False),
        (httpx.Response(529), "busy", False),
        (httpx.Response(500), "failed", True),
        (httpx.Response(200, text="<html>"), "failed", True),
        (httpx.ReadTimeout("slow"), "timeout", True),
    ],
)
async def test_haikus_failures_are_the_other_models(
    cloud: Cloud,
    answer: httpx.Response | httpx.HTTPError,
    kind: str,
    bill_unknown: bool,
) -> None:
    cloud.haiku.mock(side_effect=[answer])

    outcome = await _send(HAIKU)

    assert kind_of(outcome) == kind
    assert outcome.bill_unknown is bill_unknown
    if kind == "busy" and outcome.status == 429:
        assert outcome.retry_after == "7"


# --- no identity, no request ------------------------------------------------------


@ANY
@pytest.mark.parametrize(
    "failure",
    [
        httpx.ConnectError("no such host"),
        httpx.ReadTimeout("slow"),
        httpx.Response(404),
        httpx.Response(200, text="<html>not a token</html>"),
        httpx.Response(200, json={"access_token": ""}),
        httpx.Response(200, json=["x"]),
    ],
)
async def test_with_no_token_nothing_is_sent_and_nothing_is_owed(
    cloud: Cloud, failure: httpx.Response | httpx.HTTPError, name: str
) -> None:
    cloud.token.mock(side_effect=[failure])

    outcome = await _send(name)

    assert outcome.reply is None
    assert not outcome.bill_unknown
    assert not cloud.asked(name).called


@pytest.mark.parametrize("project", ["", "a/../b", "x y", "a\nb"])
async def test_a_project_that_is_no_id_is_never_put_in_an_address(
    cloud: Cloud, project: str
) -> None:
    cloud.project.mock(side_effect=[httpx.Response(200, text=project)])

    assert (await _send()).reply is None
    assert not cloud.model.called


@ANY
async def test_an_error_names_neither_the_token_nor_the_project(
    cloud: Cloud, name: str
) -> None:
    said = f"Permission denied on projects/{PROJECT} for {TOKEN}"
    cloud.asked(name).mock(
        side_effect=[httpx.Response(403, json={"error": {"message": said}})]
    )

    outcome = await _send(name)

    assert outcome.error is not None
    assert PROJECT not in outcome.error
    assert TOKEN not in outcome.error
    assert kind_of(outcome) == "refused"


async def test_a_redirect_never_carries_the_token_away(cloud: Cloud) -> None:
    away = {"location": "https://evil.example/"}
    cloud.model.mock(side_effect=[httpx.Response(302, headers=away)])
    assert (await _send()).status == 302


@ANY
def test_a_tool_outside_the_cloud_cannot_ask_it(cloud: Cloud, name: str) -> None:
    """The bake-off runs on a person's machine, which has no such identity."""
    assert "{project}" in url_template(entry(name))
    with pytest.raises(MissingSecret, match="own identity"):
        destination(entry(name), {"project": "x"})
    with httpx.Client() as http, pytest.raises(MissingSecret):
        send(http, entry(name), {}, {}, timeout=5)
    assert cloud.order == []


# --- the price table ---------------------------------------------------------------


def test_its_entries_name_the_company_need_no_key_and_have_a_price() -> None:
    table = load_prices()
    found = {e.name: e.company for e in table.values() if e.own_project}
    assert found == {**dict.fromkeys(NAMES, "Google"), HAIKU: "Anthropic"}
    for name in found:
        assert table[name].key_env is None
        assert table[name].input_usd_per_mtok > 0
        assert table[name].output_usd_per_mtok > 0


@pytest.mark.parametrize(
    ("changes", "message"),
    [
        ({"input_usd_per_mtok": None}, "input_usd_per_mtok"),
        ({"input_usd_per_mtok": 0}, "never free"),
        ({"output_usd_per_mtok": 0}, "never free"),
        ({"key_env": "SOME_KEY"}, "needs no key"),
        ({"base_url": "http://example.com"}, "https"),
    ],
)
@pytest.mark.parametrize("provider", ["google-cloud", "google-cloud-anthropic"])
def test_an_entry_with_no_price_or_with_a_key_is_refused(
    tmp_path: Path, changes: dict[str, Any], message: str, provider: str
) -> None:
    raw: dict[str, Any] = {
        "name": "m",
        "label": "M",
        "company": "Google",
        "provider": provider,
        "model": "m-1",
        "base_url": "https://example.com",
        "key_env": None,
        "input_usd_per_mtok": 1,
        "output_usd_per_mtok": 1,
        "price_source": "x",
        "id_source": "x",
        "date_read": "2026-12-23",
    }
    path = tmp_path / "prices.json"
    path.write_text(json.dumps({"models": [raw]}), encoding="utf-8")
    assert load_prices(path)["m"].own_project

    path.write_text(json.dumps({"models": [raw | changes]}), encoding="utf-8")
    with pytest.raises(PriceTableError, match=message):
        load_prices(path)


# --- the route ---------------------------------------------------------------------


# 1,000 tokens in and 250 out, in millionths of a dollar.
@pytest.mark.parametrize(
    ("name", "company", "cost"), [(NAME, "Google", 625), (HAIKU, "Anthropic", 225)]
)
def test_the_route_reads_a_menu_and_counts_what_it_cost(
    cloud: Cloud,
    caplog: pytest.LogCaptureFixture,
    name: str,
    company: str,
    cost: int,
) -> None:
    settings = facts_settings(FACTS_MODEL=name)
    with caplog.at_level(logging.INFO), client(settings) as test_client:
        # Built and started: nobody was asked for a token yet.
        assert cloud.order == []
        store = test_client.app.state.store  # type: ignore[attr-defined]
        reserve = store.spend.reserve

        async def held_first(*args: Any, **kwargs: Any) -> Any:
            cloud.order.append("held")
            return await reserve(*args, **kwargs)

        store.spend.reserve = held_first
        response = post(test_client, menu(dish("a", "סטייק")), provider=company)
        billed = spend(test_client)

    assert response.status_code == 200
    assert response.json()["facts"]["model"] == name
    # The money is held before anything leaves, the token's request included.
    assert cloud.order[0] == "held"
    assert cloud.order.count("held") == 1
    assert cloud.asked(name).call_count == 1
    assert billed == (cost, 0, 1)
    for secret in (PROJECT, TOKEN, "סטייק"):
        assert secret not in caplog.text


# Haiku's 16,000 tokens of output alone can cost $0.008.
@pytest.mark.parametrize(
    ("name", "company", "budget"),
    [(NAME, "Google", 0), (HAIKU, "Anthropic", 0), (HAIKU, "Anthropic", 0.008)],
)
def test_with_no_budget_not_even_a_token_is_asked_for(
    cloud: Cloud, name: str, company: str, budget: float
) -> None:
    settings = facts_settings(FACTS_MODEL=name, FACTS_MONTHLY_BUDGET_USD=budget)
    with client(settings) as test_client:
        response = post(test_client, menu(dish("a", "סטייק")), provider=company)
    assert response.status_code == 503
    assert response.json()["reason"] == "budgetSpent"
    assert cloud.order == []


def test_a_server_outside_the_cloud_owes_nothing(cloud: Cloud) -> None:
    gone = httpx.ConnectError("no such host")
    cloud.token.mock(side_effect=gone)
    cloud.project.mock(side_effect=gone)
    with client(facts_settings(FACTS_MODEL=NAME)) as test_client:
        response = post(test_client, menu(dish("a", "סטייק")), provider="Google")
        assert spend(test_client)[:2] == (0, 0)
    assert response.status_code == 502
    assert not cloud.model.called


@pytest.mark.parametrize(
    ("changes", "provider"),
    [
        ({"FACTS_ENGINE": "off"}, "Google"),
        ({}, "Another"),
        ({}, None),
        ({"FACTS_ENGINE": "off", "FACTS_MODEL": HAIKU}, "Anthropic"),
        ({"FACTS_MODEL": HAIKU}, "Google"),
        ({"FACTS_MODEL": HAIKU}, None),
    ],
)
def test_off_or_unnamed_it_opens_no_connection(
    cloud: Cloud, changes: dict[str, Any], provider: str | None
) -> None:
    settings = facts_settings(**{"FACTS_MODEL": NAME, **changes})
    with client(settings) as test_client:
        response = post(test_client, menu(dish("a", "סטייק")), provider=provider)
    assert response.status_code == 503
    assert response.json()["reason"] == "notConfigured"
    assert cloud.order == []
