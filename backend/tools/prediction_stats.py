"""Measure Keton against our own labels, from its prediction log (#535).

The server writes one document per Keton analysis, every dish of it in an
array, to the store's ``predictions`` (``app.services.prediction_log``,
D47: a Firestore collection, or the SQL table locally). This person-run
tool reads them and never writes; a dish seen in several analyses is one
record (the first). It never calls a labeller
or any model: a labelling run costs money and needs the owner's approval,
so it happens elsewhere, from the file :option:`--export` writes, and comes
back as the file :option:`--labels` reads.

It reads the store the server's settings name: ``STORE_BACKEND`` and,
for Firestore, ``FIRESTORE_PROJECT`` and ``FIRESTORE_DATABASE`` (signed in
with ``gcloud auth application-default login`` as someone who may read the
project's Firestore), or ``DATABASE_URL`` for SQL; from the environment or
``backend/.env``.

Export the dishes to label (one JSON line per record: ``key``, ``input``,
``source``, ``bundle_version``), optionally filtered and sampled::

    cd backend
    uv run python tools/prediction_stats.py --export to_label.jsonl \\
        --source wolt --bundle-version 0.4 --limit 500 --seed 1

Print the statistics from a labels file, one JSON line per dish,
``{"key": "<key>", "verdict": "orderAsIs" | "modifiable" | "nonKeto" |
"notADish"}``::

    uv run python tools/prediction_stats.py --labels labels.jsonl

For all labelled dishes, then per source (and per bundle version when more
than one is present): the number of dishes, the 4 by 4 table of the label's
verdict against Keton's, the agreement rate, green precision (of the dishes
Keton calls ``orderAsIs``, the share the labels call ``orderAsIs`` too), the
dishes the labels call ``nonKeto`` and Keton ``orderAsIs``, and the share
Keton marked unsure. Every rate comes with a 95% Wilson interval.

Reading is :func:`read_store`; :func:`read_records` turns its documents
into one record per dish, and everything after it is pure functions over
plain lists, which is what the tests exercise.
"""

import argparse
import asyncio
import json
import math
import random
import sys
from collections.abc import Callable, Iterable, Mapping, Sequence
from dataclasses import dataclass, field
from typing import Any, Final, TextIO

from app.config import Settings
from app.services.prediction_log import VERDICTS
from app.store.factory import build_store
from app.store.sql import SqlStore

Z_95: Final = 1.959963984540054
"""The normal quantile of a two-sided 95% interval."""


def read_records(
    documents: Iterable[Mapping[str, Any]],
    *,
    source: str | None = None,
    bundle_version: str | None = None,
) -> list[dict[str, Any]]:
    """One record per dish of ``documents`` (only the keys this tool reads:
    ``_id`` (the dish's key), ``input``, ``source``, ``bundle_version``,
    ``verdict``, ``unsure``), for ``source`` and ``bundle_version`` when
    given. A key met again (the same dish in a later analysis) keeps its
    first record."""
    records: dict[str, dict[str, Any]] = {}
    for document in documents:
        if source is not None and document.get("source") != source:
            continue
        if bundle_version is not None and document.get("bundle_version") != (
            bundle_version
        ):
            continue
        for dish in document.get("dishes") or ():
            key = str(dish["key"])
            records.setdefault(
                key,
                {
                    "_id": key,
                    "input": dish["input"],
                    "source": document["source"],
                    "bundle_version": document["bundle_version"],
                    "verdict": dish["verdict"],
                    "unsure": dish["unsure"],
                },
            )
    return list(records.values())


# --- export -----------------------------------------------------------------


def export_rows(
    records: Sequence[Mapping[str, Any]], *, limit: int | None = None, seed: int = 0
) -> list[dict[str, Any]]:
    """One export row per record, in key order: ``key``, ``input``,
    ``source``, ``bundle_version``. With ``limit`` below the number of
    records, a random sample of that many, the same for the same ``seed``."""
    ordered = sorted(records, key=lambda record: str(record["_id"]))
    if limit is not None and limit < len(ordered):
        picked = random.Random(seed).sample(range(len(ordered)), limit)
        ordered = [ordered[i] for i in sorted(picked)]
    return [
        {
            "key": record["_id"],
            "input": record["input"],
            "source": record["source"],
            "bundle_version": record["bundle_version"],
        }
        for record in ordered
    ]


def write_export(rows: Iterable[Mapping[str, Any]], out: TextIO) -> int:
    """Write ``rows`` as JSON lines; returns how many."""
    count = 0
    for row in rows:
        out.write(json.dumps(row, ensure_ascii=False, sort_keys=True) + "\n")
        count += 1
    return count


# --- labels -----------------------------------------------------------------


@dataclass(frozen=True)
class Labels:
    """A labels file, read."""

    verdicts: dict[str, str]
    """Each key's labelled verdict; a repeated key keeps its last line."""
    malformed: int = 0
    """Lines skipped: not JSON, not an object, no string key or an unknown
    verdict."""
    repeated: int = 0
    """Lines whose key an earlier line already labelled."""


def read_labels(lines: Iterable[str]) -> Labels:
    """Parse a JSON-lines labels file. Blank lines are ignored; a malformed
    line is skipped and counted. Never raises."""
    verdicts: dict[str, str] = {}
    malformed = repeated = 0
    for line in lines:
        if not line.strip():
            continue
        try:
            row = json.loads(line)
        except json.JSONDecodeError:
            malformed += 1
            continue
        if (
            not isinstance(row, dict)
            or not isinstance(row.get("key"), str)
            or row.get("verdict") not in VERDICTS
        ):
            malformed += 1
            continue
        if row["key"] in verdicts:
            repeated += 1
        verdicts[row["key"]] = row["verdict"]
    return Labels(verdicts=verdicts, malformed=malformed, repeated=repeated)


# --- the join ---------------------------------------------------------------


@dataclass(frozen=True)
class Pair:
    """One labelled dish: our label beside Keton's answer."""

    label: str
    keton: str
    unsure: bool
    source: str
    bundle_version: str


@dataclass(frozen=True)
class Joined:
    """Records and labels, joined by key."""

    pairs: list[Pair]
    """One per record that has a label, in key order."""
    records_without_label: int
    """Records no label names: skipped."""
    labels_without_record: int
    """Labels naming no record (another filter, another database): skipped."""


def join(records: Sequence[Mapping[str, Any]], labels: Labels) -> Joined:
    """Join ``records`` to ``labels`` by key; a record whose verdict is not
    one of the four counts as having no label to compare."""
    by_key = {str(record["_id"]): record for record in records}
    pairs: list[Pair] = []
    for key in sorted(by_key):
        record = by_key[key]
        label = labels.verdicts.get(key)
        if label is None or record.get("verdict") not in VERDICTS:
            continue
        pairs.append(
            Pair(
                label=label,
                keton=str(record["verdict"]),
                unsure=bool(record.get("unsure", False)),
                source=str(record.get("source")),
                bundle_version=str(record.get("bundle_version")),
            )
        )
    return Joined(
        pairs=pairs,
        records_without_label=len(by_key) - len(pairs),
        labels_without_record=sum(1 for key in labels.verdicts if key not in by_key),
    )


# --- the arithmetic ---------------------------------------------------------


def wilson(successes: int, trials: int, z: float = Z_95) -> tuple[float, float]:
    """The Wilson score interval of ``successes`` in ``trials``; ``(0, 1)``
    for no trials."""
    if trials == 0:
        return 0.0, 1.0
    p = successes / trials
    denominator = 1 + z * z / trials
    centre = (p + z * z / (2 * trials)) / denominator
    half = z * math.sqrt(p * (1 - p) / trials + z * z / (4 * trials * trials))
    half /= denominator
    return max(0.0, centre - half), min(1.0, centre + half)


@dataclass(frozen=True)
class Rate:
    """``hits`` out of ``total``, with its 95% interval."""

    hits: int
    total: int

    @property
    def value(self) -> float | None:
        """The rate, or ``None`` with nothing to divide by."""
        return self.hits / self.total if self.total else None

    @property
    def interval(self) -> tuple[float, float]:
        """The 95% Wilson interval."""
        return wilson(self.hits, self.total)

    def text(self) -> str:
        """``"0.750 (3/4, 95% CI 0.301-0.954)"``, or ``"n/a (0/0)"``."""
        if self.value is None:
            return "n/a (0/0)"
        low, high = self.interval
        return (
            f"{self.value:.3f} ({self.hits}/{self.total}, 95% CI {low:.3f}-{high:.3f})"
        )


@dataclass(frozen=True)
class Stats:
    """The statistics of one set of labelled dishes."""

    dishes: int
    table: dict[str, dict[str, int]] = field(default_factory=dict)
    """``table[label][keton]``: how many dishes, over all four verdicts."""
    agreement: Rate = Rate(0, 0)
    """Dishes where Keton's verdict equals the label."""
    green_precision: Rate = Rate(0, 0)
    """Of the dishes Keton calls ``orderAsIs``, those the labels call so too."""
    nonketo_called_green: Rate = Rate(0, 0)
    """Of the dishes the labels call ``nonKeto``, those Keton calls
    ``orderAsIs``: the error that hurts a dieter most."""
    unsure: Rate = Rate(0, 0)
    """Dishes Keton marked unsure."""


def stats(pairs: Sequence[Pair]) -> Stats:
    """The statistics of ``pairs``. Pure."""
    table = {label: dict.fromkeys(VERDICTS, 0) for label in VERDICTS}
    for pair in pairs:
        table[pair.label][pair.keton] += 1
    green = "orderAsIs"
    keton_green = sum(table[label][green] for label in VERDICTS)
    return Stats(
        dishes=len(pairs),
        table=table,
        agreement=Rate(sum(table[v][v] for v in VERDICTS), len(pairs)),
        green_precision=Rate(table[green][green], keton_green),
        nonketo_called_green=Rate(
            table["nonKeto"][green], sum(table["nonKeto"].values())
        ),
        unsure=Rate(sum(1 for pair in pairs if pair.unsure), len(pairs)),
    )


def sections(pairs: Sequence[Pair]) -> list[tuple[str, Stats]]:
    """The titled statistics to print: all dishes, each source, and each
    bundle version when more than one is present."""
    out = [("All labelled dishes", stats(pairs))]
    for source in sorted({pair.source for pair in pairs}):
        out.append(
            (f"Source {source}", stats([p for p in pairs if p.source == source]))
        )
    versions = sorted({pair.bundle_version for pair in pairs})
    if len(versions) > 1:
        for version in versions:
            out.append(
                (
                    f"Bundle version {version}",
                    stats([p for p in pairs if p.bundle_version == version]),
                )
            )
    return out


def render(title: str, result: Stats) -> str:
    """One section as text."""
    width = max(len(v) for v in VERDICTS) + 2
    lines = [f"== {title}", f"dishes: {result.dishes}", ""]
    lines.append(
        "label \\ keton".ljust(width + 2) + "".join(v.rjust(width) for v in VERDICTS)
    )
    for label in VERDICTS:
        row = result.table.get(label, {})
        lines.append(
            label.ljust(width + 2)
            + "".join(str(row.get(v, 0)).rjust(width) for v in VERDICTS)
        )
    lines += [
        "",
        f"agreement: {result.agreement.text()}",
        f"green precision: {result.green_precision.text()}",
        f"labels nonKeto, Keton orderAsIs: {result.nonketo_called_green.hits}"
        f" of {result.nonketo_called_green.total} labelled nonKeto,"
        f" {result.nonketo_called_green.text()}",
        f"unsure: {result.unsure.text()}",
    ]
    return "\n".join(lines)


def report(joined: Joined, labels: Labels) -> str:
    """The whole statistics report."""
    head = [
        f"labelled dishes: {len(joined.pairs)}",
        f"records without a label (skipped): {joined.records_without_label}",
        f"labels without a record (skipped): {joined.labels_without_record}",
        f"malformed label lines (skipped): {labels.malformed}",
        f"repeated label keys (last kept): {labels.repeated}",
    ]
    parts = ["\n".join(head)]
    parts += [render(title, result) for title, result in sections(joined.pairs)]
    return "\n\n".join(parts) + "\n"


# --- the command ------------------------------------------------------------

DocumentReader = Callable[[Settings], list[dict[str, Any]]]
"""Reads every prediction document of the store ``Settings`` names."""


async def _read_all(settings: Settings) -> list[dict[str, Any]]:
    store = build_store(settings)
    if isinstance(store, SqlStore):
        await store.open_read_only()
    try:
        return [document async for document in store.predictions.read_all()]
    finally:
        await store.aclose()


def read_store(settings: Settings) -> list[dict[str, Any]]:
    """Every prediction document of the store ``settings`` names; the only
    read. Nothing is written, not even the SQL store's startup work."""
    return asyncio.run(_read_all(settings))


def _arguments(argv: Sequence[str] | None) -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="Export Keton's logged predictions for labelling, or "
        "compare them with a labels file. Read-only; calls no model."
    )
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument("--export", metavar="FILE", help="write dishes to label")
    mode.add_argument("--labels", metavar="FILE", help="read labels, print stats")
    parser.add_argument("--source", help="only records from this source")
    parser.add_argument("--bundle-version", help="only records of this bundle")
    parser.add_argument("--limit", type=int, help="export a random sample this big")
    parser.add_argument("--seed", type=int, default=0, help="the sample's seed")
    return parser.parse_args(argv)


def main(
    argv: Sequence[str] | None = None,
    *,
    read_documents: DocumentReader = read_store,
    settings: Settings | None = None,
    stdout: TextIO | None = None,
) -> int:
    """Run the tool; returns the exit status."""
    out = stdout or sys.stdout
    args = _arguments(argv)
    if args.limit is not None and args.limit < 0:
        out.write("--limit must not be negative.\n")
        return 2
    records = read_records(
        read_documents(settings or Settings()),
        source=args.source,
        bundle_version=args.bundle_version,
    )
    if args.export:
        rows = export_rows(records, limit=args.limit, seed=args.seed)
        with open(args.export, "w", encoding="utf-8", newline="\n") as file:
            count = write_export(rows, file)
        out.write(f"exported {count} of {len(records)} records to {args.export}\n")
        return 0
    with open(args.labels, encoding="utf-8") as file:
        labels = read_labels(file)
    out.write(report(join(records, labels), labels))
    return 0


if __name__ == "__main__":  # pragma: no cover - the person-run entry point
    sys.exit(main())
