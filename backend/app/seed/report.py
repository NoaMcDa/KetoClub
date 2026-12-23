"""The seed's ``report`` step: one row per candidate, as a CSV the owner
marks and a short static HTML page (D49, #674).

``report.csv`` has an ``approve`` column the owner fills with ``yes`` for
each restaurant to put on the map; writing the report again keeps every
mark already made (by candidate id). Every cell a spreadsheet could read as
a formula (one starting ``=``, ``+``, ``-``, ``@``, a tab or a carriage
return) is written with a leading ``'``: names and addresses come from open
data and websites. ``report.html`` escapes every value and links only
``http``/``https`` websites.

Both files live in the work folder, which git ignores: a report holds
restaurants' names, websites and menu facts and is never committed.
"""

import csv
import html
from collections.abc import Mapping, Sequence
from dataclasses import dataclass
from pathlib import Path
from typing import Final
from urllib.parse import urlsplit

from app.seed.candidates import NO_WEBSITE, NOT_OWN_WEBSITE, PLATFORM_WEBSITE, Candidate
from app.seed.polite import PAGE_BUDGET_SPENT
from app.seed.reader import (
    ENGLISH_MENU,
    KETON,
    KETON_BUSY,
    KETON_FAILED,
    KETON_TIMEOUT,
    MODEL_UNAVAILABLE,
    NO_DISHES,
    OTHER_LANGUAGE,
    ReadResult,
)

COLUMNS: Final = (
    "approve",
    "id",
    "name",
    "address",
    "latitude",
    "longitude",
    "website",
    "osm_id",
    "overture_id",
    "menu_found",
    "why",
    "menu_from",
    "dish_count",
    "classified",
    "keto_score",
    "green",
    "yellow",
    "hidden_carb_yellow",
    "red",
)

APPROVED_VALUES: Final = frozenset({"yes", "y", "true", "1", "x", "כן"})

REASONS: Final[dict[str, str]] = {
    PLATFORM_WEBSITE: "website is on Wolt, 10bis, Tabit or Ontopo: never read",
    NOT_OWN_WEBSITE: "website is not the restaurant's own (social, listing, map)",
    NO_WEBSITE: "no usable website address",
    PAGE_BUDGET_SPENT: "this site's page budget for the run was spent",
    "notReadYet": "not read yet (run the read step)",
    "disallowedByRobots": "robots.txt does not allow KetoClubBot",
    "aiReserved": "the site opts out of AI use",
    "menuNotFound": "no menu on the page or its one menu link",
    "noDishesFound": "a menu was found but no dish could be read",
    "jsOnlyPage": "the page shows its content only with JavaScript",
    "notFound": "page not found",
    "siteRefused": "the site turned the reader away",
    "timeout": "the site did not answer in time",
    "offline": "the site could not be reached",
    "upstreamStatus": "the site answered with an error",
    "tooLarge": "the page or PDF is too large",
    "unsupportedContent": "neither a web page nor a PDF",
    "invalidUrl": "not a public web address",
    "notConfigured": "the PDF has no text layer and no Tesseract is set up",
    "otherLanguage": "the PDF is written in another script",
}

CLASSIFIED: Final[dict[str, str]] = {
    KETON: "Keton",
    MODEL_UNAVAILABLE: "not classified: model unavailable",
    ENGLISH_MENU: "not classified: English menu (D40)",
    OTHER_LANGUAGE: "not classified: menu in another language",
    NO_DISHES: "not classified: no dishes",
    KETON_BUSY: "not classified: Keton's budget ran out",
    KETON_TIMEOUT: "not classified: Keton timed out",
    KETON_FAILED: "not classified: Keton failed",
}

_FORMULA_STARTS: Final = ("=", "+", "-", "@", "\t", "\r")


@dataclass(frozen=True, slots=True)
class ReportRow:
    """One candidate and what reading its website came to."""

    candidate: Candidate
    read: ReadResult | None
    approve: str = ""

    @property
    def why(self) -> str:
        """Why no menu, in words, or empty when one was found."""
        if self.candidate.skip_reason is not None:
            return REASONS[self.candidate.skip_reason]
        if self.read is None:
            return REASONS["notReadYet"]
        if self.read.found:
            return ""
        reason = self.read.reason or "unknown"
        return REASONS.get(reason, reason)

    @property
    def classified(self) -> str:
        if self.read is None or not self.read.found:
            return ""
        code = self.read.classification or ""
        words = CLASSIFIED.get(code, code)
        if code == KETON and self.read.engine:
            # "keton 0.5.1" -> "Keton 0.5.1"
            return f"{words} {self.read.engine.split()[-1]}"
        return words

    def cells(self) -> dict[str, str]:
        """The row as CSV cells, every value text."""
        read = self.read if self.read is not None and self.read.found else None
        candidate = self.candidate
        return {
            "approve": self.approve,
            "id": candidate.id,
            "name": candidate.name,
            "address": candidate.address or "",
            "latitude": f"{candidate.latitude:.6f}",
            "longitude": f"{candidate.longitude:.6f}",
            "website": candidate.website,
            "osm_id": candidate.osm_id or "",
            "overture_id": candidate.overture_id or "",
            "menu_found": "yes" if read else "no",
            "why": self.why,
            "menu_from": (read.menu_from or "") if read else "",
            "dish_count": str(read.dish_count) if read else "",
            "classified": self.classified,
            "keto_score": _number(read.score if read else None),
            "green": _number(read.green if read else None),
            "yellow": _number(read.yellow if read else None),
            "hidden_carb_yellow": _number(read.hidden_carb_yellow if read else None),
            "red": _number(read.red if read else None),
        }


def _number(value: float | int | None) -> str:
    return "" if value is None else str(value)


def spreadsheet_safe(value: str) -> str:
    """``value`` with a leading ``'`` when a spreadsheet would read it as a
    formula."""
    return f"'{value}" if value.startswith(_FORMULA_STARTS) else value


def build_rows(
    candidates: Sequence[Candidate],
    reads: Mapping[str, ReadResult],
    approvals: Mapping[str, str],
) -> list[ReportRow]:
    """One row per candidate, menus found first (best score first), then
    the rest by name."""
    rows = [
        ReportRow(
            candidate=candidate,
            read=reads.get(candidate.website_key or "")
            if candidate.skip_reason is None
            else None,
            approve=approvals.get(candidate.id, ""),
        )
        for candidate in candidates
    ]

    def order(row: ReportRow) -> tuple[int, float, str]:
        found = row.read is not None and row.read.found
        score = row.read.score if found and row.read and row.read.score else -1.0
        return (0 if found else 1, -score, row.candidate.name.casefold())

    return sorted(rows, key=order)


def read_approvals(path: Path) -> dict[str, str]:
    """The ``approve`` cell of every row of an existing ``report.csv``, by
    candidate id; empty when there is no report yet."""
    if not path.exists():
        return {}
    with path.open(encoding="utf-8-sig", newline="") as handle:
        return {
            row["id"]: (row.get("approve") or "").strip()
            for row in csv.DictReader(handle)
            if row.get("id")
        }


def approved_ids(path: Path) -> list[str]:
    """The ids of the rows of ``report.csv`` whose ``approve`` cell is yes
    (``yes``, ``y``, ``true``, ``1``, ``x`` or ``כן``, any case)."""
    return [
        candidate_id
        for candidate_id, mark in read_approvals(path).items()
        if mark.casefold() in APPROVED_VALUES
    ]


def write_csv(path: Path, rows: Sequence[ReportRow]) -> None:
    """``rows`` as ``report.csv`` (UTF-8 with a byte-order mark, so a
    spreadsheet shows Hebrew)."""
    with path.open("w", encoding="utf-8-sig", newline="") as handle:
        writer = csv.DictWriter(handle, fieldnames=COLUMNS)
        writer.writeheader()
        for row in rows:
            cells = row.cells()
            writer.writerow(
                {
                    key: value if key in ("id", "approve") else spreadsheet_safe(value)
                    for key, value in cells.items()
                }
            )


def _link(website: str) -> str:
    if urlsplit(website).scheme.lower() not in ("http", "https"):
        return html.escape(website)
    escaped = html.escape(website, quote=True)
    return f'<a href="{escaped}" rel="noopener noreferrer nofollow">{escaped}</a>'


_STYLE: Final = """
body{font-family:system-ui,sans-serif;margin:24px;color:#222}
table{border-collapse:collapse;font-size:13px}
th,td{border:1px solid #ddd;padding:4px 6px;text-align:start;vertical-align:top}
th{background:#f4f1ea;position:sticky;top:0}
tr.found td{background:#f3faf3}
.num{text-align:end}
"""


def write_html(path: Path, rows: Sequence[ReportRow]) -> None:
    """``rows`` as a short static page: a summary, then one table row per
    candidate."""
    found = [row for row in rows if row.read is not None and row.read.found]
    keton = [row for row in found if row.read and row.read.classification == KETON]
    skipped = [row for row in rows if row.candidate.skip_reason is not None]
    heads = (
        "Restaurant",
        "Address",
        "Website",
        "Menu",
        "Why not",
        "Dishes",
        "Classified",
        "Keto score",
        "Green",
        "Yellow",
        "Red",
    )
    lines = [
        "<!DOCTYPE html>",
        '<html lang="en" dir="auto"><head><meta charset="utf-8">',
        "<title>KetoClub seed report</title>",
        f"<style>{_STYLE}</style></head><body>",
        "<h1>KetoClub seed report</h1>",
        (
            f"<p>{len(rows)} restaurants; {len(skipped)} skipped before any "
            f"request; {len(found)} menus found; {len(keton)} classified by "
            "Keton.</p>"
        ),
        (
            "<p>To put a restaurant on the map, write <code>yes</code> in the "
            "<code>approve</code> column of <code>report.csv</code>, then run "
            "the approve step.</p>"
        ),
        "<table><thead><tr>",
        *(f"<th>{head}</th>" for head in heads),
        "</tr></thead><tbody>",
    ]
    for row in rows:
        cells = row.cells()
        is_found = cells["menu_found"] == "yes"
        values = (
            html.escape(cells["name"]),
            html.escape(cells["address"]),
            _link(cells["website"]),
            "yes" if is_found else "no",
            html.escape(cells["why"]),
            cells["dish_count"],
            html.escape(cells["classified"]),
            cells["keto_score"],
            cells["green"],
            cells["yellow"],
            cells["red"],
        )
        css = ' class="found"' if is_found else ""
        lines.append(
            f"<tr{css}>" + "".join(f"<td>{value}</td>" for value in values) + "</tr>"
        )
    lines += ["</tbody></table>", "</body></html>", ""]
    path.write_text("\n".join(lines), encoding="utf-8")


def write_report(
    work: Path, candidates: Sequence[Candidate], reads: Mapping[str, ReadResult]
) -> list[ReportRow]:
    """Write ``report.csv`` and ``report.html`` in ``work``, keeping every
    approval already in ``report.csv``."""
    csv_path = work / "report.csv"
    rows = build_rows(candidates, reads, read_approvals(csv_path))
    write_csv(csv_path, rows)
    write_html(work / "report.html", rows)
    return rows
