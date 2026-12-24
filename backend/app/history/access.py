"""Who may sync their history, and how long their copy stays (D104).

The one place that knows about the pass (#903). Until a pass exists, everyone
who is signed in may sync, and a copy stays until its owner deletes it. With
``MENU_PASS`` on, the sync needs a pass that has not ended.
"""

from dataclasses import dataclass
from datetime import datetime, timedelta
from typing import Any, Final, Protocol

KEPT_AFTER_PASS: Final = timedelta(days=90)
"""How long the server keeps a copy after its owner's pass ended. It can still
be read back until then. The owner's to change (#658)."""


class Passes(Protocol):
    """What the pass (#903) has to answer."""

    async def pass_ends_at(self, uid: str) -> datetime | None:
        """When the account's latest pass ends or ended, or None when it never
        had one."""
        ...


@dataclass(frozen=True, slots=True)
class HistoryAccess:
    """``may_write``: whether changes are taken now. ``keep_until``: when the
    copy is deleted, or None for not by itself."""

    may_write: bool
    keep_until: datetime | None


async def history_access(state: Any, uid: str, now: datetime) -> HistoryAccess:
    """What ``uid`` may do now, from the app's ``state``."""
    # Both names come with the pass (#903); until then neither is there.
    if not getattr(state.settings, "MENU_PASS", False):
        return HistoryAccess(may_write=True, keep_until=None)
    passes: Passes = state.passes
    ends_at = await passes.pass_ends_at(uid)
    if ends_at is None:
        return HistoryAccess(may_write=False, keep_until=None)
    return HistoryAccess(may_write=now < ends_at, keep_until=ends_at + KEPT_AFTER_PASS)
