"""The server fetches nothing from Wolt or 10bis (D39), and reads no pasted
text (D69): every route that did answers 404 like any unknown path, and
sends nothing upstream."""

from collections.abc import Iterator

import pytest
import respx
from fastapi.testclient import TestClient

_HEADERS = {"X-KetoClub-Install-Id": "0123456789abcdef0123456789abcdef"}


@pytest.fixture
def upstream() -> Iterator[respx.MockRouter]:
    with respx.mock(assert_all_called=False) as router:
        yield router


@pytest.mark.parametrize(
    ("method", "path"),
    [
        ("GET", "/v1/proxy/wolt/venues/slug/inventa/assortment"),
        ("GET", "/v1/proxy/tenbis/restaurants/4242/menu"),
        ("GET", "/v1/proxy/wolt/pages/restaurants?lat=32.07&lon=34.77"),
        ("POST", "/v1/proxy/wolt/pages/search"),
        ("GET", "/v1/venue-menus/wolt/inventa"),
        ("GET", "/v1/venue-menus/tenbis/4242"),
        ("GET", "/v1/venues/nearby?lat=32.07&lon=34.77"),
        ("POST", "/v1/venues/search"),
        ("POST", "/v1/text-menu"),
    ],
)
def test_a_removed_route_is_404(
    client: TestClient, upstream: respx.MockRouter, method: str, path: str
) -> None:
    json_body = {"query": "sushi"} if method == "POST" else None
    response = client.request(method, path, headers=_HEADERS, json=json_body)

    assert response.status_code == 404
    assert upstream.calls.call_count == 0
