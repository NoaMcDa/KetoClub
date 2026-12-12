"""Tests of the kill switch's decisions (#666). Standard library only:

python3 -m unittest discover -s deploy/cloud-run/kill_switch
"""

from __future__ import annotations

import base64
import json
import unittest

import cost_cap

ENV = {
    "KILL_SWITCH_MODE": "close-service",
    "KILL_SWITCH_DRY_RUN": "false",
    "TARGET_PROJECT": "p",
    "TARGET_REGION": "me-west1",
    "TARGET_SERVICE": "ketoclub-backend",
}


def event(body: object) -> dict[str, object]:
    """A CloudEvent's data carrying ``body`` as a Pub/Sub message."""
    raw = json.dumps(body).encode()
    return {"message": {"data": base64.b64encode(raw).decode()}}


def notification(cost: float, budget: float) -> dict[str, object]:
    """A budget notification in Cloud Billing's format."""
    return {
        "budgetDisplayName": "ketoclub-monthly-cap",
        "costAmount": cost,
        "costIntervalStart": "2026-12-01T08:00:00Z",
        "budgetAmount": budget,
        "budgetAmountType": "SPECIFIED_AMOUNT",
        "currencyCode": "USD",
    }


class FakeActions:
    """Records the calls; ``removed`` and ``was_enabled`` set the answers."""

    def __init__(self, removed: list[str] | None = None, was_enabled: bool = True):
        self.removed = ["allUsers"] if removed is None else removed
        self.was_enabled = was_enabled
        self.calls: list[tuple[str, ...]] = []

    def close_service(self, project: str, region: str, service: str) -> list[str]:
        self.calls.append(("close_service", project, region, service))
        return self.removed

    def disable_billing(self, project: str) -> bool:
        self.calls.append(("disable_billing", project))
        return self.was_enabled


class ParseTest(unittest.TestCase):
    def test_reads_the_amounts(self) -> None:
        parsed = cost_cap.parse_notification(json.dumps(notification(3.5, 5)).encode())
        assert parsed is not None
        self.assertEqual(parsed.cost_amount, 3.5)
        self.assertEqual(parsed.budget_amount, 5.0)
        self.assertEqual(parsed.currency, "USD")

    def test_refuses_what_is_not_a_notification(self) -> None:
        for raw in (
            b"not json",
            b"\xff\xfe",
            b"[]",
            json.dumps({"budgetAmount": 5}).encode(),
            json.dumps({"costAmount": "7", "budgetAmount": 5}).encode(),
            json.dumps({"costAmount": True, "budgetAmount": 5}).encode(),
            b'{"costAmount": NaN, "budgetAmount": 5}',
        ):
            with self.subTest(raw=raw):
                self.assertIsNone(cost_cap.parse_notification(raw))

    def test_message_data_needs_base64_data(self) -> None:
        self.assertIsNone(cost_cap.message_data({}))
        self.assertIsNone(cost_cap.message_data({"message": {}}))
        self.assertIsNone(cost_cap.message_data({"message": {"data": "%%%"}}))
        self.assertEqual(cost_cap.message_data({"message": {"data": "e30="}}), b"{}")


class OverBudgetTest(unittest.TestCase):
    def check(self, cost: float, budget: float) -> bool:
        parsed = cost_cap.parse_notification(
            json.dumps(notification(cost, budget)).encode()
        )
        assert parsed is not None
        return cost_cap.over_budget(parsed)

    def test_at_or_over_the_budget(self) -> None:
        self.assertTrue(self.check(5, 5))
        self.assertTrue(self.check(5.01, 5))

    def test_under_the_budget(self) -> None:
        self.assertFalse(self.check(4.99, 5))

    def test_nothing_spent_is_never_over(self) -> None:
        self.assertFalse(self.check(0, 0))


class SettingsTest(unittest.TestCase):
    def test_dry_run_defaults_to_true(self) -> None:
        env = {k: v for k, v in ENV.items() if k != "KILL_SWITCH_DRY_RUN"}
        self.assertTrue(cost_cap.read_settings(env).dry_run)

    def test_refuses_an_unknown_mode(self) -> None:
        with self.assertRaisesRegex(ValueError, "KILL_SWITCH_MODE"):
            cost_cap.read_settings({**ENV, "KILL_SWITCH_MODE": "delete"})

    def test_refuses_an_unclear_dry_run(self) -> None:
        with self.assertRaisesRegex(ValueError, "KILL_SWITCH_DRY_RUN"):
            cost_cap.read_settings({**ENV, "KILL_SWITCH_DRY_RUN": "yes"})

    def test_needs_the_target(self) -> None:
        with self.assertRaisesRegex(ValueError, "TARGET_PROJECT"):
            cost_cap.read_settings({**ENV, "TARGET_PROJECT": ""})
        with self.assertRaisesRegex(ValueError, "TARGET_SERVICE"):
            cost_cap.read_settings({**ENV, "TARGET_SERVICE": ""})

    def test_disable_billing_needs_only_the_project(self) -> None:
        settings = cost_cap.read_settings(
            {
                "KILL_SWITCH_MODE": "disable-billing",
                "KILL_SWITCH_DRY_RUN": "false",
                "TARGET_PROJECT": "p",
            }
        )
        self.assertEqual(settings.mode, "disable-billing")


class PublicInvokersTest(unittest.TestCase):
    def test_only_public_members_of_the_invoker_role(self) -> None:
        self.assertEqual(
            cost_cap.public_invokers(
                "roles/run.invoker",
                ["allUsers", "serviceAccount:x@p.iam.gserviceaccount.com"],
            ),
            ["allUsers"],
        )
        self.assertEqual(
            cost_cap.public_invokers("roles/run.invoker", ["allAuthenticatedUsers"]),
            ["allAuthenticatedUsers"],
        )
        self.assertEqual(cost_cap.public_invokers("roles/run.admin", ["allUsers"]), [])


class HandleTest(unittest.TestCase):
    def test_under_budget_does_nothing(self) -> None:
        actions = FakeActions()
        line = cost_cap.handle(event(notification(1, 5)), ENV, actions)
        self.assertTrue(line.startswith("under budget"))
        self.assertEqual(actions.calls, [])

    def test_over_budget_closes_the_service(self) -> None:
        actions = FakeActions()
        line = cost_cap.handle(event(notification(6, 5)), ENV, actions)
        self.assertEqual(
            actions.calls,
            [("close_service", "p", "me-west1", "ketoclub-backend")],
        )
        self.assertIn("closed ketoclub-backend", line)

    def test_an_already_closed_service_is_said_so(self) -> None:
        actions = FakeActions(removed=[])
        line = cost_cap.handle(event(notification(6, 5)), ENV, actions)
        self.assertIn("already closed", line)

    def test_dry_run_acts_on_nothing(self) -> None:
        actions = FakeActions()
        line = cost_cap.handle(
            event(notification(6, 5)), {**ENV, "KILL_SWITCH_DRY_RUN": "true"}, actions
        )
        self.assertEqual(actions.calls, [])
        self.assertIn("dry run, would close-service", line)

    def test_over_budget_disables_billing_in_that_mode(self) -> None:
        actions = FakeActions()
        env = {**ENV, "KILL_SWITCH_MODE": "disable-billing"}
        line = cost_cap.handle(event(notification(6, 5)), env, actions)
        self.assertEqual(actions.calls, [("disable_billing", "p")])
        self.assertIn("disabled billing for p", line)
        actions = FakeActions(was_enabled=False)
        line = cost_cap.handle(event(notification(6, 5)), env, actions)
        self.assertIn("already disabled", line)

    def test_a_message_that_is_no_notification_is_ignored(self) -> None:
        actions = FakeActions()
        line = cost_cap.handle({"message": {"data": "e30="}}, ENV, actions)
        self.assertEqual(line, "ignored: not a budget notification")
        self.assertEqual(actions.calls, [])

    def test_a_misconfigured_switch_raises_even_under_budget(self) -> None:
        with self.assertRaises(ValueError):
            cost_cap.handle(
                event(notification(1, 5)),
                {**ENV, "KILL_SWITCH_MODE": ""},
                FakeActions(),
            )


if __name__ == "__main__":
    unittest.main()
