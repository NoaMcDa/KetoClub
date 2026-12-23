"""D52's server controls 1, 2 and 4: the security headers on every reply,
the per-address rate limits (split into light and heavy by D59), and the
admin token's length check and wrong-try block. (Control 6, revoked
tokens, is in ``test_accounts.py`` and ``test_account_identity.py``.)

Nothing leaves the sandbox; clocks are moved by hand.
"""

import asyncio
import logging
import re
from collections.abc import Iterator
from typing import Any

import pytest
from fastapi.testclient import TestClient
from pydantic import ValidationError

from app import main
from app.config import Settings
from app.main import create_app
from app.services.admin_guard import (
    BLOCK_LOG_MESSAGE,
    BLOCK_SECONDS,
    MAX_WRONG_TRIES,
    AdminGuard,
)
from app.services.client_ip import (
    UNKNOWN_CLIENT,
    client_address,
    client_key,
    forwarded_for_entries,
)
from app.services.ip_rate_limit import (
    IP_LIGHT_RATE_LIMIT_PER_MINUTE,
    IP_RATE_LIMIT_PER_MINUTE,
    ROUTE_BUCKETS,
    bucket_for,
)
from app.services.rate_limit import WindowLimiter
from app.services.security_headers import SECURITY_HEADERS
from tests.constants import settings_with

_INSTALL_ID = "0123456789abcdef0123456789abcdef"
_ADMIN_TOKEN = "an-admin-token-that-is-long-enough-for-d52"
_CLIENT = "203.0.113.7"
_OTHER_CLIENT = "198.51.100.9"


class Clock:
    """A monotonic clock moved by hand."""

    def __init__(self) -> None:
        self.now = 1000.0

    def __call__(self) -> float:
        return self.now


def _settings(**overrides: Any) -> Settings:
    values: dict[str, Any] = {
        "DATABASE_URL": "sqlite:///:memory:",
        "ADMIN_TOKEN": _ADMIN_TOKEN,
        "FIREBASE_PROJECT_ID": "",
    }
    values.update(overrides)
    return settings_with(**values)


@pytest.fixture
def client() -> Iterator[TestClient]:
    with TestClient(create_app(settings=_settings())) as test_client:
        yield test_client


def _state(test_client: TestClient) -> Any:
    return test_client.app.state  # type: ignore[attr-defined]


def _from(address: str, **headers: str) -> dict[str, str]:
    return {"X-Forwarded-For": address, "X-KetoClub-Install-Id": _INSTALL_ID, **headers}


def _assert_secured(response: Any) -> None:
    for name, value in SECURITY_HEADERS.items():
        assert response.headers.get(name) == value, (name, response.request.url)


# --- control 1: security headers ---------------------------------------------


def test_the_headers_are_the_approved_ones() -> None:
    assert SECURITY_HEADERS == {
        "X-Content-Type-Options": "nosniff",
        "Strict-Transport-Security": "max-age=31536000",
        "X-Frame-Options": "DENY",
        "Referrer-Policy": "no-referrer",
        "Content-Security-Policy": "default-src 'none'; frame-ancestors 'none'",
    }


def test_every_route_answers_with_the_security_headers(client: TestClient) -> None:
    """Every mounted route and method (from the OpenAPI schema, which lists
    them all), whatever it answers, and the schema and docs pages too."""
    checked = 0
    paths: dict[str, Any] = client.app.openapi()["paths"]  # type: ignore[attr-defined]
    for template, operations in paths.items():
        path = re.sub(r"\{[^}]+\}", "x", template)
        for method in sorted(operations):
            response = client.request(
                method.upper(),
                path,
                headers={"X-KetoClub-Install-Id": _INSTALL_ID},
                json={} if method in ("post", "put") else None,
            )
            _assert_secured(response)
            checked += 1
    assert checked >= 15
    for page in ("/openapi.json", "/docs"):
        _assert_secured(client.get(page))


def test_refusals_outside_the_routes_carry_them_too(client: TestClient) -> None:
    not_found = client.get("/v1/nowhere")
    preflight = client.options(
        "/v1/classify",
        headers={
            "Origin": "http://localhost:5000",
            "Access-Control-Request-Method": "POST",
        },
    )
    wrong_host = client.get("/v1/health", headers={"Host": "evil.example"})

    assert not_found.status_code == 404
    assert preflight.status_code == 200
    assert wrong_host.status_code == 400
    for response in (not_found, preflight, wrong_host):
        _assert_secured(response)


def test_an_unhandled_error_carries_them(client: TestClient) -> None:
    def boom() -> None:
        raise RuntimeError("bug")

    client.app.add_api_route("/v1/boom", boom)  # type: ignore[attr-defined]
    response = client.get("/v1/boom")

    assert response.status_code == 500
    _assert_secured(response)


# --- control 2: the per-address limit ----------------------------------------


def test_past_the_limit_an_address_is_429_and_another_is_not() -> None:
    with TestClient(create_app(_settings(IP_LIGHT_RATE_LIMIT_PER_MINUTE=3))) as client:
        answers = [
            client.get("/v1/health", headers=_from(_CLIENT)).status_code
            for _ in range(4)
        ]
        other = client.get("/v1/health", headers=_from(_OTHER_CLIENT))

    assert answers == [200, 200, 200, 429]
    assert other.status_code == 200


def test_the_refusal_is_the_rate_limited_body_with_cors_and_headers() -> None:
    with TestClient(create_app(_settings(IP_LIGHT_RATE_LIMIT_PER_MINUTE=1))) as client:
        origin = {"Origin": "http://localhost:5000"}
        client.get("/v1/health", headers=_from(_CLIENT, **origin))
        refused = client.get("/v1/health", headers=_from(_CLIENT, **origin))

    assert refused.status_code == 429
    assert refused.json() == {"reason": "rateLimited", "status_code": 429}
    assert refused.headers["access-control-allow-origin"] == "http://localhost:5000"
    _assert_secured(refused)


def test_a_preflight_spends_nothing() -> None:
    with TestClient(
        create_app(
            _settings(IP_RATE_LIMIT_PER_MINUTE=1, IP_LIGHT_RATE_LIMIT_PER_MINUTE=1)
        )
    ) as client:
        for _ in range(3):
            client.options(
                "/v1/classify",
                headers=_from(
                    _CLIENT,
                    Origin="http://localhost:5000",
                    **{"Access-Control-Request-Method": "POST"},
                ),
            )
        response = client.get("/v1/health", headers=_from(_CLIENT))

    assert response.status_code == 200


def test_a_client_written_entry_in_front_does_not_dodge_the_limit() -> None:
    """Cloud Run appends the address it saw: the last entry. Whatever the
    client writes before it changes nothing."""
    with TestClient(create_app(_settings(IP_LIGHT_RATE_LIMIT_PER_MINUTE=2))) as client:
        answers = [
            client.get(
                "/v1/health", headers=_from(f"10.0.0.{n}, {_CLIENT}")
            ).status_code
            for n in range(3)
        ]

    assert answers == [200, 200, 429]


def test_the_window_slides_and_the_address_is_forgotten() -> None:
    clock = Clock()
    with TestClient(create_app(_settings(IP_LIGHT_RATE_LIMIT_PER_MINUTE=1))) as client:
        limiter: WindowLimiter = _state(client).ip_light_rate_limiter
        limiter.clock = clock
        assert client.get("/v1/health", headers=_from(_CLIENT)).status_code == 200
        assert client.get("/v1/health", headers=_from(_CLIENT)).status_code == 429
        assert len(limiter) == 1
        clock.now += 60
        limiter.forget_expired()
        assert len(limiter) == 0
        assert client.get("/v1/health", headers=_from(_CLIENT)).status_code == 200


def test_the_limiter_holds_no_address(client: TestClient) -> None:
    client.get("/v1/health", headers=_from(_CLIENT))
    client.get("/v1/health")
    client.post("/v1/classify", headers=_from(_CLIENT), json={})
    light: WindowLimiter = _state(client).ip_light_rate_limiter
    heavy: WindowLimiter = _state(client).ip_rate_limiter

    keys = light.keys() + heavy.keys()
    assert light.keys()
    assert heavy.keys()
    for key in keys:
        assert _CLIENT not in key
        assert "testclient" not in key
        assert re.fullmatch(r"[0-9a-f]{32}", key)


def test_no_log_line_carries_the_address(caplog: pytest.LogCaptureFixture) -> None:
    with (
        caplog.at_level(logging.DEBUG),
        TestClient(create_app(_settings(IP_LIGHT_RATE_LIMIT_PER_MINUTE=1))) as client,
    ):
        client.get("/v1/health", headers=_from(_CLIENT))
        client.get("/v1/health", headers=_from(_CLIENT))
        for _ in range(MAX_WRONG_TRIES + 1):
            client.get("/v1/admin/metrics", headers=_from(_OTHER_CLIENT))

    assert any("status=429" in r.getMessage() for r in caplog.records)
    for record in caplog.records:
        message = record.getMessage()
        assert _CLIENT not in message
        assert _OTHER_CLIENT not in message
        assert _ADMIN_TOKEN not in message


def test_the_forgetter_sweeps_both_on_its_timer(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    calls: list[str] = []

    class Spy:
        def __init__(self, name: str) -> None:
            self.name = name

        def forget_expired(self) -> None:
            calls.append(self.name)

    sleeps = 0

    async def sleep(_: float) -> None:
        nonlocal sleeps
        sleeps += 1
        if sleeps > 2:
            raise asyncio.CancelledError

    monkeypatch.setattr(main.asyncio, "sleep", sleep)
    with pytest.raises(asyncio.CancelledError):
        asyncio.run(
            main._forget_addresses_periodically(
                (Spy("light"), Spy("heavy")),  # type: ignore[arg-type]
                Spy("guard"),  # type: ignore[arg-type]
            )
        )

    assert calls == ["light", "heavy", "guard", "light", "heavy", "guard"]


# --- control 2, split (D59): the light and heavy buckets ----------------------


def _mounted_routes() -> set[tuple[str, str]]:
    """Every (method, path template) a route answers, ``HEAD`` left out (it
    is looked up as its ``GET``): the routes of every router module under
    ``app.routers`` (each mounted at ``/v1``, every optional one on by
    default), and any the app holds itself (the schema and docs pages)."""
    import importlib
    import pkgutil

    from fastapi import APIRouter
    from fastapi.routing import APIRoute

    import app.routers

    found: set[tuple[str, str]] = set()
    for info in pkgutil.iter_modules(app.routers.__path__):
        module = importlib.import_module(f"app.routers.{info.name}")
        router = getattr(module, "router", None)
        if isinstance(router, APIRouter):
            found |= {
                (method, f"/v1{route.path}")
                for route in router.routes
                if isinstance(route, APIRoute)
                for method in route.methods
            }
    for route in create_app(_settings()).routes:
        found |= {(method, getattr(route, "path", "")) for method in _methods(route)}
    return {(method, path) for method, path in found if method != "HEAD"}


def _methods(route: object) -> set[str]:
    methods = getattr(route, "methods", None)
    return set(methods) if isinstance(methods, set) else set()


def test_every_route_is_put_in_a_bucket_on_purpose() -> None:
    """A new route fails here until ROUTE_BUCKETS names its bucket: none is
    light, or heavy, by default. An entry whose route is gone fails too."""
    mounted = _mounted_routes()

    assert sorted(mounted - set(ROUTE_BUCKETS)) == [], "unclassified routes"
    assert sorted(set(ROUTE_BUCKETS) - mounted) == [], "classified, not mounted"


def test_every_documented_operation_is_in_a_bucket(client: TestClient) -> None:
    """The same, read from the served OpenAPI document instead (where a
    ``{name:path}`` parameter is written ``{name}``), so a router mounted
    under another prefix is caught too."""
    classified = {
        (method, re.sub(r":\w+\}", "}", template)) for method, template in ROUTE_BUCKETS
    }
    paths: dict[str, Any] = client.get("/openapi.json").json()["paths"]
    documented = {
        (method.upper(), template)
        for template, operations in paths.items()
        for method in operations
    }

    assert len(documented) >= 15
    assert sorted(documented - classified) == []


def test_the_light_bucket_holds_only_reads() -> None:
    light = [key for key, bucket in ROUTE_BUCKETS.items() if bucket == "light"]

    assert light
    assert all(method == "GET" for method, _ in light)
    for write in [("POST", "/v1/menus"), ("PUT", "/v1/me"), ("DELETE", "/v1/me")]:
        assert ROUTE_BUCKETS[write] == "heavy"
    for heavy in ["/v1/classify", "/v1/scan", "/v1/website-menu"]:
        assert ROUTE_BUCKETS[("POST", heavy)] == "heavy"


@pytest.mark.parametrize(
    ("method", "path", "expected"),
    [
        ("GET", "/v1/health", "light"),
        ("HEAD", "/v1/health", "light"),
        ("get", "/v1/map/tiles/sv8wx", "light"),
        ("GET", "/v1/map/clusters/sv8w", "light"),
        ("GET", "/v1/map/config", "light"),
        ("POST", "/v1/moderation/overdue-check", "heavy"),
        ("GET", "/v1/restaurants", "heavy"),
        ("GET", "/v1/restaurants/website/example.com/menu", "light"),
        ("GET", "/v1/menus/scan/0a1b2c3d", "light"),
        ("GET", "/v1/scan/improvements/abc", "light"),
        ("GET", "/v1/me", "light"),
        ("GET", "/v1/suggestions", "heavy"),
        ("GET", "/v1/suggestions/mine", "heavy"),
        ("GET", "/v1/confirmations/{source}/{platform_id:path}", "light"),
        ("POST", "/v1/classify", "heavy"),
        ("POST", "/v1/facts", "heavy"),
        ("POST", "/v1/menus", "heavy"),
        ("PUT", "/v1/me", "heavy"),
        ("DELETE", "/v1/me", "heavy"),
        ("POST", "/v1/scan", "heavy"),
        ("POST", "/v1/places/search", "heavy"),
        ("POST", "/v1/reports", "heavy"),
        ("POST", "/v1/suggestions", "heavy"),
        ("POST", "/v1/confirmations", "heavy"),
        # The operator's routes, reads included: each is a try at the token.
        ("GET", "/v1/admin/metrics", "heavy"),
        ("GET", "/v1/admin/queue", "heavy"),
        ("GET", "/v1/admin/contributions/c1", "heavy"),
        ("GET", "/v1/admin/log", "heavy"),
        # Not a route, or not the route's method: the heavy bucket.
        ("GET", "/v1/classify", "heavy"),
        ("GET", "/v1/nowhere", "heavy"),
        ("GET", "/v1/map/tiles/a/b", "heavy"),
        ("GET", "/v1/healthz", "heavy"),
        ("OPTIONS", "/v1/health", "heavy"),
    ],
)
def test_each_request_spends_its_routes_bucket(
    method: str, path: str, expected: str
) -> None:
    assert bucket_for(method, path) == expected


def test_the_two_buckets_are_counted_apart() -> None:
    """Light reads past their bucket do not touch the heavy one, and the
    heavy one empties on its own number."""
    with TestClient(
        create_app(
            _settings(IP_LIGHT_RATE_LIMIT_PER_MINUTE=3, IP_RATE_LIMIT_PER_MINUTE=2)
        )
    ) as client:
        reads = [
            client.get("/v1/health", headers=_from(_CLIENT)).status_code
            for _ in range(4)
        ]
        writes = [
            client.post("/v1/menus", headers=_from(_CLIENT), json={}).status_code
            for _ in range(3)
        ]
        other_writes = client.post("/v1/menus", headers=_from(_OTHER_CLIENT), json={})

    assert reads == [200, 200, 200, 429]
    assert 429 not in writes[:2]
    assert writes[2] == 429
    assert other_writes.status_code != 429


def test_an_unknown_path_spends_the_heavy_bucket() -> None:
    with TestClient(
        create_app(
            _settings(IP_LIGHT_RATE_LIMIT_PER_MINUTE=50, IP_RATE_LIMIT_PER_MINUTE=1)
        )
    ) as client:
        probe = client.get("/v1/nowhere", headers=_from(_CLIENT))
        classify = client.post("/v1/classify", headers=_from(_CLIENT), json={})
        health = client.get("/v1/health", headers=_from(_CLIENT))

    assert probe.status_code == 404
    assert classify.status_code == 429
    assert health.status_code == 200


def test_the_defaults_are_the_owners() -> None:
    assert IP_LIGHT_RATE_LIMIT_PER_MINUTE == 600
    assert IP_RATE_LIMIT_PER_MINUTE == 120


# --- the client address ------------------------------------------------------


def _scope(*forwarded: str, peer: str | None = "10.9.8.7") -> dict[str, Any]:
    return {
        "type": "http",
        "headers": [(b"x-forwarded-for", value.encode()) for value in forwarded],
        "client": (peer, 4321) if peer else None,
    }


@pytest.mark.parametrize(
    ("forwarded", "position", "expected"),
    [
        ((), 1, "10.9.8.7"),
        (("203.0.113.7",), 1, "203.0.113.7"),
        (("1.1.1.1, 203.0.113.7",), 1, "203.0.113.7"),
        (("1.1.1.1", "203.0.113.7"), 1, "203.0.113.7"),
        (("1.1.1.1, 203.0.113.7, 130.211.0.1",), 2, "203.0.113.7"),
        (("203.0.113.7",), 2, "10.9.8.7"),
        (("203.0.113.7",), 0, "10.9.8.7"),
        (("1.1.1.1, not-an-address",), 1, "10.9.8.7"),
        ((" , ",), 1, "10.9.8.7"),
        (("2001:db8::1",), 1, "2001:db8::1"),
    ],
)
def test_the_client_address_is_the_trusted_entry(
    forwarded: tuple[str, ...], position: int, expected: str
) -> None:
    assert client_address(_scope(*forwarded), position) == expected


def test_with_no_peer_the_client_is_unknown() -> None:
    assert client_address(_scope(peer=None), 1) == UNKNOWN_CLIENT
    assert client_address(_scope(peer="testclient"), 0) == "testclient"


def test_entries_are_read_over_every_copy_of_the_header() -> None:
    from starlette.datastructures import Headers

    headers = Headers(scope=_scope("a, b", "c"))
    assert forwarded_for_entries(headers) == ["a", "b", "c"]


def test_an_ipv6_client_is_keyed_by_its_64_network() -> None:
    assert client_key("2001:db8:1:2::1") == client_key("2001:db8:1:2:ffff::9")
    assert client_key("2001:db8:1:2::1") != client_key("2001:db8:1:3::1")
    assert client_key("::ffff:203.0.113.7") == client_key("203.0.113.7")
    assert client_key("203.0.113.7") != client_key("203.0.113.8")
    assert client_key("testclient") == client_key("testclient")


# --- WindowLimiter -------------------------------------------------------------


def test_a_window_limiter_refuses_past_its_limit_and_records_no_refusal() -> None:
    clock = Clock()
    limiter = WindowLimiter(limit=2, window=60, clock=clock)

    assert [limiter.allow("k") for _ in range(3)] == [True, True, False]
    clock.now += 59
    assert limiter.allow("k") is False
    clock.now += 1
    assert limiter.allow("k") is True


def test_a_window_limiter_sweeps_idle_keys_once_a_window() -> None:
    clock = Clock()
    limiter = WindowLimiter(limit=5, window=60, clock=clock)
    limiter.allow("old")
    clock.now += 61
    limiter.allow("new")

    assert limiter.keys() == ["new"]


def test_a_window_limiter_is_bounded() -> None:
    limiter = WindowLimiter(limit=5, clock=Clock(), max_keys=2)
    for key in ("a", "b", "c"):
        limiter.allow(key)

    assert limiter.keys() == ["b", "c"]


# --- control 4: the admin token ----------------------------------------------


@pytest.mark.parametrize("token", ["tiny-secret", "x" * 31, "  " + "x" * 31 + "  "])
def test_a_short_admin_token_stops_the_server_without_quoting_it(token: str) -> None:
    with pytest.raises(ValidationError) as raised:
        Settings(DATABASE_URL="sqlite:///:memory:", ADMIN_TOKEN=token)

    message = str(raised.value)
    assert "ADMIN_TOKEN" in message
    assert "32" in message
    assert token.strip() not in message


@pytest.mark.parametrize("token", ["", "   ", "x" * 32])
def test_an_empty_or_long_enough_admin_token_starts(token: str) -> None:
    assert Settings(DATABASE_URL="sqlite:///:memory:", ADMIN_TOKEN=token)


def test_a_short_admin_token_in_the_environment_stops_the_server(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    monkeypatch.setenv("ADMIN_TOKEN", "secret-but-short")
    with pytest.raises(ValidationError) as raised:
        Settings(DATABASE_URL="sqlite:///:memory:")

    assert "secret-but-short" not in str(raised.value)


def _admin(client: TestClient, address: str, token: str) -> int:
    response = client.get(
        "/v1/admin/metrics",
        headers={"X-Forwarded-For": address, "Authorization": f"Bearer {token}"},
    )
    return response.status_code


def test_five_wrong_tries_block_the_address_for_fifteen_minutes(
    client: TestClient, caplog: pytest.LogCaptureFixture
) -> None:
    clock = Clock()
    guard: AdminGuard = _state(client).admin_guard
    guard.clock = clock

    with caplog.at_level(logging.WARNING, logger="ketoclub.admin"):
        wrong = [_admin(client, _CLIENT, "guess") for _ in range(MAX_WRONG_TRIES)]
        blocked_right = _admin(client, _CLIENT, _ADMIN_TOKEN)
        blocked_wrong = _admin(client, _CLIENT, "guess")
        other = _admin(client, _OTHER_CLIENT, _ADMIN_TOKEN)

    assert wrong == [401] * MAX_WRONG_TRIES
    assert blocked_right == 429
    assert blocked_wrong == 429
    assert other == 200
    blocks = [r for r in caplog.records if r.name == "ketoclub.admin"]
    assert [r.getMessage() for r in blocks] == [BLOCK_LOG_MESSAGE]
    assert blocks[0].levelno == logging.WARNING

    clock.now += BLOCK_SECONDS - 1
    assert _admin(client, _CLIENT, _ADMIN_TOKEN) == 429
    clock.now += 1
    assert _admin(client, _CLIENT, _ADMIN_TOKEN) == 200


def test_the_block_covers_every_admin_route(client: TestClient) -> None:
    for _ in range(MAX_WRONG_TRIES):
        _admin(client, _CLIENT, "guess")
    seed = client.post(
        "/v1/admin/seed-menus",
        headers={
            "X-Forwarded-For": _CLIENT,
            "Authorization": f"Bearer {_ADMIN_TOKEN}",
        },
        json={},
    )

    assert seed.status_code == 429
    assert seed.json() == {"reason": "rateLimited", "status_code": 429}


def test_wrong_tries_older_than_the_window_do_not_count(client: TestClient) -> None:
    clock = Clock()
    _state(client).admin_guard.clock = clock
    for _ in range(MAX_WRONG_TRIES - 1):
        _admin(client, _CLIENT, "guess")
    clock.now += 15 * 60
    assert _admin(client, _CLIENT, "guess") == 401
    assert _admin(client, _CLIENT, _ADMIN_TOKEN) == 200


def test_the_right_token_clears_the_wrong_tries(client: TestClient) -> None:
    for _ in range(MAX_WRONG_TRIES - 1):
        _admin(client, _CLIENT, "guess")
    assert _admin(client, _CLIENT, _ADMIN_TOKEN) == 200
    for _ in range(MAX_WRONG_TRIES - 1):
        assert _admin(client, _CLIENT, "guess") == 401
    assert _admin(client, _CLIENT, _ADMIN_TOKEN) == 200


def test_with_no_admin_token_nothing_is_counted() -> None:
    with TestClient(create_app(_settings(ADMIN_TOKEN=""))) as client:
        answers = {_admin(client, _CLIENT, "guess") for _ in range(MAX_WRONG_TRIES + 2)}
        assert _state(client).admin_guard.keys() == []

    assert answers == {503}


def test_the_guard_forgets_ended_blocks_and_old_tries_and_holds_no_address(
    client: TestClient,
) -> None:
    clock = Clock()
    guard: AdminGuard = _state(client).admin_guard
    guard.clock = clock
    for _ in range(MAX_WRONG_TRIES):
        _admin(client, _CLIENT, "guess")
    _admin(client, _OTHER_CLIENT, "guess")

    keys = guard.keys()
    assert len(keys) == 2
    assert all(re.fullmatch(r"[0-9a-f]{32}", key) for key in keys)
    clock.now += BLOCK_SECONDS
    guard.forget_expired()
    assert guard.keys() == []


def test_the_guard_is_bounded() -> None:
    guard = AdminGuard(clock=Clock(), max_clients=2)
    for key in ("a", "b", "c"):
        guard.wrong_try(key)

    assert guard.keys() == ["b", "c"]


def test_the_block_line_carries_the_words_the_owner_alert_matches() -> None:
    """deploy/cloud-run/config.sh's ALERT_ADMIN_BLOCK_TEXT is ``admin
    blocked``; the alert finds the block only if the line says it."""
    from app.services.admin_guard import BLOCK_LOG_MESSAGE

    assert "admin blocked" in BLOCK_LOG_MESSAGE
