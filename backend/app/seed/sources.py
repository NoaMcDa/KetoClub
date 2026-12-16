"""The seed's ``list`` step: download the two place lists once, keep them in
the work folder's cache, and write ``candidates.json`` (D49, #674).

- **OpenStreetMap** through the Overpass API: one query
  (:data:`OVERPASS_QUERY`) for restaurants, cafés and fast-food places with a
  ``website`` or ``contact:website`` tag inside Tel Aviv-Yafo's
  administrative boundary, ``out center tags``. Sent with the seed's
  User-Agent, once; the reply is cached in ``cache/overpass.json``.
- **Overture Maps** places through Overture's official command-line tool,
  ``overturemaps download --bbox=… -f geojson --type=place`` (run with
  ``uvx``, so the backend needs no new dependency), which reads the public
  GeoParquet release on Overture's S3 bucket and writes GeoJSON to
  ``cache/overture_places.geojson``. A release can be pinned
  (``--release``); without one the tool takes the latest.

- **A hand-made sources file** (``--sources``, :func:`read_sources`), such
  kept outside the repository (never committed): restaurants chosen by hand, each
  with its place id, position and the address of its menu (a PDF or a
  menu page on its own website). They come first; an open-data place that
  is one of them is dropped.

Nothing here reads a restaurant's website: that is the ``read`` step.
"""

import csv
import json
import subprocess
from collections.abc import Callable, Sequence
from dataclasses import dataclass
from pathlib import Path
from typing import Any, Final

import httpx

from app.seed.candidates import (
    DUPLICATE_DISTANCE_METRES,
    TEL_AVIV_LOCALITIES,
    Candidate,
    from_overpass,
    from_overture,
    from_sources,
    listed_first,
    merge,
)

OVERPASS_URL: Final = "https://overpass-api.de/api/interpreter"

TEL_AVIV_AREA: Final = 'area["wikidata"="Q33935"]["admin_level"="8"]'
"""Tel Aviv-Yafo's administrative boundary, found by its Wikidata id."""

OVERPASS_QUERY: Final = (
    "[out:json][timeout:180];\n"
    f"{TEL_AVIV_AREA}->.city;\n"
    'nwr["amenity"~"^(restaurant|cafe|fast_food)$"]'
    '[~"^(website|contact:website)$"~"."](area.city);\n'
    "out center tags;\n"
)
"""Every restaurant, café and fast-food place with a website tag in the
city, nodes as points and ways and relations by their centre."""

TEL_AVIV_BBOX: Final = (34.739, 32.029, 34.852, 32.147)
"""West, south, east, north: a box round Tel Aviv-Yafo for Overture. It
takes in parts of Ramat Gan, Givatayim and Bnei Brak, which the locality
filter (``TEL_AVIV_LOCALITIES``) drops."""

OVERPASS_TIMEOUT: Final = httpx.Timeout(240.0, connect=20.0)

CommandRunner = Callable[[Sequence[str]], None]
"""Runs one command and raises when it fails; tests pass a fake."""


def run_command(command: Sequence[str]) -> None:
    """``command`` as a subprocess, its output on this terminal; raises
    :class:`subprocess.CalledProcessError` or :class:`OSError` when it
    fails or cannot start."""
    subprocess.run(list(command), check=True)  # noqa: S603 - the owner's tool


def overture_command(
    output: Path, bbox: tuple[float, float, float, float], release: str | None
) -> list[str]:
    """The ``overturemaps download`` command for ``bbox`` into ``output``."""
    west, south, east, north = bbox
    command = [
        "uvx",
        "overturemaps",
        "download",
        f"--bbox={west},{south},{east},{north}",
        "-f",
        "geojson",
        "--type=place",
        "-o",
        str(output),
    ]
    if release:
        command += ["--release", release]
    return command


@dataclass(frozen=True, slots=True)
class ListSummary:
    """What the ``list`` step found: counts per source (``listed``: the
    rows of a hand-made sources file), the merged list's size, how many of
    it may be read, and why a source or a listed row was left out."""

    osm: int
    overture: int
    merged: int
    readable: int
    problems: tuple[str, ...]
    listed: int = 0


def fetch_overpass(
    client: httpx.Client,
    cache: Path,
    *,
    url: str = OVERPASS_URL,
    query: str = OVERPASS_QUERY,
    refresh: bool = False,
) -> dict[str, Any]:
    """The Overpass reply, from ``cache`` or fetched once and cached.

    Raises :class:`httpx.HTTPError` when Overpass cannot be reached or
    answers with an error status.
    """
    if cache.exists() and not refresh:
        cached: dict[str, Any] = json.loads(cache.read_text(encoding="utf-8"))
        return cached
    response = client.post(url, data={"data": query}, timeout=OVERPASS_TIMEOUT)
    response.raise_for_status()
    reply: dict[str, Any] = response.json()
    cache.parent.mkdir(parents=True, exist_ok=True)
    cache.write_text(json.dumps(reply, ensure_ascii=False), encoding="utf-8")
    return reply


def fetch_overture(
    cache: Path,
    *,
    bbox: tuple[float, float, float, float] = TEL_AVIV_BBOX,
    release: str | None = None,
    refresh: bool = False,
    runner: CommandRunner = run_command,
) -> dict[str, Any]:
    """Overture's places in ``bbox`` as a GeoJSON feature collection, from
    ``cache`` or downloaded once by the ``overturemaps`` tool into it."""
    if not cache.exists() or refresh:
        cache.parent.mkdir(parents=True, exist_ok=True)
        runner(overture_command(cache, bbox, release))
    collection: dict[str, Any] = json.loads(cache.read_text(encoding="utf-8"))
    return collection


def list_candidates(
    work: Path,
    client: httpx.Client,
    *,
    overpass_url: str = OVERPASS_URL,
    overpass_query: str = OVERPASS_QUERY,
    use_osm: bool = True,
    use_overture: bool = True,
    overture_bbox: tuple[float, float, float, float] = TEL_AVIV_BBOX,
    overture_release: str | None = None,
    overture_localities: frozenset[str] = TEL_AVIV_LOCALITIES,
    overture_min_confidence: float = 0.5,
    within: float = DUPLICATE_DISTANCE_METRES,
    refresh: bool = False,
    runner: CommandRunner = run_command,
    listed: Sequence[Candidate] = (),
) -> ListSummary:
    """Write ``work/candidates.json``: OpenStreetMap's candidates and
    Overture's, merged (:func:`app.seed.candidates.merge`), after the
    ``listed`` ones of a hand-made sources file
    (:func:`app.seed.candidates.listed_first`).

    A source that cannot be fetched is left out and named in the summary's
    ``problems``, so one blocked source does not stop the other.
    """
    cache = work / "cache"
    problems: list[str] = []
    osm: list[Candidate] = []
    overture: list[Candidate] = []
    if use_osm:
        try:
            osm = from_overpass(
                fetch_overpass(
                    client,
                    cache / "overpass.json",
                    url=overpass_url,
                    query=overpass_query,
                    refresh=refresh,
                )
            )
        except (httpx.HTTPError, ValueError) as error:
            problems.append(f"OpenStreetMap left out: {type(error).__name__}")
    if use_overture:
        try:
            overture = from_overture(
                fetch_overture(
                    cache / "overture_places.geojson",
                    bbox=overture_bbox,
                    release=overture_release,
                    refresh=refresh,
                    runner=runner,
                ),
                localities=overture_localities,
                min_confidence=overture_min_confidence,
            )
        except (OSError, subprocess.CalledProcessError, ValueError) as error:
            problems.append(f"Overture left out: {type(error).__name__}")
    merged = listed_first(listed, merge(osm, overture, within=within), within=within)
    work.mkdir(parents=True, exist_ok=True)
    write_candidates(work / "candidates.json", merged)
    return ListSummary(
        osm=len(osm),
        overture=len(overture),
        merged=len(merged),
        readable=sum(1 for candidate in merged if candidate.skip_reason is None),
        problems=tuple(problems),
        listed=len(listed),
    )


def read_sources(path: Path) -> tuple[list[Candidate], list[str]]:
    """The restaurants of a hand-made sources CSV
    (:func:`app.seed.candidates.from_sources`) and a line for each row left
    out. Raises :class:`OSError` when the file cannot be read."""
    with path.open(encoding="utf-8-sig", newline="") as handle:
        return from_sources(csv.DictReader(handle))


def write_candidates(path: Path, candidates: Sequence[Candidate]) -> None:
    """``candidates`` as a JSON list at ``path``."""
    path.write_text(
        json.dumps(
            [candidate.to_json() for candidate in candidates],
            ensure_ascii=False,
            indent=1,
        ),
        encoding="utf-8",
    )


def read_candidates(path: Path) -> list[Candidate]:
    """The candidates :func:`write_candidates` wrote."""
    raw = json.loads(path.read_text(encoding="utf-8"))
    return [Candidate.from_json(entry) for entry in raw]
