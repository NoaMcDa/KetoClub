"""Tests for D56 (#705): the server-wide cap on menu-store writes.

The unit tests drive :class:`app.services.write_cap.StoreWriteCap` with a
fake clock. The route tests show what the security review of 2026-12-16
found: uploads that look like many clients, all stopped at the cap, while reads
go on (D74: every contribution counts, and one with no account may take
only half).
"""

import logging
import secrets
from collections.abc import Iterator
from contextlib import contextmanager
from typing import Any

import httpx
import pytest
from fastapi.testclient import TestClient

from app.config import Settings
from app.main import create_app
from app.services.metrics import Metrics
from app.services.write_cap import StoreWriteCap
from tests.constants import settings_with
from tests.server_engine import sign_in

_HOUR = 3600.0
_DAY = 86400.0


class _Clock:
    """A monotonic clock a test moves by hand."""

    def __init__(self) -> None:
        self.now = 1000.0

    def __call__(self) -> float:
        return self.now


def _cap(per_hour: int = 5, per_day: int = 50) -> tuple[StoreWriteCap, _Clock, Metrics]:
    clock = _Clock()
    metrics = Metrics()
    cap = StoreWriteCap(
        per_hour=per_hour, per_day=per_day, metrics=metrics, clock=clock
    )
    return cap, clock, metrics


def _allowed(cap: StoreWriteCap, times: int) -> list[bool]:
    return [cap.spend().allowed for _ in range(times)]


# --- the cap itself ---------------------------------------------------------------


def test_the_hour_cap_lets_that_many_through_then_refuses() -> None:
    cap, _clock, metrics = _cap(per_hour=5)

    assert _allowed(cap, 5) == [True] * 5
    refused = cap.spend()

    assert not refused.allowed
    assert refused.refused_by == "hour"
    assert cap.used("hour") == 5
    assert metrics.snapshot()["menu_store"]["refused"] == {"hour": 1, "day": 0}


def test_the_hour_slides() -> None:
    cap, clock, _metrics = _cap(per_hour=2)
    cap.spend()
    clock.now += 1800
    cap.spend()

    clock.now += 1799  # the first write is still inside the hour
    assert not cap.spend().allowed
    clock.now += 1  # now it is an hour old
    assert cap.spend().allowed
    assert not cap.spend().allowed


def test_the_day_cap_holds_across_hours() -> None:
    cap, clock, metrics = _cap(per_hour=3, per_day=5)

    assert _allowed(cap, 3) == [True, True, True]
    clock.now += _HOUR
    assert _allowed(cap, 3) == [True, True, False]
    clock.now += _HOUR
    refused = cap.spend()

    assert refused.refused_by == "day"
    clock.now += _DAY - 2 * _HOUR  # the first three are a day old
    assert _allowed(cap, 3) == [True, True, True]
    assert metrics.snapshot()["menu_store"]["refused"] == {"hour": 0, "day": 2}


def test_a_refused_write_is_not_counted() -> None:
    cap, clock, _metrics = _cap(per_hour=1)
    cap.spend()
    for _ in range(10):
        clock.now += 60
        assert not cap.spend().allowed

    clock.now = 1000.0 + _HOUR
    assert cap.spend().allowed


def test_the_warning_line_comes_once_at_eighty_percent(
    caplog: pytest.LogCaptureFixture,
) -> None:
    cap, _clock, metrics = _cap(per_hour=5, per_day=100)

    with caplog.at_level(logging.WARNING, logger="ketoclub.menus"):
        checks = [cap.spend() for _ in range(5)]

    assert [check.near for check in checks] == [(), (), (), ("hour",), ()]
    lines = [r.getMessage() for r in caplog.records]
    assert lines == ["menus store writes near cap window=hour used=4 cap=5"]
    assert metrics.snapshot()["menu_store"]["near_cap"] == {"hour": 1, "day": 0}


def test_the_warning_comes_again_only_after_falling_below(
    caplog: pytest.LogCaptureFixture,
) -> None:
    cap, clock, _metrics = _cap(per_hour=5, per_day=100)
    _allowed(cap, 4)  # warned at 4
    clock.now += _HOUR  # all four leave the hour
    caplog.clear()

    with caplog.at_level(logging.WARNING, logger="ketoclub.menus"):
        _allowed(cap, 3)
        assert caplog.records == []
        cap.spend()

    assert [r.getMessage() for r in caplog.records] == [
        "menus store writes near cap window=hour used=4 cap=5"
    ]


def test_both_windows_warn_on_their_own() -> None:
    cap, clock, metrics = _cap(per_hour=10, per_day=10)

    near = [cap.spend().near for _ in range(8)]

    assert near[-1] == ("hour", "day")
    clock.now += _HOUR
    assert cap.spend().near == ()
    assert metrics.snapshot()["menu_store"]["near_cap"] == {"hour": 1, "day": 1}


def test_a_cap_of_one_warns_on_its_one_write() -> None:
    cap, _clock, _metrics = _cap(per_hour=1, per_day=1)

    assert cap.spend().near == ("hour", "day")


def test_the_defaults_are_the_owners_figures() -> None:
    defaults = Settings(DATABASE_URL="sqlite:///:memory:")

    assert defaults.MENU_STORE_WRITES_PER_HOUR == 500
    # 3,300 uploads of at most 6 Firestore writes each stay under the free
    # 20,000 writes a day (D56, amended by D60).
    assert defaults.MENU_STORE_WRITES_PER_DAY == 3300
    assert defaults.MENU_STORE_WRITES_PER_DAY * 6 <= 20_000


@pytest.mark.parametrize(
    "setting", ["MENU_STORE_WRITES_PER_HOUR", "MENU_STORE_WRITES_PER_DAY"]
)
def test_a_cap_below_zero_fails_at_startup(setting: str) -> None:
    with pytest.raises(ValueError, match=setting):
        Settings(DATABASE_URL="sqlite:///:memory:", **{setting: -1})  # type: ignore[arg-type]


# --- POST /v1/menus ----------------------------------------------------------------


def _settings(**overrides: object) -> Settings:
    fields: dict[str, object] = {"DATABASE_URL": "sqlite:///:memory:"}
    fields.update(overrides)
    return settings_with(**fields)


@contextmanager
def _client(**overrides: object) -> Iterator[TestClient]:
    with TestClient(create_app(settings=_settings(**overrides))) as client:
        yield client


def _menu(platform_id: str) -> dict[str, Any]:
    return {
        "venueRef": {"source": "scan", "platformId": platform_id},
        "currency": "ILS",
        "fetchedAt": "2026-12-16T09:00:00.000Z",
        "categories": [
            {
                "id": "c1",
                "name": "עיקריות",
                "dishes": [
                    {
                        "id": "d1",
                        "name": "סטייק אנטריקוט",
                        "description": "",
                        "price": 80.0,
                        "options": [],
                        "page": None,
                    }
                ],
            }
        ],
        "venueName": None,
    }


def _upload(client: TestClient, n: int) -> httpx.Response:
    """Upload menu ``n`` with an install id never seen before."""
    platform_id = f"scan/{n:08x}"
    response: httpx.Response = client.post(
        "/v1/menus",
        json={
            "source": "scan",
            "platform_id": platform_id,
            "latitude": 32.08,
            "longitude": 34.78,
            "menu": _menu(platform_id),
        },
        headers={"X-KetoClub-Install-Id": secrets.token_hex(16), **sign_in(client)},
    )
    return response


def _fake_clock(client: TestClient, **overrides: int) -> _Clock:
    """Put a cap on the app with a clock the test moves (same figures)."""
    app: Any = client.app
    settings: Settings = app.state.settings
    clock = _Clock()
    app.state.store_write_cap = StoreWriteCap(
        per_hour=overrides.get("per_hour", settings.MENU_STORE_WRITES_PER_HOUR),
        per_day=overrides.get("per_day", settings.MENU_STORE_WRITES_PER_DAY),
        metrics=app.state.metrics,
        clock=clock,
    )
    return clock


def test_past_the_cap_a_new_install_id_gets_429_and_nothing_is_stored(
    caplog: pytest.LogCaptureFixture,
) -> None:
    with _client(MENU_STORE_WRITES_PER_HOUR=3) as client:
        statuses = [_upload(client, n).status_code for n in range(3)]
        with caplog.at_level(logging.INFO, logger="ketoclub.menus"):
            refused = _upload(client, 3)
        stored = client.get("/v1/menus/scan/scan/00000003")

    assert statuses == [201, 201, 201]
    assert refused.status_code == 429
    assert refused.json() == {"reason": "storeRateLimited", "status_code": 429}
    assert stored.status_code == 404
    assert "menus store refused=storeRateLimited window=hour" in caplog.text


def test_the_cap_reopens_with_its_window() -> None:
    with _client() as client:
        clock = _fake_clock(client, per_hour=2, per_day=100)
        assert [_upload(client, n).status_code for n in range(3)] == [201, 201, 429]

        clock.now += _HOUR
        reopened = _upload(client, 3)

    assert reopened.status_code == 201


def test_the_day_cap_answers_429_too() -> None:
    with _client() as client:
        clock = _fake_clock(client, per_hour=100, per_day=2)
        _upload(client, 0)
        clock.now += _HOUR
        _upload(client, 1)
        clock.now += _HOUR

        refused = _upload(client, 2)

    assert refused.json() == {"reason": "storeRateLimited", "status_code": 429}


def test_reads_are_not_capped() -> None:
    headers = {"X-KetoClub-Install-Id": secrets.token_hex(16)}
    with _client(MENU_STORE_WRITES_PER_HOUR=1) as client:
        assert _upload(client, 0).status_code == 201
        assert _upload(client, 1).status_code == 429

        menu = client.get("/v1/menus/scan/scan/00000000")
        area = client.get(
            "/v1/restaurants", params={"bbox": "34.7,32.0,34.9,32.2"}, headers=headers
        )

    assert menu.status_code == 200
    assert area.status_code == 200
    assert len(area.json()["restaurants"]) == 1


def test_a_refused_upload_spends_no_analysis() -> None:
    with _client(MENU_STORE_WRITES_PER_HOUR=1) as client:
        asked: list[object] = []

        async def engine(menu: object, context: object) -> None:
            asked.append(menu)

        app: Any = client.app
        app.state.store_analysis = engine
        _upload(client, 0)
        _upload(client, 1)

    assert len(asked) == 1


def test_the_seed_does_not_spend_the_cap() -> None:
    token = "a-test-admin-token-that-is-long-enough-0123456789"
    with _client(ADMIN_TOKEN=token, MENU_STORE_WRITES_PER_HOUR=1) as client:
        statuses = []
        for n in range(3):
            platform_id = f"example.co.il/{n}"
            menu = {**_menu(platform_id)}
            menu["venueRef"] = {"source": "website", "platformId": platform_id}
            body = {"source": "website", "platform_id": platform_id, "menu": menu}
            response = client.post(
                "/v1/admin/seed-menus",
                json=body,
                headers={"Authorization": f"Bearer {token}"},
            )
            statuses.append(response.status_code)
        upload = _upload(client, 0)

    assert statuses == [201, 201, 201]
    assert upload.status_code == 201


def test_the_metrics_count_the_cap() -> None:
    token = "a-test-admin-token-that-is-long-enough-0123456789"
    with _client(ADMIN_TOKEN=token, MENU_STORE_WRITES_PER_HOUR=2) as client:
        for n in range(4):
            _upload(client, n)
        snapshot = client.get(
            "/v1/admin/metrics", headers={"Authorization": f"Bearer {token}"}
        ).json()

    assert snapshot["metrics"]["menu_store"] == {
        "near_cap": {"hour": 1, "day": 0},
        "refused": {"hour": 2, "day": 0},
    }


# --- what spends it (D74) ---------------------------------------------------------


def test_a_write_with_no_account_stops_at_half_of_a_window() -> None:
    cap, _clock, _metrics = _cap(per_hour=5)

    assert [cap.spend(anonymous=True).allowed for _ in range(4)] == [
        True,
        True,
        True,
        False,
    ]
    # The rest is for signed-in people, whatever the others sent.
    assert _allowed(cap, 3) == [True, True, False]


def test_a_cap_of_zero_refuses_every_write_and_no_read() -> None:
    with _client(MENU_STORE_WRITES_PER_HOUR=0) as client:
        refused = _upload(client, 0)
        read = client.get("/v1/menus/scan/scan/00000000")

    assert refused.json() == {"reason": "storeRateLimited", "status_code": 429}
    assert read.status_code == 404


def test_every_kind_of_contribution_spends_the_one_cap() -> None:
    key = {"source": "scan", "platform_id": "scan/00000000"}
    with _client(MENU_STORE_WRITES_PER_HOUR=100) as client:
        cap: StoreWriteCap = client.app.state.store_write_cap  # type: ignore[attr-defined]
        signed = sign_in(client)
        spent = []

        def noted(response: httpx.Response) -> None:
            assert response.status_code < 300, response.text
            spent.append(cap.used("hour"))

        noted(_upload(client, 0))
        noted(client.put("/v1/me", json={"anonymous": True}, headers=signed))
        noted(
            client.post(
                "/v1/suggestions",
                json={"kind": "newRestaurant", "content": {"name": "Cafe Keto"}},
                headers=signed,
            )
        )
        noted(
            client.post("/v1/reports", json={"restaurant": key, "reason": "spam"}),
        )
        menu = client.get("/v1/menus/scan/scan/00000000").json()["menu"]
        category = menu["categories"][0]
        dish = {
            "category": category["name"],
            "dish": category["dishes"][0]["name"],
        }
        noted(
            client.post(
                "/v1/confirmations",
                json={**key, **dish},
                headers={"X-KetoClub-Install-Id": "0123456789abcdef" * 2},
            )
        )
        # Deleting an account is never refused, so it spends nothing.
        noted(client.delete("/v1/me", headers=signed))

    assert spent == [1, 2, 3, 4, 5, 5]
