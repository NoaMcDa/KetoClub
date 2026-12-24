"""The request that asks a model to copy a photograph, its price before it is
sent, and what is read from the reply (D107)."""

import base64
import hashlib
import json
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
from app.facts_model.prices import load_prices
from tests.fact_bakeoff_support import entry

MODEL = "claude-haiku-5-5"
CLOUD = "claude-haiku-5-5-cloud"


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
    assert body == {
        "model": "claude-haiku-5-5",
        "max_tokens": 8000,
        "system": "system",
        "messages": [
            {
                "role": "user",
                "content": [
                    {
                        "type": "image",
                        "source": {
                            "type": "base64",
                            "media_type": "image/png",
                            "data": base64.b64encode(b"dots").decode(),
                        },
                    },
                    {
                        "type": "text",
                        "text": "Copy the dishes from these 1 photographs.",
                    },
                ],
            }
        ],
        "output_config": {"effort": "low"},
    }


def test_the_servers_own_project_gets_the_same_request() -> None:
    images = [("image/png", b"dots")]
    own = images_body(entry(CLOUD), "system", images, 8000)
    keyed = images_body(entry(MODEL), "system", images, 8000)
    assert own.pop("anthropic_version") == "2026-10-21"
    assert keyed.pop("model") == "claude-haiku-5-5"
    assert own == keyed


def test_only_the_measured_model_may_read_photographs() -> None:
    assert [e.name for e in load_prices().values() if e.reads_photos] == [MODEL, CLOUD]


# --- the price ----------------------------------------------------------------------


@pytest.mark.parametrize(
    ("size", "tokens"),
    [((1000, 1000), 1296), ((1280, 960), 1610), ((28, 28), 1), ((29, 28), 2)],
)
def test_a_picture_costs_by_its_size(size: tuple[int, int], tokens: int) -> None:
    assert image_tokens(*size) == tokens


def test_the_most_a_photograph_costs_is_half_a_cent() -> None:
    most = photos_ceiling_usd(entry(MODEL), photo_prompt(), 1, 8000)
    # 8,000 tokens out at $0.50 a million, 4,784 for the picture and one for
    # each byte of the rest at $0.10.
    empty = images_body(entry(MODEL), photo_prompt(), [("image/jpeg", b"")], 8000)
    rest = len(json.dumps(empty, ensure_ascii=False).encode())
    assert most == pytest.approx((8000 * 0.5 + (4784 + rest) * 0.1) / 1e6)
    assert 0.0045 < most < 0.0050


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
