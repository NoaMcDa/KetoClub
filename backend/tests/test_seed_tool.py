"""The seed's command line end to end (D49, #674): list, read, report and
approve against recorded-shape fixtures, with respx for every site and for
Overpass, a fake ``overturemaps`` command, and the real ``POST /v1/menus``
in process. No real network call."""

import csv
import io
import json
import shutil
from collections.abc import Sequence
from pathlib import Path
from typing import Any

import httpx
import respx
from fastapi.testclient import TestClient

from app.main import create_app
from app.seed.report import COLUMNS
from app.seed.sources import OVERPASS_URL
from tests.analysis_support import settings
from tools.seed_from_websites import main, parser

_FIXTURES = Path(__file__).parent / "fixtures" / "seed"
_GRILL = "https://grill.example.co.il"
_CAFE = "https://www.cafelev.example.com"
_HUMMUS = "http://www.hummus-hayarkon.example.co.il"


def _overture(command: Sequence[str]) -> None:
    output = Path(command[command.index("-o") + 1])
    shutil.copy(_FIXTURES / "overture_places.geojson", output)


async def _resolve(host: str) -> list[str]:
    return ["93.184.216.34"]


def _run(*argv: str, **kwargs: Any) -> tuple[int, str]:
    out = io.StringIO()
    status = main(list(argv), stdout=out, **kwargs)
    return status, out.getvalue()


def _mark(work: Path, approve: dict[str, str]) -> None:
    path = work / "report.csv"
    with path.open(encoding="utf-8-sig", newline="") as handle:
        rows = list(csv.DictReader(handle))
    for row in rows:
        row["approve"] = approve.get(row["id"], "")
    with path.open("w", encoding="utf-8-sig", newline="") as handle:
        writer = csv.DictWriter(handle, fieldnames=COLUMNS)
        writer.writeheader()
        writer.writerows(rows)


def test_the_four_steps_end_to_end(tmp_path: Path) -> None:
    work = tmp_path / "work"
    page = (_FIXTURES / "hebrew_menu.html").read_text(encoding="utf-8")
    overpass = json.loads((_FIXTURES / "overpass.json").read_text(encoding="utf-8"))
    with respx.mock(assert_all_called=False) as web:
        web.post(OVERPASS_URL).respond(200, json=overpass)
        web.get(f"{_GRILL}/robots.txt").respond(404)
        web.get(f"{_GRILL}/").respond(
            200, content=page.encode(), headers={"content-type": "text/html"}
        )
        web.get(f"{_CAFE}/robots.txt").respond(200, text="User-agent: *\nDisallow: /")
        web.get(f"{_HUMMUS}/robots.txt").respond(404)
        web.get(f"{_HUMMUS}/").respond(404)
        platforms = [
            web.route(host=host).respond(200)
            for host in ("wolt.com", "www.10bis.co.il", "www.instagram.com")
        ]

        listed = _run("--work-dir", str(work), "list", runner=_overture)
        read = _run(
            "--work-dir",
            str(work),
            "read",
            "--bundle",
            "",
            "--delay",
            "0",
            resolve_host=_resolve,
            settings_overrides={"TESSERACT_CMD": ""},
        )
        reported = _run("--work-dir", str(work), "report")

        assert not any(route.called for route in platforms)

    assert listed == (
        0,
        "list: 5 from OpenStreetMap, 3 from Overture, 7 after merging, 3 with a "
        "website the seed may read\n",
    )
    assert read[0] == 0
    assert (
        "not classified: model unavailable (MODEL_BUNDLE_PATH is not set)" in (read[1])
    )
    assert "read: 1 websites with a menu" in read[1]
    assert reported == (0, f"report: 7 rows in {work / 'report.csv'}\n")
    html = (work / "report.html").read_text(encoding="utf-8")
    assert "robots.txt does not allow KetoClubBot" in html
    assert "page not found" in html

    _mark(work, {"osm:node/1001": "yes", "osm:node/1003": "yes"})
    database = tmp_path / "store.db"
    app_settings = settings(
        DATABASE_URL=f"sqlite:///{database}",
        ADMIN_TOKEN="t0k-an-operator-token-32-characters",
    )

    def backend(**kwargs: Any) -> TestClient:
        return TestClient(create_app(settings=app_settings), **kwargs)

    approved = _run(
        "--work-dir",
        str(work),
        "approve",
        "--backend-url",
        "http://testserver",
        "--interval",
        "0",
        client_factory=backend,  # type: ignore[arg-type]
        environ={"KETOCLUB_ADMIN_TOKEN": "t0k-an-operator-token-32-characters"},
    )

    assert approved == (0, "approve: 1 created, 1 refused\n")
    with TestClient(create_app(settings=app_settings)) as store:
        stored = store.get("/v1/menus/website/place/osm:node/1001")
        wolt = store.get("/v1/menus/website/place/osm:node/1003")
    assert stored.status_code == 200
    # No Keton here, so the pin has its menu and no analysis.
    assert stored.json()["analysis"] is None
    assert wolt.status_code == 404


def test_a_dry_run_approve_and_a_failed_list(tmp_path: Path) -> None:
    work = tmp_path / "work"
    with respx.mock(assert_all_called=False) as web:
        web.post(OVERPASS_URL).respond(503)
        status, text = _run(
            "--work-dir",
            str(work),
            "list",
            "--skip-overture",
            client_factory=httpx.Client,
        )
    assert status == 1
    assert text.startswith("warning: OpenStreetMap left out: HTTPStatusError\n")

    _run("--work-dir", str(work), "report")
    status, text = _run(
        "--work-dir",
        str(work),
        "approve",
        "--backend-url",
        "http://x.example",
        "--dry-run",
    )
    assert (status, text) == (0, "approve: no approved rows\n")


def test_the_command_line_names_its_defaults() -> None:
    args = parser().parse_args(["read"])

    assert (args.delay, args.max_pages_per_site, args.limit) == (3.0, 3, None)
    listing = parser().parse_args(["list", "--overture-bbox", "1,2,3,4"])
    assert listing.overture_bbox == (1.0, 2.0, 3.0, 4.0)


def test_approve_asks_for_the_admin_token(tmp_path: Path) -> None:
    status, text = _run(
        "--work-dir",
        str(tmp_path),
        "approve",
        "--backend-url",
        "http://testserver",
        environ={},
    )

    assert (status, text) == (
        2,
        "approve: set KETOCLUB_ADMIN_TOKEN to the backend's ADMIN_TOKEN\n",
    )


def test_list_reads_a_sources_file_alone(tmp_path: Path) -> None:
    sources = tmp_path / "tel_aviv.csv"
    sources.write_text(
        "id,name,latitude,longitude,website,menu_url\n"
        f"osm:node/5,דג הים,32.08,34.768,{_GRILL},{_GRILL}/menu.pdf\n"
        "osm:node/6,Twice,32.08,34.768,https://x.example.co.il,\n"
        "osm:node/6,Twice,32.08,34.768,https://x.example.co.il,\n",
        encoding="utf-8-sig",
    )
    work = tmp_path / "work"

    status, text = _run(
        "--work-dir",
        str(work),
        "list",
        "--sources",
        str(sources),
        "--skip-osm",
        "--skip-overture",
        runner=_overture,
    )

    assert (status, text) == (
        0,
        "warning: sources line 4: osm:node/6 is listed twice\n"
        "list: 2 from the sources file, 0 from OpenStreetMap, 0 from Overture, "
        "2 after merging, 2 with a website the seed may read\n",
    )
    listed = json.loads((work / "candidates.json").read_text(encoding="utf-8"))
    assert listed[0]["website"] == f"{_GRILL}/menu.pdf"


def test_list_stops_when_the_sources_file_cannot_be_read(tmp_path: Path) -> None:
    status, text = _run(
        "--work-dir",
        str(tmp_path),
        "list",
        "--sources",
        str(tmp_path / "missing.csv"),
    )

    assert status == 2
    assert text.startswith("list: cannot read ")
    assert text.endswith("missing.csv: FileNotFoundError\n")


def test_list_reads_the_sources_path_from_the_environment(tmp_path: Path) -> None:
    sources = tmp_path / "outside.csv"
    sources.write_text(
        "id,name,latitude,longitude,website,menu_url\n"
        f"osm:node/5,דג הים,32.08,34.768,{_GRILL},{_GRILL}/menu.pdf\n",
        encoding="utf-8-sig",
    )

    status, text = _run(
        "--work-dir",
        str(tmp_path / "work"),
        "list",
        "--skip-osm",
        "--skip-overture",
        runner=_overture,
        environ={"KETOCLUB_SEED_SOURCES": str(sources)},
    )

    assert status == 0
    assert text.startswith("list: 1 from the sources file, ")


def test_list_refuses_a_sources_file_inside_the_repository(tmp_path: Path) -> None:
    inside = Path(__file__).resolve().parents[1] / "tools" / "seed_sources" / "x.csv"

    status, text = _run(
        "--work-dir",
        str(tmp_path),
        "list",
        "--sources",
        str(inside),
        environ={},
    )

    assert (status, text) == (
        2,
        "list: keep the sources file outside the repository "
        "(docs/SEED_FROM_WEBSITES.md)\n",
    )
