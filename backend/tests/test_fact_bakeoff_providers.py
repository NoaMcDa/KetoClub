"""Tests for the fact bake-off's three kinds of API (D64, proposed): the
request each one is sent, the reply each one is read from, the retries and
the errors. Every request is answered by respx; none leaves the machine."""

import json
from dataclasses import replace
from typing import Any

import httpx
import pytest
import respx

from app.facts_bakeoff.parse import parse_reply
from app.facts_bakeoff.prices import ModelEntry
from app.facts_bakeoff.providers import (
    MAX_RETRIES,
    MissingSecret,
    Outcome,
    RequestSettings,
    build_body,
    destination,
    read_reply,
    retry_delay,
    send,
    url_template,
)
from app.facts_bakeoff.schema import wire_schema
from tests.fact_bakeoff_support import (
    ANTHROPIC_URL,
    CLOUDFLARE_URL,
    DEEPSEEK_URL,
    ENV,
    OPENAI_URL,
    SCHEMA,
    SECRETS,
    answer_text,
    anthropic_reply,
    entry,
    facts,
    gemini_reply,
    gemini_url,
    openai_reply,
)

ASK = RequestSettings(effort="low", max_output_tokens=4000)

KINDS: list[tuple[str, str, Any]] = [
    ("claude-haiku-5-5", ANTHROPIC_URL, anthropic_reply),
    ("gemini-3.1-flash-lite", gemini_url("gemini-3.1-flash-lite"), gemini_reply),
    ("gpt-6-luna", OPENAI_URL, openai_reply),
]
"""One seeded model of each kind: its name, its address, its reply shape."""


def _body(name: str, effort: str | None = "low") -> dict[str, Any]:
    ask = RequestSettings(effort=effort, max_output_tokens=4000)
    return build_body(entry(name), "SYSTEM", "USER", SCHEMA, ask)


def _send(model: ModelEntry, sleeps: list[float] | None = None) -> Outcome:
    ticks = iter(range(0, 1000, 2))
    with httpx.Client() as client:
        return send(
            client,
            model,
            build_body(model, "SYSTEM", "USER", SCHEMA, ASK),
            ENV,
            timeout=30,
            sleep=(sleeps if sleeps is not None else []).append,
            clock=lambda: float(next(ticks)),
        )


# --- the request each kind is sent -----------------------------------------------


def test_anthropic_gets_effort_and_the_schema_in_output_config_and_no_sampling() -> (
    None
):
    body = _body("claude-haiku-5-5")

    assert body == {
        "model": "claude-haiku-5-5",
        "max_tokens": 4000,
        "system": "SYSTEM",
        "messages": [{"role": "user", "content": "USER"}],
        "output_config": {
            "effort": "low",
            "format": {"type": "json_schema", "schema": wire_schema(SCHEMA)},
        },
    }
    assert not {"temperature", "top_p", "top_k", "thinking"} & set(body)


def test_gemini_gets_the_thinking_level_and_the_schema_in_generation_config() -> None:
    body = _body("gemini-helium", "minimal")

    assert body == {
        "systemInstruction": {"parts": [{"text": "SYSTEM"}]},
        "contents": [{"role": "user", "parts": [{"text": "USER"}]}],
        "generationConfig": {
            "maxOutputTokens": 4000,
            "responseMimeType": "application/json",
            "responseJsonSchema": wire_schema(SCHEMA),
            "thinkingConfig": {"thinkingLevel": "minimal"},
        },
    }


def test_openai_gets_a_strict_schema_reasoning_effort_and_a_developer_message() -> None:
    body = _body("gpt-6-luna", "none")

    assert body == {
        "model": "gpt-6-luna",
        "messages": [
            {"role": "developer", "content": "SYSTEM"},
            {"role": "user", "content": "USER"},
        ],
        "max_completion_tokens": 4000,
        "reasoning_effort": "none",
        "response_format": {
            "type": "json_schema",
            "json_schema": {
                "name": "dish_facts",
                "strict": True,
                "schema": wire_schema(SCHEMA, strict=True),
            },
        },
    }


def test_deepseek_gets_json_object_mode_max_tokens_and_a_system_message() -> None:
    body = _body("deepseek-flash", "none")

    assert body["response_format"] == {"type": "json_object"}
    assert body["max_tokens"] == 4000
    assert body["reasoning_effort"] == "none"
    assert body["messages"][0]["role"] == "system"


def test_a_model_with_no_documented_control_is_sent_no_effort_and_no_json_mode() -> (
    None
):
    body = _body("gemma-4-26b-cloudflare", None)

    assert body == {
        "model": "@cf/google/gemma-4-26b-a4b-it",
        "messages": [
            {"role": "system", "content": "SYSTEM"},
            {"role": "user", "content": "USER"},
        ],
        "max_completion_tokens": 4000,
    }


def test_json_mode_none_sends_no_format_on_the_other_two_kinds_either() -> None:
    ask = RequestSettings(effort=None, max_output_tokens=10)
    claude = replace(entry("claude-haiku-5-5"), json_mode="none")
    google = replace(entry("gemini-helium"), json_mode="none")
    plain = replace(entry("gemini-helium"), json_mode="object")

    assert "output_config" not in build_body(claude, "S", "U", SCHEMA, ask)
    assert build_body(google, "S", "U", SCHEMA, ask)["generationConfig"] == {
        "maxOutputTokens": 10
    }
    assert build_body(plain, "S", "U", SCHEMA, ask)["generationConfig"] == {
        "maxOutputTokens": 10,
        "responseMimeType": "application/json",
    }


def test_no_request_body_holds_a_key() -> None:
    for name in ("claude-haiku-5-5", "gemini-helium", "gpt-6-luna", "deepseek-flash"):
        text = json.dumps(_body(name))
        assert not [secret for secret in SECRETS if secret in text]


# --- where it goes, and with which key -------------------------------------------


def test_each_kind_puts_its_key_in_its_own_header_and_never_in_the_url() -> None:
    claude = destination(entry("claude-haiku-5-5"), ENV)
    google = destination(entry("gemini-3.5-flash-lite"), ENV)
    openai = destination(entry("gpt-6-luna"), ENV)
    deepseek = destination(entry("deepseek-flash"), ENV)

    assert claude[0] == ANTHROPIC_URL
    assert claude[1] == {
        "content-type": "application/json",
        "x-api-key": ENV["ANTHROPIC_API_KEY"],
        "anthropic-version": "2026-10-21",
    }
    assert google[0] == gemini_url("gemini-3.5-flash-lite")
    assert google[1]["x-goog-api-key"] == ENV["GEMINI_API_KEY"]
    assert openai[0] == OPENAI_URL
    assert openai[1]["authorization"] == f"Bearer {ENV['OPENAI_API_KEY']}"
    assert deepseek[0] == DEEPSEEK_URL
    for url, _, _ in (claude, google, openai, deepseek):
        assert not [secret for secret in SECRETS if secret in url]


def test_cloudflares_account_id_is_filled_from_the_environment() -> None:
    model = entry("gemma-4-26b-cloudflare")

    url, headers, secrets = destination(model, ENV)

    assert url == CLOUDFLARE_URL
    assert headers["authorization"] == f"Bearer {ENV['CLOUDFLARE_API_TOKEN']}"
    assert set(secrets) == {ENV["CLOUDFLARE_ACCOUNT_ID"], ENV["CLOUDFLARE_API_TOKEN"]}
    assert "{CLOUDFLARE_ACCOUNT_ID}" in url_template(model)
    with pytest.raises(MissingSecret, match="CLOUDFLARE_ACCOUNT_ID is not set"):
        destination(model, {"CLOUDFLARE_API_TOKEN": "not-a-real-token"})


def test_a_missing_or_blank_key_is_named_by_its_variable_before_anything_is_sent() -> (
    None
):
    with respx.mock(assert_all_called=False) as router:
        route = router.post(ANTHROPIC_URL).respond(200, json={})
        for env in ({}, {"ANTHROPIC_API_KEY": "  "}):
            with (
                httpx.Client() as client,
                pytest.raises(MissingSecret, match="ANTHROPIC_API_KEY is not set"),
            ):
                send(client, entry("claude-haiku-5-5"), {}, env, timeout=5)

    assert not route.called


def test_a_local_endpoint_with_no_key_sends_no_authorization_header() -> None:
    local = replace(
        entry("deepseek-flash"), base_url="http://localhost:11434/v1/", key_env=None
    )

    url, headers, secrets = destination(local, {})

    assert url == "http://localhost:11434/v1/chat/completions"
    assert headers == {"content-type": "application/json"}
    assert secrets == []


# --- success ---------------------------------------------------------------------


@pytest.mark.parametrize(("name", "url", "shape"), KINDS)
def test_a_good_reply_is_read_with_its_billed_tokens(
    name: str, url: str, shape: Any
) -> None:
    text = answer_text({"d1": facts(dairy="core")})
    with respx.mock() as router:
        route = router.post(url).respond(200, json=shape(text, 1200, 300))

        outcome = _send(entry(name))

    assert outcome.error is None and outcome.attempts == 1 and outcome.seconds == 2.0
    reply = outcome.reply
    assert reply is not None
    assert reply.text == text
    assert reply.stop == "complete"
    assert reply.input_tokens == 1200
    assert reply.usage_reported is True
    parsed = parse_reply(reply.text, ["d1"], SCHEMA)
    assert parsed.answers["d1"].status == "ok"
    sent = route.calls.last.request
    assert json.loads(sent.content)["generationConfig" if "google" in url else "model"]


def test_gemini_bills_thinking_as_output_and_skips_the_thought_part() -> None:
    reply = read_reply(
        entry("gemini-helium"), gemini_reply("ANSWER", 1000, 200, thoughts=350)
    )

    assert reply.text == "ANSWER"
    assert reply.output_tokens == 550
    assert reply.thinking_tokens == 350


def test_anthropic_reads_the_last_text_block_and_counts_cached_input() -> None:
    payload = anthropic_reply("ANSWER", 900, 250)
    payload["usage"]["cache_read_input_tokens"] = 100
    payload["usage"]["cache_creation_input_tokens"] = 50
    payload["content"].insert(1, {"type": "text", "text": "an earlier block"})

    reply = read_reply(entry("claude-haiku-5-5"), payload)

    assert reply.text == "ANSWER"
    assert (reply.input_tokens, reply.output_tokens) == (1050, 250)
    assert reply.thinking_tokens is None


def test_openai_reports_reasoning_tokens_inside_the_billed_output() -> None:
    reply = read_reply(entry("gpt-6-luna"), openai_reply("ANSWER", 800, 640, 400))
    plain = read_reply(entry("deepseek-flash"), openai_reply("A", 8, 6, None))

    assert (reply.output_tokens, reply.thinking_tokens) == (640, 400)
    assert plain.thinking_tokens is None


@pytest.mark.parametrize(
    ("name", "payload", "stop"),
    [
        ("claude-haiku-5-5", anthropic_reply("{", stop="max_tokens"), "truncated"),
        ("claude-haiku-5-5", anthropic_reply("", stop="refusal"), "refused"),
        ("claude-haiku-5-5", anthropic_reply("x", stop="pause_turn"), "pause_turn"),
        ("gemini-helium", gemini_reply("{", finish="MAX_TOKENS"), "truncated"),
        ("gemini-helium", gemini_reply("", finish="SAFETY"), "SAFETY"),
        ("gemini-helium", {"promptFeedback": {"blockReason": "OTHER"}}, "refused"),
        ("gemini-helium", {}, "empty"),
        ("gpt-6-luna", openai_reply("{", finish="length"), "truncated"),
        ("gpt-6-luna", {"choices": []}, "empty"),
    ],
)
def test_a_reply_that_did_not_finish_says_how_it_stopped(
    name: str, payload: dict[str, Any], stop: str
) -> None:
    assert read_reply(entry(name), payload).stop == stop


def test_an_openai_refusal_is_a_refusal_whatever_the_finish_reason() -> None:
    payload = openai_reply("")
    payload["choices"][0]["message"]["refusal"] = "I cannot help with that."

    reply = read_reply(entry("gpt-6-luna"), payload)

    assert reply.stop == "refused"
    assert reply.text is None


@pytest.mark.parametrize("name", [kind[0] for kind in KINDS])
@pytest.mark.parametrize("payload", [None, [], "text", {"usage": 7}, {"content": 3}])
def test_a_reply_in_an_unexpected_shape_reads_as_nothing_and_never_raises(
    name: str, payload: Any
) -> None:
    reply = read_reply(entry(name), payload)

    assert reply.text is None
    assert (reply.input_tokens, reply.output_tokens) == (0, 0)
    assert reply.usage_reported is False


def test_a_token_count_that_is_not_a_count_reads_as_zero() -> None:
    payload = openai_reply("A")
    payload["usage"] = {"prompt_tokens": True, "completion_tokens": -4}

    reply = read_reply(entry("gpt-6-luna"), payload)

    assert (reply.input_tokens, reply.output_tokens) == (0, 0)


# --- invalid JSON and a schema-invalid dish --------------------------------------


@pytest.mark.parametrize(("name", "url", "shape"), KINDS)
def test_a_reply_that_is_not_json_leaves_every_dish_missing(
    name: str, url: str, shape: Any
) -> None:
    with respx.mock() as router:
        router.post(url).respond(200, json=shape("Sure! Here are the facts: {"))

        outcome = _send(entry(name))

    assert outcome.reply is not None
    parsed = parse_reply(outcome.reply.text, ["d1", "d2"], SCHEMA)
    assert parsed.problem == "not_json"
    assert {a.status for a in parsed.answers.values()} == {"missing"}
    assert outcome.reply.output_tokens > 0, "the provider billed it all the same"


@pytest.mark.parametrize(("name", "url", "shape"), KINDS)
def test_a_dish_that_breaks_the_schema_is_invalid_and_its_neighbour_still_counts(
    name: str, url: str, shape: Any
) -> None:
    text = answer_text({"d1": facts(dairy="core"), "d2": facts(dairy="some")})
    with respx.mock() as router:
        router.post(url).respond(200, json=shape(text))

        outcome = _send(entry(name))

    assert outcome.reply is not None
    parsed = parse_reply(outcome.reply.text, ["d1", "d2", "d3"], SCHEMA)
    assert parsed.problem is None
    assert parsed.answers["d1"].status == "ok"
    assert parsed.answers["d2"].status == "invalid"
    assert parsed.answers["d2"].errors == (
        "facts.groups.dairy: is not an allowed value",
    )
    assert parsed.answers["d2"].facts["groups"]["dairy"] == "some", "kept as written"
    assert parsed.answers["d3"].status == "missing"


def test_a_body_that_is_not_json_at_all_is_an_error_not_a_reply() -> None:
    with respx.mock() as router:
        router.post(OPENAI_URL).respond(200, text="<html>gateway</html>")

        outcome = _send(entry("gpt-6-luna"))

    assert outcome.reply is None
    assert outcome.error == "the reply was not JSON"


# --- 429, 5xx and other errors ---------------------------------------------------


@pytest.mark.parametrize(("name", "url", "shape"), KINDS)
def test_a_429_is_tried_again_and_the_second_answer_counts(
    name: str, url: str, shape: Any
) -> None:
    sleeps: list[float] = []
    with respx.mock() as router:
        route = router.post(url).mock(
            side_effect=[
                httpx.Response(429, json={"error": {"message": "slow down"}}),
                httpx.Response(200, json=shape(answer_text({"d1": facts()}))),
            ]
        )

        outcome = _send(entry(name), sleeps)

    assert route.call_count == 2
    assert outcome.attempts == 2
    assert outcome.error is None
    assert outcome.reply is not None and outcome.reply.stop == "complete"
    assert sleeps == [2.0]


def test_a_retry_waits_as_long_as_the_server_asks_up_to_a_minute() -> None:
    sleeps: list[float] = []
    with respx.mock() as router:
        router.post(ANTHROPIC_URL).mock(
            side_effect=[
                httpx.Response(529, headers={"retry-after": "7"}),
                httpx.Response(503, headers={"retry-after": "900"}),
                httpx.Response(200, json=anthropic_reply("{}")),
            ]
        )

        outcome = _send(entry("claude-haiku-5-5"), sleeps)

    assert outcome.attempts == 3
    assert sleeps == [7.0, 60.0]
    assert [retry_delay(1, None), retry_delay(2, None)] == [2.0, 6.0]
    assert retry_delay(1, "soon") == 2.0


def test_after_two_retries_the_error_is_reported_and_nothing_more_is_sent() -> None:
    sleeps: list[float] = []
    with respx.mock() as router:
        route = router.post(OPENAI_URL).respond(
            500, json={"error": {"message": "server\n error"}}
        )

        outcome = _send(entry("gpt-6-luna"), sleeps)

    assert route.call_count == MAX_RETRIES + 1 == 3
    assert outcome.reply is None
    assert outcome.error == "HTTP 500: server error"
    assert len(sleeps) == 2


@pytest.mark.parametrize("status", [400, 401, 403, 404])
def test_a_client_error_is_not_tried_again(status: int) -> None:
    with respx.mock() as router:
        route = router.post(ANTHROPIC_URL).respond(
            status, json={"type": "error", "error": {"type": "invalid_request_error"}}
        )

        outcome = _send(entry("claude-haiku-5-5"))

    assert route.call_count == 1
    assert outcome.error == f"HTTP {status}: invalid_request_error"


def test_a_timeout_is_an_error_and_is_not_tried_again() -> None:
    with respx.mock() as router:
        route = router.post(OPENAI_URL).mock(side_effect=httpx.ReadTimeout("slow"))

        outcome = _send(entry("gpt-6-luna"))

    assert route.call_count == 1
    assert outcome.reply is None
    assert outcome.error == "network: ReadTimeout"


@pytest.mark.parametrize(
    ("body", "line"),
    [
        ({"error": "plain words"}, "HTTP 400: plain words"),
        ({"errors": [{"message": "JSON Mode couldn't be met"}]}, "HTTP 400: JSON Mode"),
        ({"error": {}}, "HTTP 400"),
        ("not json", "HTTP 400"),
    ],
)
def test_an_error_line_is_the_status_and_the_providers_own_message(
    body: Any, line: str
) -> None:
    with respx.mock() as router:
        if isinstance(body, str):
            router.post(CLOUDFLARE_URL).respond(400, text=body)
        else:
            router.post(CLOUDFLARE_URL).respond(400, json=body)

        outcome = _send(entry("gemma-4-26b-cloudflare"))

    assert outcome.error is not None and outcome.error.startswith(line)


def test_a_provider_that_echoes_the_key_does_not_get_it_into_the_error_line() -> None:
    key = ENV["GEMINI_API_KEY"]
    account = ENV["CLOUDFLARE_ACCOUNT_ID"]
    with respx.mock() as router:
        router.post(gemini_url("gemini-helium")).respond(
            400, json={"error": {"message": f"API key {key} is not valid", "code": 400}}
        )
        router.post(CLOUDFLARE_URL).respond(
            403, json={"errors": [{"message": f"account {account} may not"}]}
        )

        google = _send(entry("gemini-helium"))
        cloudflare = _send(entry("gemma-4-26b-cloudflare"))

    assert google.error == "HTTP 400: API key [secret] is not valid"
    assert cloudflare.error == "HTTP 403: account [secret] may not"


def test_a_long_provider_message_is_cut_short() -> None:
    with respx.mock() as router:
        router.post(OPENAI_URL).respond(400, json={"error": {"message": "x" * 5000}})

        outcome = _send(entry("gpt-6-luna"))

    assert outcome.error is not None and len(outcome.error) == len("HTTP 400: ") + 200
