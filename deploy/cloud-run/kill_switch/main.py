"""The kill switch: a Cloud Run function on the budget's Pub/Sub topic (#666).

Entry point ``on_budget_notification``. Each message is handled by
``cost_cap.handle`` and logged as one structured line (Cloud Logging reads
``severity`` and ``message`` from JSON on stdout). An error is logged and
raised, so the invocation shows as failed; the next notification, a few
hours later at most, tries again.
"""

from __future__ import annotations

import json
import os
from typing import Any

import cost_cap
import functions_framework
from cloudevents.http import CloudEvent
from google_actions import GoogleActions


def _log(severity: str, message: str) -> None:
    print(json.dumps({"severity": severity, "message": message}), flush=True)


@functions_framework.cloud_event
def on_budget_notification(cloud_event: CloudEvent) -> None:
    """Handles one budget notification from Pub/Sub."""
    data: Any = cloud_event.data or {}
    try:
        line = cost_cap.handle(data, os.environ, GoogleActions())
    except Exception as error:
        _log("ERROR", f"kill switch failed: {type(error).__name__}: {error}")
        raise
    severity = "WARNING" if line.startswith("over budget") else "INFO"
    _log(severity, line)
