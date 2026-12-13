"""The seed's ``approve`` step: the restaurants the owner marked in
``report.csv`` go to the shared store as pins added by KetoClub (D49).

Each approved row is sent to a running backend's ``POST /v1/menus``, the
route the app's "Which restaurant is this?" step uploads through (D46,
#651, #652), never written to a table directly, so the step keeps working
whatever stores the menus behind the route. The body is the app's own
shape:

- ``source`` ``website`` and ``platform_id`` ``place/<place id>``, so a
  seeded restaurant and a user naming the same OpenStreetMap place share
  one row;
- the menu the read step saved, and its analysis without ``options`` only
  when Keton made it (a rules answer is never stored, D24);
- ``latitude``, ``longitude``, ``address``, ``place_id`` and the venue's
  name and city;
- ``origin: "seed"`` (:data:`SEED_ORIGIN`): "added by KetoClub", the map's
  ``seed`` pin source (D47). A store that does not know the field yet
  ignores it.

Nothing from Wolt, 10bis, Tabit or Ontopo is ever sent: a row whose website
or saved menu points at one is refused here, before any request. The
upload carries the work folder's own random install id (the route's rate
limit, 5 a minute and 40 a day by default, so uploads are spaced
``interval`` seconds apart and a 429 waits a minute) and never an
``Authorization`` header.
"""

import csv
import json
import secrets
import time
from collections.abc import Callable, Mapping, Sequence
from dataclasses import dataclass
from pathlib import Path
from typing import Any, Final
from urllib.parse import urlsplit

import httpx
from pydantic import ValidationError

from app.keto.models import MenuAnalysed, counts_as_analysis
from app.seed.candidates import Candidate, host_skip_reason, website_skip_reason
from app.seed.report import approved_ids, spreadsheet_safe

SEED_ORIGIN_FIELD: Final = "origin"
SEED_ORIGIN: Final = "seed"
"""How an upload says "added by KetoClub" (the map's pin source ``seed``)."""

DEFAULT_CITY: Final = "תל אביב-יפו"

MAX_NAME: Final = 200
MAX_ADDRESS: Final = 300
"""What ``POST /v1/menus`` accepts (``MenuUploadRequest``)."""

UPLOAD_TIMEOUT: Final = 60.0
"""Seconds per upload (a plain number, which every httpx-like client takes)."""


class NotUploadable(Exception):
    """An approved row the seed will not send; the message says why."""


@dataclass(frozen=True, slots=True)
class UploadOutcome:
    """What happened to one approved row: ``created``, ``refreshed``,
    ``refused`` (by this step or by the store), ``failed``, ``notSent``
    (the run stopped first) or ``dryRun``."""

    id: str
    name: str
    status: str
    detail: str = ""


def _platform_link(url: object) -> bool:
    if not isinstance(url, str):
        return False
    return host_skip_reason(urlsplit(url).hostname or "") is not None


def _counts(raw: dict[str, Any]) -> bool:
    """Whether ``raw`` is an analysis that counts (Keton's, D24): a rules
    answer, or one that does not read as an analysis, is never sent."""
    try:
        return counts_as_analysis(MenuAnalysed.model_validate(raw).engine)
    except ValidationError:
        return False


def upload_body(
    candidate: Candidate, saved: Mapping[str, Any], *, city: str
) -> dict[str, Any]:
    """The ``POST /v1/menus`` body for ``candidate`` and its saved read.

    Raises :class:`NotUploadable` for a website the seed never reads or a
    saved menu that is not a website menu of the restaurant's own site.
    """
    if candidate.skip_reason is not None or website_skip_reason(candidate.website):
        raise NotUploadable("its website is not one the seed reads")
    menu = saved.get("menu")
    if not isinstance(menu, dict):
        raise NotUploadable("no saved menu")
    ref = menu.get("venueRef")
    if not isinstance(ref, dict) or ref.get("source") != "website":
        raise NotUploadable("the saved menu is not a website menu")
    if _platform_link(ref.get("platformId")):
        raise NotUploadable("the saved menu's address is a platform's")
    analysis: dict[str, Any] | None = None
    raw = saved.get("analysis")
    if isinstance(raw, dict) and _counts(raw):
        analysis = {key: value for key, value in raw.items() if key != "options"}
    address = (candidate.address or "")[:MAX_ADDRESS].strip() or None
    return {
        "source": "website",
        "platform_id": f"place/{candidate.id}",
        "venue_name": candidate.name[:MAX_NAME].strip(),
        "city": city,
        "menu": menu,
        "analysis": analysis,
        "latitude": candidate.latitude,
        "longitude": candidate.longitude,
        "address": address,
        "place_id": candidate.id,
        SEED_ORIGIN_FIELD: SEED_ORIGIN,
    }


def work_install_id(work: Path) -> str:
    """The work folder's own install id (32 random hex characters), made
    once and kept in ``work/install_id``."""
    path = work / "install_id"
    if path.exists():
        return path.read_text(encoding="utf-8").strip()
    value = secrets.token_hex(16)
    work.mkdir(parents=True, exist_ok=True)
    path.write_text(value, encoding="utf-8")
    return value


def _detail(response: httpx.Response) -> str:
    try:
        body = response.json()
    except ValueError:
        return f"status {response.status_code}"
    if isinstance(body, dict) and body.get("reason"):
        return str(body["reason"])
    return f"status {response.status_code}"


def approve(
    work: Path,
    client: httpx.Client,
    backend_url: str,
    candidates: Sequence[Candidate],
    saved_menus: Mapping[str, Mapping[str, Any]],
    *,
    city: str = DEFAULT_CITY,
    interval: float = 13.0,
    dry_run: bool = False,
    max_retries: int = 3,
    sleep: Callable[[float], None] = time.sleep,
) -> list[UploadOutcome]:
    """Upload every row approved in ``work/report.csv``; write
    ``work/uploads.csv``.

    ``saved_menus`` maps a candidate id to its saved read
    (``{"menu", "analysis"}``). A 429 waits 61 s and is tried again up to
    ``max_retries`` times; still refused, or a 404 (no store on that
    backend), stops the run and the rest are ``notSent``.
    """
    by_id = {candidate.id: candidate for candidate in candidates}
    install_id = work_install_id(work)
    url = backend_url.rstrip("/") + "/v1/menus"
    headers = {"X-KetoClub-Install-Id": install_id}
    outcomes: list[UploadOutcome] = []
    stopped: str | None = None
    sent = 0
    for candidate_id in approved_ids(work / "report.csv"):
        candidate = by_id.get(candidate_id)
        if candidate is None:
            outcomes.append(
                UploadOutcome(candidate_id, "", "refused", "not in candidates.json")
            )
            continue
        if stopped is not None:
            outcomes.append(UploadOutcome(candidate.id, candidate.name, "notSent"))
            continue
        try:
            body = upload_body(
                candidate, saved_menus.get(candidate.id) or {}, city=city
            )
        except NotUploadable as refusal:
            outcomes.append(
                UploadOutcome(candidate.id, candidate.name, "refused", str(refusal))
            )
            continue
        if dry_run:
            outcomes.append(UploadOutcome(candidate.id, candidate.name, "dryRun"))
            continue
        if sent:
            sleep(interval)
        sent += 1
        outcome, stopped = _send(
            client, url, headers, body, candidate, max_retries, sleep
        )
        outcomes.append(outcome)
    _write_log(work / "uploads.csv", outcomes)
    return outcomes


def _send(
    client: httpx.Client,
    url: str,
    headers: Mapping[str, str],
    body: Mapping[str, Any],
    candidate: Candidate,
    max_retries: int,
    sleep: Callable[[float], None],
) -> tuple[UploadOutcome, str | None]:
    """One upload, retried on 429; the outcome and, when the run must
    stop, why."""
    for attempt in range(max_retries + 1):
        try:
            response = client.post(
                url, json=body, headers=dict(headers), timeout=UPLOAD_TIMEOUT
            )
        except httpx.HTTPError as error:
            failed = UploadOutcome(
                candidate.id, candidate.name, "failed", type(error).__name__
            )
            return failed, "backend unreachable"
        status = response.status_code
        if status == 429 and attempt < max_retries:
            sleep(61.0)
            continue
        if status in (200, 201):
            created = "created" if status == 201 else "refreshed"
            return UploadOutcome(candidate.id, candidate.name, created), None
        detail = _detail(response)
        if status == 429:
            return UploadOutcome(
                candidate.id, candidate.name, "failed", detail
            ), "rate limited"
        if status == 404:
            return UploadOutcome(
                candidate.id, candidate.name, "failed", "no menu store"
            ), "no menu store on that backend"
        kind = "refused" if status in (400, 413, 422) else "failed"
        return UploadOutcome(candidate.id, candidate.name, kind, detail), None
    raise AssertionError("unreachable")  # pragma: no cover


def _write_log(path: Path, outcomes: Sequence[UploadOutcome]) -> None:
    with path.open("w", encoding="utf-8-sig", newline="") as handle:
        writer = csv.writer(handle)
        writer.writerow(["id", "name", "status", "detail"])
        for outcome in outcomes:
            writer.writerow(
                [
                    outcome.id,
                    spreadsheet_safe(outcome.name),
                    outcome.status,
                    outcome.detail,
                ]
            )


def load_saved_menus(
    work: Path, candidates: Sequence[Candidate], reads_menu_files: Mapping[str, str]
) -> dict[str, dict[str, Any]]:
    """Each candidate's saved read, by candidate id: the file
    ``reads_menu_files`` names for its website, from ``work/menus/``."""
    saved: dict[str, dict[str, Any]] = {}
    for candidate in candidates:
        name = reads_menu_files.get(candidate.website_key or "")
        if not name:
            continue
        path = work / "menus" / name
        if path.exists():
            saved[candidate.id] = json.loads(path.read_text(encoding="utf-8"))
    return saved
