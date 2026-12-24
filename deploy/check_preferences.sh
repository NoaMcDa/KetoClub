#!/usr/bin/env bash
# Stops a deploy whose web app and server disagree about the dietary
# preferences (#842) or about the history sync (D104). Either half alone is a
# fault a person meets: an app that offers what no server answers, or a server
# ready to spend money, or to keep a copy, for an app that never asks. Reads
# six settings from the environment (in GitHub, repository variables of the
# same names) and one file. It sends nothing and changes nothing.
#
#   KETOCLUB_DIET_PREFERENCES  true, or false or unset
#   KETOCLUB_FACTS_PROVIDER    the company that receives the dishes
#   FACTS_ENGINE               model, or off or unset
#   FACTS_MODEL                a name in backend/app/facts_model/prices.json
#   KETOCLUB_HISTORY_SYNC      true, or false or unset: the app's half
#   HISTORY_SYNC               true, or false or unset: the server's half
set -euo pipefail
prices="$(cd "$(dirname "$0")/.." && pwd)/backend/app/facts_model/prices.json"

section=17
stop() {
  printf '::error::%s (docs/DEPLOY_CLOUD_RUN.md, section %s)\n' "$*" "${section}" >&2
  exit 1
}

for name in KETOCLUB_HISTORY_SYNC HISTORY_SYNC; do
  case "${!name:-false}" in true | false) ;; *) stop "${name} must be true, false or unset" ;; esac
done
[[ "${KETOCLUB_HISTORY_SYNC:-false}" == "${HISTORY_SYNC:-false}" ]] ||
  stop "KETOCLUB_HISTORY_SYNC (the app) is ${KETOCLUB_HISTORY_SYNC:-unset} but HISTORY_SYNC (the server) is ${HISTORY_SYNC:-unset}: set both or neither"
echo "The history sync: ${HISTORY_SYNC:-false}."

section=18

app="${KETOCLUB_DIET_PREFERENCES:-false}"
server="${FACTS_ENGINE:-off}"
case "${app}" in true | false) ;; *) stop "KETOCLUB_DIET_PREFERENCES must be true, false or unset" ;; esac
case "${server}" in model | off) ;; *) stop "FACTS_ENGINE must be model, off or unset" ;; esac

if [[ "${app}" == false && "${server}" == off ]]; then
  echo "The dietary preferences are off in the app and on the server."
  exit 0
fi
[[ "${app}" == true ]] ||
  stop "FACTS_ENGINE is model but KETOCLUB_DIET_PREFERENCES is not true: set both or neither"
[[ "${server}" == model ]] ||
  stop "KETOCLUB_DIET_PREFERENCES is true but FACTS_ENGINE is not model: set both or neither"

company="$(python3 -c '
import json, sys
table = json.load(open(sys.argv[1], encoding="utf-8"))
print(next((e["company"] for e in table["models"] if e["name"] == sys.argv[2]), ""))
' "${prices}" "${FACTS_MODEL:-}")"
[[ -n "${company}" ]] ||
  stop "FACTS_MODEL must be a name in backend/app/facts_model/prices.json; '${FACTS_MODEL:-}' is not one"
# The server compares the two without regard to case (app/routers/facts.py).
named="${KETOCLUB_FACTS_PROVIDER:-}"
[[ "${named,,}" == "${company,,}" ]] ||
  stop "KETOCLUB_FACTS_PROVIDER must be ${company}, the company that receives the dishes ${FACTS_MODEL} reads; it is '${named}'"
echo "The dietary preferences are on: ${company} receives the dishes."
