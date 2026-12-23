"""The bake-off's command line (``tools/fact_bakeoff.py`` calls :func:`main`).

Exit codes: 0 when the run (or the dry run) finished, whatever the models
answered; 2 on a usage error (a file that cannot be read, an unknown
model, a bad setting). Nothing is sent before every input has been read
and checked.
"""

import argparse
import hashlib
import json
import os
import sys
import time
from collections.abc import Callable, Mapping
from datetime import UTC, datetime
from pathlib import Path
from typing import Any, TextIO

import httpx

from app.facts_bakeoff.cost import Budget
from app.facts_bakeoff.dishes import (
    BakeoffDish,
    InputError,
    MenuRequest,
    plan_requests,
    read_dishes,
    read_truth,
)
from app.facts_bakeoff.report import build_report, prediction_lines, render_markdown
from app.facts_bakeoff.request_cap import (
    DEFAULT_MAX_REQUESTS,
    SLOTS_DIR,
    RequestCap,
)
from app.facts_bakeoff.run import (
    ModelRun,
    RunOptions,
    body_for,
    estimate,
    run_model,
)
from app.facts_model.prices import (
    PRICES_PATH,
    ModelEntry,
    PriceTableError,
    effort_for,
    load_prices,
    pick,
)
from app.facts_model.prompt import PROMPT_PATH, system_prompt
from app.facts_model.providers import url_template
from app.facts_model.schema import (
    FACTS_SCHEMA_PATH,
    Schema,
    UnsupportedSchema,
    load_schema,
)

DEFAULT_OUT = "bakeoff_work"
"""The work folder, git-ignored: predictions and reports hold the owner's
dish ids and a model's facts about her dishes."""


def parser() -> argparse.ArgumentParser:
    """The command line."""
    p = argparse.ArgumentParser(
        prog="fact_bakeoff.py",
        description=(
            "Measure which paid model extracts dish facts best and cheapest "
            "(D64). Keys come from the environment only."
        ),
    )
    p.add_argument("--dishes", type=Path, help="the dishes, JSONL")
    p.add_argument("--truth", type=Path, help="approved fact records, JSONL")
    p.add_argument("--models", help="names from the price table, comma-separated")
    p.add_argument("--list-models", action="store_true", help="show the price table")
    p.add_argument("--prices", type=Path, default=PRICES_PATH, help="the price table")
    p.add_argument("--prompt", type=Path, default=PROMPT_PATH, help="the system prompt")
    p.add_argument("--schema", type=Path, default=FACTS_SCHEMA_PATH, help="fact schema")
    p.add_argument("--out", type=Path, default=Path(DEFAULT_OUT), help="work folder")
    p.add_argument(
        "--max-dishes-per-request",
        type=int,
        default=60,
        help="a longer menu is split (default 60)",
    )
    p.add_argument(
        "--max-usd",
        type=float,
        default=2.00,
        help="stop before the request that could pass this (default 2.00)",
    )
    p.add_argument(
        "--max-requests",
        type=int,
        default=DEFAULT_MAX_REQUESTS,
        help=(
            "the most requests one provider ever gets, over every run and "
            f"with retries (default {DEFAULT_MAX_REQUESTS})"
        ),
    )
    p.add_argument(
        "--effort",
        action="append",
        default=[],
        metavar="LEVEL or NAME=LEVEL",
        help="thinking level for every model, or for one; default: the lowest",
    )
    p.add_argument(
        "--max-output-tokens",
        type=int,
        default=16000,
        help="output cap of a request, thinking included (default 16000)",
    )
    p.add_argument("--timeout", type=float, default=300.0, help="seconds a request")
    p.add_argument(
        "--output-tokens-per-dish",
        type=int,
        default=100,
        help="the dry run's guess of output per dish (default 100)",
    )
    p.add_argument(
        "--no-dish-table",
        action="store_true",
        help="score without the table of what dishes usually hide (D77) and the "
        "bread rule and corrections of D80",
    )
    p.add_argument("--dry-run", action="store_true", help="send nothing; estimate")
    p.add_argument(
        "--show-payload",
        action="store_true",
        help="with --dry-run: print each model's first request body",
    )
    return p


def _efforts(raw: list[str], entries: list[ModelEntry]) -> dict[str, str | None]:
    """The level to send to each entry, from the ``--effort`` values."""
    everyone: str | None = None
    single: dict[str, str] = {}
    names = {entry.name for entry in entries}
    for value in raw:
        name, sep, level = value.partition("=")
        if not sep:
            everyone = value
        elif name in names:
            single[name] = level
        else:
            raise PriceTableError(f"--effort names a model that is not run: {name}")
    return {e.name: effort_for(e, single.get(e.name, everyone)) for e in entries}


def _list_models(table: Mapping[str, ModelEntry], out: TextIO) -> None:
    for entry in table.values():
        batch = (
            ""
            if entry.batch_input_usd_per_mtok is None
            else f"; batch ${entry.batch_input_usd_per_mtok} / "
            f"${entry.batch_output_usd_per_mtok}"
        )
        print(
            f"{entry.name}\n  {entry.label} ({entry.provider}, id `{entry.model}`"
            f"{', id NOT verified' if entry.id_unverified else ''})\n"
            f"  ${entry.input_usd_per_mtok} / ${entry.output_usd_per_mtok} per 1M "
            f"tokens in / out{batch}; read {entry.date_read}\n"
            f"  key from {entry.key_env or 'no key'}; thinking level "
            f"{entry.effort or 'provider default'}; JSON mode {entry.json_mode}\n"
            f"  {entry.note}",
            file=out,
        )


def _dry_run(
    entries: list[ModelEntry],
    efforts: dict[str, str | None],
    requests: list[MenuRequest],
    schema: Schema,
    system: str,
    options: RunOptions,
    args: argparse.Namespace,
    out: TextIO,
) -> None:
    print("DRY RUN: nothing is sent. Token counts and dollars are estimates.", file=out)
    total = 0.0
    for entry in entries:
        effort = efforts[entry.name]
        print(
            f"\n{entry.name}: {len(requests)} requests to {url_template(entry)}\n"
            f"  model `{entry.model}`, thinking level {effort or 'provider default'}, "
            f"JSON mode {entry.json_mode}, key from {entry.key_env or 'no key'}",
            file=out,
        )
        model_usd = 0.0
        for number, request in enumerate(requests, start=1):
            body = body_for(entry, effort, request, schema, system, options)
            guess = estimate(entry, body, len(request.dishes), options)
            model_usd += guess.usd
            print(
                f"  request {number}: menu {request.menu_id} part "
                f"{request.part}/{request.parts}, {len(request.dishes)} dishes, "
                f"about {guess.input_tokens} tokens in, {guess.output_tokens} out, "
                f"about ${guess.usd:.5f}",
                file=out,
            )
            if args.show_payload and number == 1:
                print(json.dumps(body, ensure_ascii=False, indent=2), file=out)
        total += model_usd
        print(f"  estimated for this model: ${model_usd:.4f}", file=out)
    print(
        f"\nEstimated for the run: ${total:.4f} "
        f"(the spending limit is ${args.max_usd:.2f}).",
        file=out,
    )


def _write(
    out_dir: Path,
    runs: list[ModelRun],
    dishes: list[BakeoffDish],
    report: dict[str, Any],
) -> None:
    out_dir.mkdir(parents=True, exist_ok=True)
    for run in runs:
        lines = "\n".join(prediction_lines(run, dishes)) + "\n"
        path = out_dir / f"predictions_{run.entry.name}.jsonl"
        path.write_text(lines, encoding="utf-8", newline="\n")
    (out_dir / "report.json").write_text(
        json.dumps(report, ensure_ascii=False, indent=2) + "\n",
        encoding="utf-8",
        newline="\n",
    )
    (out_dir / "report.md").write_text(
        render_markdown(report), encoding="utf-8", newline="\n"
    )


def main(
    argv: list[str] | None = None,
    *,
    env: Mapping[str, str] | None = None,
    out: TextIO | None = None,
    sleep: Callable[[float], None] = time.sleep,
    clock: Callable[[], float] = time.perf_counter,
    now: Callable[[], datetime] = lambda: datetime.now(UTC),
    slots_dir: Path = SLOTS_DIR,
) -> int:
    """Runs the bake-off. ``env``, ``out``, ``sleep``, ``clock``, ``now`` and
    ``slots_dir`` exist for the tests; a person passes none of them."""
    env = os.environ if env is None else env
    out = sys.stdout if out is None else out
    args = parser().parse_args(argv)
    try:
        table = load_prices(args.prices)
        if args.list_models:
            _list_models(table, out)
            return 0
        if args.dishes is None or not args.models:
            raise InputError("give --dishes and --models (or --list-models)")
        names = [name.strip() for name in args.models.split(",") if name.strip()]
        entries = pick(table, names)
        efforts = _efforts(args.effort, entries)
        if args.max_usd < 0 or args.max_output_tokens < 1 or args.timeout <= 0:
            raise InputError(
                "--max-usd, --max-output-tokens and --timeout must be positive"
            )
        if args.max_requests < 0:
            raise InputError("--max-requests must not be negative")
        schema = load_schema(args.schema)
        dishes = read_dishes(args.dishes)
        truth = None if args.truth is None else read_truth(args.truth, schema)
        requests = plan_requests(dishes, args.max_dishes_per_request)
        system = system_prompt(args.prompt)
    except (InputError, PriceTableError, UnsupportedSchema, OSError) as error:
        print(f"error: {error}", file=out)
        return 2
    options = RunOptions(
        max_output_tokens=args.max_output_tokens,
        timeout=args.timeout,
        output_tokens_per_dish=args.output_tokens_per_dish,
    )
    if args.dry_run:
        _dry_run(entries, efforts, requests, schema, system, options, args, out)
        return 0
    budget = Budget(args.max_usd)
    cap = RequestCap(slots_dir, args.max_requests)
    with httpx.Client(event_hooks={"request": [cap.claim]}) as http:
        runs = [
            run_model(
                entry,
                efforts[entry.name],
                requests,
                schema,
                system,
                client=http,
                env=env,
                budget=budget,
                options=options,
                sleep=sleep,
                clock=clock,
                progress=lambda line: print(line, file=out),
            )
            for entry in entries
        ]
    header = {
        "run_at": now().strftime("%Y-%m-%d %H:%M UTC"),
        "dishes_file": args.dishes.name,
        "truth_file": None if args.truth is None else args.truth.name,
        "truth_dishes": None if truth is None else len(truth),
        "dishes": len(dishes),
        "menus": len({dish.menu_id for dish in dishes}),
        "requests": len(requests),
        "max_dishes_per_request": args.max_dishes_per_request,
        "max_usd": args.max_usd,
        "usd_spent": sum(r.usd for run in runs for r in run.requests),
        "max_output_tokens": args.max_output_tokens,
        "dish_table": not args.no_dish_table,
        "prompt_sha256": hashlib.sha256(system.encode("utf-8")).hexdigest(),
    }
    report = build_report(runs, dishes, schema, truth, header)
    _write(args.out, runs, dishes, report)
    for run in runs:
        if run.halted:
            print(f"{run.entry.name} stopped early: {run.halted}", file=out)
    print(
        f"Spent ${header['usd_spent']:.4f} at the table's prices. "
        f"Report: {args.out / 'report.md'}",
        file=out,
    )
    return 0
