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
  person to read. These lines hold dish text: they go to the terminal
  only.

It sends nothing to any service and writes no file.

The option text of ``items.jsonl`` is the labelling round's
(``ml/tags/step1_items.py``): groups joined with ``"; "``, each
``"[mark] name: v1, v2"``. ``[בחירת חובה]`` is a mandatory group
(``required`` true); ``[תוספת אופציונלית בתשלום]`` or no mark is an
optional one (false); a dish whose ``options_how`` is not ``marked`` or
``empty`` has no marks to read, so its groups are ``required`` null.

    cd backend
    uv run python tools/keto_choice_measure.py --tags ../../ml/tags --show 40
"""

import argparse
import io
import json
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

_MARKED: Final = frozenset({"marked", "empty"})


def _groups(options: str, *, marked: bool) -> list[DishOption]:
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


def _rows(path: Path) -> Iterator[dict[str, Any]]:
    with path.open(encoding="utf-8") as handle:
        for line in handle:
            if line.strip():
                yield json.loads(line)


def _pct(part: int, whole: int) -> str:
    return f"{100 * part / whole:.1f}%" if whole else "-"


def main(argv: list[str] | None = None) -> int:
    """Print the measurement table; returns the exit code."""
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    parser.add_argument("--tags", type=Path, required=True, help="ml/tags")
    parser.add_argument("--show", type=int, default=0, help="unmatched to print")
    args = parser.parse_args(argv)
    if isinstance(sys.stdout, io.TextIOWrapper):
        sys.stdout.reconfigure(encoding="utf-8")

    items: dict[str, dict[str, Any]] = {}
    for item in _rows(args.tags / "items.jsonl"):
        items.setdefault(item["uid"], item)

    counts: Counter[str] = Counter()
    unmatched: list[str] = []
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
        marked = row.get("options_how") in _MARKED
        options = _groups(row.get("options") or "", marked=marked)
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
            if normalise(value) in wanted_text:
                counts["agreed"] += 1
            elif len(unmatched) < args.show:
                unmatched.append(f"{value!r} | group {choice.group!r} | {wanted!r}")

    served = counts["served"]
    print("| measure | count | share |")
    print("|---|---|---|")
    print(f"| labelled dishes with a keto_choice | {counts['dishes']} | |")
    print(
        f"| ... with carb_choice or sweet_sauce_separable | {served} "
        f"| {_pct(served, counts['dishes'])} |"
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
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
