"""The kill switch's two actions against Google's APIs (#666).

Imported only by ``main``; the libraries are imported inside each method so
the decisions in ``cost_cap`` are tested without them.
"""

from __future__ import annotations

from cost_cap import public_invokers


class GoogleActions:
    """``cost_cap.Actions`` over the Cloud Run Admin and Cloud Billing APIs,
    as the function's own service account."""

    def close_service(self, project: str, region: str, service: str) -> list[str]:
        """Removes ``allUsers`` and ``allAuthenticatedUsers`` from the
        service's ``roles/run.invoker``; returns the members removed. Other
        bindings, and their conditions, are kept as they are. The policy's
        etag makes a concurrent change fail rather than be overwritten."""
        from google.cloud import run_v2
        from google.iam.v1 import policy_pb2

        client = run_v2.ServicesClient()
        resource = f"projects/{project}/locations/{region}/services/{service}"
        # Version 3, so a conditional binding comes back whole and is sent
        # back whole.
        policy = client.get_iam_policy(
            request={"resource": resource, "options": {"requested_policy_version": 3}}
        )
        removed: list[str] = []
        kept: list[policy_pb2.Binding] = []
        for binding in policy.bindings:
            drop = public_invokers(binding.role, list(binding.members))
            copy = policy_pb2.Binding()
            copy.CopyFrom(binding)
            if drop:
                remaining = [m for m in binding.members if m not in drop]
                del copy.members[:]
                copy.members.extend(remaining)
                removed.extend(drop)
            if copy.members:
                kept.append(copy)
        if not removed:
            return []
        del policy.bindings[:]
        policy.bindings.extend(kept)
        client.set_iam_policy(request={"resource": resource, "policy": policy})
        return removed

    def disable_billing(self, project: str) -> bool:
        """Unlinks the project from its billing account, as Google's sample
        does; returns False when billing was already disabled."""
        from google.cloud import billing_v1

        client = billing_v1.CloudBillingClient()
        name = f"projects/{project}"
        info = client.get_project_billing_info(name=name)
        if not info.billing_enabled:
            return False
        client.update_project_billing_info(
            name=name,
            project_billing_info=billing_v1.ProjectBillingInfo(billing_account_name=""),
        )
        return True
