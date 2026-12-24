"""One thing a person kept, and how two devices' changes merge (D104).

A :class:`HistoryItem` is one like, one dish that worked or did not, one usual
order or one note. It is named by its restaurant (``source``, ``platformId``),
its ``kind`` and a ``key`` (a dish's identity, or empty). Its ``value`` is what
the person kept; a null value says they removed it, so the removal reaches
their other devices too.

**The newest change wins**, item by item (:func:`merge`): two devices that
changed different dishes keep both changes, and two that changed the same one
keep the later. A time in the future is read as now, so a device with a wrong
clock cannot win for ever.

The list of opened menus and the dietary preferences are no kind here, on
purpose: they stay on the device.
"""

import json
from collections.abc import Iterable
from dataclasses import dataclass
from datetime import UTC, datetime, timedelta
from typing import Annotated, Any, Final, Literal

from pydantic import AwareDatetime, BaseModel, ConfigDict, StringConstraints

HISTORY_MAX_BODY_BYTES: Final = 512 * 1024
"""The largest body of ``POST /v1/me/history``: a person's whole history, sent
the first time they switch the sync on."""

HISTORY_MAX_ITEMS: Final = 2_000
"""The most items one account keeps, removals included."""

HISTORY_MAX_STORED_BYTES: Final = 700_000
"""The largest history one account keeps, as JSON in UTF-8. A Firestore
document holds 1 MiB."""

REMOVAL_KEPT_FOR: Final = timedelta(days=180)
"""How long a removal is remembered, for a device that was away."""

Text = Annotated[str, StringConstraints(max_length=1_000)]
Name = Annotated[str, StringConstraints(max_length=300)]


class HistoryValue(BaseModel):
    """What was kept. Which fields are set depends on the item's kind."""

    model_config = ConfigDict(extra="forbid", frozen=True)

    name: Name | None = None
    """A dish's name, as printed."""
    category: Name | None = None
    """The heading the dish is printed under."""
    worked: bool | None = None
    """Whether the dish worked for the person."""
    note: Text | None = None
    """What the person wrote for themselves."""
    waiterLine: Text | None = None  # noqa: N815 - the app's JSON name
    """What the person said to the waiter."""


class HistoryItem(BaseModel):
    """One thing a person kept or removed (module docstring)."""

    model_config = ConfigDict(extra="forbid", frozen=True)

    source: Annotated[str, StringConstraints(pattern=r"^[A-Za-z0-9]{1,32}$")]
    platformId: Annotated[  # noqa: N815 - the app's JSON name
        str, StringConstraints(min_length=1, max_length=2_048)
    ]
    kind: Literal["like", "dish", "usual", "note"]
    key: Annotated[str, StringConstraints(max_length=700)] = ""
    changedAt: AwareDatetime  # noqa: N815 - the app's JSON name
    placeName: Name | None = None  # noqa: N815 - the app's JSON name
    city: Name | None = None
    value: HistoryValue | None = None

    @property
    def identity(self) -> tuple[str, str, str, str]:
        """What names the item: two with the same one are the same thing."""
        return (self.source, self.platformId, self.kind, self.key)

    def as_json(self) -> dict[str, Any]:
        """The item as the app reads it, null fields left out."""
        return self.model_dump(mode="json", exclude_none=True)


class HistoryFullError(Exception):
    """The merged history is over :data:`HISTORY_MAX_ITEMS` or
    :data:`HISTORY_MAX_STORED_BYTES`. Nothing was written."""


@dataclass(frozen=True, slots=True)
class Merged:
    """The merged items, and whether they differ from the stored ones."""

    items: tuple[HistoryItem, ...]
    changed: bool


def merge(
    stored: Iterable[HistoryItem], changes: Iterable[HistoryItem], now: datetime
) -> Merged:
    """``stored`` with ``changes`` laid over it, the newest of each item
    winning. A tie goes to the change, so sending one twice changes nothing.
    Removals older than :data:`REMOVAL_KEPT_FOR` are dropped when something
    else changed."""
    kept = {item.identity: item for item in stored}
    changed = False
    for change in changes:
        at = min(change.changedAt.astimezone(UTC), now.astimezone(UTC))
        item = change.model_copy(update={"changedAt": at})
        if item.value is None:
            # A removal keeps only what names the thing that is gone.
            item = item.model_copy(update={"placeName": None, "city": None})
        before = kept.get(item.identity)
        if before is not None and (before.changedAt > at or before == item):
            continue
        kept[item.identity] = item
        changed = True
    if not changed:
        return Merged(tuple(kept.values()), changed=False)
    oldest = now - REMOVAL_KEPT_FOR
    return Merged(
        tuple(
            item
            for item in kept.values()
            if item.value is not None or item.changedAt >= oldest
        ),
        changed=True,
    )


def dump_items(items: Iterable[HistoryItem]) -> str:
    """``items`` as the JSON text a store keeps, or
    :class:`HistoryFullError`."""
    documents = [item.as_json() for item in items]
    text = json.dumps(documents, ensure_ascii=False, separators=(",", ":"))
    if (
        len(documents) > HISTORY_MAX_ITEMS
        or len(text.encode("utf-8")) > HISTORY_MAX_STORED_BYTES
    ):
        raise HistoryFullError
    return text


def load_items(text: str) -> tuple[HistoryItem, ...]:
    """The items :func:`dump_items` wrote."""
    return tuple(HistoryItem.model_validate(entry) for entry in json.loads(text))
