# shellcheck shell=bash
# Helpers shared by the scripts in this folder (#666). Sourced, never run.

# shellcheck source=config.sh
source "$(dirname "${BASH_SOURCE[0]}")/config.sh"

# gcloud never asks a question of its own: with no answer known in advance it
# takes the safe one, and the scripts ask what a person must decide.
export CLOUDSDK_CORE_DISABLE_PROMPTS=1

say() { printf '\n== %s\n' "$*"; }
warn() { printf 'warning: %s\n' "$*" >&2; }
die() {
  printf 'error: %s\n' "$*" >&2
  exit 1
}

# Stops unless a project is chosen and gcloud is signed in.
require_project() {
  command -v gcloud >/dev/null || die "gcloud is not installed (Cloud Shell has it)"
  [[ -n "${PROJECT_ID}" ]] ||
    die "no project: run 'gcloud config set project <PROJECT_ID>' or export PROJECT_ID"
  gcloud auth list --filter=status:ACTIVE --format='value(account)' | grep -q . ||
    die "gcloud is not signed in: run 'gcloud auth login'"
}

# Runs a command, and again after 15, 30 and 60 seconds when it fails: a
# new project, API or service account is not known everywhere at once
# (https://docs.cloud.google.com/iam/docs/service-accounts-create). Only for
# commands that are safe to repeat.
with_retries() {
  local wait
  for wait in 15 30 60; do
    if "$@"; then return 0; fi
    printf 'Google may not be ready for this yet. Trying again in %s seconds.\n' "${wait}" >&2
    sleep "${wait}"
  done
  "$@"
}

# The project's number (for the deterministic run.app URL).
project_number() {
  gcloud projects describe "${PROJECT_ID}" --format='value(projectNumber)'
}

# The billing account linked to the project, as billingAccounts/XXXXXX-...
billing_account() {
  gcloud billing projects describe "${PROJECT_ID}" --format='value(billingAccountName)'
}

# Creates a service account unless it exists.
ensure_service_account() {
  local name="$1" title="$2"
  if gcloud iam service-accounts describe "${name}@${PROJECT_ID}.iam.gserviceaccount.com" \
    --project "${PROJECT_ID}" >/dev/null 2>&1; then
    echo "service account ${name} exists"
  else
    gcloud iam service-accounts create "${name}" --project "${PROJECT_ID}" \
      --display-name "${title}"
  fi
}

# Grants a project-level role, on this project unless a third argument names
# another; repeating a grant changes nothing.
grant_project_role() {
  local member="$1" role="$2" project="${3:-${PROJECT_ID}}"
  with_retries gcloud projects add-iam-policy-binding "${project}" \
    --member "${member}" --role "${role}" --condition None \
    --format none
}

# True when $1 (a member) has $2 (a role) on the resource the rest names,
# e.g. has_role "$member" "$role" projects get-iam-policy "$PROJECT_ID".
has_role() {
  local member="$1" role="$2"
  shift 2
  gcloud "$@" --flatten 'bindings[].members' \
    --filter "bindings.role=\"${role}\" AND bindings.members=\"${member}\"" \
    --format 'value(bindings.role)' 2>/dev/null | grep -q .
}

# Makes the custom role $2 titled $3 with the permissions $4 in the project
# $1, unless it is there, and prints its full name. A role deleted in the
# last 7 days is brought back, since its id cannot be reused.
ensure_custom_role() {
  local project="$1" id="$2" title="$3" permissions="$4" deleted
  if deleted="$(gcloud iam roles describe "${id}" --project "${project}" \
    --format 'value(deleted)' 2>/dev/null)"; then
    if [[ "${deleted}" == "True" ]]; then
      gcloud iam roles undelete "${id}" --project "${project}" --format none >&2 || return 1
    fi
  else
    gcloud iam roles create "${id}" --project "${project}" \
      --title "${title}" \
      --permissions "${permissions}" --format none >&2 || return 1
  fi
  echo "projects/${project}/roles/${id}"
}

# The role that may delete a sign-in and nothing else (#811).
ensure_account_deleter_role() {
  ensure_custom_role "$1" ketoclubAccountDeleter "Komeet account deletion" \
    firebaseauth.users.delete
}

# The role that may change who can call a Cloud Run service and nothing
# else, for a kill switch installed before the service exists (#834).
ensure_service_closer_role() {
  ensure_custom_role "$1" ketoclubServiceCloser "Komeet service closing" \
    run.services.get,run.services.getIamPolicy,run.services.setIamPolicy
}

# The cost cap's budgets on the billing account $1 (an id): each one's name
# and the project it watches (by number), with a tab between.
cap_budgets() {
  gcloud billing budgets list --billing-account "$1" \
    --billing-project "${PROJECT_ID}" \
    --filter "displayName=${BUDGET_NAME}" \
    --format 'value(name,budgetFilter.projects.list())'
}

# This project's one, as billingAccounts/<id>/budgets/<id>, or nothing when
# there is none. Another project's budget of the same name is not it.
cap_budget() {
  local number
  number="$(project_number)" || return 1
  cap_budgets "$1" | awk -F '\t' -v id="projects/${PROJECT_ID}" \
    -v number="projects/${number}" \
    '!found && ($2 == id || $2 == number) { print $1; found = 1 }'
}

# Writes the headers of a request to Google's own addresses for the project
# $2 into the file $1. The token goes in a file, never on a command line.
google_headers() {
  (
    umask 077
    printf 'Authorization: Bearer %s\nx-goog-user-project: %s\nContent-Type: application/json\n' \
      "$(gcloud auth print-access-token)" "$2" >"$1"
  )
}

readonly RULES_API="https://firebaserules.googleapis.com/v1"

# The name of the release that holds the rules of the database $2 in the
# project $1.
firestore_release() {
  if [[ "$2" == "(default)" ]]; then
    echo "projects/$1/releases/cloud.firestore"
  else
    echo "projects/$1/releases/cloud.firestore/$2"
  fi
}

# Makes the file $3 the security rules of the database $2 in the project $1.
release_firestore_rules() (
  set -euo pipefail
  work="$(mktemp -d)"
  trap 'rm -rf "${work}"' EXIT
  google_headers "${work}/headers" "$1"
  python3 -c '
import json, sys
source = open(sys.argv[1], encoding="utf-8").read()
print(json.dumps({"source": {"files": [{"name": "firestore.rules", "content": source}]}}))
' "$3" >"${work}/ruleset.json"
  with_retries curl --silent --show-error --fail --header @"${work}/headers" \
    --data @"${work}/ruleset.json" \
    "${RULES_API}/projects/$1/rulesets" >"${work}/ruleset.out"
  ruleset="$(python3 -c 'import json, sys; print(json.load(sys.stdin)["name"])' \
    <"${work}/ruleset.out")"
  release="$(firestore_release "$1" "$2")"
  status="$(curl --silent --output /dev/null --write-out '%{http_code}' \
    --header @"${work}/headers" "${RULES_API}/${release}")"
  if [[ "${status}" == "200" ]]; then
    printf '{"release": {"name": "%s", "rulesetName": "%s"}}' "${release}" "${ruleset}" \
      >"${work}/release.json"
    curl --silent --show-error --fail --request PATCH --header @"${work}/headers" \
      --data @"${work}/release.json" "${RULES_API}/${release}" >/dev/null
  else
    printf '{"name": "%s", "rulesetName": "%s"}' "${release}" "${ruleset}" \
      >"${work}/release.json"
    curl --silent --show-error --fail --header @"${work}/headers" \
      --data @"${work}/release.json" \
      "${RULES_API}/projects/$1/releases" >/dev/null
  fi
  echo "released ${ruleset}"
)

# True when the file $3 already is the security rules of the database $2 in
# the project $1.
firestore_rules_released() (
  work="$(mktemp -d)"
  trap 'rm -rf "${work}"' EXIT
  google_headers "${work}/headers" "$1" || exit 1
  curl --silent --fail --header @"${work}/headers" \
    "${RULES_API}/$(firestore_release "$1" "$2")" >"${work}/release.out" || exit 1
  ruleset="$(python3 -c 'import json, sys; print(json.load(sys.stdin)["rulesetName"])' \
    <"${work}/release.out" 2>/dev/null)" || exit 1
  curl --silent --fail --header @"${work}/headers" \
    "${RULES_API}/${ruleset}" >"${work}/ruleset.out" || exit 1
  python3 -c '
import json, sys
[live] = json.load(sys.stdin)["source"]["files"]
sys.exit(live["content"] != open(sys.argv[1], encoding="utf-8").read())
' "$3" <"${work}/ruleset.out" 2>/dev/null
)

# True when the secret exists in Secret Manager.
secret_exists() {
  gcloud secrets describe "$1" --project "${PROJECT_ID}" >/dev/null 2>&1
}

# The environment variables the model $1 needs, one a line: the one that
# holds its key, and any its address is filled from. Fails when the price
# table has no such model.
facts_model_variables() {
  python3 -c '
import json, re, sys
table = json.load(open(sys.argv[1], encoding="utf-8"))
entry = next((e for e in table["models"] if e["name"] == sys.argv[2]), None)
if entry is None:
    sys.exit(1)
names = [entry.get("key_env"), *re.findall(r"{(\w+)}", entry["base_url"])]
print("\n".join(name for name in names if name))
' "${BACKEND_DIR}/app/facts_model/prices.json" "$1"
}

# True when the model $1 is asked through this project with the service's own
# identity, so there is no key to mount (D75, D81).
facts_model_in_project() {
  python3 -c '
import json, sys
table = json.load(open(sys.argv[1], encoding="utf-8"))
sys.exit(not any(e["name"] == sys.argv[2] and e["provider"] in ("google-cloud", "google-cloud-anthropic") for e in table["models"]))
' "${BACKEND_DIR}/app/facts_model/prices.json" "$1"
}

# True when the model $1 was measured on photographs, so the server may ask it
# to copy them (D107).
facts_model_reads_photos() {
  python3 -c '
import json, sys
table = json.load(open(sys.argv[1], encoding="utf-8"))
sys.exit(not any(e["name"] == sys.argv[2] and e.get("reads_photos") is True for e in table["models"]))
' "${BACKEND_DIR}/app/facts_model/prices.json" "$1"
}

# The role that may ask a hosted model for an answer and nothing else (D75).
ensure_model_caller_role() {
  ensure_custom_role "$1" ketoclubModelCaller "Komeet model requests" \
    aiplatform.endpoints.predict
}

# The Secret Manager secret that holds the environment variable $1:
# ketoclub- and its name in lower case, _ as -.
facts_secret_name() {
  printf 'ketoclub-%s' "$(tr 'A-Z_' 'a-z-' <<<"$1")"
}

# The secrets that may hold a model's key, one per line: every key the price
# table names. Which of them exist is the owner's choice.
facts_key_secrets() {
  local variable variables
  variables="$(python3 -c '
import json, sys
table = json.load(open(sys.argv[1], encoding="utf-8"))
print("\n".join(sorted({e["key_env"] for e in table["models"] if e.get("key_env")})))
' "${BACKEND_DIR}/app/facts_model/prices.json")"
  for variable in ${variables}; do
    facts_secret_name "${variable}"
    echo
  done
}

# A YAML single-quoted scalar: the value with every ' doubled.
yaml_quote() {
  local value="$1"
  printf "'%s'" "${value//\'/\'\'}"
}

# The owner's email notification channel (alerts_setup.sh) as
# projects/<project>/notificationChannels/<id>, or nothing when there is
# none yet or `gcloud beta` is missing. install_cost_cap.sh adds it to the
# budget so a rerun keeps the owner's budget emails.
owner_alert_channel() {
  gcloud beta monitoring channels list --project "${PROJECT_ID}" \
    --filter "displayName=\"${ALERT_CHANNEL_NAME}\"" \
    --format 'value(name)' 2>/dev/null | head -n 1 || true
}
