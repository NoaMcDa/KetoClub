#!/usr/bin/env bash
# Stops a deploy whose web app and server disagree about the dietary
# preferences (#842), about photographs that go to a model (D107) or about the
# history sync (D104). Either half alone is a
# fault a person meets: an app that offers what no server answers, or a server
# ready to spend money, or to keep a copy, for an app that never asks. Reads
# seven settings from the environment (in GitHub, repository variables of the
# same names) and one file. It sends nothing and changes nothing.
#
#   KETOCLUB_DIET_PREFERENCES  true, or false or unset
#   KETOCLUB_FACTS_PROVIDER    the company that receives the dishes
#   KETOCLUB_PHOTOS_PROVIDER   the company that receives the photographs of
#                              menus, or unset: none does
#   FACTS_ENGINE               model (the dishes), photos, model+photos, or
#                              off or unset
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
photos="${KETOCLUB_PHOTOS_PROVIDER:-}"
server="${FACTS_ENGINE:-off}"
case "${app}" in true | false) ;; *) stop "KETOCLUB_DIET_PREFERENCES must be true, false or unset" ;; esac
case "${server}" in
model | photos | model+photos | off) ;;
*) stop "FACTS_ENGINE must be model, photos, model+photos, off or unset" ;;
esac

if [[ "${app}" == false && -z "${photos}" && "${server}" == off ]]; then
  echo "The dietary preferences are off in the app and on the server, and no photograph goes to a model."
  exit 0
fi
if [[ "${server}" == *model* ]]; then
  [[ "${app}" == true ]] ||
    stop "FACTS_ENGINE is ${server} but KETOCLUB_DIET_PREFERENCES is not true: set both or neither"
else
  [[ "${app}" == false ]] ||
    stop "KETOCLUB_DIET_PREFERENCES is true but FACTS_ENGINE is not model: set both or neither"
fi
if [[ "${server}" == *photos* ]]; then
  [[ -n "${photos}" ]] ||
    stop "FACTS_ENGINE is ${server} but KETOCLUB_PHOTOS_PROVIDER is not set: the app must name the company that receives the photographs"
else
  [[ -z "${photos}" ]] ||
    stop "KETOCLUB_PHOTOS_PROVIDER is '${photos}' but FACTS_ENGINE is ${server}, which sends no photograph: set both or neither"
fi

# The company of FACTS_MODEL, and that of the one model that copies photographs.
company="" photo_company=""
{ read -r company && read -r photo_company; } < <(python3 -c '
import json, sys
models = json.load(open(sys.argv[1], encoding="utf-8"))["models"]
print(next((e["company"] for e in models if e["name"] == sys.argv[2]), ""))
marked = [e["company"] for e in models if e.get("reads_photos") is True]
print(marked[0] if len(marked) == 1 else "")
' "${prices}" "${FACTS_MODEL:-}")
# The server compares each name without regard to case (app/routers/facts.py
# and app/routers/scan.py).
if [[ "${app}" == true ]]; then
  [[ -n "${company}" ]] ||
    stop "FACTS_MODEL must be a name in backend/app/facts_model/prices.json; '${FACTS_MODEL:-}' is not one"
  named="${KETOCLUB_FACTS_PROVIDER:-}"
  [[ "${named,,}" == "${company,,}" ]] ||
    stop "KETOCLUB_FACTS_PROVIDER must be ${company}, the company that receives the dishes ${FACTS_MODEL} reads; it is '${named}'"
  echo "The dietary preferences are on: ${company} receives the dishes."
fi
if [[ -n "${photos}" ]]; then
  [[ -n "${photo_company}" ]] ||
    stop "exactly one model in backend/app/facts_model/prices.json must have reads_photos"
  [[ "${photos,,}" == "${photo_company,,}" ]] ||
    stop "KETOCLUB_PHOTOS_PROVIDER must be ${photo_company}, the company that receives the photographs; it is '${photos}'"
  echo "Photographs of menus go to a model: ${photo_company} receives them."
fi
