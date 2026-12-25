#!/usr/bin/env bash
# Deploys (or redeploys) the backend to Cloud Run with the cap's settings
# (#666): at most one instance, none when idle, CPU only while a request is
# served. Run from Cloud Shell after build_image.sh.
#
#   deploy/cloud-run/deploy_service.sh            # the image build_image.sh pushed last
#   IMAGE=<full image url> deploy/cloud-run/deploy_service.sh
#
# Optional environment (defaults in config.sh):
#   WEB_DOMAIN          the web build's custom domain; the browser origins
#                       admitted are then the Firebase Hosting site
#                       (WEB_PROJECT) and this domain (D65)
#   CORS_ORIGIN_REGEX   replaces those origins whole
#   APP_CHECK_MODE      monitor (the default at launch, D60), enforce-writes
#                       or off
#   FIREBASE_PROJECT_ID the Firebase project (this project by default);
#                       empty needs APP_CHECK_MODE=off
#   EXTRA_ALLOWED_HOSTS a custom domain to admit beside the run.app hosts
#   FACTS_ENGINE        off (the default); model: dish facts from the paid
#                       model FACTS_MODEL; photos: the model marked
#                       reads_photos in prices.json copies the dishes off
#                       photographs of menus (D107); or model+photos. FACTS_MONTHLY_BUDGET_USD a month at
#                       most (D64); its key must be in Secret Manager,
#                       unless this project itself reaches it (D75)
#   HISTORY_SYNC        true, or false (the default): the history sync
#                       (D104). Needs FIREBASE_PROJECT_ID, and the owner's
#                       yes first (docs/DEPLOY_CLOUD_RUN.md, section 17)
#
# A redeploy makes the service public again (--allow-unauthenticated): if
# the kill switch closed it, read docs/DEPLOY_CLOUD_RUN.md, "Reopening",
# before running this.
set -euo pipefail
# shellcheck source=lib.sh
source "$(dirname "$0")/lib.sh"
require_project

image="${IMAGE:-}"
if [[ -z "${image}" && -f "${DEPLOY_DIR}/.last_image" ]]; then
  image="$(cat "${DEPLOY_DIR}/.last_image")"
fi
[[ -n "${image}" ]] || die "no image: run build_image.sh first, or set IMAGE"
# The backend refuses to start on either mistake; stop before a revision
# that cannot serve is deployed.
case "${APP_CHECK_MODE}" in
off | monitor | enforce-writes) ;;
*) die "APP_CHECK_MODE must be off, monitor or enforce-writes" ;;
esac
if [[ "${APP_CHECK_MODE}" != "off" && -z "${FIREBASE_PROJECT_ID// /}" ]]; then
  die "APP_CHECK_MODE=${APP_CHECK_MODE} needs FIREBASE_PROJECT_ID; deploy with APP_CHECK_MODE=off to run without Firebase"
fi
case "${HISTORY_SYNC}" in
false) ;;
true)
  # It answers signed-in people only.
  [[ -n "${FIREBASE_PROJECT_ID// /}" ]] || die "HISTORY_SYNC=true needs FIREBASE_PROJECT_ID"
  ;;
*) die "HISTORY_SYNC must be true, false or unset" ;;
esac
facts_pairs=()
paid_models=()
case "${FACTS_ENGINE}" in
off) ;;
model | photos | model+photos)
  [[ "${FACTS_MONTHLY_BUDGET_USD}" =~ ^[0-9]+(\.[0-9]+)?$ ]] ||
    die "FACTS_MONTHLY_BUDGET_USD must be a number of US dollars, such as 7"
  awk -v a="${FACTS_MONTHLY_BUDGET_USD}" -v b="${FACTS_BUDGET_CEILING_USD}" \
    'BEGIN { exit !(a + 0 <= b + 0) }' ||
    die "FACTS_MONTHLY_BUDGET_USD may be at most ${FACTS_BUDGET_CEILING_USD}: the owner's limit is 10 dollars a month for everything (D65)"
  if [[ "${FACTS_ENGINE}" == *photos* ]]; then
    photo_model="$(photo_model_name)" ||
      die "exactly one model in backend/app/facts_model/prices.json must have reads_photos"
    paid_models+=("${photo_model}")
  fi
  if [[ "${FACTS_ENGINE}" == *model* ]]; then
    paid_models+=("${FACTS_MODEL}")
  fi
  variables=""
  for paid in "${paid_models[@]}"; do
    variables+=" $(facts_model_variables "${paid}")" ||
      die "FACTS_ENGINE=${FACTS_ENGINE} needs FACTS_MODEL, a name in backend/app/facts_model/prices.json; '${paid}' is not one"
  done
  for variable in $(tr ' ' '\n' <<<"${variables}" | awk '!seen[$0]++'); do
    secret="$(facts_secret_name "${variable}")"
    secret_exists "${secret}" ||
      die "FACTS_ENGINE=${FACTS_ENGINE} needs the secret ${secret} (${variable}); docs/DEPLOY_CLOUD_RUN.md, section 18, says how to make it"
    facts_pairs+=("${variable}=${secret}")
  done
  ;;
*) die "FACTS_ENGINE must be off, model, photos or model+photos" ;;
esac
gcloud firestore databases describe --project "${PROJECT_ID}" \
  --database "${FIRESTORE_DATABASE}" >/dev/null 2>&1 ||
  die "no Firestore database ${FIRESTORE_DATABASE}: run firestore_setup.sh first"
in_project=false
for paid in "${paid_models[@]}"; do
  if facts_model_in_project "${paid}"; then in_project=true; fi
done
if [[ "${in_project}" == true ]]; then
  # No key: the service signs with its own identity, which gets one
  # permission (D75). Granted once, by hand: the GitHub deploys' account may
  # read the project's roles, not change them (section 17).
  caller_role="projects/${PROJECT_ID}/roles/ketoclubModelCaller"
  if ! has_role "serviceAccount:${RUNTIME_SA}" "${caller_role}" \
    projects get-iam-policy "${PROJECT_ID}"; then
    say "the service may ask a hosted model, and nothing else of it (ketoclubModelCaller)"
    gcloud services enable --project "${PROJECT_ID}" aiplatform.googleapis.com
    caller_role="$(ensure_model_caller_role "${PROJECT_ID}")"
    grant_project_role "serviceAccount:${RUNTIME_SA}" "${caller_role}"
  fi
fi

# The hosts the backend's Host check admits (ALLOWED_HOSTS, #271): the
# deterministic run.app URL, every URL the service already has, and any
# custom domain.
hosts="${SERVICE}-$(project_number).${REGION}.run.app"
service_urls() {
  local described
  described="$(gcloud run services describe "${SERVICE}" --project "${PROJECT_ID}" \
    --region "${REGION}" --format json 2>/dev/null)" || return 0 # not deployed yet
  python3 -c '
import json, sys
from urllib.parse import urlparse
service = json.load(sys.stdin)
urls = [service.get("status", {}).get("url", "")]
annotation = service.get("metadata", {}).get("annotations", {}).get("run.googleapis.com/urls")
if annotation:
    urls += json.loads(annotation)
print(",".join(sorted({urlparse(u).hostname for u in urls if u})))
' <<<"${described}"
}
existing="$(service_urls)"
extra="${EXTRA_ALLOWED_HOSTS:-}"
for host in ${existing//,/ } ${extra//,/ }; do
  [[ ",${hosts}," == *",${host},"* ]] || hosts="${hosts},${host}"
done

# Container settings. Secrets are mounted from Secret Manager, never put
# here. Every value is the backend's own setting (backend/README.md).
env_file="$(mktemp)"
trap 'rm -f "${env_file}"' EXIT
{
  if [[ "${image}" == *-nobundle ]]; then
    echo "CLASSIFIER_ENGINE: 'off'"
  else
    echo "CLASSIFIER_ENGINE: 'keton'"
    echo "MODEL_BUNDLE_PATH: $(yaml_quote "${BUNDLE_PATH_IN_IMAGE}")"
    echo "MODEL_BUNDLE_VERSION: $(yaml_quote "${BUNDLE_VERSION}")"
    echo "MODEL_BUNDLE_SHA256: $(yaml_quote "${BUNDLE_SHA256}")"
  fi
  # One vCPU: one thread (#532). One dish a run and one inference at a time
  # are constants of the backend (#552, D74).
  echo "MODEL_THREADS: '1'"
  # The second pass (D38) runs after the answer is sent; with CPU only
  # during requests it would barely run, so it is off here. Open decision.
  echo "KETON_BACKGROUND_TAIL: 'false'"
  # The store is Firestore (D47): the menus, the map, the analysis cache
  # and Keton's prediction log (90 days, TTL) outlive the instance.
  echo "STORE_BACKEND: 'firestore'"
  echo "FIRESTORE_PROJECT: $(yaml_quote "${PROJECT_ID}")"
  echo "FIRESTORE_DATABASE: $(yaml_quote "${FIRESTORE_DATABASE}")"
  echo "PREDICTION_LOG_ENABLED: 'true'"
  # Menu-store writes, every client together, inside Firestore's free
  # 20,000 writes a day (D56, D60).
  echo "MENU_STORE_WRITES_PER_HOUR: '${MENU_STORE_WRITES_PER_HOUR}'"
  echo "MENU_STORE_WRITES_PER_DAY: '${MENU_STORE_WRITES_PER_DAY}'"
  echo "TESSERACT_CMD: 'tesseract'"
  echo "ALLOWED_HOSTS: $(yaml_quote "${hosts}")"
  # The web build on Firebase Hosting and its custom domain (D65).
  echo "CORS_ORIGIN_REGEX: $(yaml_quote "${CORS_ORIGIN_REGEX}")"
  # Sign-in and App Check tokens are checked against this project (D50,
  # D52); App Check counts at launch and refuses nothing (D60).
  echo "FIREBASE_PROJECT_ID: $(yaml_quote "${FIREBASE_PROJECT_ID}")"
  echo "APP_CHECK_MODE: $(yaml_quote "${APP_CHECK_MODE}")"
  # The map's tile source the app is told (D63); empty keeps the app's own.
  echo "MAP_TILE_URL_TEMPLATE: $(yaml_quote "${MAP_TILE_URL_TEMPLATE}")"
  echo "MAP_TILE_ATTRIBUTION: $(yaml_quote "${MAP_TILE_ATTRIBUTION}")"
  # Dish facts from a paid model (D64); its key, if it has one, is a secret, below.
  echo "FACTS_ENGINE: $(yaml_quote "${FACTS_ENGINE}")"
  echo "FACTS_MODEL: $(yaml_quote "${FACTS_MODEL}")"
  echo "FACTS_MONTHLY_BUDGET_USD: $(yaml_quote "${FACTS_MONTHLY_BUDGET_USD}")"
  # The history sync (D104).
  echo "HISTORY_SYNC: $(yaml_quote "${HISTORY_SYNC}")"
} >"${env_file}"

secrets=()
# The prediction log needs no secret since D47: it is in Firestore.
secret_pairs=("ADMIN_TOKEN=${ADMIN_TOKEN_SECRET}" ${facts_pairs[@]+"${facts_pairs[@]}"})
for pair in "${secret_pairs[@]}"; do
  secret="${pair#*=}"
  if secret_exists "${secret}"; then
    # Granted once: the GitHub deploys' account may read a secret's policy,
    # not change it (docs/DEPLOY_CLOUD_RUN.md section 17).
    if ! gcloud secrets get-iam-policy "${secret}" --project "${PROJECT_ID}" \
      --flatten 'bindings[].members' --format 'value(bindings.members)' \
      --filter 'bindings.role=roles/secretmanager.secretAccessor' |
      grep --fixed-strings --line-regexp --quiet "serviceAccount:${RUNTIME_SA}"; then
      gcloud secrets add-iam-policy-binding "${secret}" --project "${PROJECT_ID}" \
        --member "serviceAccount:${RUNTIME_SA}" \
        --role roles/secretmanager.secretAccessor --format none
    fi
    secrets+=("${pair}:latest")
  else
    echo "secret ${secret} not found: ${pair%%=*} keeps its default"
  fi
done
secret_flags=()
if ((${#secrets[@]})); then
  secret_flags=(--set-secrets "$(
    IFS=,
    echo "${secrets[*]}"
  )")
else
  secret_flags=(--clear-secrets)
fi

say "deploying ${image}"
# Cloud Run's own request log keeps every caller's IP and full URL (#706).
# The owner turned it off (2026-12-16, D60): the _Default sink drops it, so
# it is never stored. The service's own stdout/stderr lines (the admin-block
# alert matches them) are kept, and the 429/5xx alerts read the
# request_count metric, which an exclusion does not touch.
request_log_filter='resource.type="cloud_run_revision" AND log_id("run.googleapis.com/requests")'
exclusions="$(gcloud logging sinks describe _Default --project "${PROJECT_ID}" \
  --format 'value(exclusions.name)' 2>/dev/null || true)"
if [[ "${exclusions}" == *"${REQUEST_LOG_EXCLUSION}"* ]]; then
  say "the request log is already excluded (${REQUEST_LOG_EXCLUSION})"
else
  say "excluding Cloud Run's request log from storage (#706)"
  gcloud logging sinks update _Default --project "${PROJECT_ID}" \
    --add-exclusion "name=${REQUEST_LOG_EXCLUSION},filter=${request_log_filter}"
fi

gcloud run deploy "${SERVICE}" \
  --project "${PROJECT_ID}" \
  --region "${REGION}" \
  --image "${image}" \
  --service-account "${RUNTIME_SA}" \
  --cpu "${CPU}" \
  --memory "${MEMORY}" \
  --concurrency "${CONCURRENCY}" \
  --timeout "${REQUEST_TIMEOUT}" \
  --min-instances "${MIN_INSTANCES}" \
  --max-instances "${MAX_INSTANCES}" \
  --max "${MAX_INSTANCES}" \
  --cpu-throttling \
  --cpu-boost \
  --execution-environment gen2 \
  --ingress all \
  --allow-unauthenticated \
  --env-vars-file "${env_file}" \
  "${secret_flags[@]}" \
  --labels app=ketoclub,cost-cap=on

# A first deploy can add a URL that was not known before it.
after="$(service_urls)"
missing=""
for host in ${after//,/ }; do
  [[ ",${hosts}," == *",${host},"* ]] || missing="${missing},${host}"
done
if [[ -n "${missing}" ]]; then
  say "admitting the new URL's host${missing}"
  gcloud run services update "${SERVICE}" --project "${PROJECT_ID}" \
    --region "${REGION}" --update-env-vars "^@^ALLOWED_HOSTS=${hosts}${missing}"
fi

url="$(gcloud run services describe "${SERVICE}" --project "${PROJECT_ID}" \
  --region "${REGION}" --format 'value(status.url)')"
say "health check (the first request starts an instance: allow a minute)"
# --fail: a refusal (a host missing from ALLOWED_HOSTS, a 503) stops here, so
# neither a person nor the workflow takes it for a finished deploy (#776).
# Asked again a few times first: public access takes a moment to reach
# every Google front end after a first deploy.
# wait_for_model: the server answers before Keton is loaded (D88), and has CPU
# to load it only while a request is open. One such request waits 45 s at most.
for _ in 1 2 3 4; do
  health="$(curl --silent --show-error --fail --max-time 240 \
    --retry 5 --retry-delay 10 --retry-all-errors "${url}/v1/health?wait_for_model=true")" ||
    die "the revision is deployed and does not answer ${url}/v1/health; read its log: gcloud run services logs read ${SERVICE} --region ${REGION}"
  [[ "${health}" =~ \"model_loading\":\ *true ]] || break
done
echo "${health}"
if [[ "${image}" != *-nobundle && ! "${health}" =~ \"model_configured\":\ *true ]]; then
  die "the revision is deployed without Keton (model_configured is not true), so every menu gets the rule engine; its log says why the bundle did not load"
fi
say "deployed: ${url}"
echo "Build the app with --dart-define=KETOCLUB_BACKEND_URL=${url}"
