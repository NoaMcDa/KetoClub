"""The bake-off's report: one dict (``report.json``) and its Markdown.

The report holds counts, tokens, dollars, seconds and scores. It never
holds a dish's text or a key; a dish appears only by its id, and only in
the per-model predictions files, which :func:`prediction_lines` writes.

Money is always "at the table's prices": the tokens a provider billed,
multiplied by the prices in ``prices.json``. A free tier or a credit makes
the real bill smaller; the report does not know about either.
"""

import json
import statistics
from collections.abc import Iterator
from typing import Any

from app.facts_bakeoff.cost import batch_usd
from app.facts_bakeoff.dishes import BakeoffDish
from app.facts_bakeoff.run import ModelRun
from app.facts_bakeoff.score import Facts, agreement, pass_mark, score
from app.facts_model.schema import Schema
from app.services.facts_extract import served


def prediction_lines(run: ModelRun, dishes: list[BakeoffDish]) -> Iterator[str]:
    """One JSON line per dish of the input, in its order: the dish's id,
    its menu, its state (``ok``, ``invalid``, ``missing``, ``not_sent``),
    the facts as the model wrote them and, when invalid, the rules broken."""
    for dish in dishes:
        answer = run.answers.get(dish.id)
        row: dict[str, Any] = {"id": dish.id, "menu_id": dish.menu_id}
        if answer is None:
            row["status"] = "not_sent"
        else:
            row["status"] = answer.status
            if answer.status != "missing":
                row["facts"] = answer.facts
            if answer.unsure:
                row["unsure"] = list(answer.unsure)
            if answer.errors:
                row["errors"] = list(answer.errors)
        yield json.dumps(row, ensure_ascii=False)


def valid_facts(
    run: ModelRun, dishes: list[BakeoffDish], dish_table: bool
) -> dict[str, Facts]:
    """The model's valid fact records, by dish id, mended as the server mends
    them and, with ``dish_table``, with what such dishes usually hide (D77)."""
    read = {dish.id: dish.dish for dish in dishes}
    return {
        i: served(a.facts, read[i], unsure=a.unsure, dish_table=dish_table)
        for i, a in run.answers.items()
        if a.status == "ok"
    }


def _menus(run: ModelRun) -> dict[str, list[Any]]:
    menus: dict[str, list[Any]] = {}
    for record in run.requests:
        menus.setdefault(record.menu_id, []).append(record)
    return menus


def summarise(run: ModelRun) -> dict[str, Any]:
    """One model's validity, tokens, cost and speed."""
    entry = run.entry
    answered = [r for r in run.requests if r.state == "answered"]
    statuses = [a.status for a in run.answers.values()]
    whole = [
        parts
        for parts in _menus(run).values()
        if all(r.state == "answered" for r in parts)
    ]
    menu_usd = [sum(r.usd for r in parts) for parts in whole]
    menu_seconds = [sum(r.seconds or 0.0 for r in parts) for parts in whole]
    tokens_in = sum(r.input_tokens for r in answered)
    tokens_out = sum(r.output_tokens for r in answered)
    thinking = [r.thinking_tokens for r in answered if r.thinking_tokens is not None]
    spent = sum(r.usd for r in answered)
    per_menu = ratio_money(sum(menu_usd), len(whole))
    whole_in = sum(r.input_tokens for parts in whole for r in parts)
    whole_out = sum(r.output_tokens for parts in whole for r in parts)
    batch = batch_usd(entry, whole_in, whole_out)
    answered_dishes = sum(r.dishes for r in answered)
    return {
        "name": entry.name,
        "label": entry.label,
        "provider": entry.provider,
        "model": entry.model,
        "id_unverified": entry.id_unverified,
        "effort": run.effort,
        "json_mode": entry.json_mode,
        "input_usd_per_mtok": entry.input_usd_per_mtok,
        "output_usd_per_mtok": entry.output_usd_per_mtok,
        "price_source": entry.price_source,
        "price_date": entry.date_read,
        "halted": run.halted,
        "dishes": {
            "answered": statuses.count("ok"),
            "invalid": statuses.count("invalid"),
            "missing": statuses.count("missing"),
            "not_sent": len(run.not_sent),
        },
        "requests": {
            "total": len(run.requests),
            "answered": len(answered),
            "failed": sum(r.state == "failed" for r in run.requests),
            "not_sent": sum(r.state == "not_sent" for r in run.requests),
            "truncated": sum(r.stop == "truncated" for r in answered),
            "refused": sum(r.stop == "refused" for r in answered),
            "unreadable": sum(r.problem is not None for r in answered),
            "fenced": sum(r.fenced for r in answered),
            "retried": sum(r.attempts > 1 for r in run.requests),
            "no_token_count": sum(not r.usage_reported for r in answered),
            "unexpected_entries": sum(r.unexpected for r in answered),
        },
        "errors": sorted({r.error for r in run.requests if r.error}),
        "tokens": {
            "input": tokens_in,
            "output": tokens_out,
            "thinking": sum(thinking) if thinking else None,
        },
        "cost": {
            "usd_spent": spent,
            "menus_measured": len(whole),
            "usd_per_menu": per_menu,
            "usd_per_1000_menus": None if per_menu is None else per_menu * 1000,
            "batch_usd_per_1000_menus": (
                None if batch is None or not whole else batch / len(whole) * 1000
            ),
            "usd_per_dish": ratio_money(spent, answered_dishes),
            "median_seconds_per_menu": (
                statistics.median(menu_seconds) if menu_seconds else None
            ),
        },
        "request_log": [
            {
                "menu_id": r.menu_id,
                "part": r.part,
                "parts": r.parts,
                "dishes": r.dishes,
                "state": r.state,
                "stop": r.stop,
                "problem": r.problem,
                "error": r.error,
                "input_tokens": r.input_tokens,
                "output_tokens": r.output_tokens,
                "thinking_tokens": r.thinking_tokens,
                "usd": r.usd,
                "seconds": r.seconds,
                "attempts": r.attempts,
            }
            for r in run.requests
        ],
    }


def ratio_money(amount: float, count: int) -> float | None:
    """``amount / count``, or ``None`` with nothing to divide by."""
    return amount / count if count else None


def build_report(
    runs: list[ModelRun],
    dishes: list[BakeoffDish],
    schema: Schema,
    truth: dict[str, Facts] | None,
    header: dict[str, Any],
) -> dict[str, Any]:
    """The whole report as plain data. ``header`` says what was run (the
    time, the file names, the counts, the settings)."""
    records = [valid_facts(run, dishes, header["dish_table"]) for run in runs]
    models = []
    for run, found in zip(runs, records, strict=True):
        summary = summarise(run)
        if truth is not None:
            summary["scores"] = score(truth, found, schema)
            summary["fails"] = pass_mark(summary["scores"])
        models.append(summary)
    pairs = [
        {
            "first": first.entry.name,
            "second": second.entry.name,
            **agreement(records[index], records[other], schema),
        }
        for index, first in enumerate(runs)
        for other, second in enumerate(runs[index + 1 :], start=index + 1)
    ]
    return {
        **header,
        "has_truth": truth is not None,
        "models": models,
        "agreement": pairs,
    }


# --- Markdown ----------------------------------------------------------------------


def _pct(value: float | None) -> str:
    return "n/a" if value is None else f"{value * 100:.1f}%"


def _usd(value: float | None, places: int = 4) -> str:
    return "n/a" if value is None else f"${value:.{places}f}"


def _num(value: float | None, places: int = 1) -> str:
    return "n/a" if value is None else f"{value:.{places}f}"


def _table(head: list[str], rows: list[list[str]]) -> list[str]:
    lines = ["| " + " | ".join(head) + " |", "|" + "---|" * len(head)]
    lines += ["| " + " | ".join(row) + " |" for row in rows]
    return [*lines, ""]


def _setup(report: dict[str, Any]) -> list[str]:
    rows = [
        [
            m["label"],
            f"`{m['model']}`" + (" (id not verified)" if m["id_unverified"] else ""),
            m["effort"] or "provider default",
            m["json_mode"],
            f"${m['input_usd_per_mtok']:.3f} / ${m['output_usd_per_mtok']:.3f}",
            m["price_date"],
        ]
        for m in report["models"]
    ]
    head = [
        "Model",
        "Id sent",
        "Thinking level sent",
        "JSON mode",
        "$ per 1M in / out",
        "Price read",
    ]
    return ["## What was run", "", *_table(head, rows)]


def _validity(report: dict[str, Any]) -> list[str]:
    rows = []
    for m in report["models"]:
        d, r = m["dishes"], m["requests"]
        rows.append(
            [
                m["label"],
                str(d["answered"]),
                str(d["invalid"]),
                str(d["missing"]),
                str(d["not_sent"]),
                f"{r['failed']} of {r['total'] - r['not_sent']}",
                str(r["truncated"]),
                str(r["unreadable"]),
                str(r["fenced"]),
            ]
        )
    head = [
        "Model",
        "Dishes answered",
        "Invalid",
        "Missing",
        "Not sent",
        "Requests failed",
        "Cut off",
        "Unreadable",
        "In a code fence",
    ]
    lines = ["## Did the answers come, and were they valid", "", *_table(head, rows)]
    for m in report["models"]:
        if m["halted"]:
            lines.append(f"- {m['label']} stopped early: {m['halted']}.")
        for error in m["errors"]:
            lines.append(f"- {m['label']} error: {error}")
        if m["requests"]["no_token_count"]:
            lines.append(
                f"- {m['label']}: {m['requests']['no_token_count']} replies carried "
                "no token count, so their cost is not in the totals."
            )
    return [*lines, ""] if lines[-1] else lines


def _cost(report: dict[str, Any]) -> list[str]:
    rows = []
    for m in report["models"]:
        t, c = m["tokens"], m["cost"]
        rows.append(
            [
                m["label"],
                str(t["input"]),
                str(t["output"]),
                "n/a" if t["thinking"] is None else str(t["thinking"]),
                _usd(c["usd_spent"]),
                str(c["menus_measured"]),
                _usd(c["usd_per_menu"], 5),
                _usd(c["usd_per_1000_menus"], 2),
                _usd(c["batch_usd_per_1000_menus"], 2),
                _num(c["median_seconds_per_menu"]),
            ]
        )
    head = [
        "Model",
        "Input tokens billed",
        "Output tokens billed",
        "of which thinking",
        "$ this run",
        "Menus measured",
        "$ per menu",
        "$ per 1,000 menus",
        "same, batch price",
        "Median seconds per menu",
    ]
    return [
        "## Cost and speed",
        "",
        "Dollars are the billed tokens at the price table's prices. A free tier "
        'or a credit is not subtracted. "Menus measured" are the menus every '
        "request of which got a reply.",
        "",
        *_table(head, rows),
    ]


def _quality(report: dict[str, Any]) -> list[str]:
    rows = []
    for m in report["models"]:
        s = m["scores"]
        g = s["all_groups"]
        rows.append(
            [
                m["label"],
                f"{s['scored_dishes']} of {s['truth_dishes']}",
                _pct(g["exact_accuracy"]),
                _pct(g["present_accuracy"]),
                f"{g['core_called_none']} of {g['truth_core']}",
                _pct(s["protein_level"]["accuracy"]),
                _num(s["carb_facts"]["micro_f1"], 3),
                _num(s["carb_flags"]["micro_f1"], 3),
                _pct(s["item_type"]["accuracy"]),
            ]
        )
    head = [
        "Model",
        "Dishes scored",
        "Exact role",
        "Present or none",
        "Core called none",
        "Protein level",
        "Carb facts micro-F1",
        "Carb flags micro-F1",
        "Item type",
    ]
    lines = [
        "## Quality against the approved truth",
        "",
        "Only dishes with an approved record and a valid answer are scored. "
        '"Core called none" is the dangerous error: the truth says the group '
        "is the body of the dish and the model says it is not there.",
        "",
        *_table(head, rows),
    ]
    lines += _details(report)
    lines += _pass_marks(report)
    for m in report["models"]:
        groups = m["scores"]["groups"]
        lines += [f"### {m['label']}, by ingredient group", ""]
        lines += _table(
            ["Group", "Exact role", "Present or none", "Core called none"],
            [
                [
                    f"`{name}`",
                    f"{_pct(g['exact_accuracy'])} ({g['exact']} of {g['n']})",
                    f"{_pct(g['present_accuracy'])} ({g['present']} of {g['n']})",
                    f"{g['core_called_none']} of {g['truth_core']}",
                ]
                for name, g in groups.items()
            ],
        )
    return lines


def _of(part: dict[str, Any]) -> str:
    return f"{_pct(part['accuracy'])} ({part['correct']} of {part['n']})"


def _details(report: dict[str, Any]) -> list[str]:
    rows = []
    for m in report["models"]:
        s = m["scores"]
        k = s["keto"]
        rows.append(
            [
                m["label"],
                _of(s["carb_load"]),
                _of(s["dairy_kind"]),
                _of(s["sugar_kind"]),
                _of(k),
                f"{_pct(k['green_precision'])} of {k['called_green']}",
                f"{k['red_called_green']} of {k['truth_red']}",
            ]
        )
    head = [
        "Model",
        "Carb load",
        "Kind of dairy",
        "Kind of sugar",
        "Keto verdict",
        "Keto greens right",
        "Keto red called green",
    ]
    return [
        "The kinds are scored on the dishes where the truth or the model names "
        "one. The keto verdict is Keton's own tree over the carb facts.",
        "",
        *_table(head, rows),
    ]


def _pass_marks(report: dict[str, Any]) -> list[str]:
    lines = ["### Who passes the owner's bar", ""]
    for m in report["models"]:
        verdict = "; ".join(m["fails"]) if m["fails"] else "passes"
        lines.append(f"- {m['label']}: {verdict}.")
    return [*lines, ""]


def _agreement(report: dict[str, Any]) -> list[str]:
    if not report["agreement"]:
        return []
    labels = {m["name"]: m["label"] for m in report["models"]}
    rows = [
        [
            labels[p["first"]],
            labels[p["second"]],
            str(p["dishes"]),
            f"{_pct(p['role_agreement'])} ({p['roles_alike']} of {p['roles']})",
            f"{_pct(p['dish_agreement'])} ({p['dishes_all_roles_alike']})",
        ]
        for p in report["agreement"]
    ]
    head = [
        "Model",
        "Model",
        "Dishes both answered",
        "Roles alike",
        "Dishes with all roles alike",
    ]
    return [
        "## How alike the models answer",
        "",
        "Agreement is not correctness: two models can agree and both be wrong.",
        "",
        *_table(head, rows),
    ]


def render_markdown(report: dict[str, Any]) -> str:
    """``report`` as the Markdown the owner reads."""
    lines = [
        "# Fact-extractor bake-off report",
        "",
        f"Run at {report['run_at']}. {report['dishes']} dishes in "
        f"{report['menus']} menus ({report['requests']} requests a model, at most "
        f"{report['max_dishes_per_request']} dishes each), from "
        f"`{report['dishes_file']}`. "
        + (
            f"Truth: `{report['truth_file']}`, {report['truth_dishes']} records."
            if report["has_truth"]
            else "No truth file: validity, cost, speed and agreement only."
        ),
        "",
        f"Spending limit ${report['max_usd']:.2f}; spent ${report['usd_spent']:.4f} "
        f"at the table's prices. Output cap {report['max_output_tokens']} tokens a "
        f"request. Prompt `{report['prompt_sha256'][:12]}`. Scored "
        f"{'with' if report['dish_table'] else 'without'} the table of what dishes "
        "usually hide.",
        "",
        *_setup(report),
        *_validity(report),
        *_cost(report),
    ]
    if report["has_truth"]:
        lines += _quality(report)
    lines += _agreement(report)
    return "\n".join(lines).rstrip() + "\n"
