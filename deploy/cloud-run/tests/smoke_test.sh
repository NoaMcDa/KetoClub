#!/usr/bin/env bash
# Runs every deploy script, cloud_setup.sh included, against stand-ins for gcloud, curl and sleep
# (tests/fakes/) and checks the calls they make (#666). No Google account,
# no network, nothing deployed: it catches a broken script and pins the
# cap's settings, not Google's answers.
set -euo pipefail
# A script that asks when it should not reads an empty answer, not a wait.
exec </dev/null
here="$(cd "$(dirname "$0")" && pwd)"
scripts="$(cd "${here}/.." && pwd)"
work="$(mktemp -d)"
trap 'rm -rf "${work}"' EXIT
export PATH="${here}/fakes:${PATH}"
export FAKE_LOG="${work}/calls.log"
failures=0
# Nothing below may reach a real cloud tool: each one must be the stand-in.
for tool in gcloud firebase curl docker sleep; do
  [[ "$(command -v "${tool}")" == "${here}/fakes/${tool}" ]] || {
    echo "the ${tool} on PATH is not the stand-in" >&2
    exit 1
  }
done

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
absent() {
  local what="$1" pattern="$2"
  if grep -qE -- "${pattern}" "${FAKE_LOG}"; then
    echo "  FAILED: ${what} (a call matches ${pattern})"
    failures=$((failures + 1))
  else
    echo "  ok: ${what}"
  fi
}
# One whole line, read as text, not as a pattern (a regex in the log).
has_line() {
  local what="$1" line="$2"
  if grep -qxF -- "${line}" "${FAKE_LOG}"; then
    echo "  ok: ${what}"
  else
    echo "  FAILED: ${what} (no line is ${line})"
    failures=$((failures + 1))
  fi
}
# The first call matching each pattern comes after the one before it.
in_order() {
  local what="$1" last=0 line pattern
  shift
  for pattern in "$@"; do
    line="$(grep -nE -m1 -- "${pattern}" "${FAKE_LOG}" | cut -d: -f1 || true)"
    if [[ -z "${line}" ]] || ((line <= last)); then
      echo "  FAILED: ${what} (${pattern} is missing or too early)"
      failures=$((failures + 1))
      return
    fi
    last="${line}"
  done
  echo "  ok: ${what}"
}
check() {
  local what="$1"
  shift
  if "$@"; then
    echo "  ok: ${what}"
  else
    echo "  FAILED: ${what}"
    failures=$((failures + 1))
  fi
}
# The names given, in cloud_setup.sh's last list of what is left by hand.
last_list_says() { sed -n '/ONLY YOU/,$p' "${work}/out" | grep -qF -- "$1"; }
nowhere() { ! grep -qF -- "$1" "${FAKE_LOG}" "${work}/out" "${work}/err"; }
fresh() { : >"${FAKE_LOG}" && rm -f "${FAKE_LOG}.curl"; }

echo "== setup.sh"
fresh
"${scripts}/setup.sh" >/dev/null
expect "enables Cloud Run" "services enable .*run.googleapis.com"
expect "keeps two images" "set-cleanup-policies ketoclub .*--no-dry-run"
expect "creates the service's identity" "iam service-accounts create ketoclub-backend"
expect "enables Firebase Authentication's API (#762)" "services enable --project test-project identitytoolkit.googleapis.com"
expect "the service may look a signed-in user up (#762)" "projects add-iam-policy-binding test-project --member serviceAccount:ketoclub-backend@test-project.iam.gserviceaccount.com --role roles/firebaseauth.viewer "
absent "and is no administrator of them" "roles/firebaseauth.admin"
expect "a role that may delete a sign-in and nothing else (#811)" "iam roles create ketoclubAccountDeleter --project test-project .*--permissions firebaseauth.users.delete --format none"
expect "the service has it" "projects add-iam-policy-binding test-project --member serviceAccount:ketoclub-backend@test-project.iam.gserviceaccount.com --role projects/test-project/roles/ketoclubAccountDeleter "
fresh
FAKE_ROLE=False "${scripts}/setup.sh" >/dev/null
absent "the role is made once" "iam roles (create|undelete)"
expect "and granted again" "--role projects/test-project/roles/ketoclubAccountDeleter "
fresh
FAKE_ROLE=True "${scripts}/setup.sh" >/dev/null
expect "a deleted role is brought back" "iam roles undelete ketoclubAccountDeleter --project test-project"
absent "not made anew" "iam roles create"
fresh
FIREBASE_PROJECT_ID=other-project "${scripts}/setup.sh" >/dev/null
expect "in the project the sign-ins are in" "projects add-iam-policy-binding other-project .*--role roles/firebaseauth.viewer "
fresh
FIREBASE_PROJECT_ID='' "${scripts}/setup.sh" >/dev/null
absent "no Firebase: no Firebase role" "firebaseauth|identitytoolkit"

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
expect "a menu's facts expire" "firestore fields ttls update expires_at .*--collection-group facts_cache --enable-ttl"
expect "a menu's facts are not indexed" "firestore indexes fields update facts_json .*--collection-group facts_cache --disable-indexes"
expect "a new database is born protected" "firestore databases create .*--type firestore-native --delete-protection"
expect "delete protection is on" "firestore databases update --project test-project --database \(default\) --delete-protection"
expect "a weekly backup, on Sunday, kept 4 weeks" "firestore backups schedules create --project test-project --database \(default\) --recurrence weekly --day-of-week SUN --retention 4w$"
absent "no schedule is updated when there is none" "firestore backups schedules update"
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
expect "an existing database is protected too" "firestore databases update .*--delete-protection"
fresh
FAKE_FIRESTORE=1 FAKE_RELEASE=1 \
  FAKE_SCHEDULE="projects/test-project/databases/(default)/backupSchedules/s-1" \
  "${scripts}/firestore_setup.sh" >/dev/null
expect "an existing weekly schedule keeps 4 weeks" "firestore backups schedules update .*--backup-schedule s-1 --retention 4w$"
absent "no second weekly schedule" "firestore backups schedules create"

echo "== build_image.sh"
fresh
token="hf_smokeTestTokenNotReal0123456789"
MODEL_BUNDLE_URL="https://huggingface.co/owner/keton/resolve/keton-0.5.1" \
  MODEL_BUNDLE_TOKEN="${token}" "${scripts}/build_image.sh" >/dev/null
expect "builds backend/Dockerfile from backend/" "^docker build --platform linux/amd64 -f .*/backend/Dockerfile .* -t me-west1-docker.pkg.dev/test-project/ketoclub/backend:[^ ]*-keton-0.5.1 .*/backend$"
expect "the build fetches from the given URL" "docker build .*--build-arg MODEL_BUNDLE_URL=https://huggingface.co/owner/keton/resolve/keton-0.5.1 "
expect "and verifies against the pin in config.sh" "docker build .*--build-arg MODEL_BUNDLE_VERSION=0.5.1 --build-arg MODEL_BUNDLE_SHA256=c4d2655581b2bd19a6d7be3ddd2a5d850c0412437585e7ba662171b93111ed8f "
expect "one push is one version in the repository" "docker build .* --provenance=false "
expect "the token goes as a build secret" "docker build .*--secret id=model_bundle_token,env=MODEL_BUNDLE_TOKEN "
expect "the token reaches docker's environment" "^docker env: MODEL_BUNDLE_TOKEN is set$"
absent "the token is on no command line" "${token}"
expect "pushes the image" "^docker push me-west1-docker.pkg.dev/test-project/ketoclub/backend:"
fresh
NO_BUNDLE=1 NO_PUSH=1 "${scripts}/build_image.sh" >/dev/null
expect "no bundle: a plain build, tagged nobundle" "^docker build --platform linux/amd64 -f .*/backend/Dockerfile --provenance=false -t [^ ]*-nobundle .*/backend$"
absent "no bundle: no bundle argument" "MODEL_BUNDLE_URL"
absent "not pushed with NO_PUSH" "^docker push"
refuses "a bundle needs its URL" env -u MODEL_BUNDLE_URL NO_PUSH=1 \
  MODEL_BUNDLE_TOKEN=x "${scripts}/build_image.sh"
rm -f "${scripts}/.last_image"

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
expect "waits for Keton in one open request (D88)" "curl .*/v1/health\?wait_for_model=true$"
expect "1 vCPU, 2 GiB" "run deploy .*--cpu 1 --memory 2Gi "
expect "Keton on, bundle pinned" "^MODEL_BUNDLE_SHA256: 'c4d2655581b2bd19a6d7be3ddd2a5d850c0412437585e7ba662171b93111ed8f'$"
expect "both run.app hosts admitted" "^ALLOWED_HOSTS: 'ketoclub-backend-123456789.me-west1.run.app,ketoclub-backend-xyz-zf.a.run.app'$"
expect "an existing secret is mounted, and no other" "--set-secrets ADMIN_TOKEN=ketoclub-admin-token:latest --labels"
expect "dish facts are off by default (#777)" "^FACTS_ENGINE: 'off'$"
expect "the history sync is off by default (D104)" "^HISTORY_SYNC: 'false'$"
absent "and nothing asks for a model's permission (D75)" "ketoclubModelCaller|aiplatform"
expect "the store is Firestore" "^STORE_BACKEND: 'firestore'$"
expect "in this project" "^FIRESTORE_PROJECT: 'test-project'$"
expect "Keton's predictions are logged" "^PREDICTION_LOG_ENABLED: 'true'$"
expect "menu-store writes capped by the hour (D56)" "^MENU_STORE_WRITES_PER_HOUR: '500'$"
expect "and by Firestore's free writes a day (D60)" "^MENU_STORE_WRITES_PER_DAY: '3300'$"
expect "Cloud Run's request log is never stored (#706)" "^gcloud logging sinks update _Default .*--add-exclusion name=ketoclub-no-request-log,filter=resource.type=\"cloud_run_revision\" AND log_id\(\"run.googleapis.com/requests\"\)"
if grep -qE "MONGODB|DATABASE_URL" "${FAKE_LOG}"; then
  echo "  FAILED: a MongoDB or SQL setting is still deployed"
  failures=$((failures + 1))
else
  echo "  ok: no MongoDB or SQL setting"
fi
expect "the bundle where the image keeps it" "^MODEL_BUNDLE_PATH: '/srv/bundle/keton'$"
expect "App Check counts at launch (D60)" "^APP_CHECK_MODE: 'monitor'$"
expect "the app keeps its own map tiles by default (D63)" "^MAP_TILE_URL_TEMPLATE: ''$"
expect "against this project's Firebase" "^FIREBASE_PROJECT_ID: 'test-project'$"
has_line "the web build's own origins, https only" "CORS_ORIGIN_REGEX: '^https://ketoclub-web\.(web\.app|firebaseapp\.com)$'"
fresh
IMAGE="me-west1-docker.pkg.dev/test-project/ketoclub/backend:abc-keton-0.5.1" \
  WEB_DOMAIN=app.keto-club.example APP_CHECK_MODE=enforce-writes FAKE_FIRESTORE=1 \
  "${scripts}/deploy_service.sh" >/dev/null
has_line "the custom domain beside them" "CORS_ORIGIN_REGEX: '^https://(ketoclub-web\.(web\.app|firebaseapp\.com)|app\.keto-club\.example)$'"
expect "App Check enforced when asked" "^APP_CHECK_MODE: 'enforce-writes'$"
fresh
refuses "an unknown App Check mode" env APP_CHECK_MODE=strict FAKE_FIRESTORE=1 \
  IMAGE="me-west1-docker.pkg.dev/test-project/ketoclub/backend:abc-keton-0.5.1" \
  "${scripts}/deploy_service.sh"
refuses "App Check with no Firebase project" env FIREBASE_PROJECT_ID='' FAKE_FIRESTORE=1 \
  IMAGE="me-west1-docker.pkg.dev/test-project/ketoclub/backend:abc-keton-0.5.1" \
  "${scripts}/deploy_service.sh"
fresh
IMAGE="me-west1-docker.pkg.dev/test-project/ketoclub/backend:abc-keton-0.5.1" \
  FIREBASE_PROJECT_ID='' APP_CHECK_MODE=off FAKE_FIRESTORE=1 \
  "${scripts}/deploy_service.sh" >/dev/null
expect "no Firebase: App Check off" "^APP_CHECK_MODE: 'off'$"
expect "no Firebase: no project" "^FIREBASE_PROJECT_ID: ''$"
fresh
IMAGE="me-west1-docker.pkg.dev/test-project/ketoclub/backend:abc-nobundle" \
  FAKE_FIRESTORE=1 FAKE_HEALTH='{"status":"ok","model_configured":false}' \
  "${scripts}/deploy_service.sh" >/dev/null
expect "no bundle: Keton off, and that is no failure" "^CLASSIFIER_ENGINE: 'off'$"
fresh
refuses "a health check that answers an error (#776)" env FAKE_FIRESTORE=1 FAKE_HEALTH_DOWN=1 \
  IMAGE="me-west1-docker.pkg.dev/test-project/ketoclub/backend:abc-keton-0.5.1" \
  "${scripts}/deploy_service.sh"
refuses "a deploy whose bundle did not load (#776)" env FAKE_FIRESTORE=1 \
  FAKE_HEALTH='{"status":"ok","model_configured":false}' \
  IMAGE="me-west1-docker.pkg.dev/test-project/ketoclub/backend:abc-keton-0.5.1" \
  "${scripts}/deploy_service.sh"
fresh
image="me-west1-docker.pkg.dev/test-project/ketoclub/backend:abc-keton-0.5.1"
# Each model's key variable, and any its address is filled from, by the
# price table: this one has both kinds.
facts=(FACTS_ENGINE=model FACTS_MODEL=gemma-4-26b-cloudflare FAKE_FIRESTORE=1 IMAGE="${image}")
env "${facts[@]}" FACTS_MONTHLY_BUDGET_USD=6.5 FAKE_SECRETS="ketoclub-cloudflare-" \
  "${scripts}/deploy_service.sh" >/dev/null
expect "dish facts on when asked (#777)" "^FACTS_ENGINE: 'model'$"
expect "with the model" "^FACTS_MODEL: 'gemma-4-26b-cloudflare'$"
expect "and the month's cap" "^FACTS_MONTHLY_BUDGET_USD: '6.5'$"
expect "the key and the account are secrets' references" "--set-secrets ADMIN_TOKEN=ketoclub-admin-token:latest,CLOUDFLARE_API_TOKEN=ketoclub-cloudflare-api-token:latest,CLOUDFLARE_ACCOUNT_ID=ketoclub-cloudflare-account-id:latest "
expect "which the service may read" "secrets add-iam-policy-binding ketoclub-cloudflare-api-token .*--role roles/secretmanager.secretAccessor"
absent "and are not in the settings file" "^CLOUDFLARE_"
fresh
refuses "dish facts with no key in Secret Manager" env "${facts[@]}" "${scripts}/deploy_service.sh"
refuses "dish facts with no model" env "${facts[@]}" FACTS_MODEL= "${scripts}/deploy_service.sh"
refuses "dish facts with a model the price table lacks" env "${facts[@]}" FACTS_MODEL=nope \
  "${scripts}/deploy_service.sh"
refuses "a cap that is not a number" env "${facts[@]}" FAKE_SECRETS="ketoclub-cloudflare-" \
  FACTS_MONTHLY_BUDGET_USD=USD10 "${scripts}/deploy_service.sh"
refuses "a model budget over the owner's 7 dollars (D65)" env "${facts[@]}" \
  FAKE_SECRETS="ketoclub-cloudflare-" FACTS_MONTHLY_BUDGET_USD=7.01 "${scripts}/deploy_service.sh"
own=(FACTS_ENGINE=model FACTS_MODEL=gemini-3.1-flash-lite-cloud FAKE_FIRESTORE=1 IMAGE="${image}")
refuses "that budget for the project's own model too (D75)" env "${own[@]}" \
  FACTS_MONTHLY_BUDGET_USD=7.01 "${scripts}/deploy_service.sh"
refuses "dishes and photographs with no model for the dishes (D107)" env "${own[@]}" \
  FACTS_ENGINE=model+photos FACTS_MODEL= "${scripts}/deploy_service.sh"
check "and it says so" grep -q "needs FACTS_MODEL" "${work}/out"
refuses "photographs beside dishes whose key is not in Secret Manager" env "${own[@]}" \
  FACTS_ENGINE=model+photos FACTS_MODEL=claude-haiku-5-5 "${scripts}/deploy_service.sh"
refuses "a budget over 7 dollars for photographs too" env "${own[@]}" FACTS_ENGINE=photos \
  FACTS_MONTHLY_BUDGET_USD=7.01 "${scripts}/deploy_service.sh"
refuses "an unknown facts engine" env FACTS_ENGINE=on FAKE_FIRESTORE=1 IMAGE="${image}" \
  "${scripts}/deploy_service.sh"
absent "none of them deployed" "run deploy"
fresh
env "${facts[@]}" FAKE_SECRETS="ketoclub-cloudflare-" "${scripts}/deploy_service.sh" >/dev/null
expect "the model stops at 7 dollars by default" "^FACTS_MONTHLY_BUDGET_USD: '7'$"
absent "a model with a key needs no role in the project" "ketoclubModelCaller|aiplatform"
fresh
env "${own[@]}" "${scripts}/deploy_service.sh" >/dev/null
expect "the project's own model is deployed (D75)" "^FACTS_MODEL: 'gemini-3.1-flash-lite-cloud'$"
expect "with no key mounted" "--set-secrets ADMIN_TOKEN=ketoclub-admin-token:latest --labels"
absent "and no key of any other kind" "API_KEY|api-key"
expect "its service is enabled" "services enable --project test-project aiplatform.googleapis.com"
expect "a role that may ask it and nothing else" "iam roles create ketoclubModelCaller --project test-project .*--permissions aiplatform.endpoints.predict --format none"
expect "the server has that role" "projects add-iam-policy-binding test-project --member serviceAccount:ketoclub-backend@test-project.iam.gserviceaccount.com --role projects/test-project/roles/ketoclubModelCaller "
absent "and no wider one" "roles/(aiplatform|editor|owner)"
fresh
env "${own[@]}" FACTS_MODEL=claude-haiku-5-5-cloud "${scripts}/deploy_service.sh" >/dev/null
expect "Anthropic's model through the project is deployed too (D81)" "^FACTS_MODEL: 'claude-haiku-5-5-cloud'$"
expect "with the same one permission" "iam roles create ketoclubModelCaller --project test-project .*--permissions aiplatform.endpoints.predict --format none"
absent "and no key" "API_KEY|api-key"
fresh
env "${own[@]}" FACTS_ENGINE=photos FACTS_MODEL= "${scripts}/deploy_service.sh" >/dev/null
expect "photographs alone, with no model named for dishes (D107)" "^FACTS_ENGINE: 'photos'$"
expect "with the same one permission" "iam roles create ketoclubModelCaller --project test-project .*--permissions aiplatform.endpoints.predict --format none"
absent "and no key" "API_KEY|api-key"
expect "and the same month's cap" "^FACTS_MONTHLY_BUDGET_USD: '7'$"
fresh
env "${own[@]}" FACTS_ENGINE=model+photos FACTS_MODEL=claude-haiku-5-5 \
  FAKE_SECRETS="ketoclub-anthropic-" "${scripts}/deploy_service.sh" >/dev/null
expect "the dishes and the photographs together" "^FACTS_ENGINE: 'model\+photos'$"
expect "with the dish model's key mounted" "ANTHROPIC_API_KEY=ketoclub-anthropic-api-key:latest"
expect "and the permission the photographs need" "iam roles create ketoclubModelCaller --project test-project .*--permissions aiplatform.endpoints.predict --format none"
fresh
printf '%s\n' "firestore databases create --project test-project " "projects add-iam-policy-binding test-project --member serviceAccount:ketoclub-backend@test-project.iam.gserviceaccount.com --role projects/test-project/roles/ketoclubModelCaller " \
  >"${work}/granted"
env "${own[@]}" PROJECT_ID=test-project FAKE_PROJECTS=test-project FAKE_STATE="${work}/granted" "${scripts}/deploy_service.sh" >/dev/null
expect "a second deploy goes through" "run deploy"
absent "and changes no role (the GitHub deploys may not)" "services enable|iam roles|projects add-iam-policy-binding"
fresh
sync=(HISTORY_SYNC=true FAKE_FIRESTORE=1 IMAGE="${image}")
env "${sync[@]}" "${scripts}/deploy_service.sh" >/dev/null
expect "the history sync on when asked (D104)" "^HISTORY_SYNC: 'true'$"
fresh
refuses "the history sync with no Firebase project" env "${sync[@]}" FIREBASE_PROJECT_ID='' \
  APP_CHECK_MODE=off "${scripts}/deploy_service.sh"
check "and it says so" grep -q "HISTORY_SYNC=true needs FIREBASE_PROJECT_ID" "${work}/out"
refuses "a history sync that is neither on nor off" env "${sync[@]}" HISTORY_SYNC=yes \
  "${scripts}/deploy_service.sh"
check "and it says so" grep -q "HISTORY_SYNC must be true, false or unset" "${work}/out"
absent "and neither is deployed" "run deploy"
fresh
env "${sync[@]}" HISTORY_SYNC='' MENU_PASS=true "${scripts}/deploy_service.sh" >/dev/null
expect "an empty GitHub variable is off" "^HISTORY_SYNC: 'false'$"
expect "a deploy with MENU_PASS=true around it goes through" "run deploy"
absent "and does not pass it on, on purpose (D105)" "MENU_PASS"
fresh
# The cap's values are constants in config.sh: the environment cannot raise
# them (#666).
IMAGE="me-west1-docker.pkg.dev/test-project/ketoclub/backend:abc-keton-0.5.1" \
  MAX_INSTANCES=5 MIN_INSTANCES=2 CPU=4 MEMORY=8Gi FAKE_FIRESTORE=1 \
  "${scripts}/deploy_service.sh" >/dev/null
expect "the environment cannot raise the instance cap" "run deploy .*--cpu 1 --memory 2Gi .*--min-instances 0 --max-instances 1 --max 1 "

echo "== install_cost_cap.sh"
fresh
"${scripts}/install_cost_cap.sh" >/dev/null
in_order "the budget is there before the switch is built (#834)" \
  "billing budgets create" "functions deploy ketoclub-cost-cap"
expect "with a service, the switch may change only it" "run services add-iam-policy-binding ketoclub-backend .*--role roles/run.admin"
absent "and has no role on the project" "iam roles create ketoclubServiceCloser"
fresh
FAKE_NO_SERVICE=1 "${scripts}/install_cost_cap.sh" >/dev/null
expect "it installs before any service exists (#834)" "functions deploy ketoclub-cost-cap"
expect "the switch may then close a service, and nothing more" "iam roles create ketoclubServiceCloser --project test-project .*--permissions run.services.get,run.services.getIamPolicy,run.services.setIamPolicy --format none"
expect "it has that role before the service exists" "projects add-iam-policy-binding test-project --member serviceAccount:ketoclub-cost-cap@test-project.iam.gserviceaccount.com --role projects/test-project/roles/ketoclubServiceCloser "
absent "nothing is asked of a service that is not there" "run services add-iam-policy-binding ketoclub-backend"
fresh
refuses "a currency sign in the amount" env BUDGET_AMOUNT=USD5 "${scripts}/install_cost_cap.sh"
refuses "a USD budget on an account billed in shekels" env FAKE_CURRENCY=ILS \
  "${scripts}/install_cost_cap.sh"
refuses "disable-billing live without confirmation" \
  env BUDGET_AMOUNT=5 KILL_SWITCH_MODE=disable-billing "${scripts}/install_cost_cap.sh"
fresh
"${scripts}/install_cost_cap.sh" >"${work}/out"
expect "the owner's budget: 10 a month (D60)" "budgets create .*--budget-amount 10 "
if grep -q "100% of 10 USD" "${work}/out" && grep -q "shuts ketoclub-backend down" "${work}/out"; then
  echo "  ok: says \$10 and that the switch shuts the service down"
else
  echo "  FAILED: the summary does not say 10 USD and shut down"
  failures=$((failures + 1))
fi
fresh
FAKE_CURRENCY=ILS BUDGET_CURRENCY=ILS BUDGET_AMOUNT=37 "${scripts}/install_cost_cap.sh" >/dev/null
expect "an amount in the account's own currency" "budgets create .*--budget-amount 37 "
fresh
BUDGET_AMOUNT=5 "${scripts}/install_cost_cap.sh" >/dev/null
expect "alerts at 50, 90 and 100%" "budgets create .*--threshold-rule percent=0.50 --threshold-rule percent=0.90 --threshold-rule percent=1.00"
expect "the budget counts this project, after credits" "budgets create .*--filter-projects projects/test-project --credit-types-treatment include-all-credits"
expect "the budget publishes to the topic" "budgets create .*--notifications-rule-pubsub-topic projects/test-project/topics/ketoclub-budget"
expect "it is built where a new project may build" "functions deploy ketoclub-cost-cap --project test-project --region europe-west1 .*TARGET_REGION=me-west1,"
expect "the switch listens on the topic" "functions deploy ketoclub-cost-cap .*--trigger-topic ketoclub-budget"
expect "the switch closes the service, for real" "functions deploy .*KILL_SWITCH_MODE=close-service,KILL_SWITCH_DRY_RUN=false,"
expect "the switch may change only the service" "run services add-iam-policy-binding ketoclub-backend .*--role roles/run.admin"
fresh
FAKE_BUDGET="billingAccounts/AAAAAA-BBBBBB-CCCCCC/budgets/b-1" BUDGET_AMOUNT=7.50 \
  "${scripts}/install_cost_cap.sh" >/dev/null
expect "an existing budget is updated" "budgets update b-1 .*--budget-amount 7.50 "
fresh
refuses "a limit that watches another project is not taken from it" env \
  FAKE_BUDGET="billingAccounts/AAAAAA-BBBBBB-CCCCCC/budgets/b-1" FAKE_BUDGET_PROJECT=987654321 \
  "${scripts}/install_cost_cap.sh"
absent "nor is a second 10 dollars made beside it" "budgets (create|update)|functions deploy"
check "and it names that project" grep -q "projects/987654321" "${work}/out"
fresh
BUDGET_AMOUNT=5 KILL_SWITCH_MODE=disable-billing KILL_SWITCH_DRY_RUN=true \
  "${scripts}/install_cost_cap.sh" >/dev/null
expect "disable-billing gets Project Billing Manager" "add-iam-policy-binding test-project .*roles/billing.projectManager"
expect "disable-billing installs in dry run" "KILL_SWITCH_MODE=disable-billing,KILL_SWITCH_DRY_RUN=true,"

fresh
FAKE_CHANNEL="projects/test-project/notificationChannels/c-1" BUDGET_AMOUNT=5 \
  "${scripts}/install_cost_cap.sh" >/dev/null
expect "the budget also emails the owner's channel" "budgets create .*--notifications-rule-monitoring-notification-channels projects/test-project/notificationChannels/c-1"
fresh
BUDGET_AMOUNT=5 "${scripts}/install_cost_cap.sh" >/dev/null
absent "no channel yet: the budget names none" "budgets create .*--notifications-rule-monitoring-notification-channels"

echo "== alerts_setup.sh"
address="alerts-owner@example.org"
fresh
refuses "no address" "${scripts}/alerts_setup.sh"
refuses "not an address" "${scripts}/alerts_setup.sh" "not an address"
refuses "no gcloud beta" env FAKE_NO_BETA=1 "${scripts}/alerts_setup.sh" "${address}"
fresh
"${scripts}/alerts_setup.sh" "${address}" >/dev/null 2>"${work}/err"
expect "enables Monitoring and Logging" "services enable .*monitoring.googleapis.com logging.googleapis.com"
expect "creates the email channel from a file" "beta monitoring channels create --project test-project --channel-content-from-file .*channel.json"
expect "the channel is an email channel" '"type": "email"'
expect "the channel holds the address" "\"email_address\": \"${address}\""
absent "the address is on no command line" "^gcloud .*${address}"
expect "the admin-block policy is created" "policies create --project test-project --policy-from-file .*admin-blocked.json"
expect "the 429 policy is created" "policies create --project test-project --policy-from-file .*too-many-429.json"
expect "the 5xx policy is created" "policies create --project test-project --policy-from-file .*too-many-5xx.json"
expect "admin blocks are matched in the service's log" 'conditionMatchedLog'
expect "on the admin-block text or event" 'textPayload:\\"admin blocked\\" OR jsonPayload.event=\\"admin blocked\\"'
expect "at most one admin-block email in 5 minutes" '"period": "300s"'
expect "429s are counted by Cloud Run" 'metric.type=\\"run.googleapis.com/request_count\\" AND metric.labels.response_code=\\"429\\"'
expect "more than 100" '"thresholdValue": 100,'
expect "5xx are counted by class" 'metric.labels.response_code_class=\\"5xx\\"'
expect "more than 20" '"thresholdValue": 20,'
expect "in 5 minutes" '"alignmentPeriod": "300s"'
expect "each policy emails the new channel" '"projects/test-project/notificationChannels/c-new"'
expect "enables Cloud Scheduler" "services enable .*cloudscheduler.googleapis.com"
expect "the report policy is created" "policies create --project test-project --policy-from-file .*report-received.json"
expect "the overdue policy is created" "policies create --project test-project --policy-from-file .*queue-overdue.json"
expect "reports are matched on their warning line" 'severity>=WARNING AND \(textPayload:\\"moderation report received\\"'
expect "overdue items are matched on their warning line" 'textPayload:\\"moderation overdue items\\"'
expect "the reminder job is created, daily, against the service" "scheduler jobs create http ketoclub-moderation-reminder --project test-project --location europe-west1 --schedule 0 9 \\* \\* \\* --time-zone Asia/Jerusalem --uri https://ketoclub-backend-123456789.me-west1.run.app/v1/moderation/overdue-check --http-method POST"
absent "no budget yet: none updated" "budgets update"
if grep -q "install_cost_cap.sh" "${work}/err"; then
  echo "  ok: says to install the cap"
else
  echo "  FAILED: no word about the missing budget"
  failures=$((failures + 1))
fi
absent "no test line unless asked" "logging write"
fresh
FAKE_CHANNEL="projects/test-project/notificationChannels/c-1" \
  FAKE_POLICY="projects/test-project/alertPolicies/p-1" \
  FAKE_BUDGET="billingAccounts/AAAAAA-BBBBBB-CCCCCC/budgets/b-1" \
  ALERT_EMAIL="${address}" ALERT_TEST=yes "${scripts}/alerts_setup.sh" >/dev/null
expect "an existing channel is updated" "beta monitoring channels update projects/test-project/notificationChannels/c-1 .*--channel-content-from-file"
absent "no second channel" "beta monitoring channels create"
expect "existing policies are updated" "policies update projects/test-project/alertPolicies/p-1 .*--policy-from-file"
absent "no second policy" "policies create"
expect "the reminder job is created when there is none" "scheduler jobs create http ketoclub-moderation-reminder"
expect "the budget emails the channel, and keeps its topic" "budgets update b-1 .*--notifications-rule-pubsub-topic projects/test-project/topics/ketoclub-budget --notifications-rule-monitoring-notification-channels projects/test-project/notificationChannels/c-1$"
expect "a test admin-block line, when asked" "logging write ketoclub-alert-test admin blocked \(a test from alerts_setup.sh\) .*--monitored-resource-type cloud_run_revision .*service_name=ketoclub-backend"
absent "the address is on no command line" "^gcloud .*${address}"
fresh
FAKE_REMINDER_JOB=1 ALERT_EMAIL="${address}" "${scripts}/alerts_setup.sh" >/dev/null
expect "an existing reminder job is updated" "scheduler jobs update http ketoclub-moderation-reminder"
absent "no second reminder job" "scheduler jobs create"

fresh
FAKE_NO_SERVICE=1 FAKE_NO_COUNT=1 "${scripts}/alerts_setup.sh" "${address}" >/dev/null 2>"${work}/err"
expect "before the server, a refused count alert does not stop the others" "policies create .*queue-overdue.json"
check "it says to come back" grep -q "after the first upload" "${work}/err"
refuses "with a server, it is an error" env FAKE_NO_COUNT=1 "${scripts}/alerts_setup.sh" "${address}"

echo "== test_cost_cap.sh"
fresh
"${scripts}/test_cost_cap.sh" >/dev/null
expect "publishes an over-budget notification" 'pubsub topics publish ketoclub-budget .*"costAmount":2.00,.*"budgetAmount":1.00'
expect "reopens the service after the test" "run services add-iam-policy-binding ketoclub-backend .*--member allUsers --role roles/run.invoker"
fresh
refuses "a switch that does not close the server fails the test" \
  env FAKE_NEVER_CLOSES=1 "${scripts}/test_cost_cap.sh"
check "and it says to close it by hand now" grep -qF \
  "gcloud run services remove-iam-policy-binding ketoclub-backend --region me-west1 --project test-project --member allUsers --role roles/run.invoker" \
  "${work}/out"
fresh
refuses "a server that does not answer is not a closed one" \
  env FAKE_TIMES_OUT=1 "${scripts}/test_cost_cap.sh"
check "and it still says how to close it by hand" grep -qF "Close the server by hand NOW" "${work}/out"
fresh
refuses "a live disable-billing switch is not tested" \
  env FAKE_MODE=disable-billing "${scripts}/test_cost_cap.sh"

echo "== cloud_setup.sh (#834)"
entry="${scripts}/../cloud_setup.sh"
export FAKE_STATE="${work}/state"
hf_token="hf_setupTestTokenNotReal987654321"
# What a person would type or export. No real name is here.
who=(PROJECT_ID=test-server WEB_PROJECT=test-web GITHUB_REPO=example/app
  ALERT_EMAIL="${address}" MODEL_BUNDLE_TOKEN="${hf_token}" FAKE_NO_SERVICE=1)
answers() { for ((n = 0; n < $1; n++)); do echo yes; done; }
# The first thing each of the seven steps makes, in the order they must run.
firsts=(
  "projects create test-server"
  "billing budgets create"
  "artifacts repositories create"
  "firestore databases create"
  "monitoring channels create"
  "workload-identity-pools create github"
  "projects create test-web"
)
# Every command that changes something at Google.
changes="^gcloud .*(^| )(create|create-oidc|update|update-oidc|enable|link|deploy|undelete|delete|add-iam-policy-binding|add-invoker-policy-binding|set-cleanup-policies) "

fresh
: >"${FAKE_STATE}"
answers 7 | env "${who[@]}" "${entry}" >"${work}/out" 2>"${work}/err" ||
  check "it runs to the end" false
in_order "one command runs every step in order" "${firsts[@]}"
in_order "the limit and its switch come before anything billable" \
  "billing projects link test-server --billing-account AAAAAA-BBBBBB-CCCCCC" \
  "billing budgets create .*--budget-amount 10 " \
  "functions deploy ketoclub-cost-cap .*KILL_SWITCH_MODE=close-service,KILL_SWITCH_DRY_RUN=false," \
  "functions add-invoker-policy-binding" \
  "artifacts repositories create" "firestore databases create" "secrets create"
absent "it deploys no server and no web app" "gcloud run deploy|^firebase |^docker "
condition="assertion.repository=='example/app' && assertion.environment=='production' && assertion.event_name=='workflow_dispatch' && assertion.workflow_ref.startsWith('example/app/.github/workflows/deploy.yml@')"
check "Google trusts this repository's approved deploys only" grep -qE -- \
  "providers create-oidc ketoclub .*--issuer-uri https://token.actions.githubusercontent.com .*--attribute-condition ${condition//[()]/.}\$" "${FAKE_LOG}"
expect "GitHub may act as the deploy account" "service-accounts add-iam-policy-binding ketoclub-deployer@test-server.iam.gserviceaccount.com .*--member principalSet://iam.googleapis.com/projects/123456789/locations/global/workloadIdentityPools/github/attribute.repository/example/app --role roles/iam.workloadIdentityUser"
expect "which may upload the web app" "projects add-iam-policy-binding test-web --member serviceAccount:ketoclub-deployer@test-server.iam.gserviceaccount.com --role roles/firebasehosting.admin"
expect "and read the model's download key" "secrets add-iam-policy-binding ketoclub-model-bundle-token .*--role roles/secretmanager.secretAccessor"
expect "with the roles Firebase's upload tool needs" "projects add-iam-policy-binding test-web .*--role roles/serviceusage.apiKeysViewer"
expect "and its APIs on where the deploy account lives" "services enable --project test-server firebase.googleapis.com firebasehosting.googleapis.com"
absent "the web project is never linked to a card" "billing projects link test-web"
expect "the contact form's database is in the project with no card (D102)" "firestore databases create --project test-web --database \(default\) --location me-west1 --type firestore-native --delete-protection"
expect "with its own rules" "curl .*--data @.*ruleset.json https://firebaserules.googleapis.com/v1/projects/test-web/rulesets"
check "which let anyone send and nobody read" grep -q "allow create: if id.matches" "${FAKE_STATE}.rules-test-web"
absent "GitHub cannot read the messages" "binding test-web .*(datastore|owner|editor|viewer )"
check "the key is on no command line or screen" nowhere "${hf_token}"
absent "nor is the address on a command line" "^gcloud .*${address}"
check "each step says what it can cost" test "$(grep -c '^Can it cost money?' "${work}/out")" = 7
for text in "Required reviewers" "only the last 10 uploads" "GCP_PROJECT_ID = test-server" "WEB_PROJECT_ID = test-web" "KETOCLUB_MAP_TILE_ALT_URLS = https://basemaps.cartocdn.com" \
  "GCP_WIF_PROVIDER = projects/123456789/locations/global/workloadIdentityPools/github/providers/ketoclub" \
  "GCP_DEPLOY_SA = ketoclub-deployer@test-server.iam.gserviceaccount.com"; do
  check "the last list says: ${text}" last_list_says "${text}"
done

cp "${FAKE_STATE}" "${work}/state.full"
fresh
env "${who[@]}" "${entry}" </dev/null >"${work}/out" 2>&1
absent "a second run changes nothing" "${changes}"
check "and asks nothing" test "$(grep -c 'Already done' "${work}/out")" = 7
fresh
sed -i 's/4000/5000/' "${FAKE_STATE}.rules-test-web"
answers 1 | env "${who[@]}" "${entry}" >"${work}/out" 2>&1
expect "other rules on the contact form are put right" "curl .*--request PATCH .*/projects/test-web/releases/cloud.firestore$"
check "and only they are left to do" test "$(grep -c 'Already done' "${work}/out")" = 6
absent "with no second database" "firestore databases create"
fresh
env "${who[@]}" BUDGET_AMOUNT=99 "${entry}" </dev/null >/dev/null 2>&1
absent "nor does it touch a budget that is there" "${changes}"

fresh
sed -i '/too-many-/d' "${FAKE_STATE}"
env "${who[@]}" "${entry}" </dev/null >"${work}/out" 2>&1
check "before the first upload, missing count alerts are no unfinished step" \
  test "$(grep -c 'Already done' "${work}/out")" = 7
fresh
env "${who[@]}" FAKE_NO_SERVICE= FAKE_REMINDER_JOB=1 "${entry}" </dev/null >"${work}/out" 2>&1
check "after it, they are" test "$(grep -c 'Already done' "${work}/out")" = 4

for once in "billing projects link" "billing budgets create" "functions deploy" \
  "projects add-iam-policy-binding" "firestore databases create" "secrets add-iam-policy-binding"; do
  fresh
  : >"${FAKE_STATE}"
  code=0
  answers 7 | env "${who[@]}" FAKE_FAIL_ONCE="${once}" "${entry}" >/dev/null 2>&1 || code=$?
  check "a new project that is slow once does not stop it (${once})" test "${code}" = 0
done

fresh
: >"${FAKE_STATE}"
refuses "a mistyped name does not start a second setup" env "${who[@]}" \
  FAKE_OTHER_PROJECT="$(printf 'komeet-first\tKomeet')" "${entry}"
absent "before anything is made" "${changes}"
check "and it says the name to give" grep -q "komeet-first" "${work}/out"
fresh
refuses "37 shekels typed as 370 is refused" bash -c \
  'printf "yes\n370\nyes\n" | env "$@"' _ "${who[@]}" FAKE_CURRENCY=ILS "${entry}"
absent "so there is no such limit" "billing budgets create"

for ((yes = 0; yes < 7; yes++)); do
  fresh
  : >"${FAKE_STATE}"
  code=0
  { answers "${yes}"; echo no; } | env "${who[@]}" "${entry}" >"${work}/out" 2>&1 || code=$?
  made=0
  for ((n = 0; n < 7; n++)); do
    if grep -qE -- "${firsts[n]}" "${FAKE_LOG}"; then made=$((made + 1)); fi
  done
  check "no at step $((yes + 1)): ${yes} step(s) made, then a clean stop" \
    test "${code}:${made}:$(grep -c '^Stopped' "${work}/out")" = "0:${yes}:1"
  if ((yes == 0)); then absent "no at the first step: nothing at all" "${changes}"; fi
done
fresh
answers 1 | env "${who[@]}" "${entry}" >"${work}/out" 2>&1
expect "after a no, the next run goes on" "projects create test-web"
fresh
: >"${FAKE_STATE}"
printf 'y\n' | env "${who[@]}" "${entry}" >/dev/null 2>&1
absent "only a whole yes is a yes" "${changes}"
fresh
env "${who[@]}" "${entry}" </dev/null >/dev/null 2>&1
absent "no answer is a no" "${changes}"

fresh
refuses "a limit that is not there stops it before anything billable" bash -c \
  'printf "yes\nyes\nyes\nyes\n" | env "$@"' _ "${who[@]}" FAKE_NO_FUNCTION=1 "${entry}"
absent "so nothing billable was made" "artifacts repositories create|firestore databases create"
fresh
: >"${FAKE_STATE}"
refuses "nor does it go on when the switch cannot hear the budget" bash -c \
  'printf "yes\nyes\nyes\nyes\n" | env "$@"' _ "${who[@]}" FAKE_NO_PUBLISHER=1 "${entry}"
absent "nothing billable again" "artifacts repositories create|firestore databases create"
fresh
: >"${FAKE_STATE}"
refuses "a switch that only pretends is refused" env "${who[@]}" KILL_SWITCH_DRY_RUN=true "${entry}"
absent "before anything" "${changes}"

for billing in linked closed unreadable; do
  fresh
  : >"${FAKE_STATE}"
  refuses "a new web project with a card stops it (${billing})" bash -c \
    'printf "yes\nyes\nyes\nyes\nyes\nyes\nyes\n" | env "$@"' _ "${who[@]}" FAKE_WEB_BILLING="${billing}" "${entry}"
  absent "and nothing is set up in it" "services enable --project test-web|binding test-web"
done
fresh
: >"${FAKE_STATE}"
refuses "a web project that already has a card stops it at the start" \
  env "${who[@]}" FAKE_PROJECTS=test-web FAKE_WEB_BILLING=linked "${entry}"
absent "before anything is made" "${changes}"
fresh
cp "${work}/state.full" "${FAKE_STATE}"
refuses "a card added to the web project later stops the next run" \
  env "${who[@]}" FAKE_WEB_BILLING=linked "${entry}"
refuses "one project cannot be both" env "${who[@]}" WEB_PROJECT=test-server "${entry}"
refuses "a repository name that is none" env "${who[@]}" GITHUB_REPO="a/b' || 'x'=='x" "${entry}"

fresh
answers 1 | env "${who[@]}" FAKE_CONDITION="assertion.repository=='example/app'" "${entry}" >/dev/null 2>&1
check "a looser condition is put right" grep -qE -- \
  "providers update-oidc ketoclub .*--attribute-condition ${condition//[()]/.}\$" "${FAKE_LOG}"

fresh
: >"${FAKE_STATE}"
refuses "a step that breaks stops the script" bash -c \
  'printf "yes\nyes\nyes\nyes\nyes\n" | env "$@"' _ "${who[@]}" FAKE_FAIL="firestore databases create" "${entry}"
absent "later steps wait" "monitoring channels create"
fresh
cp "${work}/state.full" "${FAKE_STATE}"
sed -i '/^firestore databases create --project test-web /d' "${FAKE_STATE}"
refuses "Google will not make the contact form's database without a card" bash -c \
  'echo yes | env "$@"' _ "${who[@]}" FAKE_FAIL="firestore databases create --project test-web" "${entry}"
check "it says how to make it by hand" grep -q "console.firebase.google.com/project/test-web/firestore" "${work}/out"
absent "and gives the project no card" "billing projects link test-web"
fresh
: >"${FAKE_STATE}"
answers 3 | env "${who[@]}" "${entry}" >/dev/null 2>&1
fresh
answers 4 | env "${who[@]}" "${entry}" >/dev/null 2>&1
in_order "the next run goes on from there" "${firsts[@]:3}"
absent "and makes nothing twice" "projects create test-server|budgets create|repositories create"

fresh
: >"${FAKE_STATE}"
printf '%s\n' test-server test-web example/app yes 37 yes yes yes "${address}" yes yes yes |
  env -u PROJECT_ID -u WEB_PROJECT -u GITHUB_REPO -u ALERT_EMAIL -u MODEL_BUNDLE_TOKEN \
    FAKE_NO_SERVICE=1 FAKE_CURRENCY=ILS "${entry}" >"${work}/out" 2>&1
expect "everything can be typed; the limit is in the account's money" "budgets create .*--budget-amount 37 "
expect "up to the last step" "projects add-iam-policy-binding test-web"
fresh
: >"${FAKE_STATE}"
answers 7 | env "${who[@]}" MODEL_BUNDLE_TOKEN= "${entry}" >"${work}/out" 2>&1
absent "without Keton no download key is asked for or kept" "secrets create|model-bundle-token .*--role"
check "the last list names the dish reader's key" last_list_says "docs/LAUNCH_SETUP.md, steps 8 to 10"
fresh
env "${who[@]}" MODEL_BUNDLE_TOKEN= "${entry}" </dev/null >"${work}/out" 2>&1
check "and nothing is left unfinished" test "$(grep -c 'Already done' "${work}/out")" = 7
echo "secrets create ketoclub-anthropic-api-key --data-file=-" >>"${FAKE_STATE}"
fresh
answers 1 | env "${who[@]}" MODEL_BUNDLE_TOKEN= "${entry}" >"${work}/out" 2>&1
expect "a model's key made later: GitHub may see that it is there" "secrets add-iam-policy-binding ketoclub-anthropic-api-key .*--member serviceAccount:ketoclub-deployer@.*--role roles/secretmanager.viewer"
expect "and the server may read it" "secrets add-iam-policy-binding ketoclub-anthropic-api-key .*--member serviceAccount:ketoclub-backend@.*--role roles/secretmanager.secretAccessor"
absent "GitHub may not" "anthropic-api-key .*ketoclub-deployer@.*secretAccessor"
unset FAKE_STATE

if ((failures)); then
  echo "${failures} smoke check(s) failed"
  exit 1
fi
echo "All smoke checks passed."
