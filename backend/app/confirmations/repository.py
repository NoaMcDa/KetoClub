"""Dish confirmations (#656): the counts, and the marks that make one
install count once.

A diner who marks a dish of a restaurant on the map as one that worked for
them may share it; everyone then sees how many diners it worked for, on the
dish and on the restaurant. It needs no account: the owner's decisions of
2026-12-13 (#649) ask for one only for tips, ratings and suggested changes,
and the business plan's build order puts confirmations with the anonymous
feedback.

**What is kept, per restaurant** (``app.store.base.restaurant_id``, so a
place's menus under two sources share their counts): one count per dish,
and one count of the distinct diners who confirmed any dish there. A dish
is its category and name, normalised (``app.keto.normaliser.normalise``,
the port of the app's ``TextNormaliser.normalise`` that the golden corpus
pins), as the app's My places knows a dish (D45's ``dishMemoryKey``), so a
count survives a menu uploaded again under new dish ids. The caller
normalises; this module takes the normalised text as it is.

**One install counts once, and nothing names it.** A confirmation also
keeps two *marks* (:func:`marks_for`): the SHA-256 of a fixed label, the
install id, the restaurant and the dish; and of the label, the install id
and the restaurant. A mark is a row (a document) holding nothing but its
own digest: no install id, no restaurant, no dish, no time. A repeat finds
its dish mark and changes nothing; a second dish at the same restaurant
finds the restaurant mark and raises the dish's count only. The install id
(128 random bits) cannot be read back from a mark, two marks of one install
cannot be told to be one install's, and no count names a mark. Only someone
holding both this database and a device's own install id could test which
dishes that device confirmed, which the device already keeps in My places.

**In the store** (D47, :class:`DocumentConfirmationRepository`): the
approved spec's ``dish_stats`` (the dish counts) and ``confirmed_diners`` on
the restaurant's own ``restaurants/{id}`` document, so a restaurant's page
reads them with the restaurant, and one empty ``confirmation_marks/{digest}``
document per mark; one transaction reads the restaurant and both marks and
writes them together. The menu upload keeps fields it does not write
(``app.store.firestore_store._restaurant_doc``), so a new menu keeps the
counts.

Counts outlive a take-down, as the marks do: a restaurant
that comes back has its counts, and a diner counted before is not counted
again (#774). While it is off the map the Firestore document holds the
counts and no menu, and a confirmation of it is refused like one of a
restaurant never stored.

A restaurant counts at most :data:`MAX_DISH_COUNTS` dishes, so its
document stays far inside Firestore's 1 MiB: a new dish past it is
:class:`ConfirmationsFullError`.
"""

import hashlib
from collections.abc import Iterable, Mapping, Sequence
from dataclasses import dataclass
from typing import Any, Final, Protocol

from app.store.base import Store
from app.store.documents import Document, Documents, Transaction

MAX_DISH_COUNTS: Final = 200
"""The most dishes one restaurant keeps a count for."""

MAX_TEXT_LENGTH: Final = 300
"""The longest category or dish name a confirmation names, in characters."""

_MARK_LABEL: Final = "ketoclub-dish-confirmation-v1"
"""Fixes what a mark is a digest of, so no other digest of an install id
(none exists today) could ever equal one."""

RESTAURANT_ID_MAX_LENGTH: Final = 1600
"""A restaurant id is at most 1,500 bytes (``app.store.base``); room to
spare as characters."""


@dataclass(frozen=True, slots=True)
class Marks:
    """The two marks of one confirmation (module docstring)."""

    dish: str
    restaurant: str


def marks_for(install_id: str, rid: str, category: str, name: str) -> Marks:
    """The marks of ``install_id`` confirming the dish ``(category, name)``
    of restaurant ``rid``: hex SHA-256 digests, each part ended by a NUL so
    no two different inputs run together into one."""

    def digest(*parts: str) -> str:
        joined = "".join(f"{part}\0" for part in (_MARK_LABEL, *parts))
        return hashlib.sha256(joined.encode("utf-8")).hexdigest()

    return Marks(
        dish=digest(install_id, rid, "dish", category, name),
        restaurant=digest(install_id, rid, "restaurant"),
    )


@dataclass(frozen=True, slots=True)
class DishCount:
    """How many diners a dish worked for: its normalised category and
    name, and the count."""

    category: str
    name: str
    diners: int


@dataclass(frozen=True, slots=True)
class RestaurantConfirmations:
    """A restaurant's counts: the distinct diners who confirmed any dish
    there, and each confirmed dish, most diners first."""

    diners: int
    dishes: tuple[DishCount, ...]


NO_CONFIRMATIONS: Final = RestaurantConfirmations(diners=0, dishes=())


@dataclass(frozen=True, slots=True)
class Confirmed:
    """What one confirmation did: whether it counted (false for a repeat),
    and the dish's and the restaurant's counts after it."""

    counted: bool
    dish_diners: int
    restaurant_diners: int


class ConfirmationsFullError(Exception):
    """The restaurant already counts :data:`MAX_DISH_COUNTS` dishes and this
    one is new. Nothing was written."""


class RestaurantMissingError(Exception):
    """The store holds no such restaurant (checked in the confirmation's own
    transaction). Nothing was written."""


class ConfirmationRepository(Protocol):
    """The confirmation counts of the restaurants on the map."""

    async def confirm(
        self, *, rid: str, category: str, name: str, marks: Marks
    ) -> Confirmed:
        """Count one diner for the dish ``(category, name)`` of restaurant
        ``rid``, unless ``marks.dish`` is kept already; the restaurant's
        diners too, unless ``marks.restaurant`` is. One transaction.
        :class:`ConfirmationsFullError` for a new dish past the cap."""
        ...

    async def counts(self, rid: str) -> RestaurantConfirmations:
        """The counts of restaurant ``rid``; :data:`NO_CONFIRMATIONS` when
        none was ever confirmed."""
        ...


def sorted_counts(entries: Iterable[DishCount]) -> tuple[DishCount, ...]:
    """``entries`` most diners first, then by category and name: the order
    the counts are answered in."""
    return tuple(
        sorted(entries, key=lambda entry: (-entry.diners, entry.category, entry.name))
    )


# --- the store's documents -------------------------------------------------------

MARKS: Final = "confirmation_marks"
"""The Firestore collection of the marks."""

DISH_STATS: Final = "dish_stats"
"""The restaurant document's field of dish counts (the approved spec's
name, exempt from indexing in ``firestore.indexes.json``)."""

CONFIRMED_DINERS: Final = "confirmed_diners"
"""The restaurant document's field of distinct diners who confirmed."""


def mark_path(digest: str) -> str:
    """The document of one mark."""
    return f"{MARKS}/{digest}"


def _stats_of(document: Mapping[str, Any]) -> list[DishCount]:
    """The dish counts a restaurant document holds; an entry that does not
    read is dropped rather than failing the restaurant."""
    raw = document.get(DISH_STATS)
    if not isinstance(raw, list):
        return []
    entries: list[DishCount] = []
    for entry in raw:
        if not isinstance(entry, dict):
            continue
        category, name, diners = (
            entry.get("category"),
            entry.get("name"),
            entry.get("diners"),
        )
        if (
            isinstance(category, str)
            and isinstance(name, str)
            and isinstance(diners, int)
            and not isinstance(diners, bool)
            and diners > 0
        ):
            entries.append(DishCount(category=category, name=name, diners=diners))
    return entries


def _diners_of(document: Mapping[str, Any]) -> int:
    value = document.get(CONFIRMED_DINERS)
    if isinstance(value, int) and not isinstance(value, bool) and value > 0:
        return value
    return 0


def _stats_document(entries: Sequence[DishCount]) -> list[Document]:
    return [
        {"category": entry.category, "name": entry.name, "diners": entry.diners}
        for entry in entries
    ]


class DocumentConfirmationRepository:
    """:class:`ConfirmationRepository` over the store's documents (D47): the
    counts on ``restaurants/{id}``, the marks as empty
    ``confirmation_marks/{digest}`` documents. Only the backend reads or
    writes them (the rules deny every client)."""

    def __init__(self, documents: Documents) -> None:
        self._documents = documents

    async def confirm(
        self, *, rid: str, category: str, name: str, marks: Marks
    ) -> Confirmed:
        from app.store.firestore_store import restaurant_path

        rpath = restaurant_path(rid)
        dpath, mpath = mark_path(marks.dish), mark_path(marks.restaurant)

        async def body(transaction: Transaction) -> Confirmed:
            found = await transaction.get_many([rpath, dpath, mpath])
            restaurant = found[rpath]
            if restaurant is None or not restaurant.get("menus"):
                raise RestaurantMissingError
            entries = _stats_of(restaurant)
            diners = _diners_of(restaurant)
            index = next(
                (
                    position
                    for position, entry in enumerate(entries)
                    if entry.category == category and entry.name == name
                ),
                None,
            )
            if found[dpath] is not None:
                return Confirmed(
                    counted=False,
                    dish_diners=0 if index is None else entries[index].diners,
                    restaurant_diners=diners,
                )
            if index is None:
                if len(entries) >= MAX_DISH_COUNTS:
                    raise ConfirmationsFullError
                entries.append(DishCount(category=category, name=name, diners=1))
                dish_diners = 1
            else:
                dish_diners = entries[index].diners + 1
                entries[index] = DishCount(
                    category=category, name=name, diners=dish_diners
                )
            transaction.set(dpath, {})
            if found[mpath] is None:
                transaction.set(mpath, {})
                diners += 1
            transaction.set(
                rpath,
                {
                    **restaurant,
                    DISH_STATS: _stats_document(entries),
                    CONFIRMED_DINERS: diners,
                },
            )
            return Confirmed(
                counted=True, dish_diners=dish_diners, restaurant_diners=diners
            )

        return await self._documents.transaction(body)

    async def counts(self, rid: str) -> RestaurantConfirmations:
        from app.store.firestore_store import restaurant_path

        rpath = restaurant_path(rid)
        document = (await self._documents.get_many([rpath]))[rpath]
        if document is None:
            return NO_CONFIRMATIONS
        entries = _stats_of(document)
        diners = _diners_of(document)
        if not entries and diners == 0:
            return NO_CONFIRMATIONS
        return RestaurantConfirmations(diners=diners, dishes=sorted_counts(entries))


def confirmation_repository_for(store: Store) -> ConfirmationRepository:
    """The confirmation counts beside ``store``'s data: on the restaurant
    documents, with the marks in a collection of their own."""
    from app.store.firestore_store import FirestoreStore

    if isinstance(store, FirestoreStore):
        return DocumentConfirmationRepository(store.documents)
    raise TypeError(f"no confirmations for {type(store).__name__}")
