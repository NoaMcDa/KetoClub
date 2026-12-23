#!/usr/bin/env bash
# Sets up everything Komeet needs at Google, in the right order (#834, D71).
# Run it in Google Cloud Shell, from the repository's folder:
#
#   deploy/cloud_setup.sh
#
# Before each step it says what it makes and whether that can ever cost
# money, and waits for a typed "yes". Any other answer stops it. The monthly
# spending limit and its off switch come before anything Google can charge
# for. It never uploads the server or the web app: that is the Deploy button
# (docs/DEPLOY_CLOUD_RUN.md, section 17). Run it again at any time: what is
# done is only looked at.
#
# What it needs it asks for, or takes from the environment. None of it is
# ever written into the repository:
#   PROJECT_ID           the server's Google project
#   WEB_PROJECT          the web app's own project, which never has a card
#   GITHUB_REPO          owner/name (else read from git)
#   BILLING_ACCOUNT      the billing account, when there are several
#   BUDGET_AMOUNT, BUDGET_CURRENCY   the limit, when not billed in dollars
#   ALERT_EMAIL          where the warnings go
#   MODEL_BUNDLE_TOKEN   the read key for Keton's files on Hugging Face
#
# Each step is four functions: ready_* looks whether it is done, ask_*
# collects its answers before anything is made, about_* explains it, make_*
# does it. A step is done when the last thing it makes is there.
# shellcheck disable=SC2329 # run_step calls the four by name
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"

stop() {
  printf '\nSTOPPED: %s\n' "$*" >&2
  exit 1
}

# Asks for a value into the variable $1, unless it is set. $2 is the
# question, $3 the answer when only Enter is pressed.
ask_for() {
  local name="$1" question="$2" default="${3:-}" value="${!1:-}"
  if [[ -z "${value}" ]]; then
    printf '%s%s: ' "${question}" "${default:+ [${default}]}"
    read -r value || true
    echo
    value="${value//[[:space:]]/}"
  fi
  printf -v "${name}" '%s' "${value:-${default}}"
  [[ -n "${!name}" ]] || stop "nothing was typed. Run the script again."
}

echo "Komeet: Google setup"
echo "Nothing is made until you type yes."
echo "Nothing is uploaded by this script."
echo
echo "It needs two project names (ids). New ones must be"
echo "names nobody at Google uses yet, like komeet-server-4821."
echo "If you ran this before, give the same names."
echo

command -v gcloud >/dev/null || stop "gcloud is missing. Use Google Cloud Shell."
chosen="$(gcloud config get-value project 2>/dev/null || true)"
ask_for PROJECT_ID "Name (id) of the server's project" "${chosen}"
ask_for WEB_PROJECT "Name (id) of the web app's project" "ketoclub-web"
origin="$(git -C "${here}" remote get-url origin 2>/dev/null || true)"
origin="$(sed -nE 's#^.*github\.com[:/]([^/]+/[^/]+)$#\1#p' <<<"${origin}")"
ask_for GITHUB_REPO "The GitHub repository, as owner/name" "${origin%.git}"

for id in "${PROJECT_ID}" "${WEB_PROJECT}"; do
  [[ "${id}" =~ ^[a-z][a-z0-9-]{4,28}[a-z0-9]$ ]] ||
    stop "'${id}' cannot be a project id. Use 6 to 30 small letters, digits and hyphens."
done
[[ "${PROJECT_ID}" != "${WEB_PROJECT}" ]] ||
  stop "the web app needs a project of its own, not the server's."
# It becomes part of the rule Google checks, so nothing but a plain name.
[[ "${GITHUB_REPO}" =~ ^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$ ]] ||
  stop "the GitHub repository must look like owner/name."
export PROJECT_ID WEB_PROJECT

# shellcheck source=cloud-run/lib.sh
source "${here}/cloud-run/lib.sh"
require_project
[[ "${KILL_SWITCH_MODE}" == "close-service" && "${KILL_SWITCH_DRY_RUN}" == "false" ]] ||
  stop "the off switch must be a real one. Remove KILL_SWITCH_MODE and KILL_SWITCH_DRY_RUN and run again."

readonly DEPLOYER="ketoclub-deployer"
readonly DEPLOYER_SA="${DEPLOYER}@${PROJECT_ID}.iam.gserviceaccount.com"
readonly POOL="github" PROVIDER="ketoclub"
readonly TOKEN_SECRET="ketoclub-model-bundle-token"
# GitHub puts these two in the pass it signs, the second only after the
# owner approved the run. Google refuses any other pass.
readonly WIF_CONDITION="assertion.repository=='${GITHUB_REPO}' && assertion.environment=='production'"
readonly DEPLOYER_ROLES=(roles/run.admin roles/artifactregistry.writer
  roles/logging.configWriter roles/datastore.viewer roles/browser)

project_exists() { gcloud projects describe "$1" --format 'value(projectNumber)' >/dev/null 2>&1; }

# --- The steps -----------------------------------------------------------------
total=7
current=""
finish() {
  local code=$?
  if ((code)) && [[ -n "${current}" ]]; then
    printf '\nStep %s did not finish. Nothing after it was made.\n' "${current}" >&2
    echo "Read the message above, then run the script again." >&2
    echo "It goes on from here. (New projects sometimes need 5 minutes.)" >&2
  fi
}
trap finish EXIT

run_step() {
  local number="$1" key="$2" title="$3" answer=""
  printf '\n----------------------------------------\n'
  printf 'STEP %s of %s: %s\n\n' "${number}" "${total}" "${title}"
  if ((number == total)); then web_has_no_card; fi
  if "ready_${key}"; then
    echo "Already done. Nothing to change."
    return
  fi
  if ((number > 2)) && ! ready_limit; then
    stop "the spending limit is not complete, so nothing more is made. Run the script again in a few minutes. If a warning above names a topic, see docs/DEPLOY_CLOUD_RUN.md, step 7."
  fi
  "ask_${key}"
  "about_${key}"
  printf '\nType yes to do it, or no to stop: '
  read -r answer || true
  echo
  answer="${answer//[[:space:]]/}"
  if [[ "${answer,,}" != "yes" ]]; then
    echo "Stopped. This step was not started."
    echo "Finished steps stay. Run the script again to go on."
    exit 0
  fi
  current="${number}"
  "make_${key}"
  current=""
}

# Step 1: the server's project and its card.
ready_server() { project_exists "${PROJECT_ID}" && [[ -n "$(billing_account 2>/dev/null)" ]]; }
ask_server() {
  local accounts
  [[ -z "${BILLING_ACCOUNT:-}" ]] || return 0
  accounts="$(gcloud billing accounts list --filter open=true \
    --format 'value(name.basename(),displayName)')"
  [[ -n "${accounts}" ]] ||
    stop "you have no billing account yet. Add your card at https://console.cloud.google.com/billing and run again."
  if [[ "${accounts}" == *$'\n'* ]]; then
    echo "Your billing accounts:"
    echo "${accounts}"
    ask_for BILLING_ACCOUNT "Copy the code of the one to use"
    [[ $'\n'"${accounts}" == *$'\n'"${BILLING_ACCOUNT}"$'\t'* ]] ||
      stop "that code is not in the list."
  else
    BILLING_ACCOUNT="${accounts%%$'\t'*}"
  fi
}
about_server() {
  echo "Makes: the project ${PROJECT_ID}, if it is not there,"
  echo "  and links your card's billing account to it."
  echo "  (${BILLING_ACCOUNT})"
  echo "Can it cost money? Not by itself. But from here on"
  echo "  Google can charge this card for what the project uses."
  echo "  So the spending limit is the next step."
}
make_server() {
  if ! project_exists "${PROJECT_ID}"; then
    gcloud projects create "${PROJECT_ID}" --name "Komeet"
  fi
  if [[ -z "$(billing_account)" ]]; then
    gcloud billing projects link "${PROJECT_ID}" \
      --billing-account "${BILLING_ACCOUNT#billingAccounts/}" --format none
  fi
}

# Step 2: the limit and its off switch. Complete only when the budget is
# there, it may tell the switch, and the switch runs for real.
ready_limit() {
  local account switch
  account="$(billing_account 2>/dev/null)" && [[ -n "${account}" ]] || return 1
  [[ -n "$(cap_budget "${account#billingAccounts/}" 2>/dev/null)" ]] || return 1
  has_role serviceAccount:billing-budget-alert@system.gserviceaccount.com \
    roles/pubsub.publisher pubsub topics get-iam-policy "${BUDGET_TOPIC}" \
    --project "${PROJECT_ID}" || return 1
  switch="$(gcloud functions describe "${KILL_SWITCH_FUNCTION}" \
    --project "${PROJECT_ID}" --region "${FUNCTION_REGION}" \
    --format 'value(state,serviceConfig.environmentVariables)' 2>/dev/null)" || return 1
  [[ "${switch}" == ACTIVE* && "${switch}" == *KILL_SWITCH_MODE=close-service* &&
    "${switch}" == *KILL_SWITCH_DRY_RUN=false* ]] || return 1
  has_role "serviceAccount:${CAP_SA}" roles/run.invoker \
    run services get-iam-policy "${KILL_SWITCH_FUNCTION}" \
    --project "${PROJECT_ID}" --region "${FUNCTION_REGION}"
}
ask_limit() {
  local account currency typed=""
  account="$(billing_account)"
  currency="$(gcloud billing accounts describe "${account#billingAccounts/}" \
    --format 'value(currencyCode)' 2>/dev/null || true)"
  if [[ -n "${currency}" && "${currency}" != "${BUDGET_CURRENCY}" ]]; then
    echo "Your account is billed in ${currency}."
    ask_for typed "How much is ${BUDGET_AMOUNT} ${BUDGET_CURRENCY} in ${currency}? Type a number"
    BUDGET_AMOUNT="${typed}"
    BUDGET_CURRENCY="${currency}"
  fi
  [[ "${BUDGET_AMOUNT}" =~ ^[0-9]+(\.[0-9]{1,2})?$ ]] ||
    stop "the limit must be a plain number, such as 10."
  export BUDGET_AMOUNT BUDGET_CURRENCY
}
about_limit() {
  echo "Makes: a limit of ${BUDGET_AMOUNT} ${BUDGET_CURRENCY} a month,"
  echo "  and an off switch. At the limit the switch closes the"
  echo "  server until you open it again. Nothing is deleted."
  echo "Can it cost money? The limit is free. The off switch"
  echo "  is a tiny program. Its use fits Google's free amounts,"
  echo "  so we expect 0, and a few cents at worst."
  echo "Good to know: Google counts some hours late, so a bad"
  echo "  month can pass the limit by a little."
}
make_limit() { "${here}/cloud-run/install_cost_cap.sh"; }

# Step 3: the server's own parts (setup.sh). Its last act is the role that
# deletes a sign-in.
ready_parts() {
  gcloud artifacts repositories describe "${REPOSITORY}" \
    --project "${PROJECT_ID}" --location "${REGION}" >/dev/null 2>&1 &&
    has_role "serviceAccount:${RUNTIME_SA}" \
      "projects/${FIREBASE_PROJECT_ID}/roles/ketoclubAccountDeleter" \
      projects get-iam-policy "${FIREBASE_PROJECT_ID}"
}
ask_parts() { :; }
about_parts() {
  echo "Makes: a place to keep the server's program, the"
  echo "  server's own account, and the services it needs."
  echo "Can it cost money? Yes, a little, later: storing the"
  echo "  program is free up to 0.5 GB, then about 10 cents"
  echo "  a GB a month. It is empty now, so 0 today."
}
make_parts() { "${here}/cloud-run/setup.sh"; }

# Step 4: the database (firestore_setup.sh). Its last act is the last field
# of firestore.indexes.json.
ready_database() {
  local last inherited
  gcloud firestore databases describe --project "${PROJECT_ID}" \
    --database "${FIRESTORE_DATABASE}" >/dev/null 2>&1 || return 1
  [[ -n "$(gcloud firestore backups schedules list --project "${PROJECT_ID}" \
    --database "${FIRESTORE_DATABASE}" --format 'value(name)' 2>/dev/null)" ]] || return 1
  last="$(python3 -c '
import json, sys
field = json.load(open(sys.argv[1], encoding="utf-8"))["fieldOverrides"][-1]
print(field["fieldPath"], field["collectionGroup"])
' "${DEPLOY_DIR}/firestore.indexes.json")" || return 1
  inherited="$(gcloud firestore indexes fields describe "${last% *}" \
    --project "${PROJECT_ID}" --database "${FIRESTORE_DATABASE}" \
    --collection-group "${last#* }" \
    --format 'value(indexConfig.usesAncestorConfig)' 2>/dev/null)" || return 1
  [[ "${inherited}" != "True" ]]
}
ask_database() { :; }
about_database() {
  echo "Makes: the database for menus and the map, closed to"
  echo "  everyone but the server, with a weekly backup."
  echo "Can it cost money? Yes, if many people use the app."
  echo "  Every day has a free amount: 50,000 reads and"
  echo "  20,000 writes. Backups cost cents. Empty, it is 0."
}
make_database() { "${here}/cloud-run/firestore_setup.sh"; }

# Step 5: the emails (alerts_setup.sh). The daily reminder needs the server's
# address, so it is made on a run after the first upload.
ready_emails() {
  local account
  [[ -n "$(owner_alert_channel)" ]] || return 1
  [[ -n "$(gcloud monitoring policies list --project "${PROJECT_ID}" \
    --filter "displayName=\"${ALERT_POLICY_PREFIX} review queue overdue\"" \
    --format 'value(name)' 2>/dev/null)" ]] || return 1
  account="$(billing_account)" || return 1
  [[ -n "$(gcloud billing budgets list --billing-account "${account#billingAccounts/}" \
    --billing-project "${PROJECT_ID}" --filter "displayName=${BUDGET_NAME}" \
    --format 'value(notificationsRule.monitoringNotificationChannels)' 2>/dev/null)" ]] || return 1
  if gcloud run services describe "${SERVICE}" --project "${PROJECT_ID}" \
    --region "${REGION}" --format 'value(metadata.name)' >/dev/null 2>&1; then
    gcloud scheduler jobs describe "${REMINDER_JOB_NAME}" --project "${PROJECT_ID}" \
      --location "${SCHEDULER_REGION}" >/dev/null 2>&1 || return 1
  fi
}
ask_emails() {
  ask_for ALERT_EMAIL "Your email address, for the warnings"
  [[ "${ALERT_EMAIL}" =~ ^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$ ]] ||
    stop "that is not an email address."
  export ALERT_EMAIL
}
about_emails() {
  echo "Makes: emails to ${ALERT_EMAIL}"
  echo "  at 50%, 90% and 100% of the limit, when the server"
  echo "  has trouble, and when someone reports a place."
  echo "Can it cost money? Free until at least September 2027."
  echo "  After that Google plans about 70 cents a month."
}
make_emails() { "${here}/cloud-run/alerts_setup.sh"; }

# Step 6: Google trusts GitHub, for approved uploads only.
wif_condition() {
  gcloud iam workload-identity-pools providers describe "${PROVIDER}" \
    --project "${PROJECT_ID}" --location global --workload-identity-pool "${POOL}" \
    --format 'value(attributeCondition)' 2>/dev/null
}
wif_member() {
  echo "principalSet://iam.googleapis.com/projects/$(project_number)/locations/global/workloadIdentityPools/${POOL}/attribute.repository/${GITHUB_REPO}"
}
secret_role() { has_role "serviceAccount:$2" "$3" secrets get-iam-policy "$1" --project "${PROJECT_ID}"; }
ready_github() {
  local role
  [[ "$(wif_condition)" == "${WIF_CONDITION}" ]] || return 1
  has_role "$(wif_member)" roles/iam.workloadIdentityUser \
    iam service-accounts get-iam-policy "${DEPLOYER_SA}" --project "${PROJECT_ID}" || return 1
  has_role "serviceAccount:${DEPLOYER_SA}" roles/iam.serviceAccountUser \
    iam service-accounts get-iam-policy "${RUNTIME_SA}" --project "${PROJECT_ID}" || return 1
  for role in "${DEPLOYER_ROLES[@]}"; do
    has_role "serviceAccount:${DEPLOYER_SA}" "${role}" \
      projects get-iam-policy "${PROJECT_ID}" || return 1
  done
  secret_role "${TOKEN_SECRET}" "${DEPLOYER_SA}" roles/secretmanager.secretAccessor || return 1
  if secret_exists "${ADMIN_TOKEN_SECRET}"; then
    secret_role "${ADMIN_TOKEN_SECRET}" "${DEPLOYER_SA}" roles/secretmanager.viewer &&
      secret_role "${ADMIN_TOKEN_SECRET}" "${RUNTIME_SA}" roles/secretmanager.secretAccessor
  fi
}
ask_github() { :; }
about_github() {
  echo "Makes: a link that lets GitHub upload to this project."
  echo "  Google accepts it only from ${GITHUB_REPO}"
  echo "  and only for an upload you approved there."
  echo "  Also keeps the model's download key, locked."
  echo "  You can paste that key after yes, or skip it."
  echo "Can it cost money? The link never can. Keeping a few"
  echo "  keys is free (6 a month, then 6 cents each)."
}
grant_secret() {
  gcloud secrets add-iam-policy-binding "$1" --project "${PROJECT_ID}" \
    --member "serviceAccount:$2" --role "$3" --format none
}
make_github() {
  local role provider_action=create-oidc token="${MODEL_BUNDLE_TOKEN:-}"
  gcloud services enable --project "${PROJECT_ID}" \
    iam.googleapis.com iamcredentials.googleapis.com sts.googleapis.com \
    cloudresourcemanager.googleapis.com secretmanager.googleapis.com
  ensure_service_account "${DEPLOYER}" "GitHub deploys"
  for role in "${DEPLOYER_ROLES[@]}"; do
    grant_project_role "serviceAccount:${DEPLOYER_SA}" "${role}"
  done
  # It uploads as the server's own identity.
  gcloud iam service-accounts add-iam-policy-binding "${RUNTIME_SA}" \
    --project "${PROJECT_ID}" --member "serviceAccount:${DEPLOYER_SA}" \
    --role roles/iam.serviceAccountUser --format none
  if ! gcloud iam workload-identity-pools describe "${POOL}" \
    --project "${PROJECT_ID}" --location global >/dev/null 2>&1; then
    gcloud iam workload-identity-pools create "${POOL}" \
      --project "${PROJECT_ID}" --location global --display-name "GitHub"
  fi
  if wif_condition >/dev/null; then provider_action=update-oidc; fi
  gcloud iam workload-identity-pools providers "${provider_action}" "${PROVIDER}" \
    --project "${PROJECT_ID}" --location global --workload-identity-pool "${POOL}" \
    --issuer-uri https://token.actions.githubusercontent.com \
    --attribute-mapping 'google.subject=assertion.sub,attribute.repository=assertion.repository,attribute.environment=assertion.environment' \
    --attribute-condition "${WIF_CONDITION}"
  gcloud iam service-accounts add-iam-policy-binding "${DEPLOYER_SA}" \
    --project "${PROJECT_ID}" --member "$(wif_member)" \
    --role roles/iam.workloadIdentityUser --format none

  if ! secret_exists "${TOKEN_SECRET}"; then
    if [[ -z "${token}" ]]; then
      echo "Paste the Hugging Face read key. It stays invisible."
      printf 'Or press Enter to do it another day: '
      read -r -s token || true
      echo
    fi
    if [[ -n "${token}" ]]; then
      printf %s "${token}" | gcloud secrets create "${TOKEN_SECRET}" \
        --project "${PROJECT_ID}" --data-file=-
    fi
  fi
  if secret_exists "${TOKEN_SECRET}"; then
    grant_secret "${TOKEN_SECRET}" "${DEPLOYER_SA}" roles/secretmanager.secretAccessor
  fi
  if secret_exists "${ADMIN_TOKEN_SECRET}"; then
    # GitHub only checks that the server may read it.
    grant_secret "${ADMIN_TOKEN_SECRET}" "${RUNTIME_SA}" roles/secretmanager.secretAccessor
    grant_secret "${ADMIN_TOKEN_SECRET}" "${DEPLOYER_SA}" roles/secretmanager.viewer
  fi
}

# Step 7: the web app's project. No card is what makes it free for good, so
# a card, a closed account or an answer Google did not give all stop here.
web_card() {
  local info
  info="$(gcloud billing projects describe "${WEB_PROJECT}" --format json 2>/dev/null)" || {
    echo unknown
    return
  }
  python3 -c '
import json, sys
try:
    info = json.loads(sys.argv[1])
    linked = info.get("billingAccountName") or info.get("billingEnabled")
    print("linked" if linked else "none")
except (ValueError, AttributeError):
    print("unknown")
' "${info}"
}
web_has_no_card() {
  project_exists "${WEB_PROJECT}" || return 0
  case "$(web_card)" in
  none) ;;
  linked) stop "the web app's project ${WEB_PROJECT} has a billing account. It must have none, so it can never cost money. Open https://console.cloud.google.com/billing/projects , choose Disable billing for it, and run again." ;;
  *) stop "Google did not say whether ${WEB_PROJECT} has a billing account. Run the script again in a few minutes." ;;
  esac
}
ready_web() {
  project_exists "${WEB_PROJECT}" &&
    gcloud services list --enabled --project "${WEB_PROJECT}" \
      --filter config.name=firebasehosting.googleapis.com \
      --format 'value(config.name)' 2>/dev/null | grep -q . &&
    has_role "serviceAccount:${DEPLOYER_SA}" roles/firebasehosting.admin \
      projects get-iam-policy "${WEB_PROJECT}"
}
ask_web() { :; }
about_web() {
  echo "Makes: the project ${WEB_PROJECT}, if it is not there,"
  echo "  and lets approved uploads from GitHub reach it."
  echo "Can it cost money? Never. It has no card."
  echo "  After 10 GB of visits in a month the site rests"
  echo "  until the next month."
}
make_web() {
  if ! project_exists "${WEB_PROJECT}"; then
    gcloud projects create "${WEB_PROJECT}" --name "Komeet web"
  fi
  web_has_no_card
  gcloud services enable --project "${WEB_PROJECT}" firebasehosting.googleapis.com
  grant_project_role "serviceAccount:${DEPLOYER_SA}" roles/firebasehosting.admin "${WEB_PROJECT}"
}

# --- Go -------------------------------------------------------------------------
# A web project that already has a card stops it before anything is made. An
# answer Google does not give yet is asked again at step 7.
if project_exists "${WEB_PROJECT}" && [[ "$(web_card)" == "linked" ]]; then web_has_no_card; fi

run_step 1 server "the server's project"
run_step 2 limit "the spending limit and the off switch"
run_step 3 parts "the server's own parts"
run_step 4 database "the database"
run_step 5 emails "emails to you"
run_step 6 github "the link between GitHub and Google"
run_step 7 web "the web app's own project"

number="$(project_number)"
github="https://github.com/${GITHUB_REPO}/settings"
step=0
item() {
  step=$((step + 1))
  printf '\n%s. %s\n' "${step}" "$1"
  shift
  (($# == 0)) || printf '   %s\n' "$@"
}
cat <<EOF

========================================
The setup is done. Nothing was uploaded.

ONLY YOU can do these, by hand:
EOF
item "Make GitHub ask you before every upload." \
  "Open ${github}/environments" \
  "Make an environment named exactly: production" \
  "Tick \"Required reviewers\" and add yourself." \
  "Leave \"Prevent self-review\" off."
item "Tell GitHub the names. None is a secret." \
  "Open ${github}/variables/actions" \
  "Add each one with \"New repository variable\":" \
  "GCP_PROJECT_ID = ${PROJECT_ID}" \
  "GCP_WIF_PROVIDER = projects/${number}/locations/global/workloadIdentityPools/${POOL}/providers/${PROVIDER}" \
  "GCP_DEPLOY_SA = ${DEPLOYER_SA}" \
  "WEB_PROJECT_ID = ${WEB_PROJECT}" \
  "KETOCLUB_BACKEND_URL = https://${SERVICE}-${number}.${REGION}.run.app" \
  "MODEL_BUNDLE_URL = the address of Keton's files" \
  "More, all optional: docs/DEPLOY_WEB.md, section 1."
item "Switch on the web app's hosting." \
  "Open https://console.firebase.google.com" \
  "Create a project > Add Firebase to Google Cloud project" \
  "Choose ${WEB_PROJECT}. Say no to Analytics." \
  "Then Build > Hosting > Get started." \
  "If it offers a paid plan (Blaze), say no."
item "Keep only the last 10 uploads of the web app." \
  "In Hosting: Release storage settings > 10."
if ! secret_exists "${TOKEN_SECRET}"; then
  item "Add the model's download key (you skipped it)." \
    "Run this script again and paste it at step 6."
fi
if ! secret_exists "${ADMIN_TOKEN_SECRET}"; then
  item "Optional: a password for the operator's pages." \
    "docs/DEPLOY_CLOUD_RUN.md, step 5. Then run this script again."
fi
item "Google sign-in: docs/ACCOUNTS_SETUP.md."
item "After the first upload of the server:" \
  "run this script once more (it adds a daily reminder)," \
  "then test the off switch. It costs nothing:" \
  "PROJECT_ID=${PROJECT_ID} deploy/cloud-run/test_cost_cap.sh"
