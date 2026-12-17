"""The Keton dish input: its validator, schema file and registry (#544)."""

import json
from pathlib import Path
from typing import Any

import pytest
from pydantic_core import ErrorDetails

from app.model import dish_input
from app.model.dish_input import (
    ROOT_PATH,
    SCHEMA_PATH,
    InvalidDishInput,
    KetonDishInput,
    json_schema,
    schema_text,
    validate,
)
from app.model.sources import CONVERTERS, converter_for
from tests.test_keto_purity import _FORBIDDEN_ROOTS, _imported_modules

_FIXTURES = Path(__file__).resolve().parent / "fixtures" / "model" / "dish_input"


def _cases(name: str) -> list[dict[str, Any]]:
    cases: list[dict[str, Any]] = json.loads(
        (_FIXTURES / name).read_text(encoding="utf-8")
    )
    return cases


_VALID = _cases("valid.json")
_INVALID = _cases("invalid.json")


def _strings(value: object) -> list[str]:
    """Every string value (not key) inside ``value``."""
    if isinstance(value, str):
        return [value]
    if isinstance(value, dict):
        return [s for item in value.values() for s in _strings(item)]
    if isinstance(value, list):
        return [s for item in value for s in _strings(item)]
    return []


def _dish(**changes: object) -> dict[str, object]:
    dish: dict[str, object] = {
        "category": "Salads",
        "name": "Caesar salad",
        "description": "",
        "options": [],
    }
    dish.update(changes)
    return dish


@pytest.mark.parametrize("case", _VALID, ids=[c["name"] for c in _VALID])
def test_a_valid_dish_validates_and_round_trips(case: dict[str, Any]) -> None:
    result = validate(case["input"])

    assert isinstance(result, KetonDishInput)
    assert result.model_dump(mode="json") == case["input"]
    assert json.loads(result.model_dump_json()) == case["input"]


@pytest.mark.parametrize("case", _INVALID, ids=[c["name"] for c in _INVALID])
def test_an_invalid_dish_names_the_broken_path(case: dict[str, Any]) -> None:
    result = validate(case["input"])

    assert isinstance(result, InvalidDishInput)
    assert result.errors
    paths = [error.split(": ", 1)[0] for error in result.errors]
    assert case["error"] in paths, result.errors
    text = "\n".join(result.errors)
    for value in _strings(case["input"]):
        if value.strip():
            assert value not in text


def test_the_fixtures_hold_every_case_the_issue_lists() -> None:
    assert len(_VALID) == 11
    assert len(_INVALID) == 22
    names = [c["name"] for c in _VALID + _INVALID]
    assert len(names) == len(set(names))


def test_errors_spell_the_rule() -> None:
    result = validate(
        _dish(
            name=" ",
            options=[
                {
                    "label": "Extras",
                    "required": "yes",
                    "values": [
                        {"name": "Croutons", "paid": False},
                        {"name": "Chicken", "paid": 0},
                    ],
                },
                {"label": 3, "required": None, "values": "Croutons"},
            ],
        )
    )

    assert result == InvalidDishInput(
        errors=(
            "name: must hold a non-whitespace character",
            "options.0.required: must be true, false or null",
            "options.0.values.1.paid: must be true, false or null",
            "options.1.label: must be a string",
            "options.1.values: must be a list",
        )
    )


def test_a_missing_key_and_an_unknown_key_are_named_without_the_key() -> None:
    result = validate({"category": "Salads", "name": "x", "secret dish": ""})

    assert result == InvalidDishInput(
        errors=(
            "description: is required",
            "options: is required",
            "(dish): has a key that is not allowed",
        )
    )


@pytest.mark.parametrize(
    "dish",
    [
        _dish(name="\ud800"),
        _dish(category="Sal\udfffads"),
        _dish(description="\ud800"),
        _dish(options=[{"label": "\ud800", "required": None, "values": []}]),
        _dish(
            options=[
                {
                    "label": "Extras",
                    "required": None,
                    "values": [{"name": "\udc00", "paid": None}],
                }
            ]
        ),
    ],
)
def test_a_lone_surrogate_is_refused_anywhere(dish: dict[str, object]) -> None:
    result = validate(dish)

    assert isinstance(result, InvalidDishInput)
    assert all(e.endswith(": must not hold a lone surrogate") for e in result.errors)


@pytest.mark.parametrize(
    "raw", [None, [], [1, 2], 0, 3.5, True, "", "סלט קיסר", b"{}", object()]
)
def test_validate_never_raises_for_a_non_object(raw: object) -> None:
    result = validate(raw)

    assert result == InvalidDishInput(errors=(f"{ROOT_PATH}: must be an object",))


def test_an_unexpected_error_type_still_names_its_path() -> None:
    detail: ErrorDetails = {
        "type": "something_new",
        "loc": ("options", 0),
        "msg": "the dish text",
        "input": "the dish text",
    }

    assert dish_input._error_line(detail) == "options.0: is invalid (something_new)"


def test_the_committed_schema_file_is_the_model_schema() -> None:
    committed = SCHEMA_PATH.read_text(encoding="utf-8")

    assert committed == schema_text()
    assert json.loads(committed) == json_schema()
    assert json_schema() == KetonDishInput.model_json_schema()


def test_the_schema_requires_every_key_and_forbids_others() -> None:
    schema = json_schema()
    defs = schema["$defs"]

    for node, keys in (
        (schema, {"category", "name", "description", "options"}),
        (defs["KetonOptionGroup"], {"label", "required", "values"}),
        (defs["KetonOptionValue"], {"name", "paid"}),
    ):
        assert set(node["required"]) == keys
        assert node["additionalProperties"] is False
    for key in ("category", "name"):
        assert schema["properties"][key]["pattern"] == r"\S"


def test_write_schema_writes_the_schema_text(
    monkeypatch: pytest.MonkeyPatch, tmp_path: Path
) -> None:
    target = tmp_path / "schema.json"
    monkeypatch.setattr(dish_input, "SCHEMA_PATH", target)

    dish_input.write_schema()

    assert target.read_bytes() == schema_text().encode("utf-8")


def test_the_model_is_frozen() -> None:
    result = validate(_dish())
    assert isinstance(result, KetonDishInput)

    with pytest.raises(ValueError):
        result.name = "Other"  # type: ignore[misc]


def test_nothing_under_app_model_imports_a_framework_or_the_database() -> None:
    model = Path(dish_input.__file__).resolve().parent
    offenders = [
        f"{path.name}: {name}"
        for path in sorted(model.rglob("*.py"))
        for name in _imported_modules(path)
        if name.split(".")[0] in _FORBIDDEN_ROOTS
    ]

    assert {p.name for p in model.rglob("*.py")} >= {"dish_input.py"}
    assert offenders == []


def test_a_source_with_no_converter_gets_none() -> None:
    assert converter_for("tabit") is None
    assert converter_for("no such source") is None


def test_a_registered_converter_is_returned(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    def convert(menu: object) -> list[tuple[str, KetonDishInput]]:
        return []

    monkeypatch.setitem(CONVERTERS, "ontopo", convert)

    assert converter_for("ontopo") is convert


def test_every_source_with_a_converter_today() -> None:
    assert sorted(CONVERTERS) == ["scan", "tenbis", "website", "wolt"]
