"""Tests for the seed's report (D49, #674): the CSV the owner marks, the
HTML page, approvals kept across runs, and no formula or script getting
through. Pure files in a temporary folder."""

import csv
from pathlib import Path
from typing import Any

from app.seed.candidates import NOT_OWN_WEBSITE, PLATFORM_WEBSITE, Candidate
from app.seed.reader import ENGLISH_MENU, KETON, MODEL_UNAVAILABLE, ReadResult
from app.seed.report import (
    COLUMNS,
    approved_ids,
    build_rows,
    read_approvals,
    spreadsheet_safe,
    write_report,
)


def _candidate(number: int, **fields: Any) -> Candidate:
    base: dict[str, Any] = {
        "id": f"osm:node/{number}",
        "name": f"Place {number}",
        "latitude": 32.07,
        "longitude": 34.77,
        "website": f"https://p{number}.example.co.il",
    }
    base.update(fields)
    return Candidate(**base)


def _keton(website: str, score: float) -> ReadResult:
    return ReadResult(
        website=website,
        found=True,
        menu_from="page",
        dish_count=12,
        classification=KETON,
        engine="keton 0.5.1",
        score=score,
        green=5,
        yellow=4,
        hidden_carb_yellow=1,
        red=3,
        menu_file="x.json",
    )


def _rows(path: Path) -> list[dict[str, str]]:
    with path.open(encoding="utf-8-sig", newline="") as handle:
        return list(csv.DictReader(handle))


def _fixture() -> tuple[list[Candidate], dict[str, ReadResult]]:
    candidates = [
        _candidate(1),
        _candidate(2, name='=HYPERLINK("x")'),
        _candidate(3, website="https://wolt.com/x", skip_reason=PLATFORM_WEBSITE),
        _candidate(4, website="https://instagram.com/x", skip_reason=NOT_OWN_WEBSITE),
        _candidate(5),
        _candidate(6, name="<script>alert(1)</script>", website="javascript:alert(1)"),
        _candidate(7),
        _candidate(8),
    ]
    reads = {
        "https://p1.example.co.il": _keton("https://p1.example.co.il", 6.5),
        "https://p2.example.co.il": _keton("https://p2.example.co.il", 8.1),
        "https://p5.example.co.il": ReadResult(
            website="https://p5.example.co.il",
            found=False,
            reason="disallowedByRobots",
        ),
        "https://p7.example.co.il": ReadResult(
            website="https://p7.example.co.il",
            found=True,
            dish_count=3,
            menu_from="pdf",
            classification=ENGLISH_MENU,
        ),
        "https://p8.example.co.il": ReadResult(
            website="https://p8.example.co.il",
            found=False,
            reason="somethingNew",
        ),
    }
    return candidates, reads


def test_the_report_lists_every_candidate_with_what_its_read_came_to(
    tmp_path: Path,
) -> None:
    candidates, reads = _fixture()

    write_report(tmp_path, candidates, reads)

    rows = {row["id"]: row for row in _rows(tmp_path / "report.csv")}
    assert list(_rows(tmp_path / "report.csv")[0]) == list(COLUMNS)
    # Menus found first, best score first.
    assert [row["id"] for row in _rows(tmp_path / "report.csv")][:3] == [
        "osm:node/2",
        "osm:node/1",
        "osm:node/7",
    ]
    one = rows["osm:node/1"]
    assert one["menu_found"] == "yes"
    assert one["classified"] == "Keton 0.5.1"
    assert (one["keto_score"], one["green"], one["yellow"], one["red"]) == (
        "6.5",
        "5",
        "4",
        "3",
    )
    assert one["dish_count"] == "12"
    assert one["why"] == ""
    assert rows["osm:node/3"]["why"].startswith("website is on Wolt, 10bis")
    assert rows["osm:node/4"]["why"].startswith("website is not the restaurant")
    assert rows["osm:node/5"]["why"] == "robots.txt does not allow KetoClubBot"
    assert rows["osm:node/5"]["menu_found"] == "no"
    assert rows["osm:node/6"]["why"] == "not read yet (run the read step)"
    assert rows["osm:node/7"]["classified"] == "not classified: English menu (D40)"
    assert rows["osm:node/7"]["menu_from"] == "pdf"
    assert rows["osm:node/8"]["why"] == "somethingNew"


def test_a_cell_a_spreadsheet_would_run_is_written_as_text(tmp_path: Path) -> None:
    candidates, reads = _fixture()

    write_report(tmp_path, candidates, reads)

    rows = {row["id"]: row for row in _rows(tmp_path / "report.csv")}
    assert rows["osm:node/2"]["name"] == '\'=HYPERLINK("x")'
    assert spreadsheet_safe("-1") == "'-1"
    assert spreadsheet_safe("@x") == "'@x"
    assert spreadsheet_safe("Cafe") == "Cafe"


def test_the_html_page_escapes_names_and_links_only_web_addresses(
    tmp_path: Path,
) -> None:
    candidates, reads = _fixture()

    write_report(tmp_path, candidates, reads)

    page = (tmp_path / "report.html").read_text(encoding="utf-8")
    assert "<script>alert(1)</script>" not in page
    assert "&lt;script&gt;alert(1)&lt;/script&gt;" in page
    assert 'href="javascript:' not in page
    assert (
        '<a href="https://p1.example.co.il" rel="noopener noreferrer nofollow">' in page
    )
    assert "8 restaurants; 2 skipped before any request; 3 menus found; 2 " in page


def test_approvals_survive_a_new_report_and_are_read_back(tmp_path: Path) -> None:
    candidates, reads = _fixture()
    write_report(tmp_path, candidates, reads)
    path = tmp_path / "report.csv"
    rows = _rows(path)
    marks = {"osm:node/1": "yes", "osm:node/2": " X ", "osm:node/5": "no"}
    for row in rows:
        row["approve"] = marks.get(row["id"], "")
    with path.open("w", encoding="utf-8-sig", newline="") as handle:
        writer = csv.DictWriter(handle, fieldnames=COLUMNS)
        writer.writeheader()
        writer.writerows(rows)

    write_report(tmp_path, candidates, reads)

    assert read_approvals(path)["osm:node/1"] == "yes"
    assert read_approvals(path)["osm:node/2"] == "X"
    assert approved_ids(path) == ["osm:node/2", "osm:node/1"]
    assert read_approvals(tmp_path / "missing.csv") == {}


def test_a_model_unavailable_row_has_no_score() -> None:
    candidate = _candidate(1)
    read = ReadResult(
        website="https://p1.example.co.il",
        found=True,
        dish_count=4,
        classification=MODEL_UNAVAILABLE,
    )

    (row,) = build_rows([candidate], {read.website: read}, {})

    assert row.cells()["classified"] == "not classified: model unavailable"
    assert row.cells()["keto_score"] == ""
