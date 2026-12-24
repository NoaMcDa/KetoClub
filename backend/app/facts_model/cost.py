"""What a request costs, and a bound on it before it is sent.

The cost of a request that was sent is arithmetic on what the provider
billed: ``input tokens x input price + output tokens x output price``, with
prices per 1,000,000 tokens from the price table. Thinking tokens are part
of the output the reader already counted.

Before a request is sent nobody knows its tokens. :func:`estimate_tokens` is
a rough guess, for the bake-off's dry run and guard. :func:`ceiling_usd` is
not a guess but a bound, for the server's money cap, which must hold: no
tokenizer makes more tokens of a text than it has UTF-8 bytes, and a
provider never answers past the output cap the request names.
"""

import json
import math
from typing import Any, Final

from app.facts_model.prices import ModelEntry

MTOK: Final = 1_000_000

BYTES_PER_TOKEN: Final = 3
"""The guess: one token per three UTF-8 bytes. Hebrew letters are two
bytes each, so this gives about two tokens per three Hebrew letters and one
per three Latin ones. It is meant to err high for English and to be near
for Hebrew; the billed tokens are the truth."""


def usd(
    input_tokens: int, output_tokens: int, input_price: float, output_price: float
) -> float:
    """Dollars for the tokens, at prices per 1,000,000 tokens."""
    return (input_tokens * input_price + output_tokens * output_price) / MTOK


def request_usd(
    entry: ModelEntry,
    input_tokens: int,
    output_tokens: int,
    *,
    cache_write_tokens: int = 0,
    cache_read_tokens: int = 0,
) -> float:
    """Dollars for one request to ``entry`` at its standard prices, or at
    those of a long prompt when it is one. ``input_tokens`` is all of the
    input, the cached part included. A model with no cache prices is charged
    the ordinary price for that part."""
    input_price, output_price = entry.input_usd_per_mtok, entry.output_usd_per_mtok
    if (
        entry.long_prompt_tokens is not None
        and entry.long_input_usd_per_mtok is not None
        and entry.long_output_usd_per_mtok is not None
        and input_tokens >= entry.long_prompt_tokens
    ):
        input_price = entry.long_input_usd_per_mtok
        output_price = entry.long_output_usd_per_mtok
    total = usd(input_tokens, output_tokens, input_price, output_price)
    if (
        entry.cache_write_usd_per_mtok is None
        or entry.cache_read_usd_per_mtok is None
        or entry.input_usd_per_mtok == 0
    ):
        return total
    # The cache prices are shares of the input price, also for a long prompt.
    per_token = input_price / entry.input_usd_per_mtok / MTOK
    return (
        total
        + cache_write_tokens
        * (entry.cache_write_usd_per_mtok - entry.input_usd_per_mtok)
        * per_token
        + cache_read_tokens
        * (entry.cache_read_usd_per_mtok - entry.input_usd_per_mtok)
        * per_token
    )


def estimate_tokens(text: str) -> int:
    """A rough token count of ``text`` (:data:`BYTES_PER_TOKEN`)."""
    return math.ceil(len(text.encode("utf-8", "replace")) / BYTES_PER_TOKEN)


def ceiling_usd(
    entry: ModelEntry,
    body: dict[str, Any],
    max_output: int,
    *,
    cached: bool = False,
    image_tokens: int = 0,
) -> float:
    """The most a request with this ``body`` can cost: a token for every
    byte of it (the instructions, the dishes, any schema) and the whole
    output cap, thinking included. For one that asks the provider to keep the
    instructions (``cached``), all of its input at the price of keeping it,
    when that is the dearer one. A picture costs by its size and not by its
    bytes: ``image_tokens`` is the most the request's pictures can cost, and
    ``body`` is then the body without them."""
    sent = len(json.dumps(body, ensure_ascii=False).encode("utf-8", "replace"))
    sent += image_tokens
    plain = request_usd(entry, sent, max_output)
    if not cached:
        return plain
    return max(plain, request_usd(entry, sent, max_output, cache_write_tokens=sent))
