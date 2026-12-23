"""Pick a varied sample of the owner's labelled dishes for the bake-off.

A person-run tool. It reads Keton's training rows
(``ml/tags/train_data.jsonl``, never in git), picks dishes that differ from
each other and writes three files into a folder git ignores::

    cd backend
    uv run python tools/sample_dishes.py --rows ../ml/tags/train_data.jsonl
    # a retest on new dishes:
    uv run python tools/sample_dishes.py --rows ... --out bakeoff_work/retest \\
        --exclude bakeoff_work/sample/key.jsonl

* ``dishes.jsonl``: the bake-off's ``--dishes``, with new ids and no
  restaurant.
* ``key.jsonl``: which row each dish came from, and Keton's labels.

It prints counts only, never a dish's words, and sends nothing. The logic is
``app/facts_bakeoff/sample.py``; the guide is ``docs/FACT_BAKEOFF.md``.
"""

import argparse
import json
import sys
from collections.abc import Iterable
from pathlib import Path
from typing import Any

from app.facts_bakeoff.sample import QUOTAS, pick, trait_counts, usable, written


def _read(path: Path) -> list[dict[str, Any]]:
    with path.open(encoding="utf-8") as lines:
        return [json.loads(line) for line in lines if line.strip()]


def _write(path: Path, rows: Iterable[dict[str, Any]]) -> None:
    text = "".join(json.dumps(row, ensure_ascii=False) + "\n" for row in rows)
    path.write_text(text, encoding="utf-8")


def main(argv: list[str] | None = None) -> int:
    """Run the tool; 0 when the whole sample was written, 1 otherwise."""
    parser = argparse.ArgumentParser(description="Pick dishes for the bake-off.")
    parser.add_argument("--rows", type=Path, required=True, help="train_data.jsonl")
    parser.add_argument("--out", type=Path, default=Path("bakeoff_work/sample"))
    parser.add_argument("--count", type=int, default=100)
    parser.add_argument("--per-menu", type=int, default=25)
    parser.add_argument("--seed", type=int, default=2026)
    parser.add_argument("--exclude", type=Path, action="append", default=[])
    args = parser.parse_args(argv)
    if args.count < 1 or args.per_menu < 1:
        parser.error("--count and --per-menu must be 1 or more")

    used = frozenset(row["row_id"] for path in args.exclude for row in _read(path))
    rows = usable(_read(args.rows), exclude=used)
    picked = pick(rows, args.count, args.seed)
    dishes, key = written(picked, args.per_menu)
    args.out.mkdir(parents=True, exist_ok=True)
    _write(args.out / "dishes.jsonl", dishes)
    _write(args.out / "key.jsonl", key)

    print(f"{len(rows)} dishes could be picked, {len(picked)} were.")
    for trait, have in trait_counts(picked).items():
        wanted = QUOTAS[trait] * args.count / 100
        short = "  (fewer than wanted)" if have < wanted else ""
        print(f"  {trait}: {have}{short}")
    print(f"Written to {args.out}. These files hold real dishes: never commit them.")
    return 0 if len(picked) == args.count else 1


if __name__ == "__main__":
    sys.exit(main())
