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
# The legal texts, finished: the real ones may still have places to fill in.
legal="${repo}/assets/legal"
mkdir -p "${legal}"
for page in privacy_he privacy_en terms_he terms_en; do
  echo "Run by {operator}. The dishes go to Anthropic." >"${legal}/${page}.md"
done
export KETOCLUB_OPERATOR_NAME="Example Person" WEB_PROJECT_ID=ketoclub-web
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
lacks "no Firebase: no sign-in or reCAPTCHA in the policy" "${headers}" \
  "gstatic.com/firebasejs|identitytoolkit|recaptcha|accounts.google"
check "the legal pages' name stays one argument (D102)" "${FAKE_LOG}" \
  "--dart-define=KETOCLUB_OPERATOR_NAME=Example Person( |$)"
form="https://firestore.googleapis.com/v1/projects/ketoclub-web"
check "the contact form writes to the web app's own project" "${FAKE_LOG}" \
  "--dart-define=KETOCLUB_CONTACT_URL=${form}/databases/\(default\)/documents( |$)"
check "and the policy allows that project only" "${headers}" " ${form}/ "
lacks "the name is not printed" "${work}/out" "Example Person"

echo "== build.sh with KETOCLUB_CANVASKIT_CDN"
lacks "off: the page serves its own CanvasKit" "${headers}" "flutter-canvaskit"
: >"${FAKE_LOG}"
KETOCLUB_BACKEND_URL=https://api.ketoclub.example KETOCLUB_CANVASKIT_CDN=true \
  "${scripts}/build.sh" >"${work}/out"
check "on: a release build, no generated code" "${FAKE_LOG}" \
  "^flutter build web --release --csp --dart-define"
lacks "on: CanvasKit is left to Google's address" "${FAKE_LOG}" "no-web-resources-cdn"
check "and the policy allows its one folder" "${headers}" \
  "script-src [^;]* https://www.gstatic.com/flutter-canvaskit/[0-9a-f]{40}/;"

echo "== build.sh and the legal pages (D102)"
refuses() {
  local what="$1" why="$2"
  shift 2
  : >"${FAKE_LOG}"
  if env KETOCLUB_BACKEND_URL=https://api.ketoclub.example "$@" \
    "${scripts}/build.sh" >"${work}/out" 2>&1; then
    echo "  FAILED: built with ${what}"
    failures=$((failures + 1))
  else
    echo "  ok: refuses a build with ${what}"
  fi
  check "and says why" "${work}/out" "${why}"
  lacks "and builds nothing then" "${FAKE_LOG}" "build web"
}
refuses "no name" "set KETOCLUB_OPERATOR_NAME" KETOCLUB_OPERATOR_NAME=
refuses "nowhere for the contact form to write" "set WEB_PROJECT_ID" WEB_PROJECT_ID=
refuses "a company the privacy policy does not name" "does not name Example AI" \
  KETOCLUB_FACTS_PROVIDER="Example AI"
echo "In force from [date]" >>"${legal}/terms_en.md"
refuses "a place left to fill in" "terms_en.md:2:\[date\]"
rm "${legal}/terms_en.md"
refuses "a missing text" "terms_en.md is missing"
echo "Run by {operator}." >"${legal}/terms_en.md"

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

echo "== build.sh and the dietary preferences (#842)"
: >"${FAKE_LOG}"
if KETOCLUB_BACKEND_URL=https://api.ketoclub.example \
  KETOCLUB_DIET_PREFERENCES=true "${scripts}/build.sh" >"${work}/out" 2>&1; then
  echo "  FAILED: built the preferences with no company named"
  failures=$((failures + 1))
else
  echo "  ok: refuses the preferences with no company named"
fi
check "and says which setting is missing" "${work}/out" "needs KETOCLUB_FACTS_PROVIDER"
lacks "and builds nothing then" "${FAKE_LOG}" "build web"
KETOCLUB_BACKEND_URL=https://api.ketoclub.example KETOCLUB_DIET_PREFERENCES=true \
  KETOCLUB_FACTS_PROVIDER=Anthropic "${scripts}/build.sh" >"${work}/out"
check "with the company named, both reach the app" "${FAKE_LOG}" \
  "KETOCLUB_DIET_PREFERENCES=true --dart-define=KETOCLUB_FACTS_PROVIDER=Anthropic( |$)"

echo "== check_preferences.sh: the app and the server agree (#842)"
model="$(python3 -c '
import json, sys
print(next(e["name"] for e in json.load(open(sys.argv[1]))["models"] if e["company"] == "Anthropic"))
' "${source_dir}/../../backend/app/facts_model/prices.json")"
agree() {
  local what="$1" expected="$2"
  shift 2
  local got=accepted
  env -u KETOCLUB_DIET_PREFERENCES -u KETOCLUB_FACTS_PROVIDER -u FACTS_ENGINE \
    -u FACTS_MODEL "$@" "${source_dir}/../check_preferences.sh" \
    >"${work}/out" 2>&1 || got=refused
  if [[ "${got}" == "${expected}" ]]; then
    echo "  ok: ${what}: ${got}"
  else
    echo "  FAILED: ${what}: ${got}, not ${expected}"
    failures=$((failures + 1))
  fi
}
agree "nothing set" accepted
agree "both off, in words" accepted KETOCLUB_DIET_PREFERENCES=false FACTS_ENGINE=off
agree "both on, the model's own company" accepted \
  KETOCLUB_DIET_PREFERENCES=true KETOCLUB_FACTS_PROVIDER=anthropic \
  FACTS_ENGINE=model FACTS_MODEL="${model}"
agree "on, no company named" refused \
  KETOCLUB_DIET_PREFERENCES=true FACTS_ENGINE=model FACTS_MODEL="${model}"
agree "on, another company named" refused \
  KETOCLUB_DIET_PREFERENCES=true KETOCLUB_FACTS_PROVIDER=Google \
  FACTS_ENGINE=model FACTS_MODEL="${model}"
agree "on, a model the price table lacks" refused \
  KETOCLUB_DIET_PREFERENCES=true KETOCLUB_FACTS_PROVIDER=Anthropic \
  FACTS_ENGINE=model FACTS_MODEL=no-such-model
agree "the server on, the app off" refused \
  FACTS_ENGINE=model FACTS_MODEL="${model}"
agree "the app on, the server off" refused \
  KETOCLUB_DIET_PREFERENCES=true KETOCLUB_FACTS_PROVIDER=Anthropic
agree "a value that is neither on nor off" refused KETOCLUB_DIET_PREFERENCES=yes

if ((failures)); then
  echo "${failures} smoke check(s) failed"
  exit 1
fi
echo "All smoke checks passed."
