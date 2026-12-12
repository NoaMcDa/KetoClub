#!/usr/bin/env bash
# Runs every deploy script against stand-ins for gcloud, curl and sleep
# (tests/fakes/) and checks the calls they make (#666). No Google account,
# no network, nothing deployed: it catches a broken script and pins the
# cap's settings, not Google's answers.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
scripts="$(cd "${here}/.." && pwd)"
work="$(mktemp -d)"
trap 'rm -rf "${work}"' EXIT
export PATH="${here}/fakes:${PATH}"
export FAKE_LOG="${work}/calls.log"
failures=0

expect() {
  local what="$1" pattern="$2"
  if grep -qE -- "${pattern}" "${FAKE_LOG}"; then
    echo "  ok: ${what}"
  else
    echo "  FAILED: ${what} (no call matches ${pattern})"
    failures=$((failures + 1))
  fi
}
refuses() {
  local what="$1"
  shift
  if "$@" >"${work}/out" 2>&1; then
    echo "  FAILED: ${what} (it ran)"
    failures=$((failures + 1))
  else
    echo "  ok: ${what}"
  fi
}
fresh() { : >"${FAKE_LOG}" && rm -f "${FAKE_LOG}.curl"; }

echo "== setup.sh"
fresh
"${scripts}/setup.sh" >/dev/null
expect "enables Cloud Run" "services enable .*run.googleapis.com"
expect "keeps two images" "set-cleanup-policies ketoclub .*--no-dry-run"
expect "creates the service's identity" "iam service-accounts create ketoclub-backend"

echo "== deploy_service.sh"
fresh
IMAGE="me-west1-docker.pkg.dev/test-project/ketoclub/backend:abc-keton-0.5.1" \
  FAKE_DEPLOYED=1 "${scripts}/deploy_service.sh" >/dev/null
expect "at most one instance" "run deploy .*--max-instances 1 .*--max 1 "
expect "none when idle" "run deploy .*--min-instances 0 "
expect "CPU only during requests" "run deploy .*--cpu-throttling "
expect "1 vCPU, 2 GiB" "run deploy .*--cpu 1 --memory 2Gi "
expect "Keton on, bundle pinned" "^MODEL_BUNDLE_SHA256: 'c4d2655581b2bd19a6d7be3ddd2a5d850c0412437585e7ba662171b93111ed8f'$"
expect "both run.app hosts admitted" "^ALLOWED_HOSTS: 'ketoclub-backend-123456789.me-west1.run.app,ketoclub-backend-xyz-zf.a.run.app'$"
expect "an existing secret is mounted" "--set-secrets ADMIN_TOKEN=ketoclub-admin-token:latest"
fresh
IMAGE="me-west1-docker.pkg.dev/test-project/ketoclub/backend:abc-nobundle" \
  "${scripts}/deploy_service.sh" >/dev/null
expect "no bundle: Keton off" "^CLASSIFIER_ENGINE: 'off'$"

echo "== install_cost_cap.sh"
fresh
refuses "no budget amount" "${scripts}/install_cost_cap.sh"
refuses "a currency sign in the amount" env BUDGET_AMOUNT=USD5 "${scripts}/install_cost_cap.sh"
refuses "disable-billing live without confirmation" \
  env BUDGET_AMOUNT=5 KILL_SWITCH_MODE=disable-billing "${scripts}/install_cost_cap.sh"
fresh
BUDGET_AMOUNT=5 "${scripts}/install_cost_cap.sh" >/dev/null
expect "alerts at 50, 90 and 100%" "budgets create .*--threshold-rule percent=0.50 --threshold-rule percent=0.90 --threshold-rule percent=1.00"
expect "the budget counts this project, after credits" "budgets create .*--filter-projects projects/test-project --credit-types-treatment include-all-credits"
expect "the budget publishes to the topic" "budgets create .*--notifications-rule-pubsub-topic projects/test-project/topics/ketoclub-budget"
expect "the switch listens on the topic" "functions deploy ketoclub-cost-cap .*--trigger-topic ketoclub-budget"
expect "the switch closes the service, for real" "functions deploy .*KILL_SWITCH_MODE=close-service,KILL_SWITCH_DRY_RUN=false,"
expect "the switch may change only the service" "run services add-iam-policy-binding ketoclub-backend .*--role roles/run.admin"
fresh
FAKE_BUDGET="billingAccounts/AAAAAA-BBBBBB-CCCCCC/budgets/b-1" BUDGET_AMOUNT=7.50 \
  "${scripts}/install_cost_cap.sh" >/dev/null
expect "an existing budget is updated" "budgets update b-1 .*--budget-amount 7.50 "
fresh
BUDGET_AMOUNT=5 KILL_SWITCH_MODE=disable-billing KILL_SWITCH_DRY_RUN=true \
  "${scripts}/install_cost_cap.sh" >/dev/null
expect "disable-billing gets Project Billing Manager" "add-iam-policy-binding test-project .*roles/billing.projectManager"
expect "disable-billing installs in dry run" "KILL_SWITCH_MODE=disable-billing,KILL_SWITCH_DRY_RUN=true,"

echo "== test_cost_cap.sh"
fresh
"${scripts}/test_cost_cap.sh" >/dev/null
expect "publishes an over-budget notification" 'pubsub topics publish ketoclub-budget .*"costAmount":2.00,.*"budgetAmount":1.00'
expect "reopens the service after the test" "run services add-iam-policy-binding ketoclub-backend .*--member allUsers --role roles/run.invoker"
fresh
refuses "a live disable-billing switch is not tested" \
  env FAKE_MODE=disable-billing "${scripts}/test_cost_cap.sh"

if ((failures)); then
  echo "${failures} smoke check(s) failed"
  exit 1
fi
echo "All smoke checks passed."
