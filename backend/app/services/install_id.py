"""The ``X-KetoClub-Install-Id`` header (backend_plan.md §3.4).

The app generates 16 random bytes once per install and sends them as 32
lowercase hex characters. The id is random and unlinkable to a person. One
route needs it, ``POST /v1/confirmations``, so that one install counts once
for a dish (D74). Any client may make one up, so it limits nothing. An older
app sends it with every request, and every other route ignores it. It is never
logged and never stored.
"""

import re
from typing import Annotated, Final

from fastapi import Header

from app.errors import BackendError

INSTALL_ID_HEADER: Final = "X-KetoClub-Install-Id"

_INSTALL_ID_PATTERN: Final = re.compile(r"^[0-9a-f]{32}$")


def is_valid_install_id(value: str) -> bool:
    """Whether ``value`` is exactly 32 lowercase hex characters."""
    return _INSTALL_ID_PATTERN.fullmatch(value) is not None


def require_install_id(
    install_id: Annotated[str | None, Header(alias=INSTALL_ID_HEADER)] = None,
) -> str:
    """FastAPI dependency: the request's install id, or 400 ``badResponse``.

    Missing and malformed are the same failure: the client sent a request
    this backend cannot attribute to an install.
    """
    if install_id is None or not is_valid_install_id(install_id):
        raise BackendError(400, "badResponse")
    return install_id
