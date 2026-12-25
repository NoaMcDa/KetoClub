"""The request that asks a model to copy a photograph, its price before it is
sent, and what is read from the reply (D107)."""

import base64
import hashlib
import json
from dataclasses import replace
from typing import Any

import pytest

from app.facts_model.photos import (
    MAX_DISHES,
    PHOTO_PROMPT_PATH,
    image_tokens,
    images_body,
    photo_prompt,
    photos_ceiling_usd,
    read_photo_copy,
)
from app.facts_model.prices import PriceTableError, load_prices, photo_reader
from tests.fact_bakeoff_support import entry

MODEL = "gemini-3.1-flash-lite"
CLOUD = "gemini-3.1-flash-lite-cloud"


def row(name: str = "שניצל עוף", **changes: Any) -> dict[str, Any]:
    return {
        "page": 1,
        "category": "עיקריות",
        "name": name,
        "description": "פירה ולימון",
        "options": [],
        "price": "62",
        "unclear": False,
        **changes,
    }


def reply(*rows: Any, **changes: Any) -> str:
    return json.dumps({"dishes": list(rows), "missed": 0, **changes})


# --- the request -------------------------------------------------------------------


def test_the_instructions_are_the_measured_ones() -> None:
    """A changed word needs a new measurement (#836): then change the sum, and
    say in D107 what was measured."""
    digest = hashlib.sha256(PHOTO_PROMPT_PATH.read_bytes()).hexdigest()
    assert digest == "c0bc35ff166e73e84ab88335fcc12158e76d7625e0e73a6ae09008e543d7b8b3"
    assert photo_prompt().encode() == PHOTO_PROMPT_PATH.read_bytes()


def test_the_picture_comes_before_the_words() -> None:
    body = images_body(entry(MODEL), "system", [("image/png", b"dots")], 8000)
    dots = base64.b64encode(b"dots").decode()
    assert body == {
        "systemInstruction": {"parts": [{"text": "system"}]},
        "contents": [
            {
                "role": "user",
                "parts": [
                    {"inlineData": {"mimeType": "image/png", "data": dots}},
                    {"text": "Copy the dishes from these 1 photographs."},
                ],
            }
        ],
        "generationConfig": {
            "maxOutputTokens": 8000,
            "responseMimeType": "application/json",
            "thinkingConfig": {"thinkingLevel": "minimal"},
        },
    }


def test_the_servers_own_project_gets_the_same_request() -> None:
    images = [("image/png", b"dots")]
    own = images_body(entry(CLOUD), "system", images, 8000)
    keyed = images_body(entry(MODEL), "system", images, 8000)
    assert own["generationConfig"].pop("thinkingConfig")["thinkingLevel"] == "MINIMAL"
    assert keyed["generationConfig"].pop("thinkingConfig")
    assert own == keyed


def test_the_owners_choice_reads_photographs() -> None:
    """Another model needs a new comparison and a new choice (#923, D107)."""
    reader = photo_reader(load_prices())
    assert (reader.name, reader.company, reader.key_env) == (CLOUD, "Google", None)


@pytest.mark.parametrize("marked", [0, 2])
def test_a_table_that_marks_none_or_two_is_refused(marked: int) -> None:
    table = {
        name: replace(load_prices()[name], reads_photos=index < marked)
        for index, name in enumerate((MODEL, CLOUD))
    }
    with pytest.raises(PriceTableError, match=f"and {marked} do"):
        photo_reader(table)


# --- the price ----------------------------------------------------------------------


@pytest.mark.parametrize(
    ("size", "tokens"),
    [((1000, 1000), 1296), ((1280, 960), 1610), ((28, 28), 1), ((29, 28), 2)],
)
def test_a_picture_costs_by_its_size(size: tuple[int, int], tokens: int) -> None:
    assert image_tokens(*size) == tokens


def test_the_most_a_photograph_costs_is_a_cent_and_a_half() -> None:
    most = photos_ceiling_usd(entry(MODEL), photo_prompt(), 1, 8000)
    # 8,000 tokens out at $1.50 a million, 4,784 for the picture and one for
    # each byte of the rest at $0.25.
    empty = images_body(entry(MODEL), photo_prompt(), [("image/jpeg", b"")], 8000)
    rest = len(json.dumps(empty, ensure_ascii=False).encode())
    assert most == pytest.approx((8000 * 1.5 + (4784 + rest) * 0.25) / 1e6)
    assert 0.0130 < most < 0.0145


# --- the reply ----------------------------------------------------------------------


def test_a_good_reply_is_copied_without_its_prices() -> None:
    copy = read_photo_copy(reply(row(options=["פירה", "אורז"]), row("קבב טלה")))
    assert copy is not None and copy.complete
    assert [dish.name for dish in copy.dishes] == ["שניצל עוף", "קבב טלה"]
    assert copy.dishes[0].options == ("פירה", "אורז")
    assert "62" not in repr(copy)


def test_a_fenced_reply_is_read() -> None:
    assert read_photo_copy(f"```json\n{reply(row())}\n```") is not None


@pytest.mark.parametrize(
    "text",
    [
        None,
        "",
        "I cannot read this picture.",
        "[]",
        "{}",
        '{"dishes": "none", "missed": 0}',
        reply(),
        reply(row())[:-20],
        "Here it is: " + reply(row()),
        reply(*[row()] * (MAX_DISHES + 1)),
    ],
)
def test_what_is_not_the_asked_json_is_no_copy(text: str | None) -> None:
    assert read_photo_copy(text) is None


@pytest.mark.parametrize(
    "bad",
    [
        row(page=2),
        row(page=0),
        row(page=True),
        row(page="1"),
        row(page=None),
        row(name=""),
        row(name=None),
        row(name=7),
        row(name="א" * 201),
        row(description=["א"]),
        row(description="א" * 1001),
        row(options="פירה"),
        row(options=[1]),
        "שניצל",
        None,
    ],
)
def test_a_bad_entry_is_thrown_away_and_the_copy_says_so(bad: Any) -> None:
    copy = read_photo_copy(reply(row("א"), row("ב"), row("ג"), bad))
    assert copy is not None
    assert [dish.name for dish in copy.dishes] == ["א", "ב", "ג"]
    assert not copy.complete


def test_a_reply_that_is_mostly_bad_is_not_used() -> None:
    """An open booklet copied as two pages would lose half its dishes."""
    assert read_photo_copy(reply(row(), row(page=2))) is None


@pytest.mark.parametrize(
    "text",
    [
        reply(row(), missed=2),
        reply(row(), missed=None),
        reply(row(), missed="0"),
    ],
)
def test_what_the_model_doubts_makes_the_copy_incomplete(text: str) -> None:
    copy = read_photo_copy(text)
    assert copy is not None
    assert len(copy.dishes) == 1
    assert not copy.complete


def test_a_copied_text_is_one_clean_line() -> None:
    copy = read_photo_copy(reply(row("שניצל\n\u200fעוף \ud800", category=None)))
    assert copy is not None
    assert copy.dishes[0].name == "שניצל עוף"
    assert copy.dishes[0].category == ""
