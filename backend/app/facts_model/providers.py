"""One request to one model, over plain ``httpx``, for three kinds of API.

Each kind is a body builder, a place to send it and a reply reader. The
bake-off's :func:`send` posts any of them with a timeout and at most two
retries; the server's :func:`send_once` posts it once and says whether the
bill is known, because the server reserves money for each request. No
provider's SDK is used. The request shapes come from the providers' own
pages, read on 2026-12-22 and named beside each builder; **no request was
ever sent to a real API while this was written**, so the first real run is
the first test of every shape (``docs/FACT_BAKEOFF.md``, "Not verified").

The cheap models think before they answer and bill the thinking as output.
Every builder therefore sends the thinking or reasoning level the price
table gives for the model, which is the lowest its provider documents, and
the reply reader counts thinking tokens into the billed output.

**Keys.** A key is read from the environment when a request is sent, goes
into one header, and is never returned, logged or put in an error: an error
line is built from the status and the provider's own message, with every
secret this request used replaced by ``[secret]``. A key never goes in a URL.

**No key** (``google-cloud``, D75; ``google-cloud-anthropic``, D81). The same
Google models, and Anthropic's, are also reached through the Google Cloud
project the server runs in. Such a request is signed
with the server's own identity: :func:`send_once` asks the instance's
metadata server for the project's id and a short-lived token right before
each request, and keeps neither. Nothing is asked when the module is imported
or an extractor is built, and only the server can send one: anywhere else
there is no such identity.
"""

import asyncio
import re
import time
from collections.abc import Callable, Mapping
from dataclasses import dataclass, field
from typing import Any, Final

import httpx

from app.facts_model.prices import ModelEntry
from app.facts_model.schema import Schema, wire_schema

MAX_RETRIES: Final = 2
"""How many times a request is sent again after a 429 or a 5xx."""

ANTHROPIC_VERSION: Final = "2026-10-21"
"""The current version of Anthropic's API: the ``anthropic-version`` header,
or a field of the body through Google Cloud."""

_CLOUD_LOCATION: Final = "global"
"""Where a model of the server's project answers: the global endpoint, whose
prices the table holds (another's are 10% higher). Google does not promise
which country it answers from."""

_CLOUD_MODELS: Final = {
    "google-cloud": "publishers/google/models/{model}:generateContent",
    "google-cloud-anthropic": "publishers/anthropic/models/{model}:rawPredict",
}
"""The end of the address of a model of the server's project."""

METADATA_HOST: Final = "metadata.google.internal"
"""Where a program on Google Cloud asks who it is."""

_METADATA: Final = f"http://{METADATA_HOST}/computeMetadata/v1"
"""The instance's metadata server, which answers inside Google Cloud only
(https://docs.cloud.google.com/run/docs/securing/service-identity and
https://docs.cloud.google.com/compute/docs/metadata/querying-metadata, read
2026-12-23)."""

_METADATA_SECONDS: Final = 5.0
_PROJECT_ID: Final = re.compile(r"[a-z0-9][a-z0-9.:-]*")

_MAX_RETRY_WAIT: Final = 60.0
_ERROR_CHARS: Final = 200


class MissingSecret(Exception):
    """Something a request is signed with is missing; the message names the
    environment variable, which is not a secret, or says that only the
    server can sign it."""


class _NoIdentity(Exception):
    """The metadata server gave no usable project or token."""


@dataclass(frozen=True)
class Identity:
    """Who the server is to Google Cloud, for one request."""

    project: str = field(repr=False)
    token: str = field(repr=False)


@dataclass(frozen=True)
class RequestSettings:
    """What a request asks of a model besides the text."""

    effort: str | None
    """The thinking or reasoning level; ``None`` sends none."""

    max_output_tokens: int
    """The cap on output, thinking included."""

    cache_system: bool = False
    """Whether to ask the provider to keep the instructions for the next
    requests. Only Anthropic's requests can; the others leave it out."""


@dataclass(frozen=True)
class Reply:
    """What a model answered, and what the provider billed for it."""

    text: str | None
    """The answer's text; ``None`` when the reply holds none."""

    stop: str
    """``complete``, ``truncated`` (the output cap was hit), ``refused``, or
    the provider's own word for anything else."""

    input_tokens: int
    """Billed input tokens, as the provider counted them."""

    output_tokens: int
    """Billed output tokens, thinking included."""

    thinking_tokens: int | None
    """The thinking part of the output, where the provider reports it."""

    usage_reported: bool
    """Whether the reply carried a token count at all."""

    cache_write_tokens: int = 0
    """The part of :attr:`input_tokens` the provider now keeps."""

    cache_read_tokens: int = 0
    """The part of :attr:`input_tokens` it still had."""


@dataclass(frozen=True)
class Outcome:
    """How one request ended: a reply, or an error line."""

    reply: Reply | None
    error: str | None
    seconds: float
    """How long the last attempt took."""

    attempts: int
    """How many times the request was sent."""

    status: int | None = None
    """The HTTP status of the last attempt; ``None`` when none came."""

    retry_after: str | None = None
    """The provider's ``retry-after``, when it sent one."""

    timed_out: bool = False
    """Whether the time given ran out."""

    bill_unknown: bool = False
    """Whether the provider may have billed for a request whose price nobody
    learned (:func:`send_once` only)."""


# --- the three request bodies --------------------------------------------------


def _anthropic_body(
    entry: ModelEntry, system: str, user: str, schema: Schema, ask: RequestSettings
) -> dict[str, Any]:
    """Anthropic's Messages API.

    Shape from https://platform.claude.com/docs/en/build-with-claude/structured-outputs
    (``output_config.format`` with ``type: json_schema``) and the effort
    parameter, ``output_config.effort``. Thinking is adaptive and on by
    default on the current models, so effort is the lever; no sampling
    parameter is sent, because the current API version refuses them.

    ``cache_control`` on the instructions keeps them, and what comes before
    them, for five minutes
    (https://platform.claude.com/docs/en/build-with-claude/prompt-caching).
    """
    config: dict[str, Any] = {}
    if ask.effort is not None:
        config["effort"] = ask.effort
    if entry.json_mode == "schema":
        config["format"] = {"type": "json_schema", "schema": wire_schema(schema)}
    body: dict[str, Any] = {
        "model": entry.model,
        "max_tokens": ask.max_output_tokens,
        "system": [
            {"type": "text", "text": system, "cache_control": {"type": "ephemeral"}}
        ]
        if ask.cache_system
        else system,
        "messages": [{"role": "user", "content": user}],
    }
    if config:
        body["output_config"] = config
    return body


def _cloud_anthropic_body(
    entry: ModelEntry, system: str, user: str, schema: Schema, ask: RequestSettings
) -> dict[str, Any]:
    """Anthropic's Messages API through Google Cloud.

    By https://platform.claude.com/docs/en/build-with-claude/claude-models-on-google-cloud/google-managed
    (read 2026-12-23) it is the same request but for two things: the address
    names the model and the body does not, and the version is a field of the
    body, not a header. It names structured outputs and thinking among what
    works there, and does not name the effort parameter.
    """
    body = _anthropic_body(entry, system, user, schema, ask)
    del body["model"]
    return {"anthropic_version": ANTHROPIC_VERSION, **body}


def _gemini_body(
    entry: ModelEntry, system: str, user: str, schema: Schema, ask: RequestSettings
) -> dict[str, Any]:
    """Google's ``generateContent``.

    Shape from https://ai.google.dev/gemini-api/docs/generate-content/structured-output
    and https://ai.google.dev/gemini-api/docs/generate-content/thinking
    (``generationConfig.thinkingConfig.thinkingLevel``). The field names
    used here (``systemInstruction``, ``responseMimeType``,
    ``responseJsonSchema``, ``maxOutputTokens``, ``thinkingConfig``) were
    also accepted by the live API's own request check, which runs before
    the key is looked at (a request with no key, 2026-12-22).

    ``google-cloud`` takes the same fields, by Google's reference of its own
    Python client (the page is in ``docs/decisions/D75.md``, read
    2026-12-23). That page marks ``responseMimeType`` and
    ``responseJsonSchema`` deprecated in favour of ``responseFormat``, whose
    shape could not be read, so the documented older pair is sent.
    """
    config: dict[str, Any] = {"maxOutputTokens": ask.max_output_tokens}
    if entry.json_mode != "none":
        config["responseMimeType"] = "application/json"
    if entry.json_mode == "schema":
        config["responseJsonSchema"] = wire_schema(schema)
    if ask.effort is not None:
        config["thinkingConfig"] = {"thinkingLevel": ask.effort}
    return {
        "systemInstruction": {"parts": [{"text": system}]},
        "contents": [{"role": "user", "parts": [{"text": user}]}],
        "generationConfig": config,
    }


def _openai_body(
    entry: ModelEntry, system: str, user: str, schema: Schema, ask: RequestSettings
) -> dict[str, Any]:
    """Any endpoint that speaks OpenAI's chat completions.

    Shape from https://developers.openai.com/api/reference/resources/chat/subresources/completions/methods/create/
    and https://developers.openai.com/api/docs/guides/structured-outputs
    (``response_format`` with ``json_schema``, ``strict``);
    ``reasoning_effort`` is also DeepSeek's name for it
    (https://api-docs.deepseek.com/api/create-chat-completion/). The key
    that caps output and the role of the instructions differ between
    servers, so the price table names both.
    """
    body: dict[str, Any] = {
        "model": entry.model,
        "messages": [
            {"role": entry.system_role, "content": system},
            {"role": "user", "content": user},
        ],
        entry.max_tokens_param: ask.max_output_tokens,
    }
    if ask.effort is not None:
        body["reasoning_effort"] = ask.effort
    if entry.json_mode == "schema":
        body["response_format"] = {
            "type": "json_schema",
            "json_schema": {
                "name": "dish_facts",
                "strict": True,
                "schema": wire_schema(schema, strict=True),
            },
        }
    elif entry.json_mode == "object":
        body["response_format"] = {"type": "json_object"}
    return body


_BODIES: Final = {
    "anthropic": _anthropic_body,
    "gemini": _gemini_body,
    "google-cloud": _gemini_body,
    "google-cloud-anthropic": _cloud_anthropic_body,
    "openai": _openai_body,
}


def build_body(
    entry: ModelEntry, system: str, user: str, schema: Schema, ask: RequestSettings
) -> dict[str, Any]:
    """The JSON body of one request to ``entry``. It holds no secret, so a
    dry run may print it."""
    return _BODIES[entry.provider](entry, system, user, schema, ask)


# --- where it goes ---------------------------------------------------------------


def _secret(env: Mapping[str, str], name: str) -> str:
    value = env.get(name, "").strip()
    if not value:
        raise MissingSecret(f"the environment variable {name} is not set")
    return value


def url_template(entry: ModelEntry) -> str:
    """Where a request to ``entry`` goes, with any ``{NAME}`` of the base
    URL left unfilled: safe to print."""
    base = entry.base_url.rstrip("/")
    if entry.provider == "anthropic":
        return f"{base}/v1/messages"
    if entry.provider == "gemini":
        return f"{base}/v1beta/models/{entry.model}:generateContent"
    if entry.own_project:
        path = _CLOUD_MODELS[entry.provider].replace("{model}", entry.model)
        return f"{base}/v1/projects/{{project}}/locations/{_CLOUD_LOCATION}/{path}"
    return f"{base}/chat/completions"


def _placeholders(template: str) -> list[str]:
    names: list[str] = []
    for piece in template.split("{")[1:]:
        name = piece.split("}", 1)[0]
        if "}" in piece and name.isidentifier():
            names.append(name)
    return names


def can_sign(entry: ModelEntry, env: Mapping[str, str]) -> bool:
    """Whether the server has what a request to ``entry`` is signed with. It
    asks nobody: the server's own identity is taken to be there, and a
    request without one fails before it costs anything."""
    if entry.own_project:
        return True
    try:
        destination(entry, env)
    except MissingSecret:
        return False
    return True


def destination(
    entry: ModelEntry, env: Mapping[str, str], identity: Identity | None = None
) -> tuple[str, dict[str, str], list[str]]:
    """The URL, the headers and the secrets of a request to ``entry``.

    Raises :class:`MissingSecret` when the key, or a variable the base URL
    names, is not in ``env``, or when the model needs the server's own
    ``identity`` and there is none.
    """
    url = url_template(entry)
    if entry.own_project:
        if identity is None:
            raise MissingSecret(
                f"{entry.name} is asked with the server's own identity on Google "
                "Cloud, which this program does not have"
            )
        return (
            url.replace("{project}", identity.project),
            {
                "content-type": "application/json",
                "authorization": f"Bearer {identity.token}",
            },
            [identity.token, identity.project],
        )
    secrets: list[str] = []
    for name in _placeholders(url):
        value = _secret(env, name)
        secrets.append(value)
        url = url.replace("{" + name + "}", value)
    headers = {"content-type": "application/json"}
    if entry.key_env is not None:
        key = _secret(env, entry.key_env)
        secrets.append(key)
        if entry.provider == "anthropic":
            headers["x-api-key"] = key
        elif entry.provider == "gemini":
            headers["x-goog-api-key"] = key
        else:
            headers["authorization"] = f"Bearer {key}"
    if entry.provider == "anthropic":
        headers["anthropic-version"] = ANTHROPIC_VERSION
    return url, headers, secrets


# --- reading a reply -------------------------------------------------------------


def _dict(value: object) -> dict[str, Any]:
    return value if isinstance(value, dict) else {}


def _list(value: object) -> list[Any]:
    return value if isinstance(value, list) else []


def _count(value: object) -> int:
    if isinstance(value, bool) or not isinstance(value, int) or value < 0:
        return 0
    return value


def _stop(word: object, known: dict[str, str]) -> str:
    return known.get(str(word), str(word))


def _read_anthropic(payload: dict[str, Any]) -> Reply:
    """``content`` blocks, ``stop_reason`` and ``usage``. A reply can open
    with thinking blocks, so the answer is the last text block. Thinking is
    inside ``output_tokens`` and is not reported apart."""
    texts = [
        block["text"]
        for block in _list(payload.get("content"))
        if _dict(block).get("type") == "text" and isinstance(block.get("text"), str)
    ]
    usage = _dict(payload.get("usage"))
    written = _count(usage.get("cache_creation_input_tokens"))
    read = _count(usage.get("cache_read_input_tokens"))
    return Reply(
        text=texts[-1] if texts else None,
        stop=_stop(
            payload.get("stop_reason"),
            {"end_turn": "complete", "max_tokens": "truncated", "refusal": "refused"},
        ),
        input_tokens=_count(usage.get("input_tokens")) + written + read,
        output_tokens=_count(usage.get("output_tokens")),
        thinking_tokens=None,
        usage_reported="output_tokens" in usage,
        cache_write_tokens=written,
        cache_read_tokens=read,
    )


def _read_gemini(payload: dict[str, Any]) -> Reply:
    """``candidates[0].content.parts`` and ``usageMetadata``
    (https://ai.google.dev/api/generate-content). Thinking is counted apart
    from the answer (``thoughtsTokenCount``) and billed as output, so the
    billed output is the two together."""
    candidates = _list(payload.get("candidates"))
    first = _dict(candidates[0]) if candidates else {}
    parts = _list(_dict(first.get("content")).get("parts"))
    texts = [
        part["text"]
        for part in parts
        if isinstance(_dict(part).get("text"), str) and not part.get("thought")
    ]
    if candidates:
        stop = _stop(
            first.get("finishReason"), {"STOP": "complete", "MAX_TOKENS": "truncated"}
        )
    else:
        blocked = _dict(payload.get("promptFeedback")).get("blockReason")
        stop = "refused" if blocked else "empty"
    usage = _dict(payload.get("usageMetadata"))
    thoughts = usage.get("thoughtsTokenCount")
    return Reply(
        text="".join(texts) if texts else None,
        stop=stop,
        input_tokens=_count(usage.get("promptTokenCount")),
        output_tokens=_count(usage.get("candidatesTokenCount")) + _count(thoughts),
        thinking_tokens=_count(thoughts) if thoughts is not None else None,
        usage_reported="promptTokenCount" in usage,
    )


def _read_openai(payload: dict[str, Any]) -> Reply:
    """``choices[0].message`` and ``usage``. ``completion_tokens`` is what
    is billed as output; ``completion_tokens_details.reasoning_tokens`` is
    the thinking part of it where the server reports one."""
    choices = _list(payload.get("choices"))
    first = _dict(choices[0]) if choices else {}
    message = _dict(first.get("message"))
    content = message.get("content")
    stop = _stop(
        first.get("finish_reason") if choices else "empty",
        {"stop": "complete", "length": "truncated"},
    )
    if message.get("refusal"):
        stop = "refused"
    usage = _dict(payload.get("usage"))
    details = _dict(usage.get("completion_tokens_details"))
    thinking = details.get("reasoning_tokens")
    return Reply(
        text=content if isinstance(content, str) and content else None,
        stop=stop,
        input_tokens=_count(usage.get("prompt_tokens")),
        output_tokens=_count(usage.get("completion_tokens")),
        thinking_tokens=_count(thinking) if thinking is not None else None,
        usage_reported="prompt_tokens" in usage,
    )


_READERS: Final = {
    "anthropic": _read_anthropic,
    "gemini": _read_gemini,
    "google-cloud": _read_gemini,
    "google-cloud-anthropic": _read_anthropic,
    "openai": _read_openai,
}


def read_reply(entry: ModelEntry, payload: object) -> Reply:
    """A provider's JSON reply as a :class:`Reply`. Never raises: a reply
    in an unexpected shape reads as no text and no tokens."""
    return _READERS[entry.provider](_dict(payload))


# --- sending ---------------------------------------------------------------------


def _redact(text: str, secrets: list[str]) -> str:
    for secret in secrets:
        text = text.replace(secret, "[secret]")
    return text


def _error_line(response: httpx.Response, secrets: list[str]) -> str:
    """``HTTP <status>`` and the provider's own message, cut short."""
    detail: object = ""
    try:
        payload = _dict(response.json())
    except ValueError:
        payload = {}
    error = payload.get("error")
    if isinstance(error, dict):
        detail = error.get("message") or error.get("type") or ""
    elif isinstance(error, str):
        detail = error
    elif _list(payload.get("errors")):
        detail = _dict(payload["errors"][0]).get("message") or ""
    line = f"HTTP {response.status_code}"
    if isinstance(detail, str) and detail:
        line += f": {' '.join(detail.split())[:_ERROR_CHARS]}"
    return _redact(line, secrets)


def retry_delay(attempt: int, retry_after: str | None) -> float:
    """Seconds to wait after failed attempt number ``attempt`` (from 1):
    the server's ``retry-after`` when it is a number, else 2 then 6; never
    more than a minute."""
    try:
        wait = float(retry_after) if retry_after is not None else -1.0
    except ValueError:
        wait = -1.0
    if wait < 0:
        wait = 2.0 * 3 ** (attempt - 1)
    return min(wait, _MAX_RETRY_WAIT)


def send(
    client: httpx.Client,
    entry: ModelEntry,
    body: dict[str, Any],
    env: Mapping[str, str],
    *,
    timeout: float,
    sleep: Callable[[float], None] = time.sleep,
    clock: Callable[[], float] = time.perf_counter,
) -> Outcome:
    """Posts ``body`` to ``entry`` and reads the reply.

    A 429 or a 5xx is tried again, at most :data:`MAX_RETRIES` times, after
    :func:`retry_delay`. A timeout or a network error is not: the provider
    may have answered and billed. Raises :class:`MissingSecret` before
    anything is sent when the key is not in ``env``; raises nothing else.
    """
    url, headers, secrets = destination(entry, env)
    attempts = 0
    while True:
        attempts += 1
        started = clock()
        try:
            response = client.post(url, headers=headers, json=body, timeout=timeout)
        except httpx.HTTPError as error:
            return Outcome(
                reply=None,
                error=f"network: {type(error).__name__}",
                seconds=clock() - started,
                attempts=attempts,
            )
        seconds = clock() - started
        status = response.status_code
        if (status == 429 or status >= 500) and attempts <= MAX_RETRIES:
            sleep(retry_delay(attempts, response.headers.get("retry-after")))
            continue
        if status != 200:
            return Outcome(None, _error_line(response, secrets), seconds, attempts)
        try:
            payload = response.json()
        except ValueError:
            return Outcome(None, "the reply was not JSON", seconds, attempts)
        return Outcome(read_reply(entry, payload), None, seconds, attempts)


_NOT_STARTED: Final = (
    httpx.ConnectError,
    httpx.ConnectTimeout,
    httpx.PoolTimeout,
    httpx.LocalProtocolError,
    httpx.UnsupportedProtocol,
    httpx.InvalidURL,
    UnicodeError,
)
"""Errors raised before any of the request reached the provider: nothing can
have been billed."""

BUSY_STATUSES: Final = frozenset({429, 503, 529})
"""The answers that turn a request away before any work: over a rate limit,
or overloaded. Not billed, and worth asking again."""


async def _own_identity(client: httpx.AsyncClient) -> Identity:
    """The project this instance runs in and a token for its own service
    account, from the metadata server. Raises :class:`_NoIdentity`, which
    says nothing of the answer, when it gives no usable one."""

    async def read(path: str) -> httpx.Response:
        answer = await client.get(
            f"{_METADATA}/{path}",
            headers={"Metadata-Flavor": "Google"},
            timeout=_METADATA_SECONDS,
            follow_redirects=False,
        )
        if answer.status_code != 200:
            raise _NoIdentity
        return answer

    try:
        project = (await read("project/project-id")).text
        payload = (await read("instance/service-accounts/default/token")).json()
    except (httpx.HTTPError, ValueError) as error:
        raise _NoIdentity from error
    token = _dict(payload).get("access_token")
    if not _PROJECT_ID.fullmatch(project) or not isinstance(token, str) or not token:
        raise _NoIdentity
    return Identity(project=project, token=token)


async def send_once(
    client: httpx.AsyncClient,
    entry: ModelEntry,
    body: dict[str, Any],
    env: Mapping[str, str],
    *,
    timeout: float,
) -> Outcome:
    """Posts ``body`` to ``entry`` once and reads the reply, in at most
    ``timeout`` seconds as a whole.

    :attr:`Outcome.bill_unknown` is true when the request may have been
    billed and no token count came back: no answer in time, a connection lost
    after it was made, a 5xx that is not :data:`BUSY_STATUSES`, or a 200
    whose reply is not JSON or names no tokens. A redirect is never followed
    (it would carry the key to another address). Raises
    :class:`MissingSecret` before anything is sent when the key is not in
    ``env``, and nothing else. For a model of the server's project the
    identity is fetched here, inside ``timeout``; without one the model is not
    asked and nothing can have been billed.
    """
    started = time.perf_counter()

    def ended(**fields: Any) -> Outcome:
        fields.setdefault("reply", None)
        fields.setdefault("error", None)
        return Outcome(seconds=time.perf_counter() - started, attempts=1, **fields)

    identity: Identity | None = None
    if entry.own_project:
        try:
            async with asyncio.timeout(timeout):
                identity = await _own_identity(client)
        except TimeoutError:
            return ended(error="timeout: no identity", timed_out=True)
        except _NoIdentity:
            return ended(error="no identity from the metadata server")
        timeout -= time.perf_counter() - started
    url, headers, secrets = destination(entry, env, identity)
    try:
        async with asyncio.timeout(timeout):
            response = await client.post(
                url, headers=headers, json=body, timeout=timeout, follow_redirects=False
            )
    except _NOT_STARTED as error:
        return ended(error=f"network: {type(error).__name__}")
    except (TimeoutError, httpx.TimeoutException):
        return ended(error="timeout", timed_out=True, bill_unknown=True)
    except httpx.HTTPError as error:
        return ended(error=f"network: {type(error).__name__}", bill_unknown=True)
    status = response.status_code
    if status != 200:
        return ended(
            error=_error_line(response, secrets),
            status=status,
            retry_after=response.headers.get("retry-after"),
            bill_unknown=status >= 500 and status not in BUSY_STATUSES,
        )
    try:
        reply = read_reply(entry, response.json())
    except ValueError:
        return ended(error="the reply was not JSON", status=200, bill_unknown=True)
    # A request always has input: none counted is no count.
    counted = reply.usage_reported and reply.input_tokens > 0
    return ended(reply=reply, status=200, bill_unknown=not counted)
