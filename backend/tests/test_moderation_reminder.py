"""The owner's notifications (D63): every report and the daily 48-hour
reminder are one log line each, which the email alerts of
``deploy/cloud-run/alerts_setup.sh`` match."""

import logging
import re
from collections.abc import Iterator
from datetime import UTC, datetime, timedelta
from pathlib import Path
from typing import Any

import pytest
from fastapi.testclient import TestClient

from app.config import Settings
from app.main import create_app
from app.moderation.contributions import Contribution, Target
from app.routers.moderation_admin import already_applied
from app.routers.moderation_reminder import OVERDUE_ALERT_TEXT, ReminderClock
from app.routers.reports import REPORT_ALERT_TEXT

_ADMIN_TOKEN = "a-test-admin-token-of-at-least-32-characters"
_ROUTE = "/v1/moderation/overdue-check"
_CONFIG_SH = Path(__file__).resolve().parents[2] / "deploy" / "cloud-run" / "config.sh"


def _settings(**overrides: Any) -> Settings:
    values: dict[str, Any] = {
        "DATABASE_URL": "sqlite:///:memory:",
        "ADMIN_TOKEN": _ADMIN_TOKEN,
    }
    values.update(overrides)
    return Settings(**values)


@pytest.fixture
def client() -> Iterator[TestClient]:
    with TestClient(create_app(settings=_settings())) as test_client:
        yield test_client


def _add(client: TestClient, queued: datetime) -> str:
    assert client.portal is not None
    contributions = client.app.state.contributions  # type: ignore[attr-defined]
    made = client.portal.call(
        lambda: contributions.add(
            kind="waiterLine",
            author_uid=None,
            target=Target(source="scan", platform_id="place/osm:node/1"),
            content={"text": "Salad instead of fries"},
            now=queued,
        )
    )
    return str(made.id)


def _alerts(caplog: pytest.LogCaptureFixture) -> list[logging.LogRecord]:
    return [
        record
        for record in caplog.records
        if record.getMessage().startswith(OVERDUE_ALERT_TEXT)
    ]


def test_an_overdue_queue_logs_one_warning(
    client: TestClient, caplog: pytest.LogCaptureFixture
) -> None:
    now = datetime.now(UTC)
    _add(client, now - timedelta(hours=60))
    _add(client, now - timedelta(hours=50))
    _add(client, now - timedelta(hours=2))

    with caplog.at_level(logging.INFO, logger="ketoclub.moderation"):
        response = client.post(_ROUTE)

    assert response.status_code == 204
    assert response.content == b""
    [alert] = _alerts(caplog)
    assert alert.levelno == logging.WARNING
    assert re.search(r"count=2 oldest_hours=(59|60)\b", alert.getMessage())
    assert "Salad" not in alert.getMessage()


def test_nothing_overdue_logs_no_warning(
    client: TestClient, caplog: pytest.LogCaptureFixture
) -> None:
    _add(client, datetime.now(UTC) - timedelta(hours=47))

    with caplog.at_level(logging.INFO, logger="ketoclub.moderation"):
        response = client.post(_ROUTE)

    assert response.status_code == 204
    assert _alerts(caplog) == []
    assert any("overdue=0" in record.getMessage() for record in caplog.records)


def test_a_check_runs_at_most_once_an_interval(
    client: TestClient, caplog: pytest.LogCaptureFixture
) -> None:
    _add(client, datetime.now(UTC) - timedelta(hours=60))

    with caplog.at_level(logging.INFO, logger="ketoclub.moderation"):
        codes = [client.post(_ROUTE).status_code for _ in range(3)]

    assert codes == [204, 204, 204]
    assert len(_alerts(caplog)) == 1


async def test_the_clock_lets_a_check_through_once_the_interval_passes() -> None:
    clock = ReminderClock()

    assert await clock.due(3600, 0.0)
    assert not await clock.due(3600, 3599.0)
    assert await clock.due(3600, 3600.0)


def test_the_route_refuses_authorization_and_is_off_with_moderation(
    client: TestClient,
) -> None:
    assert client.post(_ROUTE, headers={"Authorization": "Bearer x"}).status_code == 400
    with TestClient(create_app(settings=_settings(MODERATION_ENABLED=False))) as off:
        assert off.post(_ROUTE).status_code == 404


def _config_value(name: str) -> str:
    match = re.search(
        rf'^(?:readonly )?{name}="([^"]*)"', _CONFIG_SH.read_text(), re.MULTILINE
    )
    assert match, name
    return match.group(1)


def test_the_alert_texts_match_deploy_config() -> None:
    """``alerts_setup.sh`` matches these words in the log; a change on one
    side alone would silence the owner's email."""
    assert _config_value("ALERT_REPORT_TEXT") == REPORT_ALERT_TEXT
    assert _config_value("ALERT_OVERDUE_TEXT") == OVERDUE_ALERT_TEXT


def _contribution(kind: str, reviewed: datetime | None) -> Contribution:
    now = datetime.now(UTC)
    return Contribution(
        id="c1",
        kind=kind,
        status="pending",
        author_uid=None,
        target=None,
        content={},
        reports=1,
        report_reasons={"spam": 1},
        created_at=now,
        queued_at=now,
        updated_at=now,
        reviewed_at=reviewed,
    )


def test_what_approval_changes_is_done_once() -> None:
    now = datetime.now(UTC)
    assert not already_applied(_contribution("placeCorrection", None))
    assert already_applied(_contribution("placeCorrection", now))
    assert already_applied(_contribution("menuReplacement", now))
    # A dismissed restaurant report reopened by a new one was never applied.
    assert not already_applied(_contribution("restaurantReport", now))
