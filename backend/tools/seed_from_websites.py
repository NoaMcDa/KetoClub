"""Seed the Tel Aviv map from restaurants' own websites (D49, #674).

A person-run tool; ``docs/SEED_FROM_WEBSITES.md`` is its guide. Four steps,
each reading and writing one work folder (default ``seed_work/``, which git
ignores)::

    cd backend
    uv run python tools/seed_from_websites.py list
    uv run python tools/seed_from_websites.py read --bundle bundle/keton-0.5.1
    uv run python tools/seed_from_websites.py report
    # mark approve=yes in seed_work/report.csv, then:
    export KETOCLUB_ADMIN_TOKEN=…   # the backend's ADMIN_TOKEN
    uv run python tools/seed_from_websites.py approve --backend-url https://…

``list`` downloads OpenStreetMap's (Overpass) and Overture's Tel Aviv
places once and writes ``candidates.json``, after the restaurants of a
hand-made sources file when ``--sources`` (or ``KETOCLUB_SEED_SOURCES``)
names one, a CSV kept outside the repository; ``read`` reads each restaurant's
own website with the backend's ``/v1/website-menu`` in this process (one
request every 3 s per site, robots.txt honoured) and classifies it with
Keton; ``report`` writes ``report.csv`` and ``report.html``; ``approve``
uploads the marked rows through the operator route
``POST /v1/admin/seed-menus`` with the backend's ``ADMIN_TOKEN`` (from
``KETOCLUB_ADMIN_TOKEN``), which marks each pin "added by KetoClub". Nothing from Wolt,
10bis, Tabit or Ontopo is read or sent.
"""

import argparse
import asyncio
import os
import sys
from collections.abc import Callable, Mapping, Sequence
from pathlib import Path
from typing import Any, TextIO

import httpx

from app.seed.approve import DEFAULT_CITY, approve, load_saved_menus
from app.seed.candidates import DUPLICATE_DISTANCE_METRES, Candidate
from app.seed.polite import Pacer
from app.seed.reader import (
    DEFAULT_CONTACT_URL,
    ReadResult,
    ResolveHost,
    WebsiteReader,
    load_reads,
    read_all,
    reader_settings,
    user_agent,
)
from app.seed.report import write_report
from app.seed.sources import (
    OVERPASS_URL,
    TEL_AVIV_BBOX,
    CommandRunner,
    list_candidates,
    read_candidates,
    read_sources,
    run_command,
)

DEFAULT_WORK = Path("seed_work")


def _bbox(text: str) -> tuple[float, float, float, float]:
    parts = [float(part) for part in text.split(",")]
    if len(parts) != 4:
        raise argparse.ArgumentTypeError("west,south,east,north")
    return parts[0], parts[1], parts[2], parts[3]


def parser() -> argparse.ArgumentParser:
    """The command line."""
    root = argparse.ArgumentParser(
        prog="seed_from_websites", description=__doc__.split("\n")[0]
    )
    root.add_argument("--work-dir", type=Path, default=DEFAULT_WORK)
    root.add_argument(
        "--contact-url",
        default=DEFAULT_CONTACT_URL,
        help="the page named in the User-Agent (no e-mail address)",
    )
    steps = root.add_subparsers(dest="step", required=True)

    listing = steps.add_parser("list", help="write candidates.json")
    listing.add_argument("--overpass-url", default=OVERPASS_URL)
    listing.add_argument(
        "--sources",
        type=Path,
        default=None,
        help=(
            "a hand-made sources CSV kept outside the repository; "
            f"default: ${SOURCES_VARIABLE}"
        ),
    )
    listing.add_argument("--skip-osm", action="store_true")
    listing.add_argument("--skip-overture", action="store_true")
    listing.add_argument("--overture-release", default=None)
    listing.add_argument("--overture-bbox", type=_bbox, default=TEL_AVIV_BBOX)
    listing.add_argument("--overture-min-confidence", type=float, default=0.5)
    listing.add_argument(
        "--duplicate-metres", type=float, default=DUPLICATE_DISTANCE_METRES
    )
    listing.add_argument(
        "--refresh", action="store_true", help="download again, ignoring the cache"
    )

    reading = steps.add_parser("read", help="read and classify each website")
    reading.add_argument(
        "--bundle",
        default=None,
        help="the Keton bundle folder (default: MODEL_BUNDLE_PATH)",
    )
    reading.add_argument("--delay", type=float, default=3.0, help="seconds per site")
    reading.add_argument("--max-pages-per-site", type=int, default=3)
    reading.add_argument("--limit", type=int, default=None)
    reading.add_argument("--refresh", action="store_true", help="read again")

    steps.add_parser("report", help="write report.csv and report.html")

    approving = steps.add_parser("approve", help="upload the approved rows")
    approving.add_argument("--backend-url", required=True)
    approving.add_argument("--city", default=DEFAULT_CITY)
    approving.add_argument("--interval", type=float, default=1.0)
    approving.add_argument("--dry-run", action="store_true")
    return root


def _menu_files(reads: dict[str, ReadResult]) -> dict[str, str]:
    return {
        website: result.menu_file
        for website, result in reads.items()
        if result.found and result.menu_file
    }


ADMIN_TOKEN_VARIABLE = "KETOCLUB_ADMIN_TOKEN"
"""The environment variable ``approve`` reads the backend's token from."""

SOURCES_VARIABLE = "KETOCLUB_SEED_SOURCES"
"""The environment variable ``list`` reads its sources CSV's path from when
``--sources`` is not given."""

REPOSITORY = Path(__file__).resolve().parents[2]
"""The repository's root: a sources file inside it is refused, because the
seed's restaurant lists are never committed (owner, 2026-12-16)."""


def main(
    argv: Sequence[str] | None = None,
    *,
    stdout: TextIO | None = None,
    client_factory: Callable[..., httpx.Client] = httpx.Client,
    runner: CommandRunner = run_command,
    resolve_host: ResolveHost | None = None,
    settings_overrides: dict[str, Any] | None = None,
    environ: Mapping[str, str] | None = None,
) -> int:
    """Run one step; returns the exit status (0 when the step finished)."""
    out = stdout or sys.stdout
    args = parser().parse_args(argv)
    work: Path = args.work_dir
    work.mkdir(parents=True, exist_ok=True)
    agent = user_agent(args.contact_url)
    # approve's token is the backend's ADMIN_TOKEN, read from the
    # environment so it never sits in a shell's history or a process list.
    admin_token = (
        (os.environ if environ is None else environ)
        .get(ADMIN_TOKEN_VARIABLE, "")
        .strip()
    )
    if args.step == "approve" and not admin_token and not args.dry_run:
        out.write(f"approve: set {ADMIN_TOKEN_VARIABLE} to the backend's ADMIN_TOKEN\n")
        return 2

    if args.step == "list":
        listed: list[Candidate] = []
        env = os.environ if environ is None else environ
        if args.sources is None and env.get(SOURCES_VARIABLE, "").strip():
            args.sources = Path(env[SOURCES_VARIABLE].strip())
        if args.sources is not None:
            if args.sources.resolve().is_relative_to(REPOSITORY):
                out.write(
                    "list: keep the sources file outside the repository "
                    "(docs/SEED_FROM_WEBSITES.md)\n"
                )
                return 2
            try:
                listed, left_out = read_sources(args.sources)
            except (OSError, UnicodeDecodeError) as error:
                out.write(f"list: cannot read {args.sources}: {type(error).__name__}\n")
                return 2
            for problem in left_out:
                out.write(f"warning: {problem}\n")
        with client_factory(headers={"User-Agent": agent}) as client:
            summary = list_candidates(
                work,
                client,
                overpass_url=args.overpass_url,
                use_osm=not args.skip_osm,
                use_overture=not args.skip_overture,
                overture_bbox=args.overture_bbox,
                overture_release=args.overture_release,
                overture_min_confidence=args.overture_min_confidence,
                within=args.duplicate_metres,
                refresh=args.refresh,
                runner=runner,
                listed=listed,
            )
        for problem in summary.problems:
            out.write(f"warning: {problem}\n")
        from_file = (
            f"{summary.listed} from the sources file, "
            if args.sources is not None
            else ""
        )
        out.write(
            f"list: {from_file}{summary.osm} from OpenStreetMap, "
            f"{summary.overture} from Overture, {summary.merged} after merging, "
            f"{summary.readable} "
            "with a website the seed may read\n"
        )
        return 0 if summary.merged else 1

    candidates = read_candidates(work / "candidates.json")

    if args.step == "read":
        settings = reader_settings(
            bundle=args.bundle,
            delay_seconds=args.delay,
            contact_url=args.contact_url,
            **(settings_overrides or {}),
        )
        pacer = Pacer(
            delay_seconds=args.delay, max_pages_per_site=args.max_pages_per_site
        )

        def progress(index: int, total: int, result: ReadResult) -> None:
            what = (
                f"{result.dish_count} dishes, {result.classification}"
                if result.found
                else f"no menu: {result.reason}"
            )
            out.write(f"read {index}/{total}: {what}\n")

        async def run() -> tuple[str | None, int]:
            async with WebsiteReader(
                settings, pacer, work / "menus", resolve_host=resolve_host
            ) as reader:
                problem = reader.model_problem
                if problem:
                    out.write(f"not classified: model unavailable ({problem})\n")
                done = await read_all(
                    reader,
                    candidates,
                    work / "reads.jsonl",
                    limit=args.limit,
                    refresh=args.refresh,
                    progress=progress,
                )
                return problem, sum(1 for result in done.values() if result.found)

        _, found = asyncio.run(run())
        out.write(f"read: {found} websites with a menu\n")
        return 0

    reads = load_reads(work / "reads.jsonl")
    if args.step == "report":
        rows = write_report(work, candidates, reads)
        out.write(f"report: {len(rows)} rows in {work / 'report.csv'}\n")
        return 0

    saved = load_saved_menus(work, candidates, _menu_files(reads))
    with client_factory(headers={"User-Agent": agent}) as client:
        outcomes = approve(
            work,
            client,
            args.backend_url,
            candidates,
            saved,
            admin_token=admin_token,
            city=args.city,
            interval=args.interval,
            dry_run=args.dry_run,
        )
    counts: dict[str, int] = {}
    for outcome in outcomes:
        counts[outcome.status] = counts.get(outcome.status, 0) + 1
    summary_text = ", ".join(f"{count} {status}" for status, count in counts.items())
    out.write(f"approve: {summary_text or 'no approved rows'}\n")
    return 0 if not counts.get("failed") else 1


if __name__ == "__main__":  # pragma: no cover - the person-run entry point
    sys.exit(main())
