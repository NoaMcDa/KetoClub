"""The lock on how many requests a provider ever gets (``--max-requests``).

``--max-usd`` limits one run's money, and a free tier costs none. This
limits the number of requests, over every run together: each one, retries
included, takes a numbered slot before it leaves, and with every slot taken
nothing more is sent. The owner sets the number; the tool never raises it.

A slot is an empty file, created only if it does not exist yet, so two runs
at once cannot share one, and a run that crashes has still used its slots.
A slot is never given back: not for a refused request, not for a network
error. The folder is one fixed place (:data:`SLOTS_DIR`), whatever ``--out``
says, because a count that starts again with each work folder limits
nothing.
"""

from pathlib import Path
from typing import Final

import httpx

DEFAULT_MAX_REQUESTS: Final = 30
"""The most requests one provider gets, ever, unless the owner says more."""

SLOTS_DIR: Final = Path(__file__).parents[2] / "bakeoff_work" / "request_slots"
"""``backend/bakeoff_work/request_slots``, git-ignored."""


class RequestCapReached(Exception):
    """Every slot of a provider is taken. The request was not sent."""


class RequestCap:
    """The slots of every provider, by the host a request goes to."""

    def __init__(self, folder: Path, max_requests: int) -> None:
        self.folder = folder
        self.max_requests = max_requests

    def used(self, host: str) -> int:
        """How many requests ``host`` has been sent, over every run."""
        folder = self.folder / host
        return len(list(folder.iterdir())) if folder.is_dir() else 0

    def claim(self, request: httpx.Request) -> None:
        """Takes a slot for ``request``, or raises :class:`RequestCapReached`.

        An ``httpx`` request hook: the client calls it before each request
        it sends, so nothing reaches a provider without a slot.
        """
        host = request.url.host
        folder = self.folder / host
        folder.mkdir(parents=True, exist_ok=True)
        for number in range(self.used(host) + 1, self.max_requests + 1):
            try:
                (folder / f"{number:06d}").touch(exist_ok=False)
            except FileExistsError:
                continue
            return
        raise RequestCapReached(
            f"the limit of {self.max_requests} requests to {host}, over every "
            "run, is reached"
        )
