"""Read a file of dishes through the server's own code and keep the raw replies.

A person-run tool for the check that must pass before a paid model is switched
on: the bake-off asks a model in its own way, and this asks it exactly as
``POST /v1/facts`` does. It drives :class:`app.services.facts_extract.\
ModelExtractor` itself: the same instructions, schema, settings, batches,
retry, time limit and corrections. Only the month's budget is its own, held in
memory for this run::

    cd backend
    uv run python tools/facts_server_check.py --dishes dishes.json \\
        --model NAME --dry-run
    uv run python tools/facts_server_check.py --dishes dishes.json \\
        --model NAME --out ~/check --max-usd 0.16 --max-requests 20

**It spends real money.** ``--dry-run`` sends nothing and prints the number of
requests and the most they can cost. A real run needs both maximums, and each
needs the owner's yes for that run. A request is sent only if the most it can
cost still fits under ``--max-usd``, warm-ups and retries included.

``--batch-dishes`` and ``--cache`` try another shape than the server's without
changing it.

``--dishes`` is a JSON list, or one JSON object a line. Each has an ``id``,
``name``, ``category``, ``description``, ``options`` and, if known, a
``menu_id``; dishes with none are read as menus of ``--menu-dishes``.

``--out`` must be new or empty and outside the repository, because it will hold
real dishes: ``in/map.json`` and ``out/r1_*.json`` (each reply's text, as the
scorer of the checks reads them), ``raw/`` (whole replies, with their token
counts), ``records.json`` (what the server would keep) and ``summary.json``.
Each reply is written as it comes, so a run that is cut short keeps what it paid for.

A model of the server's own project is asked with the machine's identity. On a
machine that has none, such as a laptop, give ``FACTS_CHECK_PROJECT`` and
``FACTS_CHECK_TOKEN`` (``gcloud auth print-access-token``) in the environment.
The token is sent to the model's address only and never printed or written.
"""

import argparse
import asyncio
import json
import math
import os
import sys
import time
from collections.abc import Callable, Mapping, Sequence
from dataclasses import dataclass, field, replace
from pathlib import Path
from typing import Any, Final

import httpx

from app.facts_model.prices import ModelEntry, load_prices
from app.facts_model.providers import METADATA_HOST
from app.model.dish_input import InvalidDishInput, KetonDishInput, validate
from app.services.facts import FACTS_DEADLINE_SECONDS, FACTS_MAX_DISHES
from app.services.facts_budget import MICRO, Hold, SpendCap
from app.services.facts_extract import (
    FACTS_BATCH_DISHES,
    FACTS_CACHE_INSTRUCTIONS,
    FACTS_MAX_CONCURRENT_REQUESTS,
    FACTS_MAX_OUTPUT_TOKENS,
    ModelExtractor,
    Plan,
)
from app.store.base import MonthSpend, SpendReserved

REPOSITORY: Final = Path(__file__).resolve().parents[2]

Menu = list[tuple[str, KetonDishInput]]


class CheckError(Exception):
    """Why the run cannot start."""


# --- the dishes --------------------------------------------------------------


def _rows(path: Path) -> list[Any]:
    try:
        text = path.read_text(encoding="utf-8")
    except (OSError, UnicodeDecodeError) as error:
        raise CheckError(f"cannot read {path}") from error
    try:
        if text.lstrip().startswith("["):
            rows = json.loads(text)
        else:
            rows = [json.loads(line) for line in text.splitlines() if line.strip()]
    except ValueError as error:
        raise CheckError(f"{path.name} is not JSON") from error
    if not rows:
        raise CheckError(f"{path.name} holds no dishes")
    return list(rows)


def _options(raw: object) -> list[dict[str, Any]]:
    """Option groups in the server's shape; a value may be a bare name."""
    return [
        {
            "label": group.get("label") or group.get("name") or "בחירה",
            "required": group.get("required"),
            "values": [
                {"name": v, "paid": None} if isinstance(v, str) else v
                for v in group["values"]
            ],
        }
        for group in (raw if isinstance(raw, list) else [])
    ]


def read_menus(path: Path, menu_dishes: int) -> list[Menu]:
    """The dishes of ``path`` as menus, in the file's order."""
    menus: dict[object, Menu] = {}
    seen: set[str] = set()
    for number, row in enumerate(_rows(path), start=1):
        where = f"{path.name}, dish {number}"
        dish_id = row.get("id") if isinstance(row, dict) else None
        if not isinstance(dish_id, str) or not dish_id or dish_id in seen:
            raise CheckError(f"{where}: needs an 'id' of its own")
        seen.add(dish_id)
        try:
            dish = validate(
                {
                    "category": (row.get("category") or "").strip() or "תפריט",
                    "name": row.get("name"),
                    "description": row.get("description") or "",
                    "options": _options(row.get("options")),
                }
            )
        except (AttributeError, KeyError, TypeError) as error:
            raise CheckError(f"{where}: is not a dish") from error
        if isinstance(dish, InvalidDishInput):
            raise CheckError(f"{where}: {'; '.join(dish.errors)}")
        menu = row.get("menu_id") or (number - 1) // menu_dishes
        menus.setdefault(menu, []).append((dish_id, dish))
    if max(map(len, menus.values())) > FACTS_MAX_DISHES:
        raise CheckError(f"the server reads at most {FACTS_MAX_DISHES} dishes a menu")
    return list(menus.values())


# --- the money ---------------------------------------------------------------


class _Ledger:
    """This run's spending, in memory."""

    def __init__(self) -> None:
        self.spend = MonthSpend(month="")

    async def reserve(
        self, month: str, amount: int, *, limit: int, kept: int = 0
    ) -> SpendReserved:
        allowed = self.spend.committed + amount <= limit - kept
        if allowed:
            self.spend = replace(
                self.spend,
                reserved=self.spend.reserved + amount,
                requests=self.spend.requests + 1,
            )
        return SpendReserved(allowed=allowed, near=False, spend=self.spend)

    async def settle(self, month: str, *, reserved: int, billed: int) -> MonthSpend:
        self.spend = replace(
            self.spend,
            reserved=self.spend.reserved - reserved,
            billed=self.spend.billed + billed,
        )
        return self.spend

    async def read(self, month: str) -> MonthSpend:
        return self.spend


class RunCap(SpendCap):
    """The server's money cap for one run, with a limit on requests too."""

    def __init__(self, max_usd: float, max_requests: int) -> None:
        self.ledger = _Ledger()
        super().__init__(max_usd, lambda: self.ledger)
        self._left = max_requests

    async def hold(
        self, usd: float, *, may_use_kept: bool = False, leave_share: float = 0.0
    ) -> Hold | None:
        if self._left <= 0:
            return None
        self._left -= 1
        held = await super().hold(
            usd, may_use_kept=may_use_kept, leave_share=leave_share
        )
        if held is None:
            self._left += 1
        return held


# --- the reading -------------------------------------------------------------


def plan_of(extractor: ModelExtractor, menus: Sequence[Menu]) -> Plan:
    """What reading ``menus`` would send, one after another."""
    plans = [extractor.plan(menu) for menu in menus]
    return Plan(
        requests=sum(plan.requests for plan in plans),
        most_requests=sum(plan.most_requests for plan in plans),
        expected_usd=sum(plan.expected_usd for plan in plans),
        most_usd=sum(plan.most_usd for plan in plans),
    )


@dataclass
class Replies:
    """The replies as they come, written at once: they were paid for."""

    folder: Path
    maps: dict[str, dict[str, str]] = field(default_factory=dict)
    records: dict[str, Any] = field(default_factory=dict)
    unsure: dict[str, Any] = field(default_factory=dict)

    def keep(self, text: str | None, local: Mapping[str, str]) -> None:
        name = f"{len(self.maps) + 1:03d}"
        self.maps[name] = dict(local)
        self.write(f"out/r1_{name}.json", {"model": "", "text": text or ""})
        self.write("in/map.json", self.maps)

    def read(self, records: Mapping[str, Any], unsure: Mapping[str, Any]) -> None:
        self.records |= records
        self.unsure |= {i: list(said) for i, said in unsure.items()}
        self.write("records.json", {"dishes": self.records, "unsure": self.unsure})

    def lost(self, dish_ids: Sequence[str]) -> None:
        """Dishes no reply was about, so that a scorer counts them."""
        known = {i for ids in self.maps.values() for i in ids.values()}
        missing = [i for i in dish_ids if i not in known]
        if missing:
            self.keep(None, {f"d{n}": i for n, i in enumerate(missing, start=1)})

    def write(self, name: str, value: object) -> None:
        path = self.folder / name
        path.parent.mkdir(parents=True, exist_ok=True)
        text = json.dumps(value, ensure_ascii=False, indent=1)
        path.write_text(text, encoding="utf-8")


class CheckExtractor(ModelExtractor):
    """The server's extractor, which also keeps every reply it reads."""

    replies: Replies | None = None

    def _read(
        self,
        text: str | None,
        local: Mapping[str, str],
        dishes: Mapping[str, KetonDishInput],
    ) -> Any:
        if self.replies is not None:
            self.replies.keep(text, local)
        asked = super()._read(text, local, dishes)
        if self.replies is not None:
            self.replies.read(asked.records, asked.unsure)
        return asked


def identity_mounts(env: Mapping[str, str]) -> dict[str, httpx.AsyncBaseTransport]:
    """A stand-in for the metadata server, from the environment."""
    project = env.get("FACTS_CHECK_PROJECT", "").strip()
    token = env.get("FACTS_CHECK_TOKEN", "").strip()
    if not project and not token:
        return {}
    if not project or not token:
        raise CheckError("give both FACTS_CHECK_PROJECT and FACTS_CHECK_TOKEN")

    def answer(request: httpx.Request) -> httpx.Response:
        if request.url.path.endswith("/project-id"):
            return httpx.Response(200, text=project)
        return httpx.Response(200, json={"access_token": token})

    return {f"all://{METADATA_HOST}": httpx.MockTransport(answer)}


def save_raw(replies: Replies) -> Callable[[httpx.Response], Any]:
    count = 0

    async def save(response: httpx.Response) -> None:
        nonlocal count
        if response.request.url.host == METADATA_HOST:
            return
        await response.aread()
        count += 1
        replies.write(
            f"raw/{count:03d}.json",
            {"status": response.status_code, "body": response.text},
        )

    return save


async def run(
    extractor_for: Callable[[Callable[[], httpx.AsyncClient]], CheckExtractor],
    cap: RunCap,
    menus: Sequence[Menu],
    replies: Replies,
    env: Mapping[str, str],
) -> dict[str, Any]:
    """Reads ``menus`` one after another, as the server would, and stops
    after one of which nothing was read. However it ends, the summary is written:
    what was spent, and which dishes nobody read."""
    seconds: list[float] = []
    stopped: str | None = "interrupted"
    try:
        async with httpx.AsyncClient(
            mounts=identity_mounts(env), event_hooks={"response": [save_raw(replies)]}
        ) as client:
            extractor = extractor_for(lambda: client)
            extractor.replies = replies
            for menu in menus:
                started = time.monotonic()
                found = await extractor.extract(
                    menu, deadline=started + FACTS_DEADLINE_SECONDS
                )
                seconds.append(round(time.monotonic() - started, 1))
                if found.failure is not None:
                    break
        stopped = found.failure
    finally:
        summary = _summary(cap, menus, replies, seconds, stopped)
    return summary


def _summary(
    cap: RunCap,
    menus: Sequence[Menu],
    replies: Replies,
    seconds: Sequence[float],
    stopped: str | None,
) -> dict[str, Any]:
    asked = [dish_id for menu in menus for dish_id, _ in menu]
    replies.lost(asked)
    replies.read({}, {})  # there even when no reply came
    spend = cap.ledger.spend
    summary = {
        "dishes": len(asked),
        "read": len(replies.records),
        "requests": spend.requests,
        "billed_usd": spend.billed / MICRO,
        "bill_unknown_usd": spend.reserved / MICRO,
        "seconds_a_menu": seconds,
        "stopped": stopped,
    }
    replies.write("summary.json", summary)
    return summary


# --- the command line --------------------------------------------------------


def positive(text: str) -> int:
    value = int(text)
    if value < 1:
        raise argparse.ArgumentTypeError("must be 1 or more")
    return value


def dollars(text: str) -> float:
    value = float(text)
    if not math.isfinite(value) or value <= 0:
        raise argparse.ArgumentTypeError("must be more than 0")
    return value


def parser() -> argparse.ArgumentParser:
    """The command line."""
    made = argparse.ArgumentParser(
        description="Read dishes through the server's own code. Spends real money."
    )
    made.add_argument("--dishes", type=Path, required=True)
    made.add_argument("--model", required=True, help="a name in the price table")
    made.add_argument("--dry-run", action="store_true", help="send nothing")
    made.add_argument("--out", type=Path)
    made.add_argument("--max-usd", type=dollars, help="no default: the owner's yes")
    made.add_argument(
        "--max-requests", type=positive, help="no default: the owner's yes"
    )
    made.add_argument("--menu-dishes", type=positive, default=60)
    made.add_argument("--batch-dishes", type=positive, default=FACTS_BATCH_DISHES)
    made.add_argument(
        "--cache",
        action=argparse.BooleanOptionalAction,
        default=FACTS_CACHE_INSTRUCTIONS,
        help="have the provider keep the instructions between requests",
    )
    return made


def new_folder(out: Path | None) -> Path:
    if out is None:
        raise CheckError("a real run needs --out")
    folder = out.expanduser().resolve()
    if folder.is_relative_to(REPOSITORY):
        raise CheckError("--out must be outside the repository: it gets real dishes")
    if folder.exists() and (not folder.is_dir() or any(folder.iterdir())):
        raise CheckError("--out must be new or empty")
    return folder


def _entry(name: str, cache: bool) -> ModelEntry:
    table = load_prices()
    if name not in table:
        raise CheckError(f"--model must be one of: {', '.join(table)}")
    if cache and not table[name].caches:
        raise CheckError("--cache: the price table has no cache prices for it")
    return table[name]


def _checked(args: argparse.Namespace, env: Mapping[str, str]) -> int:
    entry = _entry(args.model, args.cache)
    menus = read_menus(args.dishes, args.menu_dishes)

    def extractor(
        cap: SpendCap, client: Callable[[], httpx.AsyncClient]
    ) -> CheckExtractor:
        return CheckExtractor(
            entry,
            cap,
            client,
            batch_dishes=args.batch_dishes,
            max_output_tokens=FACTS_MAX_OUTPUT_TOKENS,
            max_concurrent=FACTS_MAX_CONCURRENT_REQUESTS,
            cache_instructions=args.cache,
            env=env,
        )

    planned = extractor(RunCap(0, 0), httpx.AsyncClient)
    plan = plan_of(planned, menus)
    print(
        f"{sum(map(len, menus))} dishes, {len(menus)} menus: {plan.requests} requests, "
        f"at most {plan.most_requests} with retries.\n"
        f"Expected about ${plan.expected_usd:.3f} (a guess), "
        f"never more than ${plan.most_usd:.3f}."
    )
    if args.dry_run:
        print("Nothing was sent.")
        return 0
    if args.max_usd is None or args.max_requests is None:
        raise CheckError(
            "a real run spends money: it needs --max-usd and --max-requests, "
            "and the owner's yes to both for this run"
        )
    if args.max_requests < plan.requests:
        raise CheckError(f"--max-requests is less than the {plan.requests} it needs")
    if args.max_usd < plan.expected_usd:
        raise CheckError("--max-usd is less than the run is expected to cost")
    if not planned.ready:
        raise CheckError(f"the environment has no key for {entry.name}")
    folder = new_folder(args.out)
    identity_mounts(env)
    cap = RunCap(args.max_usd, args.max_requests)
    summary = asyncio.run(
        run(lambda client: extractor(cap, client), cap, menus, Replies(folder), env)
    )
    print(json.dumps(summary, indent=1))
    return 0 if summary["read"] == summary["dishes"] else 1


def main(
    argv: Sequence[str] | None = None, env: Mapping[str, str] | None = None
) -> int:
    """Runs the tool: 0 when every dish was read, 1 when some were not, 2 when
    it could not start."""
    args = parser().parse_args(argv)
    try:
        return _checked(args, os.environ if env is None else env)
    except CheckError as error:
        print(error, file=sys.stderr)
        return 2


if __name__ == "__main__":
    sys.exit(main())
