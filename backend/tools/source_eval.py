"""Score Keton on labelled dishes of a menu source other than Wolt (#504).

``model_eval.py`` (#533) scores the served path on the training rows, which
are all Wolt. This person-run tool asks the same question of real menus from
another source (10bis, a restaurant website): each venue's menu is a
``Menu`` (the wire JSON the backend's mapper or website reader built), and a
labels file names, per dish, the colour the project's labelling rules give
it. Per venue the tool runs exactly what ``classify_with_keton``
(``app/services/keton_classify.py``) runs: the source's own converter
(``converter_for``, #544), the text builder (#521), the bundle (#522), the
decision module (#517) and the composer (#524). A dish whose input does not
validate is answered by the rule engine, as the service does, and counted.

It also scores the rule engine (``classify_heuristic``) on the same dishes,
the answer a source left off ``KETON_SOURCES`` gets. The rule engine has no
``notADish`` and no "unsure".

It makes no network call, needs no key and calls no model but the local
bundle. No data path is a default and nothing prints dish text: the labelled
menus are not in git::

    cd backend
    uv run python tools/source_eval.py --bundle bundle/keton-0.4 \\
        --menus ../ml/eval_504/menus_10bis \\
        --labels ../ml/eval_504/labels_10bis.jsonl \\
        --json-out ../ml/eval_504/score_10bis.json

``--menus`` is a folder of ``<venue>.json`` files, each a ``Menu`` or
``{"menu": Menu, ...}``. Each labels row is ``{"venue": <file stem>,
"dish_id": ..., "v2": [<colour>, <rule>]}`` (``"label": <colour>`` also
reads). The scores are :func:`model_eval.rule_scores`: accuracy and
macro-F1, green precision with counts, red called green and the unsure
share, each with a 95% Wilson interval.
"""

import argparse
import json
import sys
from collections import Counter
from collections.abc import Callable, Iterable, Mapping, Sequence
from dataclasses import dataclass
from pathlib import Path
from typing import Any, TextIO

# ``model_eval`` sits beside this file; mypy and a script run both read the
# tools as top-level modules (as ``model_int8.py`` does).
sys.path.insert(0, str(Path(__file__).resolve().parent))

from model_eval import (  # noqa: E402
    RuleScores,
    Verdict,
    rule_dict,
    rule_lines,
    rule_scores,
)

from app.keto.heuristic import classify_heuristic  # noqa: E402
from app.keto.models import AnalysisOptionsSnapshot, Menu  # noqa: E402
from app.keto.vocabulary import vocabulary  # noqa: E402
from app.model.compose import compose_menu, keton_engine  # noqa: E402
from app.model.decision import LABELS, CardSettings, Decision, decide  # noqa: E402
from app.model.dish_input import KetonDishInput  # noqa: E402
from app.model.dish_text import dish_text  # noqa: E402
from app.model.runtime import Logits  # noqa: E402
from app.model.sources import converter_for  # noqa: E402

_STAMP = "1970-01-01T00:00:00.000"
NOT_A_DISH = LABELS.index("notADish")


@dataclass(frozen=True)
class Labelled:
    """One labelled dish: its venue (menu file stem), id and colour index."""

    venue: str
    dish_id: str
    colour: int


def read_labels(rows: Iterable[Mapping[str, Any]]) -> list[Labelled]:
    """The labelled dishes, in order. A row's colour is ``v2[0]`` or
    ``label``; :class:`ValueError` names a row with neither, a colour that is
    not one of :data:`LABELS` or a dish labelled twice."""
    out: list[Labelled] = []
    seen: set[tuple[str, str]] = set()
    for n, row in enumerate(rows, 1):
        colour = row["v2"][0] if "v2" in row else row.get("label")
        if colour not in LABELS:
            raise ValueError(f"row {n}: colour {colour!r} is not one of {LABELS}")
        key = (str(row["venue"]), str(row["dish_id"]))
        if key in seen:
            raise ValueError(f"row {n}: dish {key} is labelled twice")
        seen.add(key)
        out.append(Labelled(key[0], key[1], LABELS.index(colour)))
    return out


def load_menu(raw: Mapping[str, Any]) -> Menu:
    """A ``Menu`` from its wire JSON, bare or under a ``menu`` key."""
    return Menu.model_validate(raw["menu"] if "menu" in raw else raw)


@dataclass(frozen=True)
class VenueAnswers:
    """What the served path and the rule engine answer for one menu."""

    keton: dict[str, Verdict]
    """Per dish id, the served verdict; ``notADish`` for a dish Keton set
    aside, the rule engine's colour for a dish whose input did not
    validate."""
    rules: dict[str, Verdict]
    """Per dish id, the rule engine's colour (never unsure)."""
    invalid: frozenset[str]
    """Dish ids whose Keton input did not validate."""


def venue_answers(
    menu: Menu,
    infer: Callable[[Sequence[str]], Logits],
    settings: CardSettings,
    card: Mapping[str, Any],
) -> VenueAnswers:
    """Run the served path and the rule engine over ``menu``.

    :class:`ValueError` when the menu's source has no converter: such a
    source is never Keton's, so there is nothing to score.
    """
    source = menu.venue_ref.source
    converter = converter_for(source)
    if converter is None:
        raise ValueError(f"source {source!r} has no Keton converter")
    snapshot = AnalysisOptionsSnapshot(
        net_carb_limit_grams=vocabulary().caps.default_net_carb_limit_grams
    )
    heuristic = classify_heuristic(menu, snapshot, analysed_at=_STAMP)
    rules = {
        d.dish_id: Verdict(LABELS.index(d.verdict), False) for d in heuristic.dishes
    }
    inputs = converter(menu)
    valid = [
        (k, dish_input)
        for k, (_, dish_input) in enumerate(inputs)
        if isinstance(dish_input, KetonDishInput)
    ]
    decisions: list[Decision | None] = [None] * len(inputs)
    if valid:
        decided = decide(infer([dish_text(d) for _, d in valid]), settings)
        for (k, _), one in zip(valid, decided, strict=True):
            decisions[k] = one
    composed = compose_menu(
        menu,
        decisions,
        engine=keton_engine(card),
        options=None,
        analysed_at=_STAMP,
    )
    shown = {d.dish_id: d for d in composed.dishes}
    keton: dict[str, Verdict] = {}
    invalid: set[str] = set()
    for (dish_id, _), decision in zip(inputs, decisions, strict=True):
        if decision is None:
            invalid.add(dish_id)
            keton[dish_id] = rules[dish_id]
        elif decision.colour == "notADish":
            keton[dish_id] = Verdict(NOT_A_DISH, False)
        else:
            answer = shown[dish_id]
            keton[dish_id] = Verdict(LABELS.index(answer.verdict), bool(answer.unsure))
    return VenueAnswers(keton, rules, frozenset(invalid))


@dataclass(frozen=True)
class SourceScores:
    """Both engines' scores on one labelled set."""

    keton: RuleScores
    rules: RuleScores
    invalid_inputs: int
    venues: int
    labels: dict[str, int]


def score(
    labelled: Sequence[Labelled], answers: Mapping[str, VenueAnswers]
) -> SourceScores:
    """Score every labelled dish; :class:`KeyError` names a venue or dish
    the menus do not hold."""
    truth: list[int] = []
    keton: list[Verdict] = []
    rules: list[Verdict] = []
    invalid = 0
    for item in labelled:
        if item.venue not in answers:
            raise KeyError(f"no menu for venue {item.venue!r}")
        venue = answers[item.venue]
        if item.dish_id not in venue.keton:
            raise KeyError(f"venue {item.venue!r} has no dish {item.dish_id!r}")
        truth.append(item.colour)
        keton.append(venue.keton[item.dish_id])
        rules.append(venue.rules[item.dish_id])
        invalid += item.dish_id in venue.invalid
    return SourceScores(
        keton=rule_scores(truth, keton),
        rules=rule_scores(truth, rules),
        invalid_inputs=invalid,
        venues=len({item.venue for item in labelled}),
        labels={LABELS[c]: n for c, n in sorted(Counter(truth).items())},
    )


def verdict_rows(
    labelled: Sequence[Labelled], answers: Mapping[str, VenueAnswers]
) -> list[dict[str, Any]]:
    """Per labelled dish, ids and colours only (never its text): the label,
    Keton's verdict and whether it is unsure, the rule engine's verdict, and
    whether the input was invalid."""
    rows: list[dict[str, Any]] = []
    for item in labelled:
        venue = answers[item.venue]
        keton = venue.keton[item.dish_id]
        rows.append(
            {
                "venue": item.venue,
                "dish_id": item.dish_id,
                "label": LABELS[item.colour],
                "keton": LABELS[keton.colour],
                "keton_unsure": keton.unsure,
                "rules": LABELS[venue.rules[item.dish_id].colour],
                "invalid_input": item.dish_id in venue.invalid,
            }
        )
    return rows


def _arguments(argv: Sequence[str] | None) -> argparse.Namespace:
    p = argparse.ArgumentParser(
        description="Score Keton and the rule engine on a labelled menu source."
    )
    p.add_argument("--bundle", type=Path, required=True, help="the bundle folder")
    p.add_argument(
        "--menus", type=Path, required=True, help="a folder of <venue>.json menus"
    )
    p.add_argument("--labels", type=Path, required=True, help="the labels (JSONL)")
    p.add_argument("--batch-size", type=int, default=8)
    p.add_argument("--threads", type=int, default=0)
    p.add_argument("--json-out", type=Path, help="write every number as JSON")
    p.add_argument(
        "--verdicts-out",
        type=Path,
        help="write each dish's ids, label and verdicts as JSONL (no text)",
    )
    return p.parse_args(argv)


def main(argv: Sequence[str] | None = None, out: TextIO = sys.stdout) -> int:
    """Score the set; 0 on success, 2 when the input cannot be scored."""
    from app.model.runtime import load_bundle

    a = _arguments(argv)
    say: Callable[[str], None] = lambda line: print(line, file=out, flush=True)  # noqa: E731
    with a.labels.open(encoding="utf-8") as handle:
        rows = [json.loads(line) for line in handle if line.strip()]
    try:
        labelled = read_labels(rows)
    except (ValueError, KeyError) as error:
        say(f"labels: {error}")
        return 2
    card = json.loads((a.bundle / "model_card.json").read_text(encoding="utf-8"))
    runtime = load_bundle(a.bundle, batch_size=a.batch_size, threads=a.threads)
    say(f"bundle {card.get('name')} {card.get('version')} ({card.get('precision')})")
    answers: dict[str, VenueAnswers] = {}
    sources: Counter[str] = Counter()
    for venue in sorted({item.venue for item in labelled}):
        path = a.menus / f"{venue}.json"
        if not path.is_file():
            say(f"no menu file for venue {venue!r}")
            return 2
        menu = load_menu(json.loads(path.read_text(encoding="utf-8")))
        sources[menu.venue_ref.source] += 1
        try:
            answers[venue] = venue_answers(
                menu, runtime.infer, runtime.card_settings, card
            )
        except ValueError as error:
            say(f"venue {venue!r}: {error}")
            return 2
    try:
        s = score(labelled, answers)
    except KeyError as error:
        say(f"labels: {error}")
        return 2
    say(f"sources {dict(sources)}; {s.venues} venues, {s.keton.n} labelled dishes")
    say(f"labels {s.labels}")
    say(f"inputs that did not validate (rule engine answered): {s.invalid_inputs}")
    say("Keton, the served rule")
    for line in rule_lines(s.keton):
        say(line)
    say("the rule engine (classify_heuristic)")
    for line in rule_lines(s.rules):
        say(line)
    if a.json_out is not None:
        result = {
            "bundle": {
                "version": card.get("version"),
                "precision": card.get("precision"),
            },
            "sources": dict(sources),
            "venues": s.venues,
            "labels": s.labels,
            "invalid_inputs": s.invalid_inputs,
            "keton": rule_dict(s.keton),
            "rules": rule_dict(s.rules),
        }
        a.json_out.write_text(json.dumps(result, indent=1) + "\n", encoding="utf-8")
    if a.verdicts_out is not None:
        with a.verdicts_out.open("w", encoding="utf-8") as handle:
            for row in verdict_rows(labelled, answers):
                handle.write(json.dumps(row) + "\n")
    return 0


if __name__ == "__main__":
    sys.exit(main())
