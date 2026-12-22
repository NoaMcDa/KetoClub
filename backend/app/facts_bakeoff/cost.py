"""The bake-off's own money arithmetic: the batch price, one request's
estimate and the run's spending guard.

What a request costs is :mod:`app.facts_model.cost`, shared with the server.
The estimate is a deliberately rough guess used for two things only: the
``--dry-run`` table and the ``--max-usd`` guard. It is never shown as a
measurement.
"""

from dataclasses import dataclass

from app.facts_model.cost import usd
from app.facts_model.prices import ModelEntry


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
