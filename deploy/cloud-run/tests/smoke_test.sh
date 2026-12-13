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

echo "== firestore_setup.sh"
fresh
"${scripts}/firestore_setup.sh" >/dev/null
expect "enables Firestore and its rules" "services enable .*firestore.googleapis.com firebaserules.googleapis.com"
expect "creates the database in Tel Aviv" "firestore databases create .*--database \(default\) --location me-west1 --type firestore-native"
expect "the service gets Firestore's user role" "add-iam-policy-binding test-project --member serviceAccount:ketoclub-backend@test-project.iam.gserviceaccount.com --role roles/datastore.user"
expect "uploads the deny-all rules" "curl .*--data @.*ruleset.json https://firebaserules.googleapis.com/v1/projects/test-project/rulesets"
expect "releases them for the database" "curl .*--data @.*release.json https://firebaserules.googleapis.com/v1/projects/test-project/releases$"
expect "the menu is not indexed" "firestore indexes fields update menu_json .*--collection-group menus --disable-indexes --async"
expect "the pins are not indexed" "firestore indexes fields update pins .*--collection-group map_tiles --disable-indexes"
expect "the counts refresh has its group index" "curl .*--request PATCH .*--data @.*field-5.json https://firestore.googleapis.com/v1/projects/test-project/databases/\(default\)/collectionGroups/menus/fields/counts_version\?updateMask=indexConfig"
expect "the analysis cache expires" "firestore fields ttls update expires_at .*--collection-group analysis_cache --enable-ttl"
expect "predictions expire" "firestore fields ttls update expires_at .*--collection-group predictions --enable-ttl"
if grep -q "fake-token" "${FAKE_LOG}"; then
  echo "  FAILED: the access token reached a command line"
  failures=$((failures + 1))
else
  echo "  ok: the access token stays in a header file"
fi
fresh
FAKE_FIRESTORE=1 FAKE_RELEASE=1 "${scripts}/firestore_setup.sh" >/dev/null
expect "an existing database is kept" "firestore databases describe"
if grep -q "firestore databases create" "${FAKE_LOG}"; then
  echo "  FAILED: an existing database was created again"
  failures=$((failures + 1))
else
  echo "  ok: no second database"
fi
expect "an existing release is updated" "curl .*--request PATCH .*releases/cloud.firestore$"

echo "== deploy_service.sh"
fresh
refuses "no Firestore database yet" env \
  IMAGE="me-west1-docker.pkg.dev/test-project/ketoclub/backend:abc-keton-0.5.1" \
  "${scripts}/deploy_service.sh"
fresh
IMAGE="me-west1-docker.pkg.dev/test-project/ketoclub/backend:abc-keton-0.5.1" \
  FAKE_DEPLOYED=1 FAKE_FIRESTORE=1 "${scripts}/deploy_service.sh" >/dev/null
expect "at most one instance" "run deploy .*--max-instances 1 .*--max 1 "
expect "none when idle" "run deploy .*--min-instances 0 "
expect "CPU only during requests" "run deploy .*--cpu-throttling "
expect "1 vCPU, 2 GiB" "run deploy .*--cpu 1 --memory 2Gi "
expect "Keton on, bundle pinned" "^MODEL_BUNDLE_SHA256: 'c4d2655581b2bd19a6d7be3ddd2a5d850c0412437585e7ba662171b93111ed8f'$"
expect "both run.app hosts admitted" "^ALLOWED_HOSTS: 'ketoclub-backend-123456789.me-west1.run.app,ketoclub-backend-xyz-zf.a.run.app'$"
expect "an existing secret is mounted" "--set-secrets ADMIN_TOKEN=ketoclub-admin-token:latest"
expect "the store is Firestore" "^STORE_BACKEND: 'firestore'$"
expect "in this project" "^FIRESTORE_PROJECT: 'test-project'$"
expect "Keton's predictions are logged" "^PREDICTION_LOG_ENABLED: 'true'$"
if grep -qE "MONGODB|DATABASE_URL" "${FAKE_LOG}"; then
  echo "  FAILED: a MongoDB or SQL setting is still deployed"
  failures=$((failures + 1))
else
  echo "  ok: no MongoDB or SQL setting"
fi
fresh
IMAGE="me-west1-docker.pkg.dev/test-project/ketoclub/backend:abc-nobundle" \
  FAKE_FIRESTORE=1 "${scripts}/deploy_service.sh" >/dev/null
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
