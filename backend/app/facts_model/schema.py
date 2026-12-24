"""The fact record's JSON Schema: read at run time, used two ways.

``app/facts/dish_facts.schema.json`` belongs to the fact rules (D64); this
module only reads it, and reads it at run time, so a change to the schema
reaches the bake-off and the server without a change here.

**Validating.** :func:`validate` checks one answer against the schema and
returns the rules it breaks. The backend has no JSON Schema library among
its dependencies, so this is a small validator for exactly the keywords
that schema uses: ``type`` (object, array, string), ``enum``, ``required``,
``properties``, ``additionalProperties`` (``false`` or a schema), ``items``,
``uniqueItems``, ``maxLength`` and ``$ref`` into ``$defs``. A schema that
uses any other keyword is refused by :func:`load_schema`, loudly, so a rule
this validator cannot check is never passed by silence. An error line is a
path and a rule; it never holds the value that broke it.

**Sending.** A provider's schema-constrained output accepts less than JSON
Schema does: no ``$ref`` everywhere, no ``maxLength`` or ``uniqueItems``,
no object with free keys (Anthropic's rules:
https://platform.claude.com/docs/en/build-with-claude/structured-outputs/schema-rules
and Google's:
https://ai.google.dev/gemini-api/docs/generate-content/structured-output,
both read 2026-12-22). :func:`wire_schema` writes the reply's schema in that
smaller language: references inlined, annotations and unenforced keywords
dropped, and ``evidence`` (free keys in the fact schema) closed to the
group names. What the wire schema cannot say, :func:`validate` still
checks on the answer.
"""

import json
from collections.abc import Iterator
from pathlib import Path
from typing import Any, Final

from app.facts.doubts import DOUBTS

FACTS_SCHEMA_PATH: Final = (
    Path(__file__).resolve().parents[1] / "facts" / "dish_facts.schema.json"
)
"""The fact record's schema, owned by ``app/facts/``."""

FACTS_SCHEMA_VERSION: Final = 3
"""The version of the fact record the file above describes: the reply's
``schemaVersion`` and part of the facts cache's key. A test holds it to the
version the file names."""

_ANNOTATIONS: Final = frozenset({"$schema", "$id", "title", "description"})
_KEYWORDS: Final = frozenset(
    {
        "type",
        "enum",
        "required",
        "properties",
        "additionalProperties",
        "items",
        "uniqueItems",
        "maxLength",
        "$ref",
        "$defs",
    }
)
_TYPES: Final = {"object": dict, "array": list, "string": str}
_REF_PREFIX: Final = "#/$defs/"

Schema = dict[str, Any]


class UnsupportedSchema(ValueError):
    """The schema uses something this module cannot check or send."""


def _resolve(node: Schema, root: Schema) -> Schema:
    """``node``, or the definition it refers to."""
    ref = node.get("$ref")
    if ref is None:
        return node
    name = ref[len(_REF_PREFIX) :] if isinstance(ref, str) else ""
    target = root.get("$defs", {}).get(name)
    if not str(ref).startswith(_REF_PREFIX) or not isinstance(target, dict):
        raise UnsupportedSchema(f"cannot follow the reference {ref!r}")
    return target


def _children(node: Schema) -> Iterator[tuple[str, Schema]]:
    """Every schema directly inside ``node``, with its place."""
    for key in ("properties", "$defs"):
        for name, child in node.get(key, {}).items():
            yield f"{key}.{name}", child
    if "items" in node:
        yield "items", node["items"]
    if isinstance(node.get("additionalProperties"), dict):
        yield "additionalProperties", node["additionalProperties"]


def check_supported(schema: Schema, root: Schema | None = None, at: str = "#") -> None:
    """Raises :class:`UnsupportedSchema` when ``schema`` uses a keyword, a
    type or a reference :func:`validate` does not check."""
    root = schema if root is None else root
    if not isinstance(schema, dict):
        raise UnsupportedSchema(f"{at}: a schema must be an object")
    unknown = sorted(set(schema) - _KEYWORDS - _ANNOTATIONS)
    if unknown:
        raise UnsupportedSchema(f"{at}: unsupported keyword {unknown[0]!r}")
    if "type" in schema and schema["type"] not in _TYPES:
        raise UnsupportedSchema(f"{at}: unsupported type {schema['type']!r}")
    extra = schema.get("additionalProperties")
    if extra is not None and extra is not False and not isinstance(extra, dict):
        raise UnsupportedSchema(f"{at}: additionalProperties must be false or a schema")
    _resolve(schema, root)
    for place, child in _children(schema):
        check_supported(child, root, f"{at}/{place}")


def load_schema(path: Path = FACTS_SCHEMA_PATH) -> Schema:
    """The fact schema at ``path``, checked by :func:`check_supported`."""
    try:
        schema = json.loads(path.read_text(encoding="utf-8"))
    except OSError as error:
        raise UnsupportedSchema(f"cannot read the fact schema: {path}") from error
    except ValueError as error:
        raise UnsupportedSchema(f"the fact schema is not JSON: {path}") from error
    check_supported(schema)
    return schema  # type: ignore[no-any-return]


def _errors(value: object, node: Schema, root: Schema, path: str) -> Iterator[str]:
    node = _resolve(node, root)
    kind = node.get("type")
    if kind is not None and not isinstance(value, _TYPES[kind]):
        article = "an" if kind[0] in "aeiou" else "a"
        yield f"{path}: must be {article} {kind}"
        return
    if "enum" in node and not any(
        type(value) is type(allowed) and value == allowed for allowed in node["enum"]
    ):
        yield f"{path}: is not an allowed value"
        return
    if isinstance(value, str) and len(value) > node.get("maxLength", len(value)):
        yield f"{path}: is longer than {node['maxLength']} characters"
    if isinstance(value, dict):
        yield from _object_errors(value, node, root, path)
    if isinstance(value, list):
        if "items" in node:
            for index, item in enumerate(value):
                yield from _errors(item, node["items"], root, f"{path}[{index}]")
        if node.get("uniqueItems") and any(
            item in value[:index] for index, item in enumerate(value)
        ):
            yield f"{path}: holds a value twice"


def _object_errors(
    value: dict[Any, Any], node: Schema, root: Schema, path: str
) -> Iterator[str]:
    properties: Schema = node.get("properties", {})
    for key in node.get("required", []):
        if key not in value:
            yield f"{path}.{key}: is required"
    extra = node.get("additionalProperties")
    unknown = False
    for key, item in value.items():
        if key in properties:
            yield from _errors(item, properties[key], root, f"{path}.{key}")
        elif isinstance(extra, dict):
            yield from _errors(item, extra, root, f"{path}.{key}"[:80])
        elif extra is False:
            unknown = True
    if unknown:
        yield f"{path}: has a key that is not allowed"


def validate(value: object, schema: Schema) -> list[str]:
    """The rules of ``schema`` that ``value`` breaks, one line each, as
    ``path: rule``; empty when it is valid. Never raises on any value."""
    return list(_errors(value, schema, schema, "facts"))


def group_names(schema: Schema) -> tuple[str, ...]:
    """The ingredient groups of the fact schema, in its order."""
    groups = schema.get("properties", {}).get("groups", {}).get("properties")
    if not isinstance(groups, dict) or not groups:
        raise UnsupportedSchema("the fact schema has no groups.properties")
    return tuple(groups)


def enum_of(schema: Schema, *path: str) -> tuple[str, ...]:
    """The allowed values at ``path`` (property names from the root; an
    array's values are its items'), following a reference."""
    node: Schema = schema
    for name in path:
        node = _resolve(node.get("properties", {}).get(name, {}), schema)
    node = _resolve(node.get("items", node), schema)
    values = node.get("enum")
    if not isinstance(values, list) or not values:
        raise UnsupportedSchema(f"the fact schema has no values at {'.'.join(path)}")
    return tuple(str(value) for value in values)


def _wire(node: Schema, root: Schema, keys: tuple[str, ...], strict: bool) -> Schema:
    node = _resolve(node, root)
    out: Schema = {}
    for key, value in node.items():
        if key in _ANNOTATIONS or key in ("$defs", "$ref", "maxLength", "uniqueItems"):
            continue
        if key == "properties":
            out[key] = {
                name: _wire(child, root, keys, strict) for name, child in value.items()
            }
        elif key == "items":
            out[key] = _wire(value, root, keys, strict)
        elif key == "additionalProperties" and isinstance(value, dict):
            if "properties" in node:
                raise UnsupportedSchema("an object with both listed and free keys")
            out["properties"] = {
                name: _wire(value, root, keys, strict) for name in keys
            }
            out[key] = False
        else:
            out[key] = value
    if (
        "enum" in out
        and "type" not in out
        and all(isinstance(v, str) for v in out["enum"])
    ):
        out["type"] = "string"
    if strict and "properties" in out:
        out["required"] = list(out["properties"])
    return out


def wire_schema(schema: Schema, *, strict: bool = False) -> Schema:
    """The schema of a whole reply, in the language a provider's structured
    output accepts: ``{"dishes": [{"id": ..., "facts": ..., "unsure": [...]}]}``.

    The root is an object because OpenAI's and Anthropic's modes need one.
    ``strict`` also makes every listed key required, which OpenAI's strict
    mode demands (its examples at
    https://developers.openai.com/api/docs/guides/structured-outputs, read
    2026-12-22, list every property under ``required``): ``evidence`` then
    carries every group, an empty string for a group that is not in
    the dish. An empty string is a valid evidence value in the fact schema,
    so nothing is rewritten after the model answers.

    ``unsure`` (D90) is beside the facts and not in the fact schema: it is about
    the reading and not about the dish.
    """
    facts = _wire(schema, schema, group_names(schema), strict)
    unsure = {"type": "array", "items": {"type": "string", "enum": list(DOUBTS)}}
    dish = {
        "type": "object",
        "additionalProperties": False,
        "required": ["id", "facts", *(["unsure"] if strict else [])],
        "properties": {"id": {"type": "string"}, "facts": facts, "unsure": unsure},
    }
    return {
        "type": "object",
        "additionalProperties": False,
        "required": ["dishes"],
        "properties": {"dishes": {"type": "array", "items": dish}},
    }
