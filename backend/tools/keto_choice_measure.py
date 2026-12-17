"""Measure the named keto choice (#525) against the labellers' ``keto_choice``.

A local, person-run measurement. It reads the labelling round's dishes
(``ml/tags/items.jsonl``) and their unique labels
(``ml/tags/LABELS_UNIQUE.jsonl``), both untracked and never committed, runs
:func:`app.model.keto_choice.keto_choice` over every labelled dish that has
a ``final.keto_choice`` text, with the labellers' own facts, and prints:

* how many such dishes there are, and how many of them have a fact the
  function serves (``carb_choice`` or ``sweet_sauce_separable``);
* the share for which a line is produced;
* the share of named values the labeller also named (a value counts as
  named when its normalised text is inside the labeller's normalised
  ``keto_choice``);
* with ``--show N``, up to N named values the labeller did not name, for a
  person to read, and with ``--sample N --seed S`` a random N of *all* the
  named values instead. These lines hold dish text: they go to the
  terminal only.

It sends nothing to any service and writes no file.

**Where the option groups come from.** The option text of ``items.jsonl``
is the labelling round's (``ml/tags/step1_items.py``): groups joined with
``"; "``, each ``"[mark] name: v1, v2"``. That text cannot be split back
into values safely: a value such as "לא, תודה" holds the separator, and the
first version of this script named "לא" and "תודה" as two keto options. So
for a dish the labelling round marked from its raw Wolt menu
(``options_how == "marked"``), the groups are read from that raw file
(``ml/newdata/menus/<slug>.json``, ``--menus``), with each value whole and
``required`` from the group's own minimum, exactly as ``step1_items.py``
read them. The raw groups are used only when they rebuild the item's option
text character for character; otherwise, and for every other dish, the text
is split as before:

* ``[בחירת חובה]`` is a mandatory group (``required`` true);
* ``[תוספת אופציונלית בתשלום]`` or no mark is an optional one (false);
* a dish whose ``options_how`` is not ``marked`` or ``empty`` has no marks
  to read, so its groups are ``required`` null.

    cd backend
    uv run python tools/keto_choice_measure.py --tags ../../ml/tags --show 40
"""

import argparse
import io
import json
import random
import re
import sys
from collections import Counter
from collections.abc import Iterator
from pathlib import Path
from typing import Any, Final

from app.keto.models import Dish, DishOption
from app.keto.normaliser import normalise
from app.model.keto_choice import CARB_CHOICE, SWEET_SAUCE_SEPARABLE, keto_choice

MANDATORY: Final = "[בחירת חובה]"
"""The labelling round's mark of a mandatory group."""

PAID: Final = "[תוספת אופציונלית בתשלום]"
"""The labelling round's mark of an optional group whose values all cost."""

_MARKED: Final = frozenset({"marked", "empty"})

_DIRECTION_MARKS: Final = re.compile("[‪-‮⁦-⁩]")

RawGroup = tuple[str, bool, list[tuple[str, float]]]
"""One raw option group: its name, whether it is mandatory, and its
``(value, price)`` pairs."""


def _clean(text: str) -> str:
    """``step1_items.py``'s ``clean``: no direction marks, single spaces."""
    bare = _DIRECTION_MARKS.sub("", text).replace("‏", "").replace("‎", "")
    return " ".join(bare.split())


def _text_groups(options: str, *, marked: bool) -> list[DishOption]:
    """The groups of an item's option text, split on its separators. A
    value that holds ``", "`` comes out as two."""
    groups: list[DishOption] = []
    for part in options.split("; "):
        text = part.strip()
        required: bool | None = False if marked else None
        if text.startswith("["):
            mark, _, text = text.partition("] ")
            required = mark + "]" == MANDATORY
        name, sep, values = text.partition(": ")
        if not sep or not name.strip():
            continue
        groups.append(
            DishOption(name=name, values=values.split(", "), required=required)
        )
    return groups


def _raw_groups(menu: dict[str, Any]) -> dict[str, list[RawGroup]]:
    """Each item's option groups in a raw Wolt assortment, as
    ``step1_items.py`` reads them: a group is mandatory when its
    ``total_range.min`` is at least one."""
    table = {
        option["id"]: option
        for option in menu.get("options") or []
        if isinstance(option, dict) and option.get("id")
    }
    items: dict[str, list[RawGroup]] = {}
    for item in menu.get("items") or []:
        groups: list[RawGroup] = []
        for link in item.get("options") or []:
            group = table.get(link.get("option_id"))
            if not group:
                continue
            values = [
                (value.get("name") or "", value.get("price") or 0)
                for value in group.get("values") or []
                if isinstance(value, dict)
            ]
            values = [value for value in values if value[0].strip()]
            if not values:
                continue
            limits = (link.get("multi_choice_config") or {}).get("total_range") or {}
            groups.append(
                (
                    link.get("name") or group.get("name") or "",
                    (limits.get("min") or 0) >= 1,
                    values,
                )
            )
        items[item["id"]] = groups
    return items


def _marked_text(groups: list[RawGroup]) -> str:
    """The option text ``step1_items.py`` wrote for ``groups``."""
    parts: list[str] = []
    for name, mandatory, values in groups:
        mark = ""
        if mandatory:
            mark = MANDATORY + " "
        elif all(price > 0 for _, price in values):
            mark = PAID + " "
        parts.append(f"{mark}{name}: {', '.join(value for value, _ in values)}")
    return _clean("; ".join(parts))


class OptionReader:
    """Reads a labelled item's option groups, from its raw menu when that
    rebuilds the item's option text exactly, else from the text."""

    def __init__(self, menus: Path) -> None:
        self._menus = menus
        self._files: dict[str, dict[str, list[RawGroup]] | None] = {}
        self.counts: Counter[str] = Counter()
        """How many items were read from the raw menu and from the text."""

    def _file(self, slug: str) -> dict[str, list[RawGroup]] | None:
        if slug not in self._files:
            path = self._menus / f"{slug}.json"
            self._files[slug] = (
                _raw_groups(json.loads(path.read_text(encoding="utf-8")))
                if path.exists()
                else None
            )
        return self._files[slug]

    def _exact(self, row: dict[str, Any]) -> list[DishOption] | None:
        if row.get("options_how") != "marked":
            return None
        parts = str(row.get("id") or "").split("/")
        if row.get("source") == "new" and len(parts) == 2:
            slug, item = parts
        elif len(parts) == 3 and parts[0] == "wolt":
            slug, item = parts[1], parts[2]
        else:
            return None
        groups = (self._file(slug) or {}).get(item)
        if groups is None or _marked_text(groups) != (row.get("options") or ""):
            return None
        return [
            DishOption(
                name=_clean(name),
                values=[_clean(value) for value, _ in values],
                required=mandatory,
            )
            for name, mandatory, values in groups
        ]

    def groups(self, row: dict[str, Any]) -> list[DishOption]:
        """The option groups of ``row``."""
        exact = self._exact(row)
        if exact is not None:
            self.counts["raw menu"] += 1
            return exact
        self.counts["option text"] += 1
        marked = row.get("options_how") in _MARKED
        return _text_groups(row.get("options") or "", marked=marked)


def _rows(path: Path) -> Iterator[dict[str, Any]]:
    with path.open(encoding="utf-8") as handle:
        for line in handle:
            if line.strip():
                yield json.loads(line)


def _pct(part: int, whole: int) -> str:
    return f"{100 * part / whole:.1f}%" if whole else "-"


def main(argv: list[str] | None = None) -> int:
    """Print the measurement table; returns the exit code."""
    parser = argparse.ArgumentParser(description=(__doc__ or "").split("\n\n")[0])
    parser.add_argument("--tags", type=Path, required=True, help="ml/tags")
    parser.add_argument(
        "--menus",
        type=Path,
        default=None,
        help="the raw Wolt menus (default: <tags>/../newdata/menus)",
    )
    parser.add_argument("--show", type=int, default=0, help="unmatched to print")
    parser.add_argument(
        "--sample", type=int, default=0, help="named values to print, at random"
    )
    parser.add_argument("--seed", type=int, default=0, help="the sample's seed")
    args = parser.parse_args(argv)
    if isinstance(sys.stdout, io.TextIOWrapper):
        sys.stdout.reconfigure(encoding="utf-8")

    reader = OptionReader(args.menus or args.tags.parent / "newdata" / "menus")
    items: dict[str, dict[str, Any]] = {}
    for item in _rows(args.tags / "items.jsonl"):
        items.setdefault(item["uid"], item)

    counts: Counter[str] = Counter()
    unmatched: list[str] = []
    named: list[str] = []
    for label in _rows(args.tags / "LABELS_UNIQUE.jsonl"):
        final = label.get("final") or {}
        wanted = final.get("keto_choice")
        row = items.get(label["uid"])
        if not wanted or row is None:
            continue
        counts["dishes"] += 1
        facts = list(final.get("facts") or [])
        if CARB_CHOICE not in facts and SWEET_SAUCE_SEPARABLE not in facts:
            continue
        counts["served"] += 1
        options = reader.groups(row)
        if not any(group.required for group in options):
            counts["no mandatory group"] += 1
        dish = Dish(
            id=label["uid"],
            name=row.get("name") or "-",
            description=row.get("description") or "",
            price=0,
            options=options,
        )
        choice = keto_choice(dish, facts)
        if choice is None:
            continue
        counts["lines"] += 1
        wanted_text = normalise(wanted)
        for value in choice.values:
            counts["named"] += 1
            agreed = normalise(value) in wanted_text
            line = f"{value!r} | group {choice.group!r} | {wanted!r}"
            named.append(("= " if agreed else "? ") + line)
            if agreed:
                counts["agreed"] += 1
            elif len(unmatched) < args.show:
                unmatched.append(line)

    served = counts["served"]
    print("| measure | count | share |")
    print("|---|---|---|")
    print(f"| labelled dishes with a keto_choice | {counts['dishes']} | |")
    print(
        f"| ... with carb_choice or sweet_sauce_separable | {served} "
        f"| {_pct(served, counts['dishes'])} |"
    )
    print(
        f"| ... options read from the raw menu | {reader.counts['raw menu']} "
        f"| {_pct(reader.counts['raw menu'], served)} |"
    )
    print(
        f"| ... with no mandatory group | {counts['no mandatory group']} "
        f"| {_pct(counts['no mandatory group'], served)} |"
    )
    print(
        f"| a line is produced | {counts['lines']} | {_pct(counts['lines'], served)} |"
    )
    print(f"| values named | {counts['named']} | |")
    print(
        f"| ... also named by the labeller | {counts['agreed']} "
        f"| {_pct(counts['agreed'], counts['named'])} |"
    )
    for line in unmatched:
        print(line)
    if args.sample:
        chosen = random.Random(args.seed).sample(named, min(args.sample, len(named)))
        for line in chosen:
            print(line)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
