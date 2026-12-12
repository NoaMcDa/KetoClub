"""The kill switch's decisions, with no Google library imported (#666).

A Cloud Billing budget publishes its status to a Pub/Sub topic several
times a day; ``main.on_budget_notification`` receives each message and
hands it here. When the month's cost has reached the budget, the switch
acts once per message, in one of two modes:

``close-service``
    Removes public access to the Cloud Run service: ``allUsers`` and
    ``allAuthenticatedUsers`` lose ``roles/run.invoker``. Requests are then
    refused by IAM, and Cloud Run does not bill requests IAM denies
    (https://cloud.google.com/run/pricing). Nothing is deleted;
    ``reopen_service.sh`` restores access.

``disable-billing``
    Google's documented pattern
    (https://docs.cloud.google.com/billing/docs/how-to/disable-billing-with-notifications):
    unlinks the project from its billing account. Every paid service in the
    project stops, and resources may be deleted irretrievably.

Neither is an exact cap: budget notifications arrive hours after the cost
is incurred. Everything here is pure; ``google_actions`` does the calls.
"""

from __future__ import annotations

import base64
import binascii
import json
import math
from collections.abc import Mapping, Sequence
from dataclasses import dataclass
from typing import Protocol

CLOSE_SERVICE = "close-service"
DISABLE_BILLING = "disable-billing"
MODES = (CLOSE_SERVICE, DISABLE_BILLING)

INVOKER_ROLE = "roles/run.invoker"
PUBLIC_MEMBERS = frozenset({"allUsers", "allAuthenticatedUsers"})


@dataclass(frozen=True)
class BudgetNotification:
    """The fields of a budget notification the switch reads.

    The format is Cloud Billing's
    (https://docs.cloud.google.com/billing/docs/how-to/budgets-programmatic-notifications).
    """

    display_name: str
    cost_amount: float
    budget_amount: float
    currency: str
    interval_start: str


@dataclass(frozen=True)
class Settings:
    """What the switch acts on, read from the function's environment."""

    mode: str
    dry_run: bool
    project: str
    region: str
    service: str


class Actions(Protocol):
    """The two things the switch can do; ``google_actions`` implements them."""

    def close_service(self, project: str, region: str, service: str) -> list[str]:
        """Removes public invokers; returns the members removed."""
        ...

    def disable_billing(self, project: str) -> bool:
        """Unlinks billing; returns False when it was already off."""
        ...


def parse_notification(data: bytes) -> BudgetNotification | None:
    """The notification in a Pub/Sub message's decoded ``data``, or None
    when it is not one (malformed JSON, a missing or non-numeric amount).
    Never raises."""
    try:
        body = json.loads(data.decode("utf-8"))
    except (UnicodeDecodeError, json.JSONDecodeError):
        return None
    if not isinstance(body, dict):
        return None
    cost = _number(body.get("costAmount"))
    budget = _number(body.get("budgetAmount"))
    if cost is None or budget is None:
        return None
    return BudgetNotification(
        display_name=str(body.get("budgetDisplayName", "")),
        cost_amount=cost,
        budget_amount=budget,
        currency=str(body.get("currencyCode", "")),
        interval_start=str(body.get("costIntervalStart", "")),
    )


def message_data(event_data: Mapping[str, object]) -> bytes | None:
    """The decoded ``data`` of the Pub/Sub message a CloudEvent carries
    (``{"message": {"data": <base64>}}``), or None when there is none."""
    message = event_data.get("message")
    if not isinstance(message, Mapping):
        return None
    encoded = message.get("data")
    if not isinstance(encoded, str):
        return None
    try:
        return base64.b64decode(encoded, validate=True)
    except (binascii.Error, ValueError):
        return None


def over_budget(notification: BudgetNotification) -> bool:
    """True when the month's cost has reached the budget. A zero cost never
    is, so a zero budget (a mistake) does not close a service that has cost
    nothing."""
    return (
        notification.cost_amount > 0
        and notification.cost_amount >= notification.budget_amount
    )


def read_settings(env: Mapping[str, str]) -> Settings:
    """The switch's settings. Raises ``ValueError`` naming what is wrong, so
    a misconfigured switch fails loudly in the logs instead of doing
    nothing quietly. ``KILL_SWITCH_DRY_RUN`` defaults to true, as Google's
    sample does; install_cost_cap.sh always sets it."""
    mode = env.get("KILL_SWITCH_MODE", "").strip()
    if mode not in MODES:
        raise ValueError(f"KILL_SWITCH_MODE must be one of {', '.join(MODES)}")
    dry_run_text = env.get("KILL_SWITCH_DRY_RUN", "true").strip().lower()
    if dry_run_text not in ("true", "false"):
        raise ValueError("KILL_SWITCH_DRY_RUN must be true or false")
    # Named explicitly: Google's sample warns that an automatic
    # GOOGLE_CLOUD_PROJECT names the project the function runs in.
    project = env.get("TARGET_PROJECT", "").strip()
    region = env.get("TARGET_REGION", "").strip()
    service = env.get("TARGET_SERVICE", "").strip()
    if not project:
        raise ValueError("TARGET_PROJECT is not set")
    if mode == CLOSE_SERVICE and not (region and service):
        raise ValueError("close-service needs TARGET_REGION and TARGET_SERVICE")
    return Settings(
        mode=mode,
        dry_run=dry_run_text == "true",
        project=project,
        region=region,
        service=service,
    )


def public_invokers(role: str, members: Sequence[str]) -> list[str]:
    """The members of one IAM binding that ``close-service`` removes: the
    public principals, and only from the invoker role."""
    if role != INVOKER_ROLE:
        return []
    return [member for member in members if member in PUBLIC_MEMBERS]


def handle(
    event_data: Mapping[str, object],
    env: Mapping[str, str],
    actions: Actions,
) -> str:
    """Handles one budget notification; returns the line to log.

    Reads the settings first, so a misconfigured switch raises on every
    message, under budget or not, and the error shows in the logs."""
    settings = read_settings(env)
    data = message_data(event_data)
    notification = parse_notification(data) if data is not None else None
    if notification is None:
        return "ignored: not a budget notification"
    amounts = (
        f"{notification.cost_amount:.2f} of {notification.budget_amount:.2f} "
        f"{notification.currency} since {notification.interval_start}"
    )
    if not over_budget(notification):
        return f"under budget: {amounts}"
    if settings.dry_run:
        return f"over budget: {amounts}; dry run, would {settings.mode}"
    if settings.mode == CLOSE_SERVICE:
        removed = actions.close_service(
            settings.project, settings.region, settings.service
        )
        if not removed:
            return f"over budget: {amounts}; {settings.service} was already closed"
        return (
            f"over budget: {amounts}; closed {settings.service} "
            f"(removed {', '.join(sorted(removed))} from {INVOKER_ROLE})"
        )
    if actions.disable_billing(settings.project):
        return f"over budget: {amounts}; disabled billing for {settings.project}"
    return f"over budget: {amounts}; billing was already disabled"


def _number(value: object) -> float | None:
    """A finite JSON number as a float; None for anything else (a bool,
    a string, NaN)."""
    if isinstance(value, bool) or not isinstance(value, int | float):
        return None
    number = float(value)
    return number if math.isfinite(number) else None
