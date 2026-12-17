"""Wrong admin tokens block their sender (D52, control 4).

``/v1/admin/*`` takes ``ADMIN_TOKEN``, a shared secret on the public
internet. ``ADMIN_TOKEN`` must be at least :data:`MIN_ADMIN_TOKEN_LENGTH`
characters (the server refuses to start otherwise, ``app.config``), and
this guard makes guessing it slow: :data:`MAX_WRONG_TRIES` wrong tries from
one address inside :data:`WRONG_TRY_WINDOW_SECONDS` block that address from
every ``/v1/admin/*`` route for :data:`BLOCK_SECONDS`, during which it is
answered ``429 rateLimited`` before its token is even compared, the right
one included. A right token clears the address's wrong tries.

Each block writes exactly one warning, :data:`BLOCK_LOG_MESSAGE`, on the
``ketoclub.admin`` logger: no address, no token, nothing from the request.
The owner's email alert (D52, control 8) matches that text.

The address is ``app.services.client_ip``'s, kept as a keyed digest in
memory only, and forgotten when its window or its block ends. Wrong tries
are counted per process (Cloud Run runs one instance, #666); a restart
forgets them.
"""

import logging
import time
from collections import deque
from collections.abc import Callable
from typing import Final

MIN_ADMIN_TOKEN_LENGTH: Final = 32
"""The shortest ``ADMIN_TOKEN`` the server starts with."""

MAX_WRONG_TRIES: Final = 5
"""Wrong tries from one address, inside the window, that block it."""

WRONG_TRY_WINDOW_SECONDS: Final = 15 * 60.0
"""How far back wrong tries count."""

BLOCK_SECONDS: Final = 15 * 60.0
"""How long a blocked address is refused."""

BLOCK_LOG_MESSAGE: Final = (
    "admin blocked: a client was blocked from /v1/admin for 15 minutes "
    "after 5 wrong tokens"
)
"""The one warning a block writes. The owner's alert matches its words
``admin blocked`` (``ALERT_ADMIN_BLOCK_TEXT`` in deploy/cloud-run/config.sh):
change both together."""

MAX_CLIENTS: Final = 10_000
"""The most addresses the guard holds at once."""

logger = logging.getLogger("ketoclub.admin")


class AdminGuard:
    """Counts wrong admin tokens per client key and blocks a key that
    reaches :data:`MAX_WRONG_TRIES` (see the module docstring)."""

    def __init__(
        self,
        clock: Callable[[], float] = time.monotonic,
        max_clients: int = MAX_CLIENTS,
    ) -> None:
        self.clock = clock
        self._max_clients = max_clients
        self._wrong: dict[str, deque[float]] = {}
        self._blocked_until: dict[str, float] = {}

    def is_blocked(self, key: str) -> bool:
        """Whether ``key`` is blocked now; an ended block is forgotten."""
        until = self._blocked_until.get(key)
        if until is None:
            return False
        if self.clock() < until:
            return True
        del self._blocked_until[key]
        return False

    def wrong_try(self, key: str) -> None:
        """Records a wrong token from ``key``; the last allowed one blocks
        it and writes the one warning."""
        now = self.clock()
        tries = self._wrong.pop(key, None) or deque()
        while tries and now - tries[0] >= WRONG_TRY_WINDOW_SECONDS:
            tries.popleft()
        tries.append(now)
        if len(tries) >= MAX_WRONG_TRIES:
            self._blocked_until[key] = now + BLOCK_SECONDS
            logger.warning(BLOCK_LOG_MESSAGE)
        else:
            self._wrong[key] = tries
        while len(self._wrong) > self._max_clients:
            del self._wrong[next(iter(self._wrong))]
        while len(self._blocked_until) > self._max_clients:
            del self._blocked_until[next(iter(self._blocked_until))]

    def right_token(self, key: str) -> None:
        """Clears ``key``'s wrong tries."""
        self._wrong.pop(key, None)

    def forget_expired(self) -> None:
        """Drops every ended block and every key with no wrong try left in
        the window."""
        now = self.clock()
        for key in [k for k, until in self._blocked_until.items() if now >= until]:
            del self._blocked_until[key]
        for key in [
            k
            for k, tries in self._wrong.items()
            if not tries or now - tries[-1] >= WRONG_TRY_WINDOW_SECONDS
        ]:
            del self._wrong[key]

    def keys(self) -> list[str]:
        """Every key held now (for tests: never an address)."""
        return [*self._wrong, *self._blocked_until]
