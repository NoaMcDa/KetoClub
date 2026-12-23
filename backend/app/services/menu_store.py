"""The rules of the anonymous shared store of opened menus (#310).

One menu per ``(source, platform_id)``: a venue's menu from one source. An
upload stores it or refreshes it; nothing here ever sees who uploaded it: no
signature below has a parameter that could carry the sender (D12, #164).

**No Wolt, 10bis, Tabit or Ontopo menu is stored (architecture.md D39,
#603).** Those sources are not :data:`app.schemas.MenuStoreSource` values, so
an upload naming one is refused before it reaches here.

The functions are pure: the store (``app.store.firestore_store``) applies them
in a write's transaction, and the routes read with them. ``now`` is always
passed in, so tests move time without sleeping.

**The map (#652).** A menu may carry its restaurant's place (coordinates,
address, place id), which only an upload supplies. Every write also reduces
the served analysis to food-only counts and a score through
:meth:`app.keto.score.VerdictCounts.of` (D21) and keeps them beside the menu,
so the map reads no menu; the store redoes that at startup for every menu
counted under older keto code.
"""

import hashlib
import json
import logging
import math
from datetime import datetime
from functools import cache
from pathlib import Path
from typing import Any, Final

from pydantic import TypeAdapter, ValidationError

from app.keto.models import AnalysisEngine, Menu, MenuAnalysed
from app.keto.score import VerdictCounts
from app.store.base import (
    utc,
)
from app.store.uploads import Upload

logger = logging.getLogger("ketoclub.store")

_ENGINE: Final = TypeAdapter[Any](AnalysisEngine)


def to_json(value: dict[str, Any]) -> str:
    """``value`` as compact JSON text, or ``ValueError`` for NaN/Infinity.

    Python's parser accepts ``NaN`` in a request body, but no JSON reader
    the app uses does, so such a menu is refused rather than stored in a
    form a later ``GET`` could not answer.
    """
    return json.dumps(value, ensure_ascii=False, separators=(",", ":"), allow_nan=False)


def count_dishes(menu: dict[str, Any]) -> int:
    """The number of dishes across ``menu["categories"][*]["dishes"]``.

    Tolerant: a missing or mis-shaped ``categories`` list, a category that is
    not an object or a ``dishes`` that is not a list each count as zero
    rather than failing the upload.
    """
    categories = menu.get("categories")
    if not isinstance(categories, list):
        return 0
    total = 0
    for category in categories:
        if not isinstance(category, dict):
            continue
        dishes = category.get("dishes")
        if isinstance(dishes, list):
            total += len(dishes)
    return total


def score_of(analysis: dict[str, Any] | None) -> float | None:
    """A top-level finite numeric ``score`` in ``analysis``, else None.

    The backend computes no score of its own; it only keeps the one the
    client's analysis carries. ``True``/``False`` are not numbers here.
    """
    if analysis is None:
        return None
    score = analysis.get("score")
    if isinstance(score, bool) or not isinstance(score, int | float):
        return None
    try:
        as_float = float(score)
    except OverflowError:
        # An integer too large for a float (#270): no usable score.
        return None
    return as_float if math.isfinite(as_float) else None


_KETO_DIR: Final = Path(__file__).resolve().parent.parent / "keto"


@cache
def counts_version() -> str:
    """A fingerprint of the code the food-only counts are computed with.

    The SHA-256 of every source file and ``vocabulary.json`` in
    ``app/keto`` (sorted by name), cut to 16 hex characters. Any change
    there, the dish-kind vocabulary or the score weights included, gives a
    new version, so the store recounts every menu at the next start
    (``FirestoreMenus.refresh_counts``). It over-triggers on a change that
    moves no count, which costs one pass over the menus and nothing else.
    """
    digest = hashlib.sha256()
    for path in sorted(_KETO_DIR.glob("*")):
        if path.suffix in {".py", ".json"}:
            digest.update(path.name.encode())
            digest.update(path.read_bytes())
    return digest.hexdigest()[:16]


def food_counts(menu_json: str, analysis_json: str | None) -> VerdictCounts | None:
    """The food-only verdict counts of a stored menu (D21), or None.

    The analysis is the one ``GET`` serves (:func:`served_analysis`), so a
    retired engine counts nothing. None when there is no such analysis, or
    when the menu or the analysis does not read as the Dart ``Menu`` /
    ``MenuAnalysed`` (an upload is stored as-is and need not); the counts
    are :meth:`VerdictCounts.of`'s, never a formula of this module's.
    """
    analysis = served_analysis(analysis_json)
    if analysis is None:
        return None
    try:
        menu = Menu.model_validate(from_json(menu_json))
        analysed = MenuAnalysed.model_validate(analysis)
    except ValidationError:
        return None
    return VerdictCounts.of(menu, analysed)


def is_weaker_upload(
    *,
    dish_count: int,
    analysis_json: str | None,
    stored_dish_count: int,
    stored_analysis_json: str | None,
) -> bool:
    """Whether an upload of a menu with ``dish_count`` dishes and
    ``analysis_json`` is weaker than the stored row, and so must leave its
    menu and analysis alone, only counting as a sighting (#688).

    Weaker is a menu with no dishes where the row has some, or no analysis
    where the row has one ``GET`` serves (:func:`served_analysis`; a retired
    engine's (#557) counts as none).
    """
    if dish_count == 0 < stored_dish_count:
        return True
    return analysis_json is None and served_analysis(stored_analysis_json) is not None


def prepare_upload(
    *,
    venue_name: str | None,
    city: str | None,
    menu: dict[str, Any],
    analysis: dict[str, Any] | None,
    now: datetime,
    latitude: float | None = None,
    longitude: float | None = None,
    address: str | None = None,
    place_id: str | None = None,
    origin: str | None = None,
) -> Upload:
    """One upload as the store reads it. ``ValueError`` when ``menu`` or
    ``analysis`` holds NaN/Infinity. Coordinates count only as a pair."""
    located = latitude is not None and longitude is not None
    return Upload(
        menu=menu,
        menu_json=to_json(menu),
        analysis_json=None if analysis is None else to_json(analysis),
        dish_count=count_dishes(menu),
        score=score_of(analysis),
        now=utc(now),
        venue_name=venue_name,
        city=city,
        address=address,
        place_id=place_id,
        latitude=latitude if located else None,
        longitude=longitude if located else None,
        origin=origin,
    )


def from_json(text: str) -> dict[str, Any]:
    """A stored ``menu_json``/``analysis_json`` back as an object.

    Only ever called on text ``to_json`` wrote, so it is an object; anything
    else (a menu edited by hand) reads as an empty one rather than a 500.
    """
    value = json.loads(text)
    return value if isinstance(value, dict) else {}


def served_analysis(text: str | None) -> dict[str, Any] | None:
    """A stored ``analysis_json`` as ``GET /v1/menus/...`` serves it.

    None when there is none, and None when it names an ``engine`` this
    server no longer has (#557): a ``kind`` that is neither ``rules`` nor
    ``model``, or one whose fields do not validate. An analysis with no
    ``engine`` key is served as stored: the upload never required one.
    """
    if text is None:
        return None
    analysis = from_json(text)
    if "engine" in analysis:
        try:
            _ENGINE.validate_python(analysis["engine"])
        except ValidationError:
            return None
    return analysis
