"""Picking a varied sample of the owner's labelled dishes for the bake-off.

Keton was trained on about 21,000 labelled dishes that never enter the
repository (``ml/README.md``). Their training rows
(``ml/tags/train_data.jsonl``, written by ``ml/tags/step8_data.py``) hold
each dish as the four-line text Keton reads, with its item type, its carb
facts and flags and its venue. This module picks a few of them, as different
from each other as it can, and writes them as the bake-off's dishes file.

**Which rows may be picked.** Real dishes of the held-out ``test`` split,
which Keton never saw, so that a model and Keton can be compared on them.
A row whose text cannot be read back into the same text is left out, and so
are a very long dish and a second copy of a name.

**Variety.** Every row gets *traits*: its keto verdict, its language and the
foods its words name (:data:`WORDS`). Each trait has a quota, and the next
dish picked is the one that fills most of what is still missing. The words
only steer the choice; they are never a label.

**What leaves the computer.** The dishes file carries new ids (``r001``) and
invented menu ids, and no venue. The *key* file ties each new id to its row
and holds Keton's labels; it stays with the owner.

Pure: no I/O, no clock, no network; the same rows and seed give the same
sample.
"""

import random
import re
import unicodedata
from collections import Counter
from collections.abc import Iterable
from dataclasses import dataclass
from typing import Any, Final

from app.model.decision import derive
from app.model.dish_input import InvalidDishInput, validate
from app.model.dish_text import MANDATORY_MARK, PAID_MARK, dish_text

MAX_TEXT_LENGTH: Final = 1200
"""The longest dish text that may be picked, in characters."""

MAX_PER_VENUE: Final = 2
"""The most dishes picked from one restaurant."""

_LINES: Final = re.compile(
    r"קטגוריה: (?P<category>[^\n]*)\n"
    r"מנה: (?P<name>[^\n]*)\n"
    r"תיאור: (?P<description>[^\n]*)\n"
    r"אפשרויות: (?P<options>[^\n]*)"
)

WORDS: Final[dict[str, tuple[str, ...]]] = {
    "beef or lamb": ("אנטריקוט", "סטייק", "כבש", "בקר", "קבב", "beef", "steak", "lamb"),
    "poultry": ("עוף", "פרגית", "הודו", "ברווז", "chicken", "turkey", "duck"),
    "processed meat": ("נקניק", "סלמי", "בייקון", "חזיר", "sausage", "bacon", "ham"),
    "fish": ("סלמון", "דניס", "טונה", "לברק", "דג ", "salmon", "tuna", "fish"),
    "shellfish": ("שרימפס", "קלמארי", "סרטן", "מולים", "shrimp", "calamari", "crab"),
    "egg": ("ביצה", "ביצים", "חביתה", "שקשוקה", "egg", "omelette"),
    "cheese": ("גבינ", "מוצרלה", "פרמזן", "פטה", "חלומי", "cheese", "mozzarella"),
    "cream or butter": ("שמנת", "חמאה", "יוגורט", "קרם", "cream", "butter", "yogurt"),
    "legumes": (
        "חומוס",
        "פלאפל",
        "עדשים",
        "שעועית",
        "טופו",
        "hummus",
        "lentil",
        "tofu",
    ),
    "plant based": ("טבעוני", "צמחוני", "vegan", "vegetarian"),
    "salad": ("סלט", "salad"),
    "soup": ("מרק", "soup"),
    "pasta or pizza": ("פסטה", "פיצה", "רביולי", "ניוקי", "pasta", "pizza"),
    "bread": ("לחמנ", "פיתה", "טוסט", "כריך", "חלה", "bun", "bread", "sandwich"),
    "rice or noodles": ("אורז", "נודלס", "סושי", "ריזוטו", "rice", "noodle", "sushi"),
    "potato": ("צ'יפס", "ציפס", "תפוח אדמה", "פירה", "fries", "potato"),
    "breaded or fried": ("שניצל", "פריך", "מטוגן", "טמפורה", "crispy", "fried"),
    "sweet": ("עוגה", "עוגת", "שוקולד", "גלידה", "קינוח", "cake", "chocolate"),
    "honey or syrup": ("דבש", "סילאן", "מייפל", "honey", "maple"),
    "sweet sauce": ("טריאקי", "צ'ילי מתוק", "ברביקיו", "teriyaki", "bbq"),
    "gluten free": ("ללא גלוטן", "בלי גלוטן", "gluten"),
    "nuts or tahini": ("טחינה", "אגוז", "שקד", "פיסטוק", "tahini", "nuts", "almond"),
    "drink": ("קפה", "מיץ", "לימונדה", "בירה", "coffee", "juice", "beer"),
}
"""Words that hint at a food, by trait: enough to steer a sample to
different dishes, not a vocabulary."""

QUOTAS: Final[dict[str, int]] = {
    "verdict orderAsIs": 25,
    "verdict modifiable": 35,
    "verdict nonKeto": 28,
    "verdict notADish": 3,
    "Hebrew": 60,
    "English": 12,
    "both languages": 15,
    "no description": 12,
    "has a choice": 25,
    **dict.fromkeys(WORDS, 7),
}
"""How many of 100 picked dishes should carry each trait."""


@dataclass(frozen=True)
class SampleRow:
    """One labelled dish that may be picked."""

    row_id: str
    """Its id in the training rows."""

    venue: str
    """Its restaurant; used to spread the sample, never written out."""

    dish: dict[str, Any]
    """The Keton dish input its text says."""

    labels: dict[str, Any]
    """Keton's labels: ``item_type``, ``carb_facts``, ``carb_flags`` and the
    ``verdict`` its tree gives them in a restaurant."""

    traits: frozenset[str]
    """The traits of :data:`QUOTAS` it carries."""


def _group(text: str) -> dict[str, Any]:
    required = text.startswith(MANDATORY_MARK + " ")
    paid = text.startswith(PAID_MARK + " ")
    if required or paid:
        text = text.split("] ", 1)[1]
    label, _, values = text.partition(": ")
    return {
        "label": label,
        "required": True if required else None,
        "values": [
            {"name": name, "paid": True if paid else None}
            for name in values.split(", ")
        ],
    }


def dish_of_text(text: str) -> dict[str, Any] | None:
    """The dish input whose Keton text is ``text``, or ``None`` when it
    cannot be read back exactly."""
    match = _LINES.fullmatch(text)
    if match is None:
        return None
    groups: list[str] = []
    for part in match["options"].split("; ") if match["options"] else []:
        if ": " in part or not groups:
            groups.append(part)
        else:
            groups[-1] += "; " + part
    row = {
        "category": match["category"],
        "name": match["name"],
        "description": match["description"],
        "options": [_group(group) for group in groups],
    }
    dish = validate(row)
    if isinstance(dish, InvalidDishInput) or dish_text(dish) != text:
        return None
    return row


def _language(text: str) -> str:
    hebrew = len(re.findall(r"[א-ת]", text))
    latin = len(re.findall(r"[A-Za-z]", text))
    if latin > 4 * hebrew:
        return "English"
    return "both languages" if latin >= 4 and hebrew else "Hebrew"


def _traits(dish: dict[str, Any], verdict: str) -> frozenset[str]:
    own = f"{dish['category']} {dish['name']} {dish['description']} ".lower()
    traits = {f"verdict {verdict}", _language(own)}
    traits.update(
        trait for trait, words in WORDS.items() if any(word in own for word in words)
    )
    if not dish["description"]:
        traits.add("no description")
    if any(group["required"] for group in dish["options"]):
        traits.add("has a choice")
    return frozenset(traits)


def _name_key(name: str) -> str:
    kept = (c for c in name.lower() if unicodedata.category(c)[0] in "LN")
    return "".join(kept)


def usable(
    rows: Iterable[dict[str, Any]], *, exclude: frozenset[str] = frozenset()
) -> list[SampleRow]:
    """The training rows that may be picked, in their order. ``exclude``
    holds row ids an earlier sample used, so that a retest is on new
    dishes."""
    kept: list[SampleRow] = []
    names: set[str] = set()
    for row in rows:
        if row["split"] != "test" or row["synthetic"]:
            continue
        if row["id"] in exclude or len(row["text"]) > MAX_TEXT_LENGTH:
            continue
        dish = dish_of_text(row["text"])
        if dish is None:
            continue
        name = _name_key(dish["name"])
        if not name or name in names:
            continue
        names.add(name)
        verdict = derive(row["item_type"], row["facts"], row["flags"], False)[0]
        kept.append(
            SampleRow(
                row_id=row["id"],
                venue=row["venue"],
                dish=dish,
                labels={
                    "item_type": row["item_type"],
                    "carb_facts": sorted(row["facts"]),
                    "carb_flags": sorted(row["flags"]),
                    "verdict": verdict,
                },
                traits=_traits(dish, verdict),
            )
        )
    return kept


def pick(rows: list[SampleRow], count: int, seed: int) -> list[SampleRow]:
    """``count`` of ``rows`` (fewer when they run out), chosen one at a time:
    always the dish whose traits fill most of the quotas' missing share."""
    order = sorted(rows, key=lambda row: row.row_id)
    random.Random(seed).shuffle(order)  # noqa: S311 - a sample, not a secret
    quotas = {trait: quota * count / 100 for trait, quota in QUOTAS.items()}
    have: Counter[str] = Counter()
    venues: Counter[str] = Counter()
    picked: list[SampleRow] = []

    def gain(row: SampleRow) -> float:
        return sum(
            max(0.0, 1 - have[trait] / quotas[trait]) for trait in sorted(row.traits)
        )

    while order and len(picked) < count:
        best = max(range(len(order)), key=lambda index: gain(order[index]))
        row = order.pop(best)
        if venues[row.venue] >= MAX_PER_VENUE:
            continue
        venues[row.venue] += 1
        have.update(row.traits)
        picked.append(row)
    return picked


def written(
    picked: list[SampleRow], per_menu: int
) -> tuple[list[dict[str, Any]], list[dict[str, Any]]]:
    """The lines of the dishes file and of the key file for ``picked``, in
    invented menus of ``per_menu`` dishes."""
    dishes, key = [], []
    for index, row in enumerate(picked):
        new_id = f"r{index + 1:03d}"
        menu_id = f"m{index // per_menu + 1}"
        dishes.append({"id": new_id, "menu_id": menu_id, **row.dish})
        key.append({"id": new_id, "row_id": row.row_id, **row.labels})
    return dishes, key


def trait_counts(picked: list[SampleRow]) -> dict[str, int]:
    """How many picked dishes carry each trait of :data:`QUOTAS`."""
    have = Counter(trait for row in picked for trait in row.traits)
    return {trait: have[trait] for trait in QUOTAS}
