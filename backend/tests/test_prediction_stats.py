"""Tests for ``tools/prediction_stats.py`` (#535, D47): the tables from
hand-built records and labels, the labels reader, the export file and the
per-source split, and reading the store's one-document-per-analysis log
(the SQL store; the Firestore store's reading is the store contract
suite's)."""

import asyncio
import io
import json
from collections.abc import Mapping
from datetime import UTC, datetime, timedelta
from pathlib import Path
from typing import Any

import pytest

from app.config import Settings
from app.store.sql import SqlStore
from tools.prediction_stats import (
    Labels,
    Pair,
    Rate,
    export_rows,
    join,
    main,
    read_labels,
    read_records,
    read_store,
    report,
    sections,
    stats,
    wilson,
    write_export,
)


def _record(
    key: str,
    verdict: str,
    *,
    source: str = "wolt",
    version: str = "0.4",
    unsure: bool = False,
) -> dict[str, Any]:
    return {
        "_id": key,
        "input": {
            "category": "Mains",
            "name": f"Dish {key}",
            "description": "",
            "options": [],
        },
        "output": {"logits": {}, "decision": {}},
        "verdict": verdict,
        "unsure": unsure,
        "bundle_version": version,
        "source": source,
        "created_at": "2026-12-01T12:00:00Z",
        "seen": 1,
    }


_RECORDS = [
    _record("a", "orderAsIs"),
    _record("b", "orderAsIs"),
    _record("c", "modifiable", unsure=True),
    _record("d", "nonKeto"),
    _record("e", "notADish", source="tenbis"),
    _record("f", "orderAsIs", source="tenbis"),
    _record("g", "modifiable"),  # never labelled
]

_LABELS = {
    "a": "orderAsIs",
    "b": "nonKeto",  # Keton said green: the costly error
    "c": "orderAsIs",
    "d": "nonKeto",
    "e": "notADish",
    "f": "orderAsIs",
    "zz": "modifiable",  # no record
}


def _documents(records: list[dict[str, Any]]) -> list[dict[str, Any]]:
    """The records as the log keeps them: one document per (source,
    bundle) here, every dish in its ``dishes``."""
    documents: dict[tuple[str, str], dict[str, Any]] = {}
    for record in records:
        document = documents.setdefault(
            (record["source"], record["bundle_version"]),
            {
                "bundle_version": record["bundle_version"],
                "source": record["source"],
                "created_at": datetime(2026, 12, 1, 12, tzinfo=UTC),
                "expires_at": datetime(2027, 3, 1, 12, tzinfo=UTC),
                "dishes": [],
            },
        )
        document["dishes"].append(
            {
                "key": record["_id"],
                "input": record["input"],
                "output": record["output"],
                "verdict": record["verdict"],
                "unsure": record["unsure"],
            }
        )
    return list(documents.values())


def _labels_lines(labels: Mapping[str, str]) -> list[str]:
    return [json.dumps({"key": k, "verdict": v}) + "\n" for k, v in labels.items()]


def _pairs() -> list[Pair]:
    return join(_RECORDS, read_labels(_labels_lines(_LABELS))).pairs


# --- the arithmetic ---------------------------------------------------------


def test_the_table_and_rates_from_a_hand_built_set() -> None:
    result = stats(_pairs())

    assert result.dishes == 6
    assert result.table["orderAsIs"] == {
        "orderAsIs": 2,  # a, f
        "modifiable": 1,  # c
        "nonKeto": 0,
        "notADish": 0,
    }
    assert result.table["nonKeto"] == {
        "orderAsIs": 1,  # b
        "modifiable": 0,
        "nonKeto": 1,  # d
        "notADish": 0,
    }
    assert result.table["notADish"]["notADish"] == 1
    assert sum(sum(row.values()) for row in result.table.values()) == 6
    assert result.agreement == Rate(4, 6)  # a, d, e, f
    assert result.green_precision == Rate(2, 3)  # Keton green: a, b, f
    assert result.nonketo_called_green == Rate(1, 2)
    assert result.unsure == Rate(1, 6)


def test_the_wilson_interval() -> None:
    low, high = wilson(4, 6)
    assert low == pytest.approx(0.3000, abs=1e-3)
    assert high == pytest.approx(0.9032, abs=1e-3)
    assert wilson(0, 0) == (0.0, 1.0)
    assert wilson(0, 10)[0] == 0.0
    assert wilson(10, 10)[1] == pytest.approx(1.0)
    assert Rate(0, 0).value is None and Rate(0, 0).text() == "n/a (0/0)"
    assert Rate(3, 4).text().startswith("0.750 (3/4, 95% CI ")


def test_an_empty_set_has_no_rates() -> None:
    result = stats([])
    assert result.dishes == 0
    assert result.agreement.value is None
    assert result.green_precision.value is None


# --- labels and the join ----------------------------------------------------


def test_a_malformed_label_line_is_skipped_and_counted() -> None:
    lines = [
        '{"key": "a", "verdict": "orderAsIs"}\n',
        "not json\n",
        "[1, 2]\n",
        '{"key": 7, "verdict": "nonKeto"}\n',
        '{"key": "b", "verdict": "green"}\n',
        '{"verdict": "nonKeto"}\n',
        "\n",
        '{"key": "a", "verdict": "nonKeto"}\n',
    ]

    labels = read_labels(lines)

    assert labels.verdicts == {"a": "nonKeto"}
    assert labels.malformed == 5
    assert labels.repeated == 1


def test_labels_and_records_without_a_partner_are_counted_and_skipped() -> None:
    joined = join(_RECORDS, read_labels(_labels_lines(_LABELS)))

    assert [pair.label for pair in joined.pairs] == [
        "orderAsIs",
        "nonKeto",
        "orderAsIs",
        "nonKeto",
        "notADish",
        "orderAsIs",
    ]
    assert joined.records_without_label == 1  # g
    assert joined.labels_without_record == 1  # zz


def test_the_per_source_split() -> None:
    titled = dict(sections(_pairs()))

    assert list(titled) == ["All labelled dishes", "Source tenbis", "Source wolt"]
    assert titled["Source wolt"].dishes == 4
    assert titled["Source tenbis"].dishes == 2
    assert titled["Source tenbis"].agreement == Rate(2, 2)
    assert titled["Source wolt"].agreement == Rate(2, 4)


def test_bundle_versions_are_split_only_when_there_are_two() -> None:
    records = [*_RECORDS, _record("h", "nonKeto", version="0.5")]
    labels = read_labels(_labels_lines({**_LABELS, "h": "nonKeto"}))

    titled = dict(sections(join(records, labels).pairs))

    assert titled["Bundle version 0.4"].dishes == 6
    assert titled["Bundle version 0.5"].dishes == 1


def test_the_report_names_every_count() -> None:
    labels = read_labels([*_labels_lines(_LABELS), "garbage\n"])
    text = report(join(_RECORDS, labels), labels)

    assert "labelled dishes: 6" in text
    assert "records without a label (skipped): 1" in text
    assert "labels without a record (skipped): 1" in text
    assert "malformed label lines (skipped): 1" in text
    assert "== Source wolt" in text
    assert "agreement: 0.667 (4/6, 95% CI " in text
    assert "green precision: 0.667 (2/3, " in text
    assert "labels nonKeto, Keton orderAsIs: 1 of 2 labelled nonKeto" in text
    assert "unsure: 0.167 (1/6, " in text


# --- reading and exporting --------------------------------------------------


def test_read_records_flattens_filters_and_projects() -> None:
    rows = read_records(_documents(_RECORDS), source="tenbis", bundle_version="0.4")

    assert [row["_id"] for row in rows] == ["e", "f"]
    assert set(rows[0]) == {
        "_id",
        "input",
        "source",
        "bundle_version",
        "verdict",
        "unsure",
    }
    assert read_records(_documents(_RECORDS), bundle_version="0.5") == []


def test_a_dish_in_two_analyses_is_one_record_the_first() -> None:
    first = _documents([_record("a", "orderAsIs")])
    again = _documents([_record("a", "nonKeto")])

    [row] = read_records(first + again)

    assert row["verdict"] == "orderAsIs"


def test_the_export_file_shape() -> None:
    out = io.StringIO()

    count = write_export(export_rows(_RECORDS), out)

    lines = [json.loads(line) for line in out.getvalue().splitlines()]
    assert count == len(_RECORDS) == len(lines)
    assert [line["key"] for line in lines] == list("abcdefg")
    for line in lines:
        assert set(line) == {"key", "input", "source", "bundle_version"}
    assert lines[0]["input"]["name"] == "Dish a"


def test_a_limited_export_is_a_seeded_sample() -> None:
    first = export_rows(_RECORDS, limit=3, seed=7)
    again = export_rows(_RECORDS, limit=3, seed=7)
    other = [export_rows(_RECORDS, limit=3, seed=s) for s in range(20)]

    assert first == again
    assert len(first) == 3
    assert [row["key"] for row in first] == sorted(row["key"] for row in first)
    assert len({tuple(r["key"] for r in rows) for rows in other}) > 1
    assert len(export_rows(_RECORDS, limit=99)) == len(_RECORDS)


# --- the command ------------------------------------------------------------


class _Reader:
    """A stand-in for :func:`read_store`: the documents, and the settings
    it was asked with."""

    def __init__(self, documents: list[dict[str, Any]]) -> None:
        self.documents = documents
        self.asked: list[Settings] = []

    def __call__(self, settings: Settings) -> list[dict[str, Any]]:
        self.asked.append(settings)
        return self.documents


def test_main_exports_then_prints_statistics(tmp_path: Path) -> None:
    reader = _Reader(_documents(_RECORDS))
    exported = tmp_path / "to_label.jsonl"
    labels = tmp_path / "labels.jsonl"
    labels.write_text("".join(_labels_lines(_LABELS)), encoding="utf-8")
    out = io.StringIO()
    settings = Settings(DATABASE_URL="sqlite:///:memory:")

    status = main(
        ["--export", str(exported), "--source", "wolt"],
        read_documents=reader,
        settings=settings,
        stdout=out,
    )
    assert status == 0
    assert len(exported.read_text(encoding="utf-8").splitlines()) == 5
    status = main(
        ["--labels", str(labels)], read_documents=reader, settings=settings, stdout=out
    )

    assert status == 0
    assert "== All labelled dishes" in out.getvalue()
    assert reader.asked == [settings, settings]


def test_main_refuses_a_negative_limit(tmp_path: Path) -> None:
    out = io.StringIO()
    reader = _Reader([])
    status = main(
        ["--export", str(tmp_path / "x"), "--limit", "-1"],
        read_documents=reader,
        stdout=out,
    )
    assert status == 2
    assert reader.asked == []


def test_read_store_reads_every_document_of_the_sql_store(tmp_path: Path) -> None:
    settings = Settings(DATABASE_URL=f"sqlite:///{tmp_path / 'log.db'}")
    made = datetime(2026, 12, 1, 12, tzinfo=UTC)
    documents = _documents(_RECORDS)

    async def write() -> None:
        store = SqlStore(settings)
        await store.open()
        for offset, document in enumerate(documents):
            when = made + timedelta(minutes=offset)
            await store.predictions.add(
                {**document, "created_at": when, "expires_at": when + timedelta(90)}
            )
        await store.aclose()

    asyncio.run(write())

    read = read_store(settings)

    assert [document["source"] for document in read] == ["wolt", "tenbis"]
    assert read[0]["created_at"] == made
    assert [row["_id"] for row in read_records(read)] == list("abcdgef")


def test_read_store_writes_nothing(tmp_path: Path) -> None:
    path = tmp_path / "empty.db"
    settings = Settings(DATABASE_URL=f"sqlite:///{path}")

    async def make() -> None:
        store = SqlStore(settings)
        await store.open()
        await store.aclose()

    asyncio.run(make())
    before = path.stat().st_mtime_ns, path.stat().st_size

    assert read_store(settings) == []
    assert (path.stat().st_mtime_ns, path.stat().st_size) == before


def test_labels_type_is_plain_data() -> None:
    assert Labels(verdicts={}).malformed == 0
