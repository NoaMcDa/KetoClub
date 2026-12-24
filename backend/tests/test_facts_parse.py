"""Reading a model's reply: a carb fact written as a key of its own is filed."""

import json
from typing import Any

import pytest

from app.facts_model.parse import parse_reply
from tests.fact_bakeoff_support import SCHEMA
from tests.fact_bakeoff_support import facts as record


def _read(facts: dict[str, Any]) -> Any:
    text = json.dumps({"dishes": [{"id": "d1", "facts": facts}]})
    return parse_reply(text, ["d1"], SCHEMA).answers["d1"]


def test_a_true_carb_fact_beside_the_list_joins_the_list() -> None:
    facts = record() | {"keto_option_exists": True, "check_coating": True}

    answer = _read(facts)

    assert answer.status == "ok"
    assert "keto_option_exists" in answer.facts["carb_facts"]
    assert "check_coating" in answer.facts["carb_flags"]
    assert "keto_option_exists" not in answer.facts


def test_a_false_carb_fact_beside_the_list_is_left_out() -> None:
    answer = _read(record() | {"missing_info": False})

    assert answer.status == "ok"
    assert answer.facts == record()


@pytest.mark.parametrize(
    "extra", [{"calories": 300}, {"keto_option_exists": "yes"}, {"keto": True}]
)
def test_any_other_unknown_key_still_breaks_the_record(extra: dict[str, Any]) -> None:
    assert _read(record() | extra).status == "invalid"


@pytest.mark.parametrize(
    ("said", "read"),
    [
        (["shellfish", "gluten", "shellfish"], ("gluten", "shellfish")),
        (["honey", "Dairy", 3, None, {"dairy": 1}, "dairy"], ("dairy",)),
        (["food", "carbs", "protein", "added_sugar"],)
        + (("food", "added_sugar", "carbs", "protein"),),
        ([], ()),
        (None, ()),
        ("gluten", ()),
        ({"gluten": True}, ()),
    ],
)
@pytest.mark.parametrize("inside", [False, True])
def test_doubts_are_read_and_never_cost_the_dish(
    said: object, read: tuple[str, ...], inside: bool
) -> None:
    entry: dict[str, Any] = {"id": "d1", "facts": record()}
    (entry["facts"] if inside else entry)["unsure"] = said

    answer = parse_reply(json.dumps({"dishes": [entry]}), ["d1"], SCHEMA).answers["d1"]

    assert (answer.status, answer.unsure) == ("ok", read)
    assert answer.facts == record()


def test_a_reply_with_no_doubts_has_none() -> None:
    assert _read(record()).unsure == ()
