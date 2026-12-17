"""#689: every POST route reads its body under a size cap.

An oversized body is 413 ``payloadTooLarge`` before anything parses it,
whether it declares its length or streams without one, and nothing goes
upstream (respx refuses any unmocked request). The Wolt routes this once
covered (``/v1/venues/search``, ``/v1/proxy/wolt/pages/search``) are gone
since D38. A body at the largest a
valid request can be still gets through.
"""

import json
from collections.abc import Iterator

import httpx
import pytest
from fastapi.testclient import TestClient

from app.config import Settings
from app.schemas import MAX_TEXT_MENU_CHARS

_INSTALL_ID = "0123456789abcdef0123456789abcdef"
_HEADERS = {"Content-Type": "application/json", "X-KetoClub-Install-Id": _INSTALL_ID}
_OPTIONS = {"netCarbLimitGrams": 6, "dietaryConstraints": []}

# Each capped route, a valid body for it, and the cap that applies.
_ROUTES = [
    pytest.param(
        "/v1/text-menu",
        {"text": "Steak 52", "options": _OPTIONS},
        "TEXT_MENU_MAX_BODY_BYTES",
        id="text-menu",
    ),
    pytest.param(
        "/v1/places/search",
        {"query": "Herzl", "language": "he"},
        "QUERY_MAX_BODY_BYTES",
        id="places-search",
    ),
    pytest.param(
        "/v1/website/fetch",
        {"url": "https://cafe.example/"},
        "QUERY_MAX_BODY_BYTES",
        id="website-fetch",
    ),
    pytest.param(
        "/v1/confirmations",
        {
            "source": "scan",
            "platform_id": "place/osm:node/1",
            "category": "Mains",
            "dish": "Steak",
        },
        "QUERY_MAX_BODY_BYTES",
        id="confirmations",
    ),
    pytest.param(
        "/v1/website-menu",
        {"url": "https://cafe.example/", "options": _OPTIONS},
        "QUERY_MAX_BODY_BYTES",
        id="website-menu",
    ),
]


def _padded(body: dict[str, object], size: int) -> bytes:
    """``body`` as JSON, padded with trailing whitespace to ``size`` bytes."""
    raw = json.dumps(body).encode()
    return raw + b" " * (size - len(raw))


def _assert_too_large(response: httpx.Response) -> None:
    assert response.status_code == 413
    assert response.json() == {
        "reason": "payloadTooLarge",
        "status_code": 413,
    }


@pytest.mark.parametrize(("path", "body", "cap"), _ROUTES)
def test_a_declared_oversized_body_is_413(
    client: TestClient, settings: Settings, path: str, body: dict[str, object], cap: str
) -> None:
    size = getattr(settings, cap) + 1
    response = client.post(path, content=_padded(body, size), headers=_HEADERS)
    _assert_too_large(response)


@pytest.mark.parametrize(("path", "body", "cap"), _ROUTES)
def test_a_streamed_oversized_body_is_413(
    client: TestClient, settings: Settings, path: str, body: dict[str, object], cap: str
) -> None:
    raw = _padded(body, getattr(settings, cap) + 1)

    def chunks() -> Iterator[bytes]:
        for start in range(0, len(raw), 65_536):
            yield raw[start : start + 65_536]

    response = client.post(path, content=chunks(), headers=_HEADERS)
    _assert_too_large(response)


def test_junk_fields_on_places_search_are_413_not_forwarded(
    client: TestClient, settings: Settings
) -> None:
    """The issue's reproduction: a valid query padded with junk fields."""
    junk = "x" * settings.QUERY_MAX_BODY_BYTES
    body = {"query": "Herzl", "junk": junk}
    response = client.post(
        "/v1/places/search", content=json.dumps(body), headers=_HEADERS
    )
    _assert_too_large(response)


def test_an_extra_field_on_places_search_is_422(client: TestClient) -> None:
    response = client.post(
        "/v1/places/search",
        json={"query": "Herzl", "language": "he", "extra": 1},
        headers=_HEADERS,
    )
    assert response.status_code == 422


@pytest.mark.parametrize(
    ("path", "body"),
    [
        ("/v1/text-menu", {"options": _OPTIONS}),
        ("/v1/places/search", {"query": "x"}),
        ("/v1/website/fetch", {}),
        ("/v1/website-menu", {"url": "https://cafe.example/"}),
    ],
)
def test_an_invalid_body_under_the_cap_is_still_422(
    client: TestClient, path: str, body: dict[str, object]
) -> None:
    response = client.post(path, content=json.dumps(body), headers=_HEADERS)
    assert response.status_code == 422
    assert response.json()["detail"][0]["loc"][0] == "body"


def test_the_longest_escaped_text_menu_fits_under_its_cap(
    settings: Settings,
) -> None:
    """The text-menu cap admits the longest text the schema allows, even with
    every character JSON-escaped as a surrogate pair (12 bytes)."""
    text = "\U0001f969" * MAX_TEXT_MENU_CHARS
    raw = json.dumps({"text": text, "options": _OPTIONS}, ensure_ascii=True)
    assert len(raw.encode()) <= settings.TEXT_MENU_MAX_BODY_BYTES


def test_the_longest_escaped_url_fits_under_the_query_cap(
    settings: Settings,
) -> None:
    """The query cap admits a 2,048-character URL, every character escaped."""
    url = "\U0001f969" * 2048
    raw = json.dumps({"url": url, "options": _OPTIONS}, ensure_ascii=True)
    assert len(raw.encode()) <= settings.QUERY_MAX_BODY_BYTES


def test_the_longest_escaped_confirmation_fits_under_the_query_cap(
    settings: Settings,
) -> None:
    """The query cap admits the longest confirmation (#656): a 512-character
    key and two 300-character names, every character escaped."""
    long = "\U0001f969"
    raw = json.dumps(
        {
            "source": "website",
            "platform_id": long * 512,
            "category": long * 300,
            "dish": long * 300,
        },
        ensure_ascii=True,
    )
    assert len(raw.encode()) <= settings.QUERY_MAX_BODY_BYTES


def test_no_route_lets_fastapi_parse_its_body() -> None:
    """A route that declares its body as a parameter has FastAPI read and
    parse it whole before any dependency runs: no cap, and before the
    install id, the rate limit or a token is checked. ``PUT /v1/me`` did,
    and a 30 MiB body of nested arrays held about 700 MiB with no credential
    at all. Every body is read by hand (``app.services.request_body``)."""
    import importlib
    import pkgutil

    from fastapi import APIRouter
    from fastapi.routing import APIRoute

    import app.routers

    routes: list[APIRoute] = []
    for info in pkgutil.iter_modules(app.routers.__path__):
        module = importlib.import_module(f"app.routers.{info.name}")
        router = getattr(module, "router", None)
        if isinstance(router, APIRouter):
            routes += [route for route in router.routes if isinstance(route, APIRoute)]
    parsed = sorted(
        f"{sorted(route.methods)} {route.path}"
        for route in routes
        if route.body_field is not None
    )

    assert parsed == []
    assert any(route.path == "/me" and "PUT" in route.methods for route in routes)
    assert len(routes) >= 15


def test_the_routes_still_document_their_body(client: TestClient) -> None:
    """The bodies are read by hand, so each route names its schema in the
    OpenAPI document itself."""
    paths = client.get("/openapi.json").json()["paths"]
    for param in _ROUTES:
        path = str(param.values[0])
        content = paths[path]["post"]["requestBody"]["content"]
        assert "schema" in content["application/json"], path
