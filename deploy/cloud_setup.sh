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
#   MODEL_BUNDLE_TOKEN   the read key for Keton's files on Hugging Face, only
#                        for a server that carries Keton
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
# The first real question to Google. Cloud Shell asks for leave in a window of
# its own; without it every "is it there?" below would wrongly answer no.
echo "If Google opens a window, press Authorize."
gcloud auth print-access-token >/dev/null ||
  stop "Google did not let this window work for you. Run the script again and press Authorize."
echo "You are signed in as: $(gcloud config get-value account 2>/dev/null || true)"
echo "Not the account with your card? Close this window and"
echo "switch the account at the top right of Google's page."
echo
chosen="$(gcloud config get-value project 2>/dev/null || true)"
ask_for PROJECT_ID "Name (id) of the server's project" "${chosen}"
ask_for WEB_PROJECT "Name (id) of the web app's project" "ketoclub-web"
origin="$(git -C "${here}" remote get-url origin 2>/dev/null || true)"
origin="$(sed -nE 's#^.*github\.com[:/]([^/]+/[^/]+)$#\1#p' <<<"${origin}")"
ask_for GITHUB_REPO "The GitHub repository, as owner/name, with its capital letters" "${origin%.git}"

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
# The last two let in the Deploy button's workflow and no other one.
readonly WIF_CONDITION="assertion.repository=='${GITHUB_REPO}' && assertion.environment=='production' && assertion.event_name=='workflow_dispatch' && assertion.workflow_ref.startsWith('${GITHUB_REPO}/.github/workflows/deploy.yml@')"
readonly DEPLOYER_ROLES=(roles/run.admin roles/artifactregistry.writer
  roles/logging.configWriter roles/datastore.viewer roles/browser)

# The names people see for the two projects this script makes.
readonly SERVER_TITLE="Komeet" WEB_TITLE="Komeet web"
project_exists() { gcloud projects describe "$1" --format 'value(projectNumber)' >/dev/null 2>&1; }

# Stops when the project $1, called $2, is not there but another one of that
# name is: a mistyped name would start a second setup beside the first.
refuse_second_project() {
  local others
  ! project_exists "$1" || return 0
  others="$(gcloud projects list --format 'value(projectId,name)' |
    awk -F '\t' -v title="$2" '$2 == title { print $1 }')"
  [[ -z "${others}" ]] ||
    stop "you already have a project called ${2}: ${others//$'\n'/, }. Run the script again and give that name. (If you really want a new one, first delete the old one at https://console.cloud.google.com/cloud-resource-manager )"
}
# Makes the project $1, called $2.
make_project() {
  gcloud projects create "$1" --name "$2" ||
    stop "Google did not make the project ${1}. If it says the name is in use, somebody else has it: run the script again with another name."
}
# What a step will do with the project $1.
about_project() {
  if project_exists "$1"; then
    echo "Uses: the project ${1}, which is there already,"
  else
    echo "Makes: a new project, ${1},"
  fi
}

# --- The steps -----------------------------------------------------------------
total=7
current=""
finish() {
  local code=$?
  if ((code)) && [[ -n "${current}" ]]; then
    printf '\nStep %s did not finish. Nothing after it was made.\n' "${current}" >&2
    echo "Read the message above, then run the script again." >&2
    echo "It goes on from here. (New projects sometimes need 5 minutes.)" >&2
    echo "Give the same names: ${PROJECT_ID} and ${WEB_PROJECT}" >&2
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
  refuse_second_project "${PROJECT_ID}" "${SERVER_TITLE}"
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
  about_project "${PROJECT_ID}"
  echo "  and links your card's billing account to it."
  echo "  (${BILLING_ACCOUNT})"
  echo "Can it cost money? Not by itself. But from here on"
  echo "  Google can charge this card for what the project uses."
  echo "  So the spending limit is the next step."
}
make_server() {
  if ! project_exists "${PROJECT_ID}"; then
    make_project "${PROJECT_ID}" "${SERVER_TITLE}"
  fi
  if [[ -z "$(billing_account)" ]]; then
    with_retries gcloud billing projects link "${PROJECT_ID}" \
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
    # A dollar is under 5 shekels: more is a slip of the finger, and this
    # number is what stops the bill.
    if [[ "${currency}" == "ILS" ]] &&
      ! awk -v typed="${typed}" -v usd="${BUDGET_AMOUNT}" 'BEGIN { exit !(typed + 0 <= usd * 5) }'; then
      stop "${typed} ILS is far more than ${BUDGET_AMOUNT} USD. Look at today's rate and run again."
    fi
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
  echo "  month can pass the limit by a few dollars, and a real"
  echo "  attack by more (docs/DEPLOY_CLOUD_RUN.md, section 1)."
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
has_alert() {
  [[ -n "$(gcloud monitoring policies list --project "${PROJECT_ID}" \
    --filter "displayName=\"${ALERT_POLICY_PREFIX} $1\"" \
    --format 'value(name)' 2>/dev/null)" ]]
}
ready_emails() {
  local account
  [[ -n "$(owner_alert_channel)" ]] || return 1
  has_alert "review queue overdue" || return 1
  account="$(billing_account)" || return 1
  [[ -n "$(gcloud billing budgets list --billing-account "${account#billingAccounts/}" \
    --billing-project "${PROJECT_ID}" --filter "displayName=${BUDGET_NAME}" \
    --format 'value(notificationsRule.monitoringNotificationChannels)' 2>/dev/null)" ]] || return 1
  if gcloud run services describe "${SERVICE}" --project "${PROJECT_ID}" \
    --region "${REGION}" --format 'value(metadata.name)' >/dev/null 2>&1; then
    has_alert "429 flood" && has_alert "5xx burst" || return 1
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
# What the server itself reads: the operator's password and a model's key.
SERVER_SECRETS="${ADMIN_TOKEN_SECRET} $(facts_key_secrets)"
readonly SERVER_SECRETS
ready_github() {
  local role secret
  [[ "$(wif_condition)" == "${WIF_CONDITION}" ]] || return 1
  has_role "$(wif_member)" roles/iam.workloadIdentityUser \
    iam service-accounts get-iam-policy "${DEPLOYER_SA}" --project "${PROJECT_ID}" || return 1
  has_role "serviceAccount:${DEPLOYER_SA}" roles/iam.serviceAccountUser \
    iam service-accounts get-iam-policy "${RUNTIME_SA}" --project "${PROJECT_ID}" || return 1
  for role in "${DEPLOYER_ROLES[@]}"; do
    has_role "serviceAccount:${DEPLOYER_SA}" "${role}" \
      projects get-iam-policy "${PROJECT_ID}" || return 1
  done
  if secret_exists "${TOKEN_SECRET}"; then
    secret_role "${TOKEN_SECRET}" "${DEPLOYER_SA}" roles/secretmanager.secretAccessor || return 1
  elif [[ -n "${MODEL_BUNDLE_TOKEN:-}" ]]; then
    return 1
  fi
  for secret in ${SERVER_SECRETS}; do
    secret_exists "${secret}" || continue
    secret_role "${secret}" "${DEPLOYER_SA}" roles/secretmanager.viewer || return 1
    secret_role "${secret}" "${RUNTIME_SA}" roles/secretmanager.secretAccessor || return 1
  done
}
ask_github() { :; }
about_github() {
  echo "Makes: a link that lets GitHub upload to this project."
  echo "  Google accepts it only from ${GITHUB_REPO}"
  echo "  and only from its Deploy button, after you approve."
  echo "  It also lets the server read the keys you kept here."
  echo "Can it cost money? The link never can. Keeping a few"
  echo "  keys is free (6 a month, then 6 cents each)."
}
grant_secret() {
  with_retries gcloud secrets add-iam-policy-binding "$1" --project "${PROJECT_ID}" \
    --member "serviceAccount:$2" --role "$3" --format none
}
make_github() {
  local role secret provider_action=create-oidc token="${MODEL_BUNDLE_TOKEN:-}"
  gcloud services enable --project "${PROJECT_ID}" \
    iam.googleapis.com iamcredentials.googleapis.com sts.googleapis.com \
    cloudresourcemanager.googleapis.com secretmanager.googleapis.com
  ensure_service_account "${DEPLOYER}" "GitHub deploys"
  for role in "${DEPLOYER_ROLES[@]}"; do
    grant_project_role "serviceAccount:${DEPLOYER_SA}" "${role}"
  done
  # It uploads as the server's own identity.
  with_retries gcloud iam service-accounts add-iam-policy-binding "${RUNTIME_SA}" \
    --project "${PROJECT_ID}" --member "serviceAccount:${DEPLOYER_SA}" \
    --role roles/iam.serviceAccountUser --format none
  if ! gcloud iam workload-identity-pools describe "${POOL}" \
    --project "${PROJECT_ID}" --location global >/dev/null 2>&1; then
    gcloud iam workload-identity-pools create "${POOL}" \
      --project "${PROJECT_ID}" --location global --display-name "GitHub"
  fi
  if wif_condition >/dev/null; then provider_action=update-oidc; fi
  with_retries gcloud iam workload-identity-pools providers "${provider_action}" "${PROVIDER}" \
    --project "${PROJECT_ID}" --location global --workload-identity-pool "${POOL}" \
    --issuer-uri https://token.actions.githubusercontent.com \
    --attribute-mapping 'google.subject=assertion.sub,attribute.repository=assertion.repository,attribute.environment=assertion.environment' \
    --attribute-condition "${WIF_CONDITION}"
  with_retries gcloud iam service-accounts add-iam-policy-binding "${DEPLOYER_SA}" \
    --project "${PROJECT_ID}" --member "$(wif_member)" \
    --role roles/iam.workloadIdentityUser --format none

  # Only for a server that carries Keton, which the launch does not (D95).
  if [[ -n "${token}" ]] && ! secret_exists "${TOKEN_SECRET}"; then
    printf %s "${token}" | gcloud secrets create "${TOKEN_SECRET}" \
      --project "${PROJECT_ID}" --data-file=-
  fi
  if secret_exists "${TOKEN_SECRET}"; then
    grant_secret "${TOKEN_SECRET}" "${DEPLOYER_SA}" roles/secretmanager.secretAccessor
  fi
  for secret in ${SERVER_SECRETS}; do
    secret_exists "${secret}" || continue
    # GitHub only checks that the server may read it.
    grant_secret "${secret}" "${RUNTIME_SA}" roles/secretmanager.secretAccessor
    grant_secret "${secret}" "${DEPLOYER_SA}" roles/secretmanager.viewer
  done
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
# The contact form's messages (D102) are in the project with no card, so that
# they arrive when the spending limit has closed the server, and can never
# cost money.
readonly CONTACT_DATABASE="(default)"
readonly CONTACT_RULES="${DEPLOY_DIR}/../firebase-hosting/contact.rules"
contact_database_exists() {
  gcloud firestore databases describe --project "${WEB_PROJECT}" \
    --database "${CONTACT_DATABASE}" >/dev/null 2>&1
}
ready_web() {
  project_exists "${WEB_PROJECT}" &&
    gcloud services list --enabled --project "${WEB_PROJECT}" \
      --filter config.name=firebasehosting.googleapis.com \
      --format 'value(config.name)' 2>/dev/null | grep -q . &&
    has_role "serviceAccount:${DEPLOYER_SA}" roles/firebasehosting.admin \
      projects get-iam-policy "${WEB_PROJECT}" &&
    contact_database_exists &&
    firestore_rules_released "${WEB_PROJECT}" "${CONTACT_DATABASE}" "${CONTACT_RULES}"
}
ask_web() { refuse_second_project "${WEB_PROJECT}" "${WEB_TITLE}"; }
about_web() {
  about_project "${WEB_PROJECT}"
  echo "  and lets approved uploads from GitHub reach it."
  echo "  It also makes the contact form's database there."
  echo "  Anyone can send a message. Only you can read them."
  echo "Can it cost money? Never. It has no card."
  echo "  After 10 GB of visits in a month the site rests"
  echo "  until the next month."
}
make_web() {
  local role
  if ! project_exists "${WEB_PROJECT}"; then
    make_project "${WEB_PROJECT}" "${WEB_TITLE}"
  fi
  web_has_no_card
  with_retries gcloud services enable --project "${WEB_PROJECT}" firebasehosting.googleapis.com
  # The upload tool's requests count against the project its identity lives
  # in, the server's, and Google refuses them where the API is off
  # (https://docs.cloud.google.com/docs/quotas/quota-project). Free.
  gcloud services enable --project "${PROJECT_ID}" \
    firebase.googleapis.com firebasehosting.googleapis.com serviceusage.googleapis.com
  # What Firebase asks for an upload with its command line tool
  # (https://firebase.google.com/docs/projects/iam/roles-predefined-product):
  # to look at the project's keys and services, and to change its site.
  for role in roles/serviceusage.apiKeysViewer roles/serviceusage.serviceUsageConsumer \
    roles/firebasehosting.admin; do
    grant_project_role "serviceAccount:${DEPLOYER_SA}" "${role}" "${WEB_PROJECT}"
  done
  make_contact_database
}
make_contact_database() {
  with_retries gcloud services enable --project "${WEB_PROJECT}" \
    firestore.googleapis.com firebaserules.googleapis.com
  if ! contact_database_exists; then
    with_retries gcloud firestore databases create --project "${WEB_PROJECT}" \
      --database "${CONTACT_DATABASE}" --location "${FIRESTORE_LOCATION}" \
      --type firestore-native --delete-protection ||
      stop "Google did not make the contact form's database. Make it by hand, and give no card: open https://console.firebase.google.com/project/${WEB_PROJECT}/firestore , choose Create database, the location ${FIRESTORE_LOCATION} and production mode. If the project is not in Firebase yet, first add it there (Add Firebase to Google Cloud project). If it offers a paid plan (Blaze), say no. Then run the script again."
  fi
  release_firestore_rules "${WEB_PROJECT}" "${CONTACT_DATABASE}" "${CONTACT_RULES}"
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

The server's project: ${PROJECT_ID}
The web app's project: ${WEB_PROJECT}
Write both down. This script needs them again.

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
  "KETOCLUB_MAP_TILE_ALT_URLS = https://basemaps.cartocdn.com" \
  "More, all optional: docs/DEPLOY_WEB.md, section 1."
item "Switch on the web app's hosting." \
  "Open https://console.firebase.google.com" \
  "Create a project > Add Firebase to Google Cloud project" \
  "Choose ${WEB_PROJECT}. Say no to Analytics." \
  "Then Build > Hosting > Get started." \
  "If it offers a paid plan (Blaze), say no."
item "Tell GitHub your full name, for the legal pages." \
  "Open ${github}/secrets/actions" \
  "New repository secret: KETOCLUB_OPERATOR_NAME" \
  "A secret, so that no public log shows it."
item "Read the contact form's messages here, once a day:" \
  "https://console.firebase.google.com/project/${WEB_PROJECT}/firestore" \
  "Nothing tells you that one arrived."
item "Keep only the last 10 uploads of the web app." \
  "In Hosting: Release storage settings > 10."
if ! secret_exists "${ADMIN_TOKEN_SECRET}"; then
  item "Optional: a password for the operator's pages." \
    "First type: gcloud config set project ${PROJECT_ID}" \
    "Then docs/DEPLOY_CLOUD_RUN.md, step 5, and this script again."
fi
item "The dish reader's key and its four settings:" \
  "docs/LAUNCH_SETUP.md, steps 8 to 10."
item "Google sign-in: docs/ACCOUNTS_SETUP.md."
item "After the first upload of the server:" \
  "run this script once more (it adds a daily reminder)," \
  "then test the off switch. It costs nothing:" \
  "PROJECT_ID=${PROJECT_ID} deploy/cloud-run/test_cost_cap.sh" \
  "If that test fails, close the server at once:" \
  "docs/DEPLOY_CLOUD_RUN.md, section 7, the command at the top."
