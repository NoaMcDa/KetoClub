"""The price table: every model that can be asked for facts, and its price.

``prices.json`` beside this file is the only place a price, a model id, a
base URL or the name of a key's environment variable is written. The owner
edits it; nothing else holds one. Each entry is dated and names
the page its price was read on.

An entry never holds a key. ``key_env`` names the environment variable the
key is read from when a request is sent (:mod:`app.facts_model.providers`).
"""

import json
from collections.abc import Mapping
from dataclasses import dataclass
from pathlib import Path
from typing import Any, Final, Literal, cast, get_args

PRICES_PATH: Final = Path(__file__).with_name("prices.json")
"""The committed price table."""

Provider = Literal[
    "gemini", "google-cloud", "google-cloud-anthropic", "anthropic", "openai"
]
"""The kinds of API: Google's with a key, the same models through the
server's own Google Cloud project with no key (D75), Anthropic's models
through that project (D81), Anthropic's Messages API, and any endpoint that
speaks OpenAI's chat-completions shape."""

_OWN_PROJECT: Final = ("google-cloud", "google-cloud-anthropic")

_CACHING: Final = ("anthropic", "google-cloud-anthropic")
"""The APIs a request can ask to keep its instructions."""

JsonMode = Literal["schema", "object", "none"]
"""How a model is held to JSON: the provider's schema-constrained output, a
JSON-object mode with no schema, or the prompt alone."""

_PROVIDERS: Final = get_args(Provider)
_JSON_MODES: Final = get_args(JsonMode)
_TOKENS_PARAMS: Final = ("max_completion_tokens", "max_tokens")
_SYSTEM_ROLES: Final = ("system", "developer")


class PriceTableError(ValueError):
    """The price table cannot be used; the message names the entry and the
    key, never a secret (the table holds none)."""


@dataclass(frozen=True)
class ModelEntry:
    """One model of the price table."""

    name: str
    """The handle ``--models`` takes; unique in the table."""

    label: str
    """The name the report shows."""

    company: str
    """Who receives the text sent, as the app's privacy text names them
    (#812): not always the maker of the model."""

    provider: Provider
    """Which kind of API serves it."""

    model: str
    """The model id sent to the API."""

    id_unverified: bool
    """Whether ``model`` could not be confirmed on the provider's own pages."""

    base_url: str
    """The API's base URL; ``{NAME}`` is filled from the environment variable
    ``NAME`` when a request is sent (an account id in the path)."""

    key_env: str | None
    """The environment variable holding the key; ``None`` for an endpoint
    that needs none (a local server, or the server's own project)."""

    input_usd_per_mtok: float
    """US dollars per 1,000,000 input tokens."""

    output_usd_per_mtok: float
    """US dollars per 1,000,000 output tokens, thinking included."""

    long_prompt_tokens: int | None
    """The prompt length, in tokens, from which the two prices below are
    charged for the whole request; ``None`` when the length changes nothing."""

    long_input_usd_per_mtok: float | None
    """The price of input for such a prompt."""

    long_output_usd_per_mtok: float | None
    """The price of output for such a prompt."""

    cache_write_usd_per_mtok: float | None
    """The price of input that the provider keeps for five minutes (prompt
    caching); ``None`` when no request asks it to keep any."""

    cache_read_usd_per_mtok: float | None
    """The price of input it still had."""

    batch_input_usd_per_mtok: float | None
    """The batch price of input, when the provider lists one."""

    batch_output_usd_per_mtok: float | None
    """The batch price of output, when the provider lists one."""

    json_mode: JsonMode
    """How the model is held to JSON."""

    effort: str | None
    """The thinking or reasoning level sent by default: the lowest the
    provider documents. ``None`` sends nothing."""

    effort_values: tuple[str, ...]
    """The levels the provider documents; empty when it documents none."""

    max_tokens_param: str
    """The request key that caps output on an OpenAI-shaped endpoint."""

    system_role: str
    """The role of the instructions on an OpenAI-shaped endpoint."""

    reads_photos: bool
    """Whether it is the one model the server may ask to copy menu photographs
    (D107, :func:`photo_reader`)."""

    note: str
    """What the owner should know before choosing it."""

    price_source: str
    """The page the price was read on."""

    id_source: str
    """The page the model id was read on."""

    date_read: str
    """When both were read, ``YYYY-MM-DD``."""

    @property
    def caches(self) -> bool:
        """Whether the table has the prices of prompt caching."""
        return self.cache_write_usd_per_mtok is not None

    @property
    def own_project(self) -> bool:
        """Whether it is asked through the server's own Google Cloud project,
        with the server's identity and no key (D75, D81)."""
        return self.provider in _OWN_PROJECT


def _text(raw: dict[str, Any], key: str, name: str) -> str:
    value = raw.get(key)
    if not isinstance(value, str) or not value.strip():
        raise PriceTableError(f"{name}: '{key}' must be a non-empty string")
    return value


def _price(raw: dict[str, Any], key: str, name: str) -> float:
    value = raw.get(key)
    if isinstance(value, bool) or not isinstance(value, int | float) or value < 0:
        raise PriceTableError(f"{name}: '{key}' must be a number, 0 or more")
    return float(value)


def _optional_price(raw: dict[str, Any], key: str, name: str) -> float | None:
    return None if raw.get(key) is None else _price(raw, key, name)


def _choice(
    raw: dict[str, Any], key: str, name: str, allowed: tuple[str, ...], default: str
) -> str:
    value = raw.get(key, default)
    if value not in allowed:
        raise PriceTableError(f"{name}: '{key}' must be one of {', '.join(allowed)}")
    return cast(str, value)


def _long_prompt(
    raw: dict[str, Any], name: str
) -> tuple[int, float, float] | tuple[None, None, None]:
    """The length a dearer price starts at, and that price: all three or
    none, and never below the ordinary price."""
    tokens = raw.get("long_prompt_tokens")
    prices = [
        (_optional_price(raw, f"long_{key}", name), _price(raw, key, name))
        for key in ("input_usd_per_mtok", "output_usd_per_mtok")
    ]
    if tokens is None and all(long is None for long, _ in prices):
        return None, None, None
    if isinstance(tokens, bool) or not isinstance(tokens, int) or tokens <= 0:
        raise PriceTableError(f"{name}: 'long_prompt_tokens' must be a whole number")
    (long_in, usual_in), (long_out, usual_out) = prices
    if long_in is None or long_out is None:
        raise PriceTableError(f"{name}: give both long-prompt prices")
    if long_in < usual_in or long_out < usual_out:
        raise PriceTableError(f"{name}: a long prompt cannot cost less")
    return tokens, long_in, long_out


def _check_own_project(raw: dict[str, Any], name: str) -> None:
    """The rules of a model asked with the server's own identity (D75). A
    price of 0 would pass the money cap uncounted, so it is refused."""
    if raw.get("key_env") is not None:
        raise PriceTableError(f"{name}: a model of the server's project needs no key")
    if not _text(raw, "base_url", name).startswith("https://"):
        raise PriceTableError(f"{name}: 'base_url' must be https, it gets a token")
    for key in ("input_usd_per_mtok", "output_usd_per_mtok"):
        if _price(raw, key, name) == 0:
            raise PriceTableError(f"{name}: '{key}' is 0, and this is never free")


def _entry(raw: object, position: int) -> ModelEntry:
    if not isinstance(raw, dict):
        raise PriceTableError(f"models[{position}]: must be an object")
    name = _text(raw, "name", f"models[{position}]")
    provider = _choice(raw, "provider", name, _PROVIDERS, "")
    values = raw.get("effort_values", [])
    if not isinstance(values, list) or not all(isinstance(v, str) for v in values):
        raise PriceTableError(f"{name}: 'effort_values' must be a list of strings")
    effort = raw.get("effort")
    if effort is not None and not isinstance(effort, str):
        raise PriceTableError(f"{name}: 'effort' must be a string or null")
    if effort is not None and values and effort not in values:
        raise PriceTableError(f"{name}: 'effort' is not one of its 'effort_values'")
    key_env = raw.get("key_env")
    if key_env is not None and (not isinstance(key_env, str) or not key_env):
        raise PriceTableError(f"{name}: 'key_env' must be a name or null")
    if provider in _OWN_PROJECT:
        _check_own_project(raw, name)
    batch_in = _optional_price(raw, "batch_input_usd_per_mtok", name)
    batch_out = _optional_price(raw, "batch_output_usd_per_mtok", name)
    if (batch_in is None) != (batch_out is None):
        raise PriceTableError(f"{name}: give both batch prices or neither")
    cache_write = _optional_price(raw, "cache_write_usd_per_mtok", name)
    cache_read = _optional_price(raw, "cache_read_usd_per_mtok", name)
    if (cache_write is None) != (cache_read is None):
        raise PriceTableError(f"{name}: give both cache prices or neither")
    if cache_write is not None and provider not in _CACHING:
        raise PriceTableError(f"{name}: no request can ask '{provider}' to cache")
    long_tokens, long_in, long_out = _long_prompt(raw, name)
    return ModelEntry(
        name=name,
        label=_text(raw, "label", name),
        company=_text(raw, "company", name),
        provider=cast(Provider, provider),
        model=_text(raw, "model", name),
        id_unverified=raw.get("id_unverified") is True,
        base_url=_text(raw, "base_url", name),
        key_env=key_env,
        input_usd_per_mtok=_price(raw, "input_usd_per_mtok", name),
        output_usd_per_mtok=_price(raw, "output_usd_per_mtok", name),
        long_prompt_tokens=long_tokens,
        long_input_usd_per_mtok=long_in,
        long_output_usd_per_mtok=long_out,
        cache_write_usd_per_mtok=cache_write,
        cache_read_usd_per_mtok=cache_read,
        batch_input_usd_per_mtok=batch_in,
        batch_output_usd_per_mtok=batch_out,
        json_mode=cast(
            JsonMode, _choice(raw, "json_mode", name, _JSON_MODES, "schema")
        ),
        effort=effort,
        effort_values=tuple(values),
        max_tokens_param=_choice(
            raw, "max_tokens_param", name, _TOKENS_PARAMS, "max_completion_tokens"
        ),
        system_role=_choice(raw, "system_role", name, _SYSTEM_ROLES, "system"),
        reads_photos=raw.get("reads_photos") is True,
        note=str(raw.get("note", "")),
        price_source=_text(raw, "price_source", name),
        id_source=_text(raw, "id_source", name),
        date_read=_text(raw, "date_read", name),
    )


def load_prices(path: Path = PRICES_PATH) -> dict[str, ModelEntry]:
    """The table at ``path`` as entries by name, in the file's order.

    Raises :class:`PriceTableError` when the file is missing, is not JSON,
    or an entry breaks a rule.
    """
    try:
        raw = json.loads(path.read_text(encoding="utf-8"))
    except OSError as error:
        raise PriceTableError(f"cannot read the price table: {path}") from error
    except ValueError as error:
        raise PriceTableError(f"the price table is not JSON: {path}") from error
    models = raw.get("models") if isinstance(raw, dict) else None
    if not isinstance(models, list) or not models:
        raise PriceTableError("the price table needs a non-empty 'models' list")
    entries: dict[str, ModelEntry] = {}
    for position, item in enumerate(models):
        entry = _entry(item, position)
        if entry.name in entries:
            raise PriceTableError(f"{entry.name}: the name is in the table twice")
        entries[entry.name] = entry
    return entries


def pick(table: dict[str, ModelEntry], names: list[str]) -> list[ModelEntry]:
    """The entries ``names`` asks for, in that order, each once.

    Raises :class:`PriceTableError` naming the first one the table lacks.
    """
    picked: list[ModelEntry] = []
    for name in names:
        if name not in table:
            known = ", ".join(table)
            raise PriceTableError(f"unknown model '{name}'; the table has: {known}")
        if table[name] not in picked:
            picked.append(table[name])
    return picked


def effort_for(entry: ModelEntry, override: str | None) -> str | None:
    """The level to send to ``entry``: ``override`` when given, else the
    table's default.

    Raises :class:`PriceTableError` when the model documents levels and
    ``override`` is not one, or documents no control at all.
    """
    if override is None:
        return entry.effort
    if not entry.effort_values:
        raise PriceTableError(
            f"{entry.name}: the table lists no effort level for it "
            "('effort_values'), so --effort cannot set one"
        )
    if override not in entry.effort_values:
        allowed = ", ".join(entry.effort_values)
        raise PriceTableError(f"{entry.name}: effort must be one of {allowed}")
    return override


def photo_reader(table: Mapping[str, ModelEntry]) -> ModelEntry:
    """The one entry marked ``reads_photos`` (D107). The owner chose it after
    a comparison (#923), so another one is a change of the table and not a
    setting. None, or more than one, is a :class:`PriceTableError`."""
    marked = [entry for entry in table.values() if entry.reads_photos]
    if len(marked) != 1:
        raise PriceTableError(
            f"exactly one model must have reads_photos, and {len(marked)} do"
        )
    return marked[0]
