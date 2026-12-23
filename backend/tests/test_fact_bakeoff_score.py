"""Tests for the fact bake-off's arithmetic (D64, proposed): the reply
parser's counting, the scorer on a hand-made truth and prediction pair with
known numbers, the agreement between two models, and the cost."""

import json

import pytest

from app.facts_bakeoff.cost import Budget, batch_usd
from app.facts_bakeoff.score import agreement, pass_mark, ratio, score
from app.facts_model.cost import estimate_tokens, request_usd, usd
from app.facts_model.parse import parse_reply
from tests.fact_bakeoff_support import SCHEMA, answer_text, entry, facts

# --- the parser ------------------------------------------------------------------


def test_every_dish_sent_ends_in_exactly_one_state() -> None:
    text = answer_text(
        {
            "d1": facts(),
            "d2": {"item_type": "dish"},
            "d9": facts(),
        }
    )

    parsed = parse_reply(text, ["d1", "d2", "d3"], SCHEMA)

    assert {i: a.status for i, a in parsed.answers.items()} == {
        "d1": "ok",
        "d2": "invalid",
        "d3": "missing",
    }
    assert parsed.unexpected == 1
    assert len(parsed.answers["d2"].errors) == 5


def test_a_bare_list_is_read_like_the_wrapped_one() -> None:
    text = json.dumps([{"id": "d1", "facts": facts()}])

    assert parse_reply(text, ["d1"], SCHEMA).answers["d1"].status == "ok"


def test_a_dish_answered_twice_is_invalid_not_a_pick_of_one() -> None:
    text = json.dumps(
        {"dishes": [{"id": "d1", "facts": facts()}, {"id": "d1", "facts": facts()}]}
    )

    answer = parse_reply(text, ["d1"], SCHEMA).answers["d1"]

    assert answer.status == "invalid"
    assert answer.errors == ("the reply holds this dish more than once",)


@pytest.mark.parametrize(
    "fence", ["```json\n{}\n```", "Here you go:\n```\n{}\n```\nDone.", "```{}```"]
)
def test_json_inside_a_code_fence_is_read_and_counted_as_fenced(fence: str) -> None:
    text = fence.replace("{}", answer_text({"d1": facts()}))

    parsed = parse_reply(text, ["d1"], SCHEMA)

    assert parsed.fenced is True
    assert parsed.answers["d1"].status == "ok"


def test_bare_json_is_not_fenced() -> None:
    assert parse_reply(answer_text({"d1": facts()}), ["d1"], SCHEMA).fenced is False


@pytest.mark.parametrize(
    ("text", "problem"),
    [
        (None, "no_text"),
        ("  \n", "no_text"),
        ("The dishes are fine.", "not_json"),
        ("```json\n{broken\n```", "not_json"),
        ("``` only one fence", "not_json"),
        ('{"dishes": "none"}', "wrong_shape"),
        ('"d1"', "wrong_shape"),
        ("7", "wrong_shape"),
    ],
)
def test_a_reply_that_cannot_be_read_leaves_every_dish_missing(
    text: str | None, problem: str
) -> None:
    parsed = parse_reply(text, ["d1", "d2"], SCHEMA)

    assert parsed.problem == problem
    assert [a.status for a in parsed.answers.values()] == ["missing", "missing"]


def test_entries_that_are_not_objects_or_have_no_id_are_counted_not_guessed() -> None:
    text = json.dumps({"dishes": ["d1", {"facts": facts()}, {"id": 1}, {"id": "d1"}]})

    parsed = parse_reply(text, ["d1"], SCHEMA)

    assert parsed.unexpected == 3
    assert parsed.answers["d1"].status == "invalid", "an entry with no facts"
    assert parsed.answers["d1"].errors == ("facts: must be an object",)


# --- the scorer ------------------------------------------------------------------

TRUTH = {
    "a": facts(
        dairy="core",
        meat="core",
        gluten="removable",
        protein_level="high",
        carb_facts=["keto_core", "fixed_carb_side"],
        carb_flags=["check_binder"],
    ),
    "b": facts(dairy="core", egg="possible", protein_level="medium"),
    "c": facts(dairy="removable", item_type="dip", carb_facts=["carb_body"]),
    "d": facts(meat="core", protein_level="high", carb_facts=["keto_core"]),
    "e": facts(dairy="core"),
}
"""Five approved dishes. ``e`` gets no valid answer below."""

ANSWERS = {
    "a": facts(
        dairy="core",
        meat="core",
        gluten="core",
        protein_level="high",
        carb_facts=["keto_core", "carb_choice"],
        carb_flags=[],
    ),
    "b": facts(dairy="none", egg="none", protein_level="high"),
    "c": facts(dairy="core", item_type="dish", carb_facts=["carb_body"]),
    "d": facts(meat="core", protein_level="high", carb_facts=["keto_core"]),
    "z": facts(),
}
"""A model's valid answers for four of them, and one dish with no truth.

By hand, over the four scored dishes (a, b, c, d):

* dairy: exact a, d = 2 of 4; present-or-none a, c, d = 3 of 4; truth
  core a, b = 2; core called none b = 1.
* gluten: exact b, c, d = 3; present 4 (a is removable against core).
* egg: exact a, c, d = 3; present 3 (b is possible against none).
* meat and the other ten groups: 4 of 4 on both; meat's truth core is
  a, d = 2.
* all fourteen groups: exact 2 + 3 + 3 + 4 x 11 = 52 of 56; present
  3 + 4 + 3 + 44 = 54 of 56; truth core 2 + 2 = 4; core called none 1.
* protein level: a, d right; b wrong; c right (low) = 3 of 4.
* item type: c wrong = 3 of 4.
* carb facts: truth 2 + 0 + 1 + 1 = 4, given 2 + 0 + 1 + 1 = 4, shared
  keto_core (a), carb_body (c), keto_core (d) = tp 3, fp 1, fn 1; F1 0.75.
* carb flags: truth 1, given 0: tp 0, fp 0, fn 1; F1 0.
"""


def test_the_scorer_gives_the_numbers_worked_out_by_hand() -> None:
    result = score(TRUTH, ANSWERS, SCHEMA)

    assert (result["truth_dishes"], result["scored_dishes"]) == (5, 4)
    assert result["groups"]["dairy"] == {
        "n": 4,
        "exact": 2,
        "exact_accuracy": 0.5,
        "present": 3,
        "present_accuracy": 0.75,
        "truth_core": 2,
        "core_called_none": 1,
    }
    assert (
        result["groups"]["gluten"]["exact"],
        result["groups"]["gluten"]["present"],
    ) == (3, 4)
    assert (result["groups"]["egg"]["exact"], result["groups"]["egg"]["present"]) == (
        3,
        3,
    )
    assert result["groups"]["meat"]["exact_accuracy"] == 1.0
    assert result["groups"]["meat"]["truth_core"] == 2
    assert result["all_groups"] == {
        "n": 56,
        "exact": 52,
        "exact_accuracy": 52 / 56,
        "present": 54,
        "present_accuracy": 54 / 56,
        "truth_core": 4,
        "core_called_none": 1,
    }
    assert result["protein_level"] == {"n": 4, "correct": 3, "accuracy": 0.75}
    assert result["item_type"] == {"n": 4, "correct": 3, "accuracy": 0.75}
    assert result["carb_facts"] == {
        "tp": 3,
        "fp": 1,
        "fn": 1,
        "precision": 0.75,
        "recall": 0.75,
        "micro_f1": 0.75,
    }
    assert result["carb_flags"] == {
        "tp": 0,
        "fp": 0,
        "fn": 1,
        "precision": None,
        "recall": 0.0,
        "micro_f1": 0.0,
    }


def test_a_perfect_model_scores_one_everywhere_and_no_dangerous_error() -> None:
    result = score(TRUTH, TRUTH, SCHEMA)

    assert result["scored_dishes"] == 5
    assert result["all_groups"]["exact_accuracy"] == 1.0
    assert result["all_groups"]["core_called_none"] == 0
    assert result["carb_facts"]["micro_f1"] == 1.0


def test_nothing_to_score_gives_no_number_instead_of_a_zero() -> None:
    result = score(TRUTH, {}, SCHEMA)

    assert result["scored_dishes"] == 0
    assert result["all_groups"]["exact_accuracy"] is None
    assert result["protein_level"]["accuracy"] is None
    assert result["carb_facts"]["micro_f1"] is None
    assert ratio(0, 0) is None


def test_the_kinds_are_scored_only_where_one_is_named() -> None:
    truth = {
        "a": facts(dairy="core", dairy_kind="low_lactose"),
        "b": facts(dairy="core", dairy_kind="other", carb_load="moderate"),
        "c": facts(),
        "d": facts(),
    }
    answers = {
        "a": facts(dairy="core", dairy_kind="low_lactose"),
        "b": facts(),
        "c": facts(dairy="possible", dairy_kind="other"),
        "d": facts(),
    }

    result = score(truth, answers, SCHEMA)

    assert result["dairy_kind"] == {"n": 3, "correct": 1, "accuracy": 1 / 3}
    assert result["sugar_kind"] == {"n": 0, "correct": 0, "accuracy": None}
    assert result["carb_load"] == {"n": 4, "correct": 3, "accuracy": 0.75}


def test_the_keto_verdict_is_scored_through_ketons_own_tree() -> None:
    truth = {
        "green": facts(carb_facts=["keto_core"]),
        "yellow": facts(carb_facts=["keto_core", "fixed_carb_side"]),
        "red": facts(carb_facts=["carb_body"]),
        "red too": facts(carb_facts=["coated"]),
    }
    answers = {
        "green": facts(carb_facts=["keto_core"]),
        "yellow": facts(carb_facts=["keto_core", "carb_choice"]),
        "red": facts(carb_facts=["keto_core"]),
        "red too": facts(carb_facts=["carb_body"]),
    }

    assert score(truth, answers, SCHEMA)["keto"] == {
        "n": 4,
        "correct": 3,
        "accuracy": 0.75,
        "called_green": 2,
        "green_precision": 0.5,
        "truth_red": 2,
        "red_called_green": 1,
    }


# --- the owner's bar -------------------------------------------------------------


def _many(count: int, **changes: str) -> dict[str, dict[str, object]]:
    return {str(n): facts(**changes) for n in range(count)}


def test_a_perfect_model_passes() -> None:
    assert pass_mark(score(TRUTH, TRUTH, SCHEMA)) == []


def test_one_dangerous_error_in_a_hundred_passes_and_two_do_not() -> None:
    truth = _many(100, egg="core")

    one = pass_mark(score(truth, {**truth, "0": facts()}, SCHEMA))
    two = pass_mark(score(truth, {**truth, "0": facts(), "1": facts()}, SCHEMA))

    assert one == []
    assert two == ["core called none 2 times of 100"]


@pytest.mark.parametrize("group", ["meat", "dairy", "gluten", "shellfish"])
def test_one_dangerous_error_on_a_strict_group_fails(group: str) -> None:
    truth = _many(200, **{group: "core"})

    assert pass_mark(score(truth, {**truth, "0": facts()}, SCHEMA)) == [
        f"{group} called none 1 times when it is core"
    ]


def test_a_dish_with_no_answer_and_a_weak_reading_fail() -> None:
    truth = _many(4)
    answers = {str(n): facts(egg="possible") for n in range(3)}

    reasons = pass_mark(score(truth, answers, SCHEMA))

    assert reasons == [
        "1 dishes have no valid answer",
        "present or none is right on 92.9% only",
    ]
    assert "nothing was scored" in pass_mark(score(truth, {}, SCHEMA))


def test_two_models_agreement_counts_roles_and_whole_dishes() -> None:
    result = agreement(TRUTH, ANSWERS, SCHEMA)

    assert result == {
        "dishes": 4,
        "roles": 56,
        "roles_alike": 52,
        "role_agreement": 52 / 56,
        "dishes_all_roles_alike": 1,
        "dish_agreement": 0.25,
    }
    assert agreement(TRUTH, {}, SCHEMA)["role_agreement"] is None


# --- the cost --------------------------------------------------------------------


def test_cost_is_tokens_times_the_price_per_million() -> None:
    assert usd(8_000, 6_000, 0.10, 0.50) == pytest.approx(0.0038)
    assert usd(1_000_000, 1_000_000, 1.50, 7.50) == pytest.approx(9.0)
    assert usd(0, 0, 3.0, 9.0) == 0.0


@pytest.mark.parametrize(
    ("name", "per_menu", "batch_per_menu"),
    [
        ("claude-haiku-5-5", 0.0038, 0.0019),
        ("claude-haiku-5-5-cloud", 0.0038, 0.0019),
        ("gpt-6-luna", 0.0038, 0.0019),
        ("gemini-3.1-flash-lite", 0.011, 0.0055),
        ("gemini-3.5-flash-lite", 0.0174, 0.0087),
        ("gemma-4-26b-cloudflare", 0.0026, None),
        ("gemini-helium", 0.057, 0.0285),
        ("deepseek-flash", 0.0096, None),
    ],
)
def test_the_seeded_prices_give_the_researched_cost_of_the_owners_menu(
    name: str, per_menu: float, batch_per_menu: float | None
) -> None:
    """``docs/MODEL_COSTS.md``: 8,000 tokens in and 6,000 out a menu."""
    model = entry(name)

    assert request_usd(model, 8_000, 6_000) == pytest.approx(per_menu)
    assert batch_usd(model, 8_000, 6_000) == (
        None if batch_per_menu is None else pytest.approx(batch_per_menu)
    )


@pytest.mark.parametrize("name", ["claude-haiku-5-5", "claude-haiku-5-5-cloud"])
def test_a_long_prompt_costs_haiku_more_for_the_whole_request(name: str) -> None:
    model = entry(name)

    assert request_usd(model, 99_999, 1_000) == pytest.approx(0.0104999)
    assert request_usd(model, 100_000, 1_000) == pytest.approx(0.0525)


def test_the_token_guess_is_one_per_three_bytes_rounded_up() -> None:
    assert estimate_tokens("") == 0
    assert estimate_tokens("abc") == 1
    assert estimate_tokens("abcd") == 2
    assert estimate_tokens("שלום") == 3, "eight bytes"


def test_the_budget_says_no_once_the_next_request_would_pass_the_limit() -> None:
    budget = Budget(0.01)

    assert budget.allows(0.01)
    budget.spend(0.006)
    assert budget.allows(0.004)
    assert not budget.allows(0.0041)
    assert not Budget(0.0).allows(0.000001)
