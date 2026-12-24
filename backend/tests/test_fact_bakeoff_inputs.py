"""Tests for the fact bake-off's inputs (D64, proposed): the price table,
the schema reader and validator, the wire schema, the dishes and truth
files, the request plan and the prompt. Every dish is invented."""

import json
from pathlib import Path
from typing import Any

import pytest

from app.facts.doubts import DOUBTS
from app.facts.record import validate as record_rules
from app.facts_bakeoff.dishes import (
    InputError,
    plan_requests,
    read_dishes,
    read_truth,
)
from app.facts_bakeoff.score import known_values
from app.facts_model.prices import (
    PRICES_PATH,
    PriceTableError,
    effort_for,
    load_prices,
    pick,
)
from app.facts_model.prompt import PROMPT_PATH, system_prompt, user_message
from app.facts_model.schema import (
    FACTS_SCHEMA_PATH,
    UnsupportedSchema,
    check_supported,
    enum_of,
    load_schema,
    validate,
    wire_schema,
)
from tests.fact_bakeoff_support import GROUPS, SCHEMA, dish_row, facts, write_jsonl

# --- the price table -------------------------------------------------------------

SEEDED = {
    "claude-haiku-5-5": ("anthropic", "claude-haiku-5-5", 0.10, 0.50, "low"),
    "gpt-6-luna": ("openai", "gpt-6-luna", 0.10, 0.50, "none"),
    "gemini-3.1-flash-lite": ("gemini", "gemini-3.1-flash-lite", 0.25, 1.50, "minimal"),
    "gemini-3.5-flash-lite": ("gemini", "gemini-3.5-flash-lite", 0.30, 2.50, "minimal"),
    "gemma-4-26b-cloudflare": (
        "openai",
        "@cf/google/gemma-4-26b-a4b-it",
        0.10,
        0.30,
        None,
    ),
    "gemini-helium": ("gemini", "gemini-helium", 1.50, 7.50, "minimal"),
    "deepseek-flash": ("openai", "deepseek-flash", 0.30, 1.20, "none"),
    "gemini-3.1-flash-lite-cloud": (
        "google-cloud",
        "gemini-3.1-flash-lite",
        0.25,
        1.50,
        "MINIMAL",
    ),
    "gemini-3.5-flash-lite-cloud": (
        "google-cloud",
        "gemini-3.5-flash-lite",
        0.30,
        2.50,
        "MINIMAL",
    ),
    "claude-haiku-5-5-cloud": (
        "google-cloud-anthropic",
        "claude-haiku-5-5",
        0.10,
        0.50,
        "low",
    ),
    "claude-sonnet-5-6": ("anthropic", "claude-sonnet-5-6", 2.0, 10.0, "low"),
    "gemini-3.8-flash": ("gemini", "gemini-3.8-flash", 0.75, 3.75, "minimal"),
}
"""The seven seeded models with the prices of ``docs/MODEL_COSTS.md``, the
three asked through the server's own project (D75, D81), and two for the photo
comparison only (#923)."""


def test_the_seeded_table_holds_the_candidates_at_the_researched_prices() -> None:
    table = load_prices()

    assert {
        name: (
            e.provider,
            e.model,
            e.input_usd_per_mtok,
            e.output_usd_per_mtok,
            e.effort,
        )
        for name, e in table.items()
    } == SEEDED


def test_every_seeded_entry_is_dated_sourced_and_defaults_to_its_lowest_effort() -> (
    None
):
    for entry in load_prices().values():
        assert "2026-12-22" <= entry.date_read <= "2026-12-24"
        assert entry.price_source.startswith("https://")
        assert entry.id_source.startswith("https://")
        if entry.effort_values:
            assert entry.effort == entry.effort_values[0], entry.name


def test_the_two_labels_the_owner_asked_for_are_on_their_entries() -> None:
    table = load_prices()

    assert "quality ceiling only" in table["gemini-helium"].label
    assert "optional; data stored in China" in table["deepseek-flash"].label


def test_no_seeded_entry_holds_anything_that_looks_like_a_key() -> None:
    raw = json.loads(PRICES_PATH.read_text(encoding="utf-8"))

    for model in raw["models"]:
        assert not {"key", "api_key", "token", "secret"} & set(model)
        if model["provider"].startswith("google-cloud"):
            assert model["key_env"] is None
        else:
            assert model["key_env"].isupper()


def _table(tmp_path: Path, **changes: Any) -> Path:
    model: dict[str, Any] = {
        "name": "m",
        "label": "M",
        "company": "Example AI",
        "provider": "openai",
        "model": "m-1",
        "base_url": "http://localhost:11434/v1",
        "key_env": None,
        "input_usd_per_mtok": 0,
        "output_usd_per_mtok": 0,
        "price_source": "local",
        "id_source": "local",
        "date_read": "2026-12-22",
    }
    model.update(changes)
    path = tmp_path / "prices.json"
    path.write_text(json.dumps({"models": [model]}), encoding="utf-8")
    return path


def test_a_local_model_needs_no_key_and_gets_the_defaults(tmp_path: Path) -> None:
    entry = load_prices(_table(tmp_path))["m"]

    assert entry.key_env is None
    assert entry.json_mode == "schema"
    assert entry.effort is None
    assert entry.max_tokens_param == "max_completion_tokens"
    assert entry.system_role == "system"
    assert entry.batch_input_usd_per_mtok is None
    assert entry.id_unverified is False


@pytest.mark.parametrize(
    ("changes", "words"),
    [
        ({"provider": "bard"}, "'provider' must be one of"),
        ({"input_usd_per_mtok": -1}, "'input_usd_per_mtok' must be a number"),
        ({"output_usd_per_mtok": True}, "'output_usd_per_mtok' must be a number"),
        ({"json_mode": "yaml"}, "'json_mode' must be one of"),
        ({"effort": "low", "effort_values": ["high"]}, "not one of its"),
        ({"effort": 3}, "'effort' must be a string or null"),
        ({"effort_values": "low"}, "'effort_values' must be a list"),
        ({"key_env": ""}, "'key_env' must be a name or null"),
        ({"batch_input_usd_per_mtok": 1}, "both batch prices or neither"),
        ({"long_input_usd_per_mtok": 1}, "'long_prompt_tokens' must be"),
        ({"long_prompt_tokens": 9}, "both long-prompt prices"),
        (
            {
                "input_usd_per_mtok": 2,
                "long_prompt_tokens": 9,
                "long_input_usd_per_mtok": 1,
                "long_output_usd_per_mtok": 1,
            },
            "cannot cost less",
        ),
        ({"model": " "}, "'model' must be a non-empty string"),
        ({"max_tokens_param": "limit"}, "'max_tokens_param' must be one of"),
    ],
)
def test_a_broken_entry_is_refused_by_name(
    tmp_path: Path, changes: dict[str, Any], words: str
) -> None:
    with pytest.raises(PriceTableError, match=words):
        load_prices(_table(tmp_path, **changes))


def test_a_table_that_is_missing_not_json_empty_or_repeats_a_name_is_refused(
    tmp_path: Path,
) -> None:
    with pytest.raises(PriceTableError, match="cannot read"):
        load_prices(tmp_path / "none.json")
    bad = tmp_path / "bad.json"
    bad.write_text("{", encoding="utf-8")
    with pytest.raises(PriceTableError, match="not JSON"):
        load_prices(bad)
    bad.write_text('{"models": []}', encoding="utf-8")
    with pytest.raises(PriceTableError, match="non-empty 'models'"):
        load_prices(bad)
    bad.write_text('{"models": [3]}', encoding="utf-8")
    with pytest.raises(PriceTableError, match="must be an object"):
        load_prices(bad)
    twice = json.loads(_table(tmp_path).read_text(encoding="utf-8"))
    twice["models"] *= 2
    bad.write_text(json.dumps(twice), encoding="utf-8")
    with pytest.raises(PriceTableError, match="in the table twice"):
        load_prices(bad)


def test_pick_keeps_the_asked_order_once_each_and_names_an_unknown_model() -> None:
    table = load_prices()

    picked = pick(table, ["gpt-6-luna", "claude-haiku-5-5", "gpt-6-luna"])

    assert [e.name for e in picked] == ["gpt-6-luna", "claude-haiku-5-5"]
    with pytest.raises(PriceTableError, match="unknown model 'gpt-9'"):
        pick(table, ["gpt-9"])


def test_effort_is_the_tables_lowest_unless_overridden_with_a_listed_level() -> None:
    table = load_prices()

    assert effort_for(table["claude-haiku-5-5"], None) == "low"
    assert effort_for(table["claude-haiku-5-5"], "high") == "high"
    assert effort_for(table["gemma-4-26b-cloudflare"], None) is None
    with pytest.raises(PriceTableError, match="effort must be one of"):
        effort_for(table["claude-haiku-5-5"], "minimal")
    with pytest.raises(PriceTableError, match="lists no effort level"):
        effort_for(table["gemma-4-26b-cloudflare"], "low")


# --- the schema ------------------------------------------------------------------


def test_the_fact_schema_is_read_from_the_facts_folder_and_is_supported() -> None:
    assert FACTS_SCHEMA_PATH.parts[-3:] == ("app", "facts", "dish_facts.schema.json")
    assert len(GROUPS) == 14
    assert enum_of(SCHEMA, "carb_load") == ("trace", "moderate", "high", "unknown")
    assert enum_of(SCHEMA, "dairy_kind") == (
        "none",
        "clarified",
        "butter",
        "low_lactose",
        "other",
    )
    assert enum_of(SCHEMA, "sugar_kind") == ("none", "syrup", "other")
    assert enum_of(SCHEMA, "groups", "dairy") == (
        "none",
        "core",
        "removable",
        "possible",
    )
    assert len(enum_of(SCHEMA, "carb_facts")) == 12
    assert len(enum_of(SCHEMA, "carb_flags")) == 5


def test_a_valid_record_has_no_errors() -> None:
    record = facts(dairy="core", evidence={"dairy": "גבינה"}, protein_level="high")

    assert validate(record, SCHEMA) == []


@pytest.mark.parametrize(
    ("record", "error"),
    [
        ("text", "facts: must be an object"),
        (None, "facts: must be an object"),
        (facts(item_type="snack"), "facts.item_type: is not an allowed value"),
        (facts(dairy="CORE"), "facts.groups.dairy: is not an allowed value"),
        (facts(dairy=True), "facts.groups.dairy: is not an allowed value"),
        (facts(dairy=["core"]), "facts.groups.dairy: is not an allowed value"),
        (facts(protein_level=None), "facts.protein_level: is not an allowed value"),
        (facts(carb_load="some"), "facts.carb_load: is not an allowed value"),
        (facts(dairy_kind="ghee"), "facts.dairy_kind: is not an allowed value"),
        (facts(sugar_kind="honey"), "facts.sugar_kind: is not an allowed value"),
        (
            facts(option_exists=["dairy", "dairy"]),
            "facts.option_exists: holds a value twice",
        ),
        (facts(carb_facts="keto_core"), "facts.carb_facts: must be an array"),
        (facts(carb_facts=["sweet"]), "facts.carb_facts[0]: is not an allowed value"),
        (
            facts(carb_flags=["gray_keto", "gray_keto"]),
            "facts.carb_flags: holds a value twice",
        ),
        (
            facts(evidence={"dairy": "x" * 61}),
            "facts.evidence.dairy: is longer than 60 characters",
        ),
        (facts(evidence={"dairy": 5}), "facts.evidence.dairy: must be a string"),
        (facts(evidence=[]), "facts.evidence: must be an object"),
        (facts(calories=500), "facts: has a key that is not allowed"),
    ],
)
def test_each_broken_rule_is_named_by_path_without_the_value(
    record: Any, error: str
) -> None:
    assert validate(record, SCHEMA) == [error]


def test_a_missing_key_and_a_missing_group_are_each_reported() -> None:
    record = facts()
    del record["protein_level"]
    del record["groups"]["egg"]
    record["groups"]["pork"] = "core"

    assert sorted(validate(record, SCHEMA)) == [
        "facts.groups.egg: is required",
        "facts.groups: has a key that is not allowed",
        "facts.protein_level: is required",
    ]


@pytest.mark.parametrize(
    ("schema", "words"),
    [
        ({"type": "object", "minProperties": 1}, "unsupported keyword 'minProperties'"),
        ({"type": "integer"}, "unsupported type 'integer'"),
        ({"additionalProperties": True}, "must be false or a schema"),
        ({"$ref": "#/$defs/none"}, "cannot follow the reference"),
        ({"$ref": "https://example.invalid/s"}, "cannot follow the reference"),
        ({"properties": {"a": {"pattern": "x"}}}, "#/properties.a: unsupported"),
        ({"items": 3}, "a schema must be an object"),
    ],
)
def test_a_schema_the_validator_cannot_check_is_refused_loudly(
    schema: dict[str, Any], words: str
) -> None:
    with pytest.raises(UnsupportedSchema, match=words):
        check_supported(schema)


def test_a_schema_file_that_is_missing_or_not_json_is_refused(tmp_path: Path) -> None:
    with pytest.raises(UnsupportedSchema, match="cannot read"):
        load_schema(tmp_path / "none.json")
    bad = tmp_path / "bad.json"
    bad.write_text("[", encoding="utf-8")
    with pytest.raises(UnsupportedSchema, match="not JSON"):
        load_schema(bad)


def _keys(node: Any) -> set[str]:
    if isinstance(node, dict):
        return set(node) | {k for v in node.values() for k in _keys(v)}
    if isinstance(node, list):
        return {k for v in node for k in _keys(v)}
    return set()


def test_the_wire_schema_uses_only_what_every_provider_accepts() -> None:
    wire = wire_schema(SCHEMA)
    record = wire["properties"]["dishes"]["items"]["properties"]["facts"]

    assert wire["type"] == "object"
    assert wire["required"] == ["dishes"]
    named = {*GROUPS, *record["properties"], "dishes", "id", "facts", "unsure"}
    assert _keys(wire) - named == {
        "type",
        "properties",
        "required",
        "additionalProperties",
        "items",
        "enum",
    }
    assert record["properties"]["groups"]["properties"]["dairy"] == {
        "enum": ["none", "core", "removable", "possible"],
        "type": "string",
    }
    assert record["properties"]["evidence"] == {
        "type": "object",
        "properties": {group: {"type": "string"} for group in GROUPS},
        "additionalProperties": False,
    }
    assert "evidence" not in record["required"]


def test_the_wire_schema_lets_a_reader_say_what_it_doubts() -> None:
    entry = wire_schema(SCHEMA)["properties"]["dishes"]["items"]

    assert entry["properties"]["unsure"]["items"]["enum"] == list(DOUBTS)
    assert entry["required"] == ["id", "facts"], "a reply without it still counts"
    strict = wire_schema(SCHEMA, strict=True)["properties"]["dishes"]["items"]
    assert strict["required"] == list(strict["properties"])


def test_the_strict_wire_schema_requires_every_listed_key() -> None:
    wire = wire_schema(SCHEMA, strict=True)
    record = wire["properties"]["dishes"]["items"]["properties"]["facts"]

    assert record["required"] == list(record["properties"])
    assert record["properties"]["evidence"]["required"] == list(GROUPS)
    assert validate(facts(evidence=dict.fromkeys(GROUPS, "")), SCHEMA) == [], (
        "what strict mode makes a model write is valid under the fact schema"
    )


def test_a_schema_with_listed_and_free_keys_cannot_be_sent() -> None:
    schema = {
        "type": "object",
        "properties": {
            "groups": {"type": "object", "properties": {"dairy": {"type": "string"}}},
            "notes": {
                "type": "object",
                "properties": {"a": {"type": "string"}},
                "additionalProperties": {"type": "string"},
            },
        },
    }

    with pytest.raises(UnsupportedSchema, match="both listed and free keys"):
        wire_schema(schema)
    with pytest.raises(UnsupportedSchema, match="no groups.properties"):
        wire_schema({"type": "object"})
    with pytest.raises(UnsupportedSchema, match="no values at item_type"):
        enum_of(schema, "item_type")


# --- the dishes, the truth and the plan ------------------------------------------


def test_dishes_are_read_in_order_with_their_menu(tmp_path: Path) -> None:
    path = write_jsonl(
        tmp_path / "dishes.jsonl",
        [dish_row("a", "m1"), dish_row("b", "m1", "פסטה"), dish_row("c", "m2")],
    )

    dishes = read_dishes(path)

    assert [(d.id, d.menu_id, d.dish.name) for d in dishes] == [
        ("a", "m1", "Steak"),
        ("b", "m1", "פסטה"),
        ("c", "m2", "Steak"),
    ]


@pytest.mark.parametrize(
    ("lines", "words"),
    [
        ("", "holds no rows"),
        ("not json\n", "line 1: is not JSON"),
        ("[1]\n", "line 1: must be an object"),
        (json.dumps({"menu_id": "m"}) + "\n", "line 1: 'id' must be"),
        (json.dumps({"id": "a"}) + "\n", "line 1: 'menu_id' must be"),
        (
            json.dumps(dish_row("a", "m")) + "\n\n" + json.dumps(dish_row("a", "m")),
            "line 3: its 'id' is in the file twice",
        ),
        (
            json.dumps({**dish_row("a", "m"), "name": " "}),
            "line 1: name: must hold a non-whitespace character",
        ),
        (
            json.dumps({**dish_row("a", "m"), "price": 5}),
            "line 1: .*has a key that is not allowed",
        ),
    ],
)
def test_a_broken_dishes_file_is_refused_by_line_without_dish_text(
    tmp_path: Path, lines: str, words: str
) -> None:
    path = tmp_path / "dishes.jsonl"
    path.write_text(lines, encoding="utf-8")

    with pytest.raises(InputError, match=words):
        read_dishes(path)


def test_a_file_that_cannot_be_read_is_refused(tmp_path: Path) -> None:
    with pytest.raises(InputError, match="cannot read"):
        read_dishes(tmp_path / "none.jsonl")


def test_truth_is_read_by_id_and_an_invalid_or_repeated_record_is_refused(
    tmp_path: Path,
) -> None:
    good = write_jsonl(
        tmp_path / "truth.jsonl", [{"id": "a", "facts": facts(dairy="core")}]
    )
    assert read_truth(good, SCHEMA) == {"a": facts(dairy="core")}

    bad = write_jsonl(
        tmp_path / "bad.jsonl", [{"id": "a", "facts": facts(dairy="lots")}]
    )
    with pytest.raises(InputError, match="line 1: facts.groups.dairy: is not an"):
        read_truth(bad, SCHEMA)
    twice = write_jsonl(tmp_path / "twice.jsonl", [{"id": "a", "facts": facts()}] * 2)
    with pytest.raises(InputError, match="line 2: its 'id' is in the file twice"):
        read_truth(twice, SCHEMA)


def test_one_request_per_menu_and_a_long_menu_is_split_at_the_cap(
    tmp_path: Path,
) -> None:
    rows = [dish_row(f"a{n}", "m1") for n in range(5)]
    rows.insert(2, dish_row("b0", "m2"))
    dishes = read_dishes(write_jsonl(tmp_path / "dishes.jsonl", rows))

    plan = plan_requests(dishes, 2)

    assert [(r.menu_id, r.part, r.parts, [d.id for d in r.dishes]) for r in plan] == [
        ("m1", 1, 3, ["a0", "a1"]),
        ("m1", 2, 3, ["a2", "a3"]),
        ("m1", 3, 3, ["a4"]),
        ("m2", 1, 1, ["b0"]),
    ]
    assert plan[0].local_ids() == {"d1": "a0", "d2": "a1"}
    assert len(plan_requests(dishes, 60)) == 2
    with pytest.raises(InputError, match="1 or more"):
        plan_requests(dishes, 0)


# --- the prompt ------------------------------------------------------------------


def test_the_prompt_explains_every_name_the_schema_allows() -> None:
    prompt = system_prompt()

    missing = [
        f"{kind}: {value}"
        for kind, values in known_values(SCHEMA).items()
        for value in values
        if f"`{value}`" not in prompt
    ]
    assert missing == []


def test_the_prompt_names_every_doubt_a_reader_may_have() -> None:
    values = system_prompt().rsplit("## Unsure", 1)[1].split("\n\n")[1]

    for doubt in DOUBTS:
        assert f"`{doubt}`" in values


def test_the_prompts_note_to_the_owner_is_not_sent() -> None:
    raw = PROMPT_PATH.read_text(encoding="utf-8")
    prompt = system_prompt()

    assert raw.lstrip().startswith("<!--")
    assert "<!--" not in prompt
    assert "This comment is not sent" not in prompt
    assert prompt.startswith("You read restaurant menu dishes")
    assert "ONLY one JSON object" in prompt


def test_a_prompt_with_no_note_is_sent_whole(tmp_path: Path) -> None:
    path = tmp_path / "prompt.md"
    path.write_text("Answer JSON.\n", encoding="utf-8")

    assert system_prompt(path) == "Answer JSON.\n"


def test_the_prompts_own_example_answer_is_valid_under_the_schema() -> None:
    prompt = system_prompt()
    answer = prompt.rsplit("Answer:", 1)[1].split("```")[1]

    entries = json.loads(answer)["dishes"]

    assert [entry["id"] for entry in entries] == ["d1", "d2"]
    for entry in entries:
        assert entry["unsure"] == []
        assert validate(entry["facts"], SCHEMA) == [], entry["id"]
        assert record_rules(entry["facts"]) == [], entry["id"]
    example = prompt.rsplit("Input:", 1)[1].split("```")[1]
    for entry in entries:
        for words in entry["facts"].get("evidence", {}).values():
            assert words in example, "evidence is copied from the dish"


def test_a_menus_dishes_go_under_short_ids_as_ketons_four_lines(
    tmp_path: Path,
) -> None:
    rows = [dish_row("wolt-771", "venue-9"), dish_row("wolt-772", "venue-9", "סלט")]
    request = plan_requests(
        read_dishes(write_jsonl(tmp_path / "dishes.jsonl", rows)), 60
    )[0]

    message = user_message(request.numbered())

    assert message.startswith("2 dishes of one menu follow.\n\n[d1]\nקטגוריה: Mains\n")
    assert "[d2]\nקטגוריה: Mains\nמנה: סלט\nתיאור: \nאפשרויות: " in message
    assert "wolt-77" not in message and "venue-9" not in message
