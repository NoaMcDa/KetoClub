#!/usr/bin/env bash
# Runs build.sh against a stand-in flutter (tests/fakes/) and checks what it
# builds with and the firebase.json it writes (#707, D65). No Flutter, no
# network. Runs in a copy of the scripts and pubspec.yaml in a temporary
# folder, so this checkout's build/ is left alone.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
source_dir="$(cd "${here}/.." && pwd)"
work="$(mktemp -d)"
trap 'rm -rf "${work}"' EXIT
repo="${work}/repo"
scripts="${repo}/deploy/firebase-hosting"
mkdir -p "${scripts}"
cp "${source_dir}/build.sh" "${source_dir}/web_headers.py" "${scripts}/"
cp "${source_dir}/../../pubspec.yaml" "${repo}/"
export PATH="${here}/fakes:${PATH}"
export FAKE_LOG="${work}/calls.log"
headers="${repo}/build/firebase.json"
failures=0

check() {
  local what="$1" file="$2" pattern="$3"
  if grep -qE -- "${pattern}" "${file}"; then
    echo "  ok: ${what}"
  else
    echo "  FAILED: ${what} (nothing in ${file##*/} matches ${pattern})"
    failures=$((failures + 1))
  fi
}
lacks() {
  local what="$1" file="$2" pattern="$3"
  if grep -qE -- "${pattern}" "${file}"; then
    echo "  FAILED: ${what} (${file##*/} matches ${pattern})"
    failures=$((failures + 1))
  else
    echo "  ok: ${what}"
  fi
}

echo "== build.sh"
: >"${FAKE_LOG}"
if env -u KETOCLUB_BACKEND_URL "${scripts}/build.sh" >"${work}/out" 2>&1; then
  echo "  FAILED: built with no backend URL"
  failures=$((failures + 1))
else
  echo "  ok: refuses a build with no backend URL"
fi
lacks "and calls no flutter then" "${FAKE_LOG}" "build web"

: >"${FAKE_LOG}"
KETOCLUB_BACKEND_URL=https://api.ketoclub.example \
  KETOCLUB_MAP_ATTRIBUTION="© OpenStreetMap contributors" \
  "${scripts}/build.sh" >"${work}/out"
check "a release build, no CDN, no generated code" "${FAKE_LOG}" \
  "^flutter build web --release --csp --no-web-resources-cdn "
check "the backend reaches the app" "${FAKE_LOG}" \
  "--dart-define=KETOCLUB_BACKEND_URL=https://api.ketoclub.example( |$)"
check "a define with spaces stays one argument" "${FAKE_LOG}" \
  "--dart-define=KETOCLUB_MAP_ATTRIBUTION=© OpenStreetMap contributors"
lacks "no map file: the app looks for none" "${FAKE_LOG}" "KETOCLUB_MAP_FILE_URL"
lacks "an unset value is not defined" "${FAKE_LOG}" "KETOCLUB_FIREBASE"
check "writes firebase.json beside the app" "${headers}" '^    "public": "web",$'
check "the policy names the backend's origin" "${headers}" \
  "connect-src 'self' https://api.ketoclub.example "
lacks "no Firebase: no Google in the policy" "${headers}" "google"

: >"${FAKE_LOG}"
if KETOCLUB_BACKEND_URL=http://api.ketoclub.example \
  "${scripts}/build.sh" >"${work}/out" 2>&1; then
  echo "  FAILED: an http backend was accepted"
  failures=$((failures + 1))
else
  echo "  ok: an http backend stops the build at its headers"
fi

: >"${FAKE_LOG}"
echo '{"version":1,"pins":[]}' >"${work}/made.json"
MAP_FILE="${work}/made.json" KETOCLUB_BACKEND_URL=https://api.ketoclub.example \
  "${scripts}/build.sh" >"${work}/out"
check "the app reads the map's file from its own address (D72)" "${FAKE_LOG}" \
  "--dart-define=KETOCLUB_MAP_FILE_URL=/map_restaurants.json( |$)"
check "and the file ships beside it" \
  "${repo}/build/web/map_restaurants.json" '^\{"version":1,"pins":\[\]\}$'

if ((failures)); then
  echo "${failures} smoke check(s) failed"
  exit 1
fi
echo "All smoke checks passed."
