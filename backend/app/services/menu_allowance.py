"""Whether the person who asks may open one more new menu (D97, D103).

``MENU_PASS=true`` makes ``POST /v1/facts`` ask a :class:`Diner` before it
pays for a menu that nobody has opened lately. A menu that the server already
knows never gets this far, so it needs no account, and its reader is not even
looked up. Neither does a menu that is on the map: when its facts have
outlived their time it is read again for whoever opens it, and nobody is
counted. Refusals: 401 ``signInRequired`` with no token, those of
``require_user`` for a token that is no good, and 403 ``tasteSpent`` or
``passSpent`` past the limit, with the day a pass's next menus come
(``againOn``) when there is one.
"""

import logging
from collections.abc import AsyncIterator
from contextlib import asynccontextmanager
from dataclasses import dataclass
from datetime import UTC, datetime
from typing import Final

from fastapi import Request

from app.accounts.dependencies import require_user
from app.accounts.passes import PassRepository, Refused
from app.errors import BackendError
from app.keto.models import Menu
from app.services.map_menu import is_on_the_map

logger = logging.getLogger("ketoclub.facts")

KEPT_FOR_PASSES: Final = 0.5
"""The share of the month's model money that only a new menu opened with a
pass may use, while ``MENU_PASS`` is on. The money is one sum for everyone, so
without this the free menus could use up what people paid for."""


@dataclass(slots=True)
class Place:
    """One new menu, allowed."""

    with_pass: bool
    counted: bool = False
    """Set once the menu was answered; otherwise nothing is counted."""


class Diner:
    """Whoever sent ``request``, unknown until a new menu needs them."""

    def __init__(self, request: Request, authorization: str | None) -> None:
        self._request = request
        self._authorization = authorization

    @asynccontextmanager
    async def new_menu(self, menu: Menu) -> AsyncIterator[Place]:
        """Holds one place while ``menu`` is read. Raises
        :class:`~app.errors.BackendError` when there is none."""
        if await is_on_the_map(self._request.app.state.store, menu):
            yield Place(with_pass=False)
            return
        if self._authorization is None:
            raise BackendError(401, "signInRequired")
        user = await require_user(self._request, self._authorization)
        passes: PassRepository = self._request.app.state.passes
        taken = await passes.take(user.uid, datetime.now(UTC))
        if isinstance(taken, Refused):
            logger.info("facts refused reason=%s", taken.reason)
            raise BackendError(403, taken.reason, again_on=taken.left.again_on)
        place = Place(with_pass=taken.with_pass)
        try:
            yield place
        finally:
            try:
                await passes.finish(user.uid, taken, counted=place.counted)
            except Exception as error:  # noqa: BLE001 - the answer goes out anyway
                logger.warning("menu count failed error=%s", type(error).__name__)
