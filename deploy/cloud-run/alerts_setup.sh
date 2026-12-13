#!/usr/bin/env bash
# Email alerts to the owner (D52, control 8): one email notification
# channel and three alerting policies, and the channel added to the cost
# cap's budget. Safe to run again: it updates what exists. Run from Cloud
# Shell after install_cost_cap.sh:
#
#   deploy/cloud-run/alerts_setup.sh owner@example.com
#   ALERT_EMAIL=owner@example.com deploy/cloud-run/alerts_setup.sh
#   ALERT_TEST=yes deploy/cloud-run/alerts_setup.sh owner@example.com
#
# ALERT_TEST=yes also writes one made-up admin-block line to the service's
# log, so the first email shows that the whole path works.
#
# The address is never written to a file in git, and it reaches gcloud in a
# temporary file, not on a command line.
#
# The alerts (thresholds in config.sh):
#   admin blocked   a log-match condition on the backend's warning line when
#                   an IP is blocked from /v1/admin/* (control 4); at most
#                   one email in each 5 minutes
#   429 flood       more than 100 replies 429 in 5 minutes (Cloud Run's
#                   request count, so its own "no instance" 429s count too)
#   5xx burst       more than 20 replies 5xx in 5 minutes
#   budget          50%, 90% and 100% of the monthly budget (the thresholds
#                   install_cost_cap.sh sets; at 100% the kill switch acts)
#
# Alerting is free until at least 2027-09-01; then each metric reference
# costs $0.35 a month, so the two request-count policies would cost $0.70.
# The log-match policy and the budget emails reference no metric.
#
# Needs: Owner (or Monitoring Editor) on the project, `gcloud beta`
# (installed in Cloud Shell), and for the budget Billing Account
# Administrator or Costs Manager.
set -euo pipefail
# shellcheck source=lib.sh
source "$(dirname "$0")/lib.sh"
require_project

email="${1:-${ALERT_EMAIL:-}}"
[[ -n "${email}" ]] ||
  die "give the owner's address: alerts_setup.sh <address>, or ALERT_EMAIL=<address>"
[[ "${email}" =~ ^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$ ]] ||
  die "that does not look like an email address"
gcloud beta --help >/dev/null 2>&1 ||
  die "gcloud beta is needed for notification channels (Cloud Shell has it; elsewhere: gcloud components install beta)"

work="$(mktemp -d)"
trap 'rm -rf "${work}"' EXIT

say "enabling Cloud Monitoring and Cloud Logging"
gcloud services enable --project "${PROJECT_ID}" \
  monitoring.googleapis.com \
  logging.googleapis.com

say "email channel ${ALERT_CHANNEL_NAME}"
(
  umask 077
  python3 -c '
import json, sys
print(json.dumps({
    "type": "email",
    "displayName": sys.argv[1],
    "description": "KetoClub alerts to the owner (D52)",
    "labels": {"email_address": sys.argv[2]},
}))
' "${ALERT_CHANNEL_NAME}" "${email}" >"${work}/channel.json"
)
channel="$(owner_alert_channel)"
if [[ -n "${channel}" ]]; then
  gcloud beta monitoring channels update "${channel}" --project "${PROJECT_ID}" \
    --channel-content-from-file "${work}/channel.json" --format none
  echo "channel updated"
else
  channel="$(gcloud beta monitoring channels create --project "${PROJECT_ID}" \
    --channel-content-from-file "${work}/channel.json" --format 'value(name)')"
  [[ -n "${channel}" ]] || die "the channel was not created"
  echo "channel created"
fi

say "alerting policies"
# One JSON file per policy, written by Python so every filter is quoted
# right. Its name is the policy's display name.
python3 - "${work}" "${channel}" "${SERVICE}" "${ALERT_POLICY_PREFIX}" \
  "${ALERT_ADMIN_BLOCK_TEXT}" "${ALERT_429_THRESHOLD}" "${ALERT_5XX_THRESHOLD}" \
  "${ALERT_WINDOW}" <<'PY'
import json
import sys

work, channel, service, prefix, admin_text, limit_429, limit_5xx, window = sys.argv[1:]
service_filter = (
    'resource.type="cloud_run_revision" '
    f'AND resource.labels.service_name="{service}"'
)


def request_count(name, label, value, limit, what):
    return {
        "displayName": f"{prefix} {name}",
        "documentation": {
            "mimeType": "text/markdown",
            "content": (
                f"More than {limit} replies {value} from {service} in "
                f"{window}. {what} See docs/DEPLOY_CLOUD_RUN.md, "
                "\"Email alerts\"."
            ),
        },
        "combiner": "OR",
        "conditions": [
            {
                "displayName": f"more than {limit} {value} in {window}",
                "conditionThreshold": {
                    "filter": (
                        f"{service_filter} "
                        'AND metric.type="run.googleapis.com/request_count" '
                        f'AND metric.labels.{label}="{value}"'
                    ),
                    "aggregations": [
                        {
                            "alignmentPeriod": window,
                            "perSeriesAligner": "ALIGN_SUM",
                            "crossSeriesReducer": "REDUCE_SUM",
                        }
                    ],
                    "comparison": "COMPARISON_GT",
                    "thresholdValue": int(limit),
                    "duration": "0s",
                    "trigger": {"count": 1},
                },
            }
        ],
        "alertStrategy": {"autoClose": "1800s"},
        "notificationChannels": [channel],
        "userLabels": {"app": "ketoclub"},
    }


policies = {
    "admin-blocked": {
        "displayName": f"{prefix} admin blocked",
        "documentation": {
            "mimeType": "text/markdown",
            "content": (
                "An address was blocked from /v1/admin/* after repeated "
                "wrong tokens (D52, control 4). If it was not you, rotate "
                "the admin token (docs/DEPLOY_CLOUD_RUN.md, step 5). The "
                "log line holds no address and no token."
            ),
        },
        "combiner": "OR",
        "conditions": [
            {
                "displayName": "the backend logged an admin block",
                "conditionMatchedLog": {
                    "filter": (
                        f"{service_filter} AND ("
                        f'textPayload:"{admin_text}" '
                        f'OR jsonPayload.event="{admin_text}" '
                        f'OR jsonPayload.message:"{admin_text}")'
                    ),
                },
            }
        ],
        "alertStrategy": {
            "notificationRateLimit": {"period": "300s"},
            "autoClose": "1800s",
        },
        "notificationChannels": [channel],
        "userLabels": {"app": "ketoclub"},
    },
    "too-many-429": request_count(
        "429 flood",
        "response_code",
        "429",
        limit_429,
        "Someone may be flooding the service, or the one instance is full.",
    ),
    "too-many-5xx": request_count(
        "5xx burst",
        "response_code_class",
        "5xx",
        limit_5xx,
        "The backend is failing; read its logs.",
    ),
}
with open(f"{work}/policies", "w", encoding="utf-8") as listing:
    for key, policy in policies.items():
        with open(f"{work}/{key}.json", "w", encoding="utf-8") as out:
            json.dump(policy, out, indent=1)
        listing.write(f"{work}/{key}.json\t{policy['displayName']}\n")
PY
while IFS=$'\t' read -r file name; do
  existing="$(gcloud monitoring policies list --project "${PROJECT_ID}" \
    --filter "displayName=\"${name}\"" --format 'value(name)' | head -n 1)"
  if [[ -n "${existing}" ]]; then
    gcloud monitoring policies update "${existing}" --project "${PROJECT_ID}" \
      --policy-from-file "${file}" --format none
    echo "updated: ${name}"
  else
    gcloud monitoring policies create --project "${PROJECT_ID}" \
      --policy-from-file "${file}" --format none
    echo "created: ${name}"
  fi
done <"${work}/policies"

say "budget emails at 50%, 90% and 100% to the channel"
# Without the billing roles these reads fail; the policies are made by
# then, so only the budget's emails are left, with a warning.
account="$(billing_account 2>/dev/null || true)"
budget=""
if [[ -n "${account}" ]]; then
  budget="$(gcloud billing budgets list --billing-account "${account#billingAccounts/}" \
    --billing-project "${PROJECT_ID}" \
    --filter "displayName=${BUDGET_NAME}" --format 'value(name)' 2>/dev/null |
    head -n 1 || true)"
fi
if [[ -n "${budget}" ]]; then
  # The topic is named again so the kill switch keeps its notifications
  # whatever gcloud's update replaces.
  gcloud billing budgets update "${budget##*/}" \
    --billing-account "${account#billingAccounts/}" \
    --billing-project "${PROJECT_ID}" \
    --notifications-rule-pubsub-topic "projects/${PROJECT_ID}/topics/${BUDGET_TOPIC}" \
    --notifications-rule-monitoring-notification-channels "${channel}"
  echo "budget ${BUDGET_NAME} emails the channel too"
else
  warn "no budget ${BUDGET_NAME} found (or no billing role to read it): run install_cost_cap.sh, which adds this channel to it"
fi

if [[ "${ALERT_TEST:-}" == "yes" ]]; then
  say "a test: one made-up admin-block line in the service's log"
  # Matches the admin-blocked policy, so an email should arrive within
  # minutes. It names no address and no token, like the real line.
  gcloud logging write ketoclub-alert-test \
    "${ALERT_ADMIN_BLOCK_TEXT} (a test from alerts_setup.sh)" \
    --project "${PROJECT_ID}" --severity WARNING \
    --monitored-resource-type cloud_run_revision \
    --monitored-resource-labels "project_id=${PROJECT_ID},service_name=${SERVICE},location=${REGION},revision_name=${SERVICE}-alert-test,configuration_name=${SERVICE}"
fi

say "done"
cat <<EOF
The channel and three policies are in Monitoring, Alerting. To see an
email arrive, run again with ALERT_TEST=yes: it writes one made-up
admin-block line, and the email should come within minutes
(docs/DEPLOY_CLOUD_RUN.md, "Email alerts").
EOF
