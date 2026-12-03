"""Helpers shared by the D25 analysis route tests (#333).

Every upstream here is a respx route; nothing leaves the sandbox. Wolt's and
10bis's hosts are the default ``*_BASE_URL`` settings. No language model is
called anywhere (#557): a test that wants to show it routes Google's host
and asserts the route was never called.
"""

import json
from collections.abc import Iterator
from contextlib import contextmanager
from pathlib import Path
from typing import Any

from fastapi.testclient import TestClient
from sqlalchemy import Engine, inspect, text

from app.config import Settings
from app.main import create_app

INSTALL_ID = "fedcba9876543210fedcba9876543210"
HEADERS = {"X-KetoClub-Install-Id": INSTALL_ID}

_GOLDEN = Path(__file__).parent / "fixtures" / "golden"


def golden(name: str) -> Any:
    """One golden fixture file, parsed."""
    return json.loads((_GOLDEN / name).read_text(encoding="utf-8"))


def steak_and_salad_menu() -> dict[str, Any]:
    """A two-dish Wolt menu as Dart's ``Menu.toJson`` writes it: a grilled
    steak and a Greek salad, no descriptions, no options. A fresh copy on
    every call, so a test may edit it."""
    return {
        "categories": [
            {
                "dishes": [
                    _plain_dish("dish-steak", "Grilled Steak"),
                    _plain_dish("dish-salad", "Greek Salad"),
                ],
                "id": "cat-1",
                "name": "Mains",
            }
        ],
        "currency": "ILS",
        "fetchedAt": "2026-01-01T00:00:00.000Z",
        "venueName": None,
        "venueRef": {"platformId": "steak-and-salad", "source": "wolt"},
    }


def _plain_dish(dish_id: str, name: str) -> dict[str, Any]:
    return {
        "description": "",
        "id": dish_id,
        "imageUrl": None,
        "name": name,
        "options": [],
        "page": None,
        "price": 10.0,
    }


def golden_entry(name: str, entry: str) -> dict[str, Any]:
    """The entry named ``entry`` of a list-shaped golden file."""
    found: dict[str, Any] = next(e for e in golden(name) if e["name"] == entry)
    return found


GOOGLE_HOST = "generativelanguage.googleapis.com"
"""Gemini's old host: a test routes every request to it and asserts none was
made (#527, #557)."""


def keton_settings(bundle: Path, **overrides: object) -> Settings:
    """:func:`settings` with Keton switched on over the stand-in bundle at
    ``bundle`` (``tests/keton_bundle.py``)."""
    fields: dict[str, object] = {
        "CLASSIFIER_ENGINE": "keton",
        "MODEL_BUNDLE_PATH": str(bundle),
    }
    fields.update(overrides)
    return settings(**fields)


def settings(**overrides: object) -> Settings:
    """Settings over an in-memory database with a roomy Keton bucket, unless
    overridden."""
    fields: dict[str, object] = {
        "DATABASE_URL": "sqlite:///:memory:",
        "KETON_RATE_LIMIT_PER_MINUTE": 100,
        "KETON_RATE_LIMIT_PER_DAY": 1000,
        # No Tesseract unless a test asks (#506): a developer's .env must not
        # decide whether a photograph can be read.
        "TESSERACT_CMD": "",
    }
    fields.update(overrides)
    return Settings(**fields)  # type: ignore[arg-type]


@contextmanager
def client(app_settings: Settings) -> Iterator[TestClient]:
    """A ``TestClient`` over an app built with ``app_settings``."""
    with TestClient(create_app(settings=app_settings)) as test_client:
        yield test_client


def database_text(engine: Engine) -> str:
    """Every row of every table, as text: for "the install id is nowhere"."""
    dumped: list[str] = []
    with engine.connect() as connection:
        for table in inspect(engine).get_table_names():
            for row in connection.execute(text(f'SELECT * FROM "{table}"')):
                dumped.append(repr(tuple(row)))
    return "\n".join(dumped)
