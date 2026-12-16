"""Tests for the seed's ``list`` step (D49, #674): Overpass through respx,
the ``overturemaps`` command through a fake runner, both cached in the work
folder. No real network call and no subprocess."""

import json
import shutil
import subprocess
from collections.abc import Sequence
from pathlib import Path
from urllib.parse import parse_qs

import httpx
import pytest
import respx

from app.seed.sources import (
    OVERPASS_QUERY,
    OVERPASS_URL,
    TEL_AVIV_BBOX,
    fetch_overpass,
    fetch_overture,
    list_candidates,
    overture_command,
    read_candidates,
    read_sources,
)

_FIXTURES = Path(__file__).parent / "fixtures" / "seed"
_OVERPASS = json.loads((_FIXTURES / "overpass.json").read_text(encoding="utf-8"))


class FakeOverture:
    """Stands in for ``uvx overturemaps download``: copies the fixture to
    the ``-o`` path and records each command."""

    def __init__(self, fail: BaseException | None = None) -> None:
        self.commands: list[list[str]] = []
        self.fail = fail

    def __call__(self, command: Sequence[str]) -> None:
        self.commands.append(list(command))
        if self.fail is not None:
            raise self.fail
        output = Path(command[command.index("-o") + 1])
        shutil.copy(_FIXTURES / "overture_places.geojson", output)


def test_the_overture_command_is_the_official_download() -> None:
    command = overture_command(Path("/w/o.geojson"), TEL_AVIV_BBOX, "2026-11-18.0")

    assert command == [
        "uvx",
        "overturemaps",
        "download",
        "--bbox=34.739,32.029,34.852,32.147",
        "-f",
        "geojson",
        "--type=place",
        "-o",
        "/w/o.geojson",
        "--release",
        "2026-11-18.0",
    ]
    assert "--release" not in overture_command(Path("x"), TEL_AVIV_BBOX, None)


def test_the_overpass_query_asks_for_eateries_with_a_website_in_the_city() -> None:
    assert '"wikidata"="Q33935"' in OVERPASS_QUERY
    assert "restaurant|cafe|fast_food" in OVERPASS_QUERY
    assert "website|contact:website" in OVERPASS_QUERY
    assert "out center tags;" in OVERPASS_QUERY


def test_overpass_is_asked_once_then_read_from_the_cache(tmp_path: Path) -> None:
    cache = tmp_path / "cache" / "overpass.json"
    with respx.mock() as router:
        route = router.post(OVERPASS_URL).respond(200, json=_OVERPASS)
        with httpx.Client(headers={"User-Agent": "KetoClubBot/1.0"}) as client:
            first = fetch_overpass(client, cache)
            second = fetch_overpass(client, cache)

    assert first == second == _OVERPASS
    assert route.call_count == 1
    sent = route.calls[0].request
    assert parse_qs(sent.content.decode())["data"] == [OVERPASS_QUERY]
    assert sent.headers["User-Agent"] == "KetoClubBot/1.0"


def test_overture_is_downloaded_once_then_read_from_the_cache(tmp_path: Path) -> None:
    cache = tmp_path / "cache" / "overture_places.geojson"
    runner = FakeOverture()

    fetch_overture(cache, runner=runner)
    collection = fetch_overture(cache, runner=runner)
    fetch_overture(cache, runner=runner, refresh=True)

    assert len(runner.commands) == 2
    assert len(collection["features"]) == 8


def test_list_merges_both_sources_into_candidates_json(tmp_path: Path) -> None:
    runner = FakeOverture()
    with respx.mock() as router:
        router.post(OVERPASS_URL).respond(200, json=_OVERPASS)
        with httpx.Client() as client:
            summary = list_candidates(tmp_path, client, runner=runner)

    candidates = read_candidates(tmp_path / "candidates.json")
    assert summary.osm == 5
    assert summary.overture == 3
    assert summary.merged == 7 == len(candidates)
    # Readable: the grill (both sources), Cafe Lev, the hummus place.
    assert summary.readable == 3
    assert summary.problems == ()
    assert (tmp_path / "cache" / "overpass.json").exists()
    assert (tmp_path / "cache" / "overture_places.geojson").exists()


@pytest.mark.parametrize(
    "failure",
    [OSError("uvx not found"), subprocess.CalledProcessError(1, ["uvx"])],
)
def test_a_source_that_fails_is_left_out_and_named(
    tmp_path: Path, failure: BaseException
) -> None:
    with respx.mock() as router:
        router.post(OVERPASS_URL).respond(504)
        with httpx.Client() as client:
            summary = list_candidates(
                tmp_path, client, runner=FakeOverture(fail=failure)
            )

    assert summary.merged == 0
    assert summary.problems == (
        "OpenStreetMap left out: HTTPStatusError",
        f"Overture left out: {type(failure).__name__}",
    )
    assert read_candidates(tmp_path / "candidates.json") == []


def test_either_source_can_be_switched_off(tmp_path: Path) -> None:
    runner = FakeOverture()
    with httpx.Client() as client:
        summary = list_candidates(
            tmp_path, client, use_osm=False, use_overture=False, runner=runner
        )

    assert summary.merged == 0
    assert runner.commands == []


_SOURCES = (
    "id,name,address,latitude,longitude,website,menu_url,language\n"
    "osm:node/1001,מסעדת הגריל,דיזנגוף 50,32.0702,34.7741,"
    "https://grill.example.co.il/,https://grill.example.co.il/menu.pdf,he\n"
    "osm:node/4242,דג הים,הירקון 3,32.0811,34.7681,https://dag.example.co.il,,he\n"
    ",No Id,,32.08,34.77,https://x.example.co.il,,he\n"
)


def test_a_sources_file_is_read_with_or_without_a_byte_order_mark(
    tmp_path: Path,
) -> None:
    path = tmp_path / "tel_aviv.csv"
    path.write_text(_SOURCES, encoding="utf-8-sig")

    candidates, problems = read_sources(path)

    assert [candidate.id for candidate in candidates] == [
        "osm:node/1001",
        "osm:node/4242",
    ]
    assert candidates[0].website == "https://grill.example.co.il/menu.pdf"
    assert problems == ["sources line 4: no place id (osm:… or overture:…)"]


def test_listed_restaurants_come_first_and_replace_their_open_data_twin(
    tmp_path: Path,
) -> None:
    path = tmp_path / "tel_aviv.csv"
    path.write_text(_SOURCES, encoding="utf-8")
    listed, _ = read_sources(path)
    with respx.mock() as router:
        router.post(OVERPASS_URL).respond(200, json=_OVERPASS)
        with httpx.Client() as client:
            summary = list_candidates(
                tmp_path, client, runner=FakeOverture(), listed=listed
            )

    candidates = read_candidates(tmp_path / "candidates.json")
    assert summary.listed == 2
    # The grill is listed by hand, so its OpenStreetMap twin (with
    # Overture's twin merged into it) is one row, read from its menu.
    assert summary.merged == 8 == len(candidates)
    assert candidates[0].id == "osm:node/1001"
    assert candidates[0].website == "https://grill.example.co.il/menu.pdf"
    assert candidates[0].overture_id is not None
    assert [candidate.id for candidate in candidates].count("osm:node/1001") == 1


def test_the_committed_tel_aviv_list_reads_without_a_problem() -> None:
    sources = Path(__file__).parent.parent / "tools" / "seed_sources"

    listed, problems = read_sources(sources / "tel_aviv.csv")

    assert problems == []
    assert len(listed) >= 30
    assert all(candidate.skip_reason is None for candidate in listed)
    # Image menus are kept apart: the reader takes pages and PDFs only.
    images = (sources / "tel_aviv_images.csv").read_text(encoding="utf-8-sig")
    assert images.splitlines()[0].split(",")[:2] == ["id", "name"]
