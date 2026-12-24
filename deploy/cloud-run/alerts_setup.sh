#!/usr/bin/env bash
# Email alerts to the owner (D52, control 8; D63): one email notification
# channel, five alerting policies, the channel added to the cost cap's
# budget, and one Cloud Scheduler job for the review queue's reminder. Safe to run again: it updates what exists. Run from Cloud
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
#   report          a log-match condition on the backend's warning line for
#                   every diner's report (D63): whether it hid what was
#                   reported, never who sent it or what it says; at most
#                   one email in each 5 minutes
#   overdue         a log-match condition on the backend's warning line when
#                   a queue item waits past 48 hours (D63). The line is
#                   written only when asked: the Cloud Scheduler job
#                   (REMINDER_JOB_NAME in config.sh) posts to
#                   /v1/moderation/overdue-check once a day, so the reminder
#                   comes daily while anything is late
#
# Cloud Scheduler gives each billing account three jobs a month free; this
# is the project's only one. Without a deployed service the job is skipped
# with a warning: run the script again after deploy_service.sh.
#
# Alerting is free until at least 2027-09-01; then each metric reference
# costs $0.35 a month, so the two request-count policies would cost $0.70.
# The three log-match policies and the budget emails reference no metric.
#
# Needs: Owner (or Monitoring Editor and Cloud Scheduler Admin) on the
# project, `gcloud beta`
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

say "enabling Cloud Monitoring, Cloud Logging and Cloud Scheduler"
gcloud services enable --project "${PROJECT_ID}" \
  monitoring.googleapis.com \
  logging.googleapis.com \
  cloudscheduler.googleapis.com

say "email channel ${ALERT_CHANNEL_NAME}"
(
  umask 077
  python3 -c '
import json, sys
print(json.dumps({
    "type": "email",
    "displayName": sys.argv[1],
    "description": "Komeet alerts to the owner (D52)",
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
  channel="$(with_retries gcloud beta monitoring channels create --project "${PROJECT_ID}" \
    --channel-content-from-file "${work}/channel.json" --format 'value(name)')"
  [[ -n "${channel}" ]] || die "the channel was not created"
  echo "channel created"
fi

say "alerting policies"
# One JSON file per policy, written by Python so every filter is quoted
# right. Its name is the policy's display name.
python3 - "${work}" "${channel}" "${SERVICE}" "${ALERT_POLICY_PREFIX}" \
  "${ALERT_ADMIN_BLOCK_TEXT}" "${ALERT_429_THRESHOLD}" "${ALERT_5XX_THRESHOLD}" \
  "${ALERT_WINDOW}" "${ALERT_REPORT_TEXT}" "${ALERT_OVERDUE_TEXT}" <<'PY'
import json
import sys

(
    work,
    channel,
    service,
    prefix,
    admin_text,
    limit_429,
    limit_5xx,
    window,
    report_text,
    overdue_text,
) = sys.argv[1:]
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


def log_match(name, text, what, content):
    """A policy that emails once a warning line of the service's log
    carries ``text``, at most once in 5 minutes."""
    return {
        "displayName": f"{prefix} {name}",
        "documentation": {"mimeType": "text/markdown", "content": content},
        "combiner": "OR",
        "conditions": [
            {
                "displayName": what,
                "conditionMatchedLog": {
                    "filter": (
                        f"{service_filter} AND severity>=WARNING AND ("
                        f'textPayload:"{text}" '
                        f'OR jsonPayload.message:"{text}")'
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
    "report-received": log_match(
        "report received",
        report_text,
        "the backend logged a diner's report",
        (
            "A diner reported a restaurant or a contribution (D63). "
            "\"hidden=True\" means a contributor you trust reported it "
            "and it is hidden until you decide; otherwise it is still "
            "shown. Open the review queue on /admin. The log line names "
            "no one and quotes nothing. More reports within 5 minutes "
            "send no second email."
        ),
    ),
    "queue-overdue": log_match(
        "review queue overdue",
        overdue_text,
        "the backend logged overdue queue items",
        (
            "Something in the review queue has waited more than 48 hours "
            "(D57, D63): the line says how many and how long the oldest "
            "has waited. Open the review queue on /admin. This reminder "
            "comes once a day while anything is overdue."
        ),
    ),
}
with open(f"{work}/policies", "w", encoding="utf-8") as listing:
    for key, policy in policies.items():
        with open(f"{work}/{key}.json", "w", encoding="utf-8") as out:
            json.dump(policy, out, indent=1)
        listing.write(f"{work}/{key}.json\t{policy['displayName']}\n")
PY
service_url="$(gcloud run services describe "${SERVICE}" --project "${PROJECT_ID}" \
  --region "${REGION}" --format 'value(status.url)' 2>/dev/null || true)"
later=""
while IFS=$'\t' read -r file name; do
  existing="$(gcloud monitoring policies list --project "${PROJECT_ID}" \
    --filter "displayName=\"${name}\"" --format 'value(name)' | head -n 1)"
  if [[ -n "${existing}" ]]; then
    gcloud monitoring policies update "${existing}" --project "${PROJECT_ID}" \
      --policy-from-file "${file}" --format none
    echo "updated: ${name}"
  elif [[ "${file}" == */too-many-* && -z "${service_url}" ]]; then
    # These two count Cloud Run's replies, and Google can refuse an alert on
    # a count that no service has made yet. So one try, and then later.
    if gcloud monitoring policies create --project "${PROJECT_ID}" \
      --policy-from-file "${file}" --format none; then
      echo "created: ${name}"
    else
      later="yes"
    fi
  else
    with_retries gcloud monitoring policies create --project "${PROJECT_ID}" \
      --policy-from-file "${file}" --format none
    echo "created: ${name}"
  fi
done <"${work}/policies"
if [[ -n "${later}" ]]; then
  warn "an alert that counts the server's replies must wait for the server. That is normal: run this again after the first upload"
fi

say "budget emails at 50%, 90% and 100% to the channel"
# Without the billing roles these reads fail; the policies are made by
# then, so only the budget's emails are left, with a warning.
account="$(billing_account 2>/dev/null || true)"
budget=""
if [[ -n "${account}" ]]; then
  budget="$(cap_budget "${account#billingAccounts/}" 2>/dev/null || true)"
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

say "the review queue's daily reminder (Cloud Scheduler)"
# The job posts to the backend's reminder route, which logs the overdue
# line the queue-overdue policy matches. It needs no credential: the route
# answers 204 to anyone and reads the queue at most once an hour.
if [[ -z "${service_url}" ]]; then
  warn "no service ${SERVICE} deployed yet: run deploy_service.sh, then this script again, for the reminder job"
else
  reminder_uri="${service_url%/}/v1/moderation/overdue-check"
  job_action=create
  if gcloud scheduler jobs describe "${REMINDER_JOB_NAME}" --project "${PROJECT_ID}" \
    --location "${SCHEDULER_REGION}" >/dev/null 2>&1; then
    job_action=update
  fi
  gcloud scheduler jobs "${job_action}" http "${REMINDER_JOB_NAME}" \
    --project "${PROJECT_ID}" --location "${SCHEDULER_REGION}" \
    --schedule "${REMINDER_SCHEDULE}" --time-zone "${REMINDER_TIME_ZONE}" \
    --uri "${reminder_uri}" --http-method POST \
    --attempt-deadline 60s --max-retry-attempts 1 --format none
  echo "reminder job ${job_action}d: ${REMINDER_SCHEDULE} (${REMINDER_TIME_ZONE})"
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
What was made is in Monitoring, Alerting, and in Cloud Scheduler. To see an
email arrive, run again with ALERT_TEST=yes: it writes one made-up
admin-block line, and the email should come within minutes
(docs/DEPLOY_CLOUD_RUN.md, "Email alerts").
EOF
