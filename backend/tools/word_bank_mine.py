"""Print candidate words for Keton's word bank from labelled dishes (#548).

A person-run tool. It joins the labelling round's two files on ``uid``
(``items.jsonl``: ``name``, ``description``, ``options_flat``;
``LABELS_UNIQUE.jsonl``: ``final.facts``, ``final.flags``) and, for each
fact and flag the bank explains (:data:`app.model.word_bank.EXPLAINABLE`),
prints the words and two-word phrases that appear much more often in dishes
with that fact than in dishes without it, with both counts, leaving out the
words the bank already holds. A person reads the list and adds to
``app/model/word_bank.json`` only the words that really name a carb source.

It reads local files only, sends nothing anywhere and writes nothing into
the repository: its output goes to the terminal or to ``--out``. The data
files are not in git, so no test runs this tool, and dish text never reaches
a commit.

    cd backend
    uv run python tools/word_bank_mine.py \\
        --items ../ml/tags/items.jsonl \\
        --labels ../ml/tags/LABELS_UNIQUE.jsonl \\
        --split ../ml/tags/split.json --only train \\
        --out /tmp/candidates.txt

Text per fact follows the matcher: the dish's name and description for every
fact and flag, plus its option text for ``carb_choice`` and
``sweet_sauce_separable``.
"""

import argparse
import json
import sys
from collections import Counter
from collections.abc import Iterable, Iterator
from dataclasses import dataclass
from pathlib import Path
from typing import Final, TextIO

from app.keto.normaliser import normalise
from app.model.word_bank import BANK, EXPLAINABLE, OPTION_TEXT_KEYS

_MIN_WITH: Final = 5
"""A candidate must appear in at least this many dishes with the key."""


@dataclass(frozen=True)
class Row:
    """One labelled dish: its texts and its final facts and flags."""

    key: str
    core: str
    options: str
    labels: frozenset[str]


def _jsonl(path: Path) -> Iterator[dict[str, object]]:
    with path.open(encoding="utf-8") as handle:
        for line in handle:
            if line.strip():
                yield json.loads(line)


def load_rows(
    items: Path, labels: Path, split: Path | None, only: str | None
) -> list[Row]:
    """The labelled dishes joined on ``uid``, optionally one split only."""
    by_uid: dict[str, frozenset[str]] = {}
    for record in _jsonl(labels):
        final = record.get("final")
        if not isinstance(final, dict):
            continue
        names = [*final.get("facts", []), *final.get("flags", [])]
        by_uid[str(record["uid"])] = frozenset(str(name) for name in names)
    splits: dict[str, str] = {}
    if split is not None:
        splits = json.loads(split.read_text(encoding="utf-8"))["dish"]
    rows: list[Row] = []
    for item in _jsonl(items):
        uid = str(item.get("uid"))
        if uid not in by_uid:
            continue
        key = str(item.get("key"))
        if only is not None and splits.get(key) != only:
            continue
        core = normalise(f"{item.get('name') or ''} {item.get('description') or ''}")
        rows.append(
            Row(key, core, normalise(str(item.get("options_flat") or "")), by_uid[uid])
        )
    return rows


def grams(text: str) -> set[str]:
    """The distinct words and two-word phrases of normalised ``text``."""
    words = [word for word in text.split(" ") if len(word) > 1]
    return {*words, *(f"{a} {b}" for a, b in zip(words, words[1:], strict=False))}


def candidates(
    rows: Iterable[Row], target: str, known: set[str], top: int
) -> list[tuple[str, int, int, float]]:
    """``(gram, with, without, lift)`` for ``target``, best lift first."""
    with_key: Counter[str] = Counter()
    without_key: Counter[str] = Counter()
    n_with = n_without = 0
    for row in rows:
        text = row.core
        if target in OPTION_TEXT_KEYS:
            text = f"{row.core} {row.options}"
        seen = grams(text)
        if target in row.labels:
            n_with += 1
            with_key.update(seen)
        else:
            n_without += 1
            without_key.update(seen)
    if not n_with or not n_without:
        return []
    scored = []
    for gram, count in with_key.items():
        if count < _MIN_WITH or gram in known:
            continue
        share_with = count / n_with
        share_without = (without_key[gram] + 1) / n_without
        scored.append((gram, count, without_key[gram], share_with / share_without))
    scored.sort(key=lambda entry: (-entry[3], -entry[1]))
    return scored[:top]


def report(rows: list[Row], top: int, out: TextIO) -> None:
    """Write each key's candidates to ``out``."""
    known = {entry.normalised for entry in BANK}
    for target in EXPLAINABLE:
        n_with = sum(1 for row in rows if target in row.labels)
        out.write(f"== {target} ({n_with} dishes)\n")
        for gram, n_in, n_out, lift in candidates(rows, target, known, top):
            out.write(f"{lift:8.1f}  {n_in:5d}  {n_out:6d}  {gram}\n")


def main(argv: list[str] | None = None) -> int:
    """Parse the arguments and print the report."""
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--items", type=Path, required=True)
    parser.add_argument("--labels", type=Path, required=True)
    parser.add_argument("--split", type=Path)
    parser.add_argument("--only", help="keep one split (train, dev, test)")
    parser.add_argument("--top", type=int, default=60)
    parser.add_argument("--out", type=Path, help="a path outside the repository")
    args = parser.parse_args(argv)
    rows = load_rows(args.items, args.labels, args.split, args.only)
    if args.out is None:
        report(rows, args.top, sys.stdout)
    else:
        with args.out.open("w", encoding="utf-8") as handle:
            report(rows, args.top, handle)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
