"""Few settings and few limits (D74, #824).

A setting is what a deployment changes: at most 30, each in
``.env.example``. Five limits are left. Three have their tests elsewhere:
requests per address and wrong admin tokens (``test_security_hardening``)
and the model's monthly budget (``test_facts_budget``). Here: the pace of
other sites, what each write spends of the store's cap, and that nothing but
a confirmation asks for an install id.
"""

import logging
import re
from collections.abc import Iterator
from pathlib import Path
from typing import Any

import httpx
import pytest
import respx
from fastapi.testclient import TestClient

from app.config import Settings
from app.main import create_app
from app.services.install_id import INSTALL_ID_HEADER
from tests.constants import settings_with

_ENV_EXAMPLE = Path(__file__).resolve().parents[1] / ".env.example"
_PHOTON = "https://photon.komoot.io/api/"
_SITE = "https://cafe.example/"
_ID = "0123456789abcdef0123456789abcdef"


def _settings(**overrides: Any) -> Settings:
    return settings_with(**overrides)


@pytest.fixture
def web() -> Iterator[respx.MockRouter]:
    with respx.mock(assert_all_called=False) as router:
        yield router


# --- the settings -----------------------------------------------------------------


def test_the_settings_are_few_and_every_one_is_in_env_example() -> None:
    named = re.findall(
        r"^([A-Z][A-Z0-9_]*)=", _ENV_EXAMPLE.read_text(encoding="utf-8"), re.M
    )

    assert sorted(named) == sorted(Settings.model_fields)
    assert len(named) <= 30


def test_env_example_gives_the_defaults(caplog: pytest.LogCaptureFixture) -> None:
    with caplog.at_level(logging.WARNING, logger="ketoclub.config"):
        read = Settings(_env_file=_ENV_EXAMPLE)  # type: ignore[call-arg]

    assert read == Settings(_env_file=None)  # type: ignore[call-arg]
    assert not caplog.records


def test_an_old_env_starts_and_warns_with_names_only(
    tmp_path: Path, caplog: pytest.LogCaptureFixture
) -> None:
    env = tmp_path / ".env"
    env.write_text(
        "KETON_RATE_LIMIT_PER_MINUTE=3\n"
        "MENU_STORE_ENABLED=false\n"
        "WEBSITE_USER_AGENT=private-value\n"
        "VISION_MAX_IMAGES=not-a-number\n"
        # D84: the two settings of the store that went.
        "STORE_BACKEND=sql\n"
        "DATABASE_URL=sqlite:///./private-value.db\n",
        encoding="utf-8",
    )
    with caplog.at_level(logging.WARNING, logger="ketoclub.config"):
        old = Settings(_env_file=env)  # type: ignore[call-arg]
        with TestClient(create_app(settings=old)) as client:
            assert client.get("/v1/health").status_code == 200

    [warning] = [r for r in caplog.records if r.name == "ketoclub.config"]
    for name in (
        "KETON_RATE_LIMIT_PER_MINUTE",
        "MENU_STORE_ENABLED",
        "WEBSITE_USER_AGENT",
        "VISION_MAX_IMAGES",
        "STORE_BACKEND",
        "DATABASE_URL",
    ):
        assert name in warning.getMessage()
    assert "private-value" not in caplog.text
    assert "not-a-number" not in caplog.text


# --- the install id ---------------------------------------------------------------


@pytest.mark.parametrize("header", [None, _ID, "not-an-id"])
@pytest.mark.parametrize(
    ("method", "path"),
    [
        ("GET", "/v1/restaurants?bbox=31,34,33,35"),
        ("GET", "/v1/map/tiles/sv8wr"),
        ("GET", "/v1/map/config"),
        ("GET", "/v1/menus/scan/nothing"),
        ("GET", "/v1/confirmations/scan/nothing"),
        ("GET", "/v1/scan/improvements/nothing"),
        ("GET", "/v1/me"),
        ("POST", "/v1/classify"),
        ("POST", "/v1/scan"),
        ("POST", "/v1/facts"),
        ("POST", "/v1/reports"),
        ("POST", "/v1/places/search"),
        ("POST", "/v1/website-menu"),
    ],
)
def test_a_route_answers_the_same_with_any_install_id(
    method: str, path: str, header: str | None
) -> None:
    """An older app still sends the header, and a newer one does not."""
    with TestClient(create_app(settings=_settings())) as client:
        bare = client.request(method, path)
        sent = {} if header is None else {INSTALL_ID_HEADER: header}
        answer = client.request(method, path, headers=sent)

    assert (answer.status_code, answer.json()) == (bare.status_code, bare.json())
    assert answer.json() != {"reason": "badResponse", "status_code": 400}


def test_an_older_web_build_may_still_send_the_header() -> None:
    with TestClient(create_app(settings=_settings())) as client:
        preflight = client.options(
            "/v1/classify",
            headers={
                "Origin": "http://localhost:5000",
                "Access-Control-Request-Method": "POST",
                "Access-Control-Request-Headers": INSTALL_ID_HEADER.lower(),
            },
        )

    assert preflight.status_code == 200


# --- the pace of other sites ------------------------------------------------------


def test_one_site_is_read_at_its_pace_and_the_geocoder_at_its_own(
    web: respx.MockRouter,
) -> None:
    web.get(_PHOTON).mock(
        return_value=httpx.Response(200, json={"features": []}),
    )
    web.get(f"{_SITE}robots.txt").mock(return_value=httpx.Response(404))
    page = web.get(_SITE).mock(
        return_value=httpx.Response(200, html="<h1>Menu</h1>" + "<p>Steak 90</p>" * 40)
    )
    app = create_app(
        settings=_settings(WEBSITE_HOST_RATE_LIMIT_PER_MINUTE=2),
    )

    async def resolve(host: str) -> list[str]:
        return ["93.184.216.34"]

    app.state.resolve_host = resolve
    with TestClient(app) as client:
        reads = [
            client.post("/v1/website/fetch", json={"url": _SITE}).status_code
            for _ in range(3)
        ]
        searches = [
            client.post(
                "/v1/places/search", json={"query": "Herzl", "language": "en"}
            ).status_code
            for _ in range(5)
        ]

    assert reads == [200, 200, 429]
    assert page.call_count == 2
    assert searches == [200] * 5
