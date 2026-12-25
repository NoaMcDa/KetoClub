"""Read menu photos through the server's own code, a paid model included.

A person-run tool for the check that must pass before photographs are sent to a
model (D107). ``photo_bakeoff.py`` asked models in its own way; this reads each
photograph as ``POST /v1/scan`` does: Tesseract first, then the model for the
pages it struggled with alone, with the same preparation of the picture, the
same request, the same check of the model's copy and the same fallback. It then
compares the dishes with the hand transcription, and does so for Tesseract alone
too::

    cd backend
    uv run python tools/photo_server_check.py --photos photos.jsonl \\
        --model NAME --dry-run
    uv run python tools/photo_server_check.py --photos photos.jsonl \\
        --model NAME --out ~/check --max-usd 0.05 --max-requests 10

``photos.jsonl`` is ``photo_bakeoff.py``'s, and photographs with the same
``request`` are one scan. Tesseract runs when ``TESSERACT_CMD`` is set
(``docs/RUNNING.md``); without it nothing checks the model's copy, and the
result is not the server's.

**It spends real money.** ``--dry-run`` prepares every picture, sends nothing
and prints the most requests there can be and the most they can cost: it does
not know yet which pages Tesseract will read well. A real run needs
both maximums, and each needs the owner's yes for that run. A request is sent
only if the most it can cost still fits under ``--max-usd``.

``--out`` must be new or empty and outside the repository, because it will hold
real menus: ``raw/`` (whole replies, with their token counts), ``dishes.json``
(what the server would show) and ``summary.json`` (counts only).

A model of the server's own project needs ``FACTS_CHECK_PROJECT`` and
``FACTS_CHECK_TOKEN``, as in ``facts_server_check.py``.
"""

import argparse
import asyncio
import os
import sys
import time
from collections.abc import Mapping, Sequence
from datetime import UTC, datetime
from pathlib import Path
from typing import Any, Final

import httpx

from app.facts_model.cost import estimate_tokens, request_usd
from app.facts_model.photos import image_tokens, photo_prompt
from app.facts_model.prices import ModelEntry, load_prices, photo_reader
from app.keto.text_menu import dart_iso8601
from app.reading import images
from app.reading.budget import ReadBudget
from app.reading.reader import PageReader
from app.reading.structure import read_dishes
from app.reading.tesseract import configured as tesseract_configured
from app.services.facts_budget import MICRO
from app.services.photo_copy import PhotoCopier, ready_to_send
from app.services.scan import (
    SCAN_DEADLINE_SECONDS,
    SCAN_MAX_PAGE_BYTES,
    SCAN_MAX_PAGES,
    SCAN_MAX_WAIT_SECONDS,
    MenuRead,
    ScanReader,
    ScanSlots,
)

sys.path.insert(0, str(Path(__file__).resolve().parent))
from facts_server_check import (  # noqa: E402
    CheckError,
    Replies,
    RunCap,
    dollars,
    identity_mounts,
    new_folder,
    positive,
    save_raw,
)
from ocr_eval import ParsedDish  # noqa: E402
from photo_bakeoff import (  # noqa: E402
    TOKENS_PER_DISH,
    InputError,
    PhotoRequest,
    ReadDish,
    Score,
    read_photos,
    table,
)

SERVED: Final = "the server"
FREE: Final = "Tesseract alone"


def scans_of(path: Path) -> list[tuple[PhotoRequest, list[bytes]]]:
    """The scans of ``path``, within what the route accepts."""
    try:
        requests = read_photos(path)
        scans = [(r, [photo.path.read_bytes() for photo in r.photos]) for r in requests]
    except (InputError, OSError) as error:
        raise CheckError(str(error)) from error
    for request, pages in scans:
        if len(pages) > SCAN_MAX_PAGES:
            raise CheckError(f"{request.id}: over {SCAN_MAX_PAGES} photographs")
        if any(len(page) > SCAN_MAX_PAGE_BYTES for page in pages):
            raise CheckError(
                f"{request.id}: a photograph is over {SCAN_MAX_PAGE_BYTES} bytes; "
                "the app makes it smaller first"
            )
    return scans


def plan(
    entry: ModelEntry, scans: Sequence[tuple[PhotoRequest, list[bytes]]]
) -> tuple[int, float]:
    """The photographs that would be sent, and a guess of what they cost."""
    count, usd = 0, 0.0
    for request, pages in scans:
        for photo, page in zip(request.photos, pages, strict=True):
            ready = ready_to_send(page, ReadBudget())
            size = None if ready is None else images.picture_size(ready[1])
            if size is None:
                continue
            count += 1
            tokens = image_tokens(*size) + estimate_tokens(photo_prompt())
            usd += request_usd(entry, tokens, len(photo.dishes) * TOKENS_PER_DISH)
    return count, usd


async def read_scans(
    scans: Sequence[tuple[PhotoRequest, list[bytes]]],
    reader: PageReader,
    entry: ModelEntry,
    cap: RunCap,
    replies: Replies,
    env: Mapping[str, str],
) -> dict[str, Any]:
    """Reads ``scans`` one after another, writes what was read and gives the
    summary."""
    scores = {SERVED: Score(), FREE: Score()}
    shown: dict[str, Any] = {}
    copied = doubtful = 0
    async with httpx.AsyncClient(
        mounts=identity_mounts(env), event_hooks={"response": [save_raw(replies)]}
    ) as client:
        copier = PhotoCopier(entry, cap, lambda: client, env=env)
        for request, pages in scans:
            scan_reader = ScanReader(
                reader,
                ScanSlots(1, 0),
                SCAN_MAX_WAIT_SECONDS,
                SCAN_DEADLINE_SECONDS,
            )
            started = time.monotonic()
            read = await scan_reader.read(
                pages, fetched_at=dart_iso8601(datetime.now(UTC)), photos=copier
            )
            scores[SERVED].seconds.append(time.monotonic() - started)
            copied += len(read.copied)
            doubtful += len(read.doubtful)
            shown[request.id] = _shown(read)
            replies.write("dishes.json", shown)
            _add(scores, request, read)
    spend = cap.ledger.spend
    scores[SERVED].usd = spend.billed / MICRO
    print(table(scores))
    summary = {
        "photos": sum(len(pages) for _, pages in scans),
        "requests": spend.requests,
        "copied_by_the_model": copied,
        "of_them_doubtful": doubtful,
        "dishes_marked_unsure": sum(
            d["unsure"] for menu in shown.values() for d in menu
        ),
        "billed_usd": spend.billed / MICRO,
        "bill_unknown_usd": spend.reserved / MICRO,
        "scores": {name: score.as_json() for name, score in scores.items()},
    }
    replies.write("summary.json", summary)
    return summary


def _shown(read: MenuRead) -> list[dict[str, Any]]:
    menu = read.menu
    return [
        {
            "page": dish.page,
            "category": category.name,
            "name": dish.name,
            "description": dish.description,
            "copied": dish.page in read.copied,
            "unsure": dish.unsure,
            "doubtful_page": dish.page in read.doubtful,
        }
        for category in (menu.categories if menu else [])
        for dish in category.dishes
    ]


def _add(scores: Mapping[str, Score], request: PhotoRequest, read: MenuRead) -> None:
    served = [
        ReadDish(dish.page or 0, ParsedDish("", dish.name, dish.description), "")
        for dish in (read.menu.all_dishes() if read.menu else [])
    ]
    free = [
        ReadDish(dish.page, ParsedDish("", dish.name, dish.description), "")
        for dish in read_dishes(read.reading.pages)
    ]
    for name, dishes in ((SERVED, served), (FREE, free)):
        for number, photo in enumerate(request.photos, start=1):
            scores[name].add(photo, [dish for dish in dishes if dish.page == number])


def parser() -> argparse.ArgumentParser:
    """The command line."""
    made = argparse.ArgumentParser(
        description="Read photos through the server's own code. Spends real money."
    )
    made.add_argument("--photos", type=Path, required=True, help="photos.jsonl")
    made.add_argument("--model", required=True, help="a name in the price table")
    made.add_argument("--dry-run", action="store_true", help="send nothing")
    made.add_argument("--out", type=Path)
    made.add_argument("--max-usd", type=dollars, help="no default: the owner's yes")
    made.add_argument(
        "--max-requests", type=positive, help="no default: the owner's yes"
    )
    return made


def _checked(args: argparse.Namespace, env: Mapping[str, str]) -> int:
    # The model that copies photographs, with a key or through the project.
    table = load_prices()
    entry = table.get(args.model)
    if entry is None or entry.model != photo_reader(table).model:
        names = ", ".join(
            e.name for e in table.values() if e.model == photo_reader(table).model
        )
        raise CheckError(f"--model must be one of: {names}")
    scans = scans_of(args.photos)
    count, expected = plan(entry, scans)
    planned = PhotoCopier(entry, RunCap(0, 0), httpx.AsyncClient, env=env)
    most = count * planned.most_usd
    print(
        f"{sum(len(pages) for _, pages in scans)} photographs: {count} requests.\n"
        f"Expected about ${expected:.4f} (a guess), never more than ${most:.4f}."
    )
    if args.dry_run:
        print("Nothing was sent.")
        return 0
    if args.max_usd is None or args.max_requests is None:
        raise CheckError(
            "a real run spends money: it needs --max-usd and --max-requests, "
            "and the owner's yes to both for this run"
        )
    if args.max_requests < count:
        raise CheckError(f"--max-requests is less than the {count} it needs")
    if args.max_usd < most:
        raise CheckError("--max-usd is less than the most the run can cost")
    if not planned.ready:
        raise CheckError(f"the environment has no key for {entry.name}")
    identity_mounts(env)
    folder = new_folder(args.out)
    tesseract = tesseract_configured(
        env.get("TESSERACT_CMD", ""), env.get("TESSDATA_DIR", "")
    )
    if tesseract is None:
        print("No TESSERACT_CMD: the model's copy is not checked.")
    summary = asyncio.run(
        read_scans(
            scans,
            PageReader(tesseract=tesseract),
            entry,
            RunCap(args.max_usd, args.max_requests),
            Replies(folder),
            env,
        )
    )
    return 0 if summary["copied_by_the_model"] == count else 1


def main(
    argv: Sequence[str] | None = None, env: Mapping[str, str] | None = None
) -> int:
    """Runs the tool: 0 when the server used the model's copy of every
    photograph it sent, 1 when Tesseract answered for some, 2 when it could not
    start."""
    args = parser().parse_args(argv)
    try:
        return _checked(args, os.environ if env is None else env)
    except CheckError as error:
        print(error, file=sys.stderr)
        return 2


if __name__ == "__main__":
    sys.exit(main())
