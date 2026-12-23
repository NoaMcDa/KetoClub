# shellcheck shell=bash
# Helpers shared by the scripts in this folder (#666). Sourced, never run.

# shellcheck source=config.sh
source "$(dirname "${BASH_SOURCE[0]}")/config.sh"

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
  gcloud projects add-iam-policy-binding "${project}" \
    --member "${member}" --role "${role}" --condition None \
    --format none
}

# Makes the custom role that may delete a sign-in and nothing else, unless
# the project named by $1 has it (#811), and prints its full name. A role
# deleted in the last 7 days is brought back, since its id cannot be reused.
ensure_account_deleter_role() {
  local project="$1" id=ketoclubAccountDeleter deleted
  if deleted="$(gcloud iam roles describe "${id}" --project "${project}" \
    --format 'value(deleted)' 2>/dev/null)"; then
    if [[ "${deleted}" == "True" ]]; then
      gcloud iam roles undelete "${id}" --project "${project}" --format none >&2 || return 1
    fi
  else
    gcloud iam roles create "${id}" --project "${project}" \
      --title "KetoClub account deletion" \
      --permissions firebaseauth.users.delete --format none >&2 || return 1
  fi
  echo "projects/${project}/roles/${id}"
}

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

# The Secret Manager secret that holds the environment variable $1:
# ketoclub- and its name in lower case, _ as -.
facts_secret_name() {
  printf 'ketoclub-%s' "$(tr 'A-Z_' 'a-z-' <<<"$1")"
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
