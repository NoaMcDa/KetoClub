"""What one upload may do to a restaurant already on the map (D62, #759).

Whether an upload replaces something is one question, asked once, against
the **restaurant**: a place's menus under every source are one restaurant
and one pin (``app.store.base.restaurant_id``), so an upload is compared
with the menu the map shows of it (:func:`app.store.base.chosen`),
whatever source either came from. The store asks it inside the write's own
transaction, so nothing can slip in between the answer and the write.

:data:`UploadMode` says what the sender may do:

- ``guarded``, anyone's upload: a restaurant that shows no menu takes it; a
  menu that changes nothing (:meth:`Upload.changes`) is a sighting of the
  one shown (:meth:`Upload.sighted`), which writes nothing the sender sent;
  anything else writes nothing and is ``refused``, for the review queue.
- ``replace``, a trusted account's upload or one the owner approved: it
  becomes the menu shown (:meth:`Upload.replacing`), always.
- ``merge``, the operator's seed: ``app.store.firestore_store._merged``'s rules.

Pure: the store applies these functions in the write's transaction.
"""

import json
import unicodedata
from collections.abc import Mapping
from dataclasses import dataclass
from datetime import datetime, timedelta
from typing import Any, Final, Literal

from app.store.base import PLACE_KEY_PREFIX, StoredMenuRecord, same_dishes

UploadMode = Literal["merge", "guarded", "replace"]
"""What an upload may do to a restaurant on the map (module docstring)."""

_TEXT_IDENTITY: Final = ("venue_name", "city", "address")


def menu_content(menu: Mapping[str, Any]) -> list[Any]:
    """What a diner reads in ``menu`` (its wire JSON): the currency, and each
    heading with its dishes' names, descriptions, prices and options, in
    order. Not when it was read, where from, the ids a reader numbered the
    dishes with, or a dish's page."""
    return [
        menu["currency"],
        [
            [
                category["name"],
                [
                    [
                        dish["name"],
                        dish.get("description") or "",
                        dish["price"],
                        [
                            [
                                option["name"],
                                option["values"],
                                option.get("required"),
                                option.get("paid"),
                            ]
                            for option in dish["options"]
                        ],
                    ]
                    for dish in category["dishes"]
                ],
            ]
            for category in menu["categories"]
        ],
    ]


def _same_text(left: str, right: str | None) -> bool:
    if right is None:
        return False
    a, b = (" ".join(unicodedata.normalize("NFC", x).split()) for x in (left, right))
    return a == b


@dataclass(frozen=True, slots=True)
class Upload:
    """One upload, prepared for a store: the menu and analysis as the JSON
    text the store keeps, and the restaurant's identity as the sender gave
    it (None: not given)."""

    menu: Mapping[str, Any]
    menu_json: str
    analysis_json: str | None
    dish_count: int
    score: float | None
    now: datetime
    venue_name: str | None = None
    city: str | None = None
    address: str | None = None
    place_id: str | None = None
    latitude: float | None = None
    longitude: float | None = None
    origin: str | None = None

    @property
    def located(self) -> bool:
        """Whether it names coordinates (both, or it names none)."""
        return self.latitude is not None and self.longitude is not None

    def same_content(self, stored: StoredMenuRecord) -> bool:
        """Whether a diner would read the same menu in ``stored``."""
        try:
            return menu_content(json.loads(stored.menu_json)) == menu_content(self.menu)
        except (KeyError, TypeError, ValueError):
            return False

    def changes(self, shown: StoredMenuRecord) -> bool:
        """Whether storing it would change what the map shows of the
        restaurant whose menu ``shown`` is: another menu, or a name, city,
        address, place or coordinates it gives that differ."""
        for name in _TEXT_IDENTITY:
            given = getattr(self, name)
            if given is not None and not _same_text(given, getattr(shown, name)):
                return True
        if self.place_id is not None:
            known = shown.place_id or shown.platform_id.removeprefix(PLACE_KEY_PREFIX)
            if self.place_id != known:
                return True
        if self.located and (self.latitude, self.longitude) != (
            shown.latitude,
            shown.longitude,
        ):
            return True
        return not self.same_content(shown)

    def sighted(self, shown: StoredMenuRecord) -> dict[str, Any]:
        """The fields of ``shown`` that change when this upload, which
        :meth:`changes` nothing, counts as a sighting of it: its time and
        count, and the server's own newer analysis when it is of these very
        dishes. Nothing the sender wrote is stored."""
        fields: dict[str, Any] = {
            "last_seen_at": max(self.now, shown.last_seen_at),
            "submission_count": shown.submission_count + 1,
        }
        if self.analysis_json is not None and same_dishes(shown.menu_json, self.menu):
            fields["analysis_json"] = self.analysis_json
            fields["score"] = self.score
        return fields

    def replacing(
        self,
        source: str,
        platform_id: str,
        old: StoredMenuRecord | None,
        shown: StoredMenuRecord | None,
    ) -> dict[str, Any]:
        """Every field of the ``(source, platform_id)`` menu once this upload
        has replaced what the map showed (``shown``; ``old`` is the menu
        this source had). It is what the map shows next: what it leaves out
        of the restaurant's identity, its coordinates above all, comes from
        ``shown``, and it is the menu seen last. An upload with no analysis
        still replaces the menu; the stored analysis (and fit, D64) stays
        only if it is of these very dishes."""
        base = shown or old
        kept = next(
            (
                record
                for record in (old, shown)
                if record is not None and same_dishes(record.menu_json, self.menu)
            ),
            None,
        )
        analysis_json, score = self.analysis_json, self.score
        if analysis_json is None and kept is not None:
            analysis_json, score = kept.analysis_json, kept.score
        seen = self.now
        if shown is not None and shown.source != source:
            seen = max(seen, shown.last_seen_at + timedelta(microseconds=1))
        origin = self.origin
        if origin is None and old is not None and self.same_content(old):
            origin = old.origin
        fields: dict[str, Any] = {
            "source": source,
            "platform_id": platform_id,
            "menu_json": self.menu_json,
            "dish_count": self.dish_count,
            "analysis_json": analysis_json,
            "score": score,
            "fit": None if kept is None else kept.fit,
            "origin": origin,
            "first_seen_at": self.now if old is None else old.first_seen_at,
            "last_seen_at": seen,
            "submission_count": 1 if old is None else old.submission_count + 1,
        }
        for name in (*_TEXT_IDENTITY, "place_id"):
            given = getattr(self, name)
            fields[name] = (
                given if given is not None or base is None else (getattr(base, name))
            )
        place = self if self.located or base is None else base
        fields["latitude"] = place.latitude
        fields["longitude"] = place.longitude
        return fields
