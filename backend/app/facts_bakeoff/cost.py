"""What a request costs, and a guess at it before it is sent.

The cost of a request that was sent is arithmetic on what the provider
billed: ``input tokens x input price + output tokens x output price``, with
prices per 1,000,000 tokens from the price table. Thinking tokens are part
of the output the reader already counted.

Before a request is sent nobody knows its tokens, and tokenizers differ by
model (and count Hebrew very differently), so :func:`estimate_tokens` is a
deliberately rough guess used for two things only: the ``--dry-run`` table
and the ``--max-usd`` guard. It is never shown as a measurement.
"""

import math
from dataclasses import dataclass
from typing import Final

from app.facts_bakeoff.prices import ModelEntry

MTOK: Final = 1_000_000

BYTES_PER_TOKEN: Final = 3
"""The guess: one token per three UTF-8 bytes. Hebrew letters are two
bytes each, so this gives about two tokens per three Hebrew letters and one
per three Latin ones. It is meant to err high for English and to be near
for Hebrew; the report's billed tokens are the truth."""


def usd(
    input_tokens: int, output_tokens: int, input_price: float, output_price: float
) -> float:
    """Dollars for the tokens, at prices per 1,000,000 tokens."""
    return (input_tokens * input_price + output_tokens * output_price) / MTOK


def request_usd(entry: ModelEntry, input_tokens: int, output_tokens: int) -> float:
    """Dollars for one request to ``entry`` at its standard prices."""
    return usd(
        input_tokens,
        output_tokens,
        entry.input_usd_per_mtok,
        entry.output_usd_per_mtok,
    )


def batch_usd(entry: ModelEntry, input_tokens: int, output_tokens: int) -> float | None:
    """The same tokens at ``entry``'s batch prices; ``None`` when the
    table lists none."""
    if (
        entry.batch_input_usd_per_mtok is None
        or entry.batch_output_usd_per_mtok is None
    ):
        return None
    return usd(
        input_tokens,
        output_tokens,
        entry.batch_input_usd_per_mtok,
        entry.batch_output_usd_per_mtok,
    )


def estimate_tokens(text: str) -> int:
    """A rough token count of ``text`` (:data:`BYTES_PER_TOKEN`)."""
    return math.ceil(len(text.encode("utf-8", "replace")) / BYTES_PER_TOKEN)


@dataclass(frozen=True)
class Estimate:
    """A guess at one request before it is sent."""

    input_tokens: int
    output_tokens: int
    usd: float


class Budget:
    """The run's spending guard (``--max-usd``).

    One budget covers every model of a run. Before a request is sent the
    run asks :meth:`allows` with the request's estimated cost; once the
    money already spent plus that estimate would pass the limit, the
    request and every later one are not sent.
    """

    def __init__(self, max_usd: float) -> None:
        self.max_usd = max_usd
        self.spent = 0.0

    def allows(self, next_usd: float) -> bool:
        """Whether a request guessed to cost ``next_usd`` may be sent."""
        return self.spent + next_usd <= self.max_usd

    def spend(self, amount: float) -> None:
        """Records money a request really cost."""
        self.spent += amount
