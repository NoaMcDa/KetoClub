"""``GET /v1/map/config``: the map's tile source, switchable on the server
(D63)."""

from typing import Any

import pytest
from fastapi.testclient import TestClient
from pydantic import ValidationError

from app.config import (
    MAP_TILE_ATTRIBUTION_MAX_LENGTH,
    MAP_TILE_TEMPLATE_MAX_LENGTH,
    Settings,
    map_tile_template_problem,
)
from app.main import create_app

_TEMPLATE = "https://tiles.example.org/{z}/{x}/{y}.png"


def _client(**overrides: Any) -> TestClient:
    settings = Settings(DATABASE_URL="sqlite:///:memory:", **overrides)
    return TestClient(create_app(settings=settings))


def test_with_nothing_set_the_app_keeps_its_own() -> None:
    with _client() as client:
        response = client.get("/v1/map/config")

    assert response.status_code == 200
    assert response.json() == {"tile_url_template": None, "attribution": None}
    assert response.headers["Cache-Control"] == "public, max-age=3600"


def test_a_set_source_is_served_trimmed() -> None:
    with _client(
        MAP_TILE_URL_TEMPLATE=f" {_TEMPLATE} ",
        MAP_TILE_ATTRIBUTION=" © Example, © OpenStreetMap contributors ",
    ) as client:
        response = client.get("/v1/map/config")

    assert response.json() == {
        "tile_url_template": _TEMPLATE,
        "attribution": "© Example, © OpenStreetMap contributors",
    }


def test_it_needs_no_install_id_and_refuses_authorization() -> None:
    with _client() as client:
        refused = client.get("/v1/map/config", headers={"Authorization": "Bearer x"})

    assert refused.status_code == 400


def test_it_is_mounted_whatever_else_is_off() -> None:
    with _client(
        RESTAURANTS_ENABLED=False, MODERATION_ENABLED=False, MENU_STORE_ENABLED=False
    ) as client:
        assert client.get("/v1/map/config").status_code == 200


@pytest.mark.parametrize(
    ("template", "problem"),
    [
        ("http://tiles.example.org/{z}/{x}/{y}.png", "https"),
        ("https://tiles.example.org/{z}/{x}.png", "{y}"),
        ("https://tiles.example.org/{x}/{y}.png", "{z}"),
        ("https:///{z}/{x}/{y}.png", "host"),
        ("https://user@evil.example/{z}/{x}/{y}.png", "host"),
        ("https://tiles.example.org/{z}/{x}/{y} .png", "whitespace"),
        (
            "https://t.example/" + "a" * MAP_TILE_TEMPLATE_MAX_LENGTH + "{z}{x}{y}",
            "longer",
        ),
    ],
)
def test_an_unusable_template_stops_the_server(template: str, problem: str) -> None:
    assert problem in (map_tile_template_problem(template) or "")
    with pytest.raises(ValidationError, match="MAP_TILE_URL_TEMPLATE"):
        Settings(MAP_TILE_URL_TEMPLATE=template, MAP_TILE_ATTRIBUTION="© Example")


@pytest.mark.parametrize(
    "attribution", ["", "  ", "x" * (MAP_TILE_ATTRIBUTION_MAX_LENGTH + 1)]
)
def test_a_template_needs_its_credit(attribution: str) -> None:
    with pytest.raises(ValidationError, match="MAP_TILE_ATTRIBUTION"):
        Settings(MAP_TILE_URL_TEMPLATE=_TEMPLATE, MAP_TILE_ATTRIBUTION=attribution)


def test_a_good_template_has_no_problem() -> None:
    assert map_tile_template_problem(_TEMPLATE) is None
    assert (
        map_tile_template_problem("https://{s}.tile.example/{z}/{x}/{y}@2x.png") is None
    )
