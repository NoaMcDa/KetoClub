#!/usr/bin/env bash
# Tests the kill switch end to end (#666) by publishing a made-up "over
# budget" notification to the budget's topic, exactly as Cloud Billing
# would. Spends nothing: the amounts are invented.
#
#   deploy/cloud-run/test_cost_cap.sh
#
# close-service: waits until the service refuses requests (403), checks it,
# then reopens it and checks it answers again.
# disable-billing: refuses to run unless the switch is in dry run, and then
# shows the function's log line ("dry run, would disable-billing").
set -euo pipefail
# shellcheck source=lib.sh
source "$(dirname "$0")/lib.sh"
require_project

deployed_env="$(gcloud functions describe "${KILL_SWITCH_FUNCTION}" \
  --project "${PROJECT_ID}" --region "${FUNCTION_REGION}" \
  --format 'value(serviceConfig.environmentVariables)')" ||
  die "kill switch ${KILL_SWITCH_FUNCTION} not found: run install_cost_cap.sh first"
mode="$(sed -n 's/.*KILL_SWITCH_MODE=\([a-z-]*\).*/\1/p' <<<"${deployed_env}")"
dry_run="$(sed -n 's/.*KILL_SWITCH_DRY_RUN=\([a-z]*\).*/\1/p' <<<"${deployed_env}")"
echo "deployed switch: mode=${mode:-?} dry_run=${dry_run:-?}"
if [[ "${mode}" == "disable-billing" && "${dry_run}" != "true" ]]; then
  die "the switch would really disable billing; reinstall it with KILL_SWITCH_DRY_RUN=true to test"
fi

url="$(gcloud run services describe "${SERVICE}" --project "${PROJECT_ID}" \
  --region "${REGION}" --format 'value(status.url)')"
# A request that fails or times out prints 000: not closed, and no reason to stop.
status() { curl --silent --output /dev/null --write-out '%{http_code}' --max-time 240 "${url}/v1/health" || true; }

say "service before the test: HTTP $(status)"
now="$(date -u +%Y-%m-01T00:00:00Z)"
message="$(printf '{"budgetDisplayName":"%s (test)","costAmount":2.00,"costIntervalStart":"%s","budgetAmount":1.00,"budgetAmountType":"SPECIFIED_AMOUNT","alertThresholdExceeded":1.0,"currencyCode":"USD"}' "${BUDGET_NAME}" "${now}")"
say "publishing a test notification: cost 2.00 of budget 1.00"
gcloud pubsub topics publish "${BUDGET_TOPIC}" --project "${PROJECT_ID}" \
  --message "${message}" --attribute schemaVersion=1.0,billingAccountId=test,budgetId=test

if [[ "${mode}" == "close-service" && "${dry_run}" == "false" ]]; then
  say "waiting for the service to close (up to 5 minutes)"
  code=""
  for _ in $(seq 1 30); do
    sleep 10
    code="$(status)"
    echo "  HTTP ${code}"
    [[ "${code}" == "403" ]] && break
  done
  [[ "${code}" == "403" ]] || die "the off switch did not close the server, so nothing stops the spending by itself.
  Close the server by hand NOW (docs/DEPLOY_CLOUD_RUN.md, section 7):
  gcloud run services remove-iam-policy-binding ${SERVICE} --region ${REGION} --project ${PROJECT_ID} --member allUsers --role roles/run.invoker
  Then read the switch's log:
  gcloud functions logs read ${KILL_SWITCH_FUNCTION} --region ${FUNCTION_REGION} --project ${PROJECT_ID}"
  say "closed as expected; reopening"
  "${DEPLOY_DIR}/reopen_service.sh"
else
  say "dry run: waiting a minute, then the switch's log"
  sleep 60
fi
gcloud functions logs read "${KILL_SWITCH_FUNCTION}" --project "${PROJECT_ID}" \
  --region "${FUNCTION_REGION}" --limit 10
