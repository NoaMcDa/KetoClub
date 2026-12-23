#!/usr/bin/env bash
# The backend's Firestore (D47): the database, its security rules, its
# index exemptions and its TTL policies, and the service's right to use it;
# its delete protection and weekly backup (D52).
# Safe to run again. deploy/cloud_setup.sh runs it (#834). Alone, from
# Cloud Shell after setup.sh:
#
#   deploy/cloud-run/firestore_setup.sh
#
# What it applies is in git beside it:
#   firestore.rules          deny every client: only the backend, through
#                            its own service account, reads or writes
#   firestore.indexes.json   no composite index; the big fields left out of
#                            indexing; the one collection-group index the
#                            counts refresh queries; TTL on expires_at for
#                            analysis_cache, predictions and facts_cache
set -euo pipefail
# shellcheck source=lib.sh
source "$(dirname "$0")/lib.sh"
require_project

say "enabling the Firestore and security-rules APIs"
gcloud services enable --project "${PROJECT_ID}" \
  firestore.googleapis.com \
  firebaserules.googleapis.com

say "Firestore database ${FIRESTORE_DATABASE} in ${FIRESTORE_LOCATION}"
if gcloud firestore databases describe --project "${PROJECT_ID}" \
  --database "${FIRESTORE_DATABASE}" >/dev/null 2>&1; then
  echo "database exists"
else
  with_retries gcloud firestore databases create --project "${PROJECT_ID}" \
    --database "${FIRESTORE_DATABASE}" \
    --location "${FIRESTORE_LOCATION}" \
    --type firestore-native \
    --delete-protection
fi

say "delete protection and a weekly backup kept ${FIRESTORE_BACKUP_RETENTION} (D52)"
# A protected database cannot be deleted until the protection is turned
# off (docs/DEPLOY_CLOUD_RUN.md, "Removing everything"). Set on every run,
# so a database made before this line is protected too.
gcloud firestore databases update --project "${PROJECT_ID}" \
  --database "${FIRESTORE_DATABASE}" --delete-protection --quiet
# Firestore allows one weekly schedule per database: keep it, with this
# retention, or make it. Its day cannot be changed in place (delete the
# schedule to move it). Backups outlive a deleted database.
schedule="$(gcloud firestore backups schedules list --project "${PROJECT_ID}" \
  --database "${FIRESTORE_DATABASE}" --filter 'weeklyRecurrence:*' \
  --format 'value(name)' | head -n 1)"
if [[ -n "${schedule}" ]]; then
  gcloud firestore backups schedules update --project "${PROJECT_ID}" \
    --database "${FIRESTORE_DATABASE}" --backup-schedule "${schedule##*/}" \
    --retention "${FIRESTORE_BACKUP_RETENTION}"
else
  with_retries gcloud firestore backups schedules create --project "${PROJECT_ID}" \
    --database "${FIRESTORE_DATABASE}" \
    --recurrence weekly --day-of-week "${FIRESTORE_BACKUP_DAY}" \
    --retention "${FIRESTORE_BACKUP_RETENTION}"
fi

say "the service may read and write documents (roles/datastore.user)"
grant_project_role "serviceAccount:${RUNTIME_SA}" roles/datastore.user

say "security rules: deny every client (firestore.rules)"
work="$(mktemp -d)"
trap 'rm -rf "${work}"' EXIT
# The token goes in a header file, never on a command line.
(
  umask 077
  printf 'Authorization: Bearer %s\nx-goog-user-project: %s\nContent-Type: application/json\n' \
    "$(gcloud auth print-access-token)" "${PROJECT_ID}" >"${work}/headers"
)
rules_api="https://firebaserules.googleapis.com/v1"
python3 -c '
import json, sys
source = open(sys.argv[1], encoding="utf-8").read()
print(json.dumps({"source": {"files": [{"name": "firestore.rules", "content": source}]}}))
' "${DEPLOY_DIR}/firestore.rules" >"${work}/ruleset.json"
with_retries curl --silent --show-error --fail --header @"${work}/headers" \
  --data @"${work}/ruleset.json" \
  "${rules_api}/projects/${PROJECT_ID}/rulesets" >"${work}/ruleset.out"
ruleset="$(python3 -c 'import json, sys; print(json.load(sys.stdin)["name"])' \
  <"${work}/ruleset.out")"
if [[ "${FIRESTORE_DATABASE}" == "(default)" ]]; then
  release="projects/${PROJECT_ID}/releases/cloud.firestore"
else
  release="projects/${PROJECT_ID}/releases/cloud.firestore/${FIRESTORE_DATABASE}"
fi
status="$(curl --silent --output /dev/null --write-out '%{http_code}' \
  --header @"${work}/headers" "${rules_api}/${release}")"
if [[ "${status}" == "200" ]]; then
  printf '{"release": {"name": "%s", "rulesetName": "%s"}}' "${release}" "${ruleset}" \
    >"${work}/release.json"
  curl --silent --show-error --fail --request PATCH --header @"${work}/headers" \
    --data @"${work}/release.json" "${rules_api}/${release}" >/dev/null
else
  printf '{"name": "%s", "rulesetName": "%s"}' "${release}" "${ruleset}" \
    >"${work}/release.json"
  curl --silent --show-error --fail --header @"${work}/headers" \
    --data @"${work}/release.json" \
    "${rules_api}/projects/${PROJECT_ID}/releases" >/dev/null
fi
echo "released ${ruleset}"

say "index exemptions and TTL policies (firestore.indexes.json)"
# One line per field override: group, field, "ttl" or "-", and the file of
# the index configuration it keeps, or "-" when it is not indexed at all.
# gcloud's --index cannot name a query scope, so a kept index (the counts
# refresh's collection-group one) is set through Firestore's admin API, as
# the Firebase CLI sets it.
python3 -c '
import json, sys
spec = json.load(open(sys.argv[1], encoding="utf-8"))
if spec.get("indexes"):
    sys.exit("composite indexes are not applied by this script")
for number, field in enumerate(spec["fieldOverrides"]):
    body = "-"
    if field["indexes"]:
        body = "{}/field-{}.json".format(sys.argv[2], number)
        indexes = [
            {
                "queryScope": entry["queryScope"],
                "fields": [{"fieldPath": field["fieldPath"], "order": entry["order"]}],
            }
            for entry in field["indexes"]
        ]
        with open(body, "w", encoding="utf-8") as out:
            json.dump({"indexConfig": {"indexes": indexes}}, out)
    ttl = "ttl" if field.get("ttl") else "-"
    print(field["collectionGroup"], field["fieldPath"], ttl, body)
' "${DEPLOY_DIR}/firestore.indexes.json" "${work}" >"${work}/fields"
admin_api="https://firestore.googleapis.com/v1/projects/${PROJECT_ID}/databases/${FIRESTORE_DATABASE}"
while read -r group field ttl body; do
  if [[ "${body}" == "-" ]]; then
    with_retries gcloud firestore indexes fields update "${field}" --project "${PROJECT_ID}" \
      --database "${FIRESTORE_DATABASE}" --collection-group "${group}" \
      --disable-indexes --async --quiet
  else
    with_retries curl --silent --show-error --fail --request PATCH --header @"${work}/headers" \
      --data @"${body}" \
      "${admin_api}/collectionGroups/${group}/fields/${field}?updateMask=indexConfig" \
      >/dev/null
  fi
  if [[ "${ttl}" == "ttl" ]]; then
    with_retries gcloud firestore fields ttls update "${field}" --project "${PROJECT_ID}" \
      --database "${FIRESTORE_DATABASE}" --collection-group "${group}" \
      --enable-ttl --async --quiet
  fi
done <"${work}/fields"
echo "requested; Firestore applies them in the background (minutes)"

say "the database is ready"
