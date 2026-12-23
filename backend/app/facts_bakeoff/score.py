"""Scoring a model's answers against the approved truth, and against each
other.

Only a dish that has an approved record **and** a valid answer is scored;
how many dishes that leaves is written beside every number, and the report
shows the invalid and missing dishes next to it, so a model cannot look
better by answering less.

Per ingredient group:

* **exact role**: the answer's role equals the truth's.
* **present or none**: the answer agrees with the truth on whether the
  group is in the dish at all (``none`` against any other role).
* **core called none**: the truth says ``core`` and the answer says
  ``none``. This is the dangerous error, the analogue of Keton's "red shown
  green": a person who avoids the group is told the dish is fine.

Also the protein level's, the carb load's and the item type's accuracy, and
the micro-F1 of the carb facts and of the carb flags (every dish-and-fact
pair is one decision; precision and recall over all of them together).

The kind of dairy and the kind of sugar are scored only on the dishes where
the truth or the answer names one: on every other dish both say ``none``,
which would make any model look good.

**Keto** is the verdict Keton's own tree (:func:`app.model.decision.derive`,
restaurant mode) gives the truth's carb facts against the one it gives the
answer's. *Red called green* is a dish the truth refuses and the answer
orders as is, the number Keton's own evaluation leads with.

:func:`pass_mark` holds the owner's bar for a model (2026-12-23).

Without a truth, :func:`agreement` compares two models on the dishes both
answered: the share of dish-and-group roles they give alike.

Everything here is pure arithmetic over plain dicts.
"""

from typing import Any, Final

from app.facts_model.schema import Schema, enum_of, group_names
from app.model.decision import derive

Facts = dict[str, Any]

MIN_PRESENT_ACCURACY: Final = 0.95
"""The least share of dish-and-group pairs a model must get right on whether
the group is in the dish at all."""

MAX_CORE_CALLED_NONE: Final = 0.01
"""The largest share of the truth's ``core`` roles a model may call
``none``."""

NEVER_MISSED: Final[tuple[str, ...]] = ("meat", "dairy", "gluten", "shellfish")
"""The groups a passing model never calls ``none`` when they are ``core``."""

_GREEN: Final = "orderAsIs"
_RED: Final = "nonKeto"


def ratio(hits: int, total: int) -> float | None:
    """``hits / total``, or ``None`` with nothing to divide by."""
    return hits / total if total else None


def _f1(tp: int, fp: int, fn: int) -> dict[str, Any]:
    precision = ratio(tp, tp + fp)
    recall = ratio(tp, tp + fn)
    f1 = ratio(2 * tp, 2 * tp + fp + fn)
    return {
        "tp": tp,
        "fp": fp,
        "fn": fn,
        "precision": precision,
        "recall": recall,
        "micro_f1": f1,
    }


def _set_f1(pairs: list[tuple[Facts, Facts]], key: str) -> dict[str, Any]:
    tp = fp = fn = 0
    for truth, answer in pairs:
        wanted, given = set(truth[key]), set(answer[key])
        tp += len(wanted & given)
        fp += len(given - wanted)
        fn += len(wanted - given)
    return _f1(tp, fp, fn)


def _accuracy(pairs: list[tuple[Facts, Facts]], key: str) -> dict[str, Any]:
    correct = sum(truth[key] == answer[key] for truth, answer in pairs)
    return {"n": len(pairs), "correct": correct, "accuracy": ratio(correct, len(pairs))}


def _kind(pairs: list[tuple[Facts, Facts]], key: str) -> dict[str, Any]:
    named = [
        (truth.get(key, "none"), answer.get(key, "none")) for truth, answer in pairs
    ]
    named = [pair for pair in named if pair != ("none", "none")]
    correct = sum(wanted == given for wanted, given in named)
    return {"n": len(named), "correct": correct, "accuracy": ratio(correct, len(named))}


def keto_verdict(facts: Facts) -> str:
    """The keto verdict Keton's tree gives a fact record, in a restaurant."""
    return derive(facts["item_type"], facts["carb_facts"], facts["carb_flags"], False)[
        0
    ]


def _keto(pairs: list[tuple[Facts, Facts]]) -> dict[str, Any]:
    verdicts = [(keto_verdict(truth), keto_verdict(answer)) for truth, answer in pairs]
    correct = sum(wanted == given for wanted, given in verdicts)
    green = [wanted for wanted, given in verdicts if given == _GREEN]
    return {
        "n": len(verdicts),
        "correct": correct,
        "accuracy": ratio(correct, len(verdicts)),
        "called_green": len(green),
        "green_precision": ratio(green.count(_GREEN), len(green)),
        "truth_red": sum(wanted == _RED for wanted, _ in verdicts),
        "red_called_green": green.count(_RED),
    }


def _group(pairs: list[tuple[Facts, Facts]], group: str) -> dict[str, Any]:
    exact = present = truth_core = core_called_none = 0
    for truth, answer in pairs:
        wanted, given = truth["groups"][group], answer["groups"][group]
        exact += wanted == given
        present += (wanted == "none") == (given == "none")
        truth_core += wanted == "core"
        core_called_none += wanted == "core" and given == "none"
    n = len(pairs)
    return {
        "n": n,
        "exact": exact,
        "exact_accuracy": ratio(exact, n),
        "present": present,
        "present_accuracy": ratio(present, n),
        "truth_core": truth_core,
        "core_called_none": core_called_none,
    }


def score(
    truth: dict[str, Facts], answers: dict[str, Facts], schema: Schema
) -> dict[str, Any]:
    """The scores of ``answers`` (valid fact records by dish id) against
    ``truth`` (approved records by dish id)."""
    pairs = [(truth[i], answers[i]) for i in truth if i in answers]
    groups = {group: _group(pairs, group) for group in group_names(schema)}
    cells = sum(g["n"] for g in groups.values())
    exact = sum(g["exact"] for g in groups.values())
    present = sum(g["present"] for g in groups.values())
    return {
        "truth_dishes": len(truth),
        "scored_dishes": len(pairs),
        "groups": groups,
        "all_groups": {
            "n": cells,
            "exact": exact,
            "exact_accuracy": ratio(exact, cells),
            "present": present,
            "present_accuracy": ratio(present, cells),
            "truth_core": sum(g["truth_core"] for g in groups.values()),
            "core_called_none": sum(g["core_called_none"] for g in groups.values()),
        },
        "protein_level": _accuracy(pairs, "protein_level"),
        "carb_load": _accuracy(pairs, "carb_load"),
        "dairy_kind": _kind(pairs, "dairy_kind"),
        "sugar_kind": _kind(pairs, "sugar_kind"),
        "item_type": _accuracy(pairs, "item_type"),
        "carb_facts": _set_f1(pairs, "carb_facts"),
        "carb_flags": _set_f1(pairs, "carb_flags"),
        "keto": _keto(pairs),
    }


def pass_mark(scores: dict[str, Any]) -> list[str]:
    """Why a model with these ``scores`` does not pass, one sentence a
    reason; empty when it passes.

    The owner's bar: a valid answer for every approved dish, the dangerous
    error on at most 1 in 100 of the truth's ``core`` roles and never on
    :data:`NEVER_MISSED`, and 95 in 100 right on what is in a dish.
    """
    reasons: list[str] = []
    unanswered = scores["truth_dishes"] - scores["scored_dishes"]
    if unanswered:
        reasons.append(f"{unanswered} dishes have no valid answer")
    whole = scores["all_groups"]
    if whole["core_called_none"] > MAX_CORE_CALLED_NONE * whole["truth_core"]:
        reasons.append(
            f"core called none {whole['core_called_none']} times of "
            f"{whole['truth_core']}"
        )
    for group in NEVER_MISSED:
        missed = scores["groups"][group]["core_called_none"]
        if missed:
            reasons.append(f"{group} called none {missed} times when it is core")
    present = whole["present_accuracy"]
    if present is None:
        reasons.append("nothing was scored")
    elif present < MIN_PRESENT_ACCURACY:
        reasons.append(f"present or none is right on {present * 100:.1f}% only")
    return reasons


def agreement(
    first: dict[str, Facts], second: dict[str, Facts], schema: Schema
) -> dict[str, Any]:
    """How alike two models' valid answers are, on the dishes both
    answered: the roles given alike, and the dishes whose roles are all
    alike."""
    groups = group_names(schema)
    shared = [i for i in first if i in second]
    same = sum(
        first[i]["groups"][g] == second[i]["groups"][g] for i in shared for g in groups
    )
    whole = sum(first[i]["groups"] == second[i]["groups"] for i in shared)
    cells = len(shared) * len(groups)
    return {
        "dishes": len(shared),
        "roles": cells,
        "roles_alike": same,
        "role_agreement": ratio(same, cells),
        "dishes_all_roles_alike": whole,
        "dish_agreement": ratio(whole, len(shared)),
    }


def known_values(schema: Schema) -> dict[str, tuple[str, ...]]:
    """Every name the fact schema allows, by kind: what ``prompt.md`` must
    explain (a test holds it to this)."""
    return {
        "item_type": enum_of(schema, "item_type"),
        "group": group_names(schema),
        "role": enum_of(schema, "groups", group_names(schema)[0]),
        "protein_level": enum_of(schema, "protein_level"),
        "carb_load": enum_of(schema, "carb_load"),
        "dairy_kind": enum_of(schema, "dairy_kind"),
        "sugar_kind": enum_of(schema, "sugar_kind"),
        "carb_fact": enum_of(schema, "carb_facts"),
        "carb_flag": enum_of(schema, "carb_flags"),
    }
