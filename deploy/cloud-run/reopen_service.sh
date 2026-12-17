#!/usr/bin/env bash
# Reopens the service after the kill switch closed it (#666): gives
# allUsers roles/run.invoker back. Run from Cloud Shell.
#
#   deploy/cloud-run/reopen_service.sh
#
# The budget counts the whole month. If this month's cost is still at or
# over the budget, the next notification (within hours) closes the service
# again; raise the budget first (install_cost_cap.sh with a higher
# BUDGET_AMOUNT) or wait for the next month.
set -euo pipefail
# shellcheck source=lib.sh
source "$(dirname "$0")/lib.sh"
require_project

gcloud run services add-iam-policy-binding "${SERVICE}" --project "${PROJECT_ID}" \
  --region "${REGION}" --member allUsers --role roles/run.invoker --format none

url="$(gcloud run services describe "${SERVICE}" --project "${PROJECT_ID}" \
  --region "${REGION}" --format 'value(status.url)')"
say "waiting for public access to return (IAM changes take up to a few minutes)"
code=""
for _ in $(seq 1 30); do
  code="$(curl --silent --output /dev/null --write-out '%{http_code}' --max-time 240 "${url}/v1/health")"
  echo "  HTTP ${code}"
  [[ "${code}" == "200" ]] && break
  sleep 10
done
[[ "${code}" == "200" ]] || die "the service still does not answer 200"
say "reopened: ${url}"
