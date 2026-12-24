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

echo "== build.sh and photographs that go to a model (D107)"
lacks "unset: the app is not told of a company" "${FAKE_LOG}" "KETOCLUB_PHOTOS_PROVIDER"
refuses "a company for photographs that the privacy policy does not name" \
  "does not name Example AI" KETOCLUB_PHOTOS_PROVIDER="Example AI"
cp "${legal}/privacy_en.md" "${work}/privacy_en.md"
echo "The server does not send them to anyone." >>"${legal}/privacy_en.md"
refuses "photographs that go out while the policy says they do not" \
  "still says that photographs are sent to nobody" KETOCLUB_PHOTOS_PROVIDER=Anthropic
cp "${work}/privacy_en.md" "${legal}/privacy_en.md"
: >"${FAKE_LOG}"
KETOCLUB_BACKEND_URL=https://api.ketoclub.example KETOCLUB_PHOTOS_PROVIDER=Anthropic \
  "${scripts}/build.sh" >"${work}/out"
check "named in the policy, the company reaches the app" "${FAKE_LOG}" \
  "--dart-define=KETOCLUB_PHOTOS_PROVIDER=Anthropic( |$)"
# The words that build.sh looks for are the ones the real policy has today.
real="${source_dir}/../../assets/legal"
if grep -qF "does not send them to anyone" "${real}/privacy_en.md" &&
  grep -qF "ולא שולח אותם לאף אחד" "${real}/privacy_he.md"; then
  echo "  ok: today's policy stops such a build in both languages"
else
  echo "  note: the policy no longer says that photographs go to nobody"
fi

echo "== build.sh and the history sync (D104)"
lacks "unset: the app is not told of it" "${FAKE_LOG}" "KETOCLUB_HISTORY_SYNC"
: >"${FAKE_LOG}"
KETOCLUB_BACKEND_URL=https://api.ketoclub.example KETOCLUB_HISTORY_SYNC=true \
  "${scripts}/build.sh" >"${work}/out"
check "on: it reaches the app" "${FAKE_LOG}" \
  "--dart-define=KETOCLUB_HISTORY_SYNC=true( |$)"
refuses "a history sync that is neither on nor off" \
  "KETOCLUB_HISTORY_SYNC must be true, false or unset" KETOCLUB_HISTORY_SYNC=yes

echo "== check_preferences.sh: the app and the server agree (#842, D104, D107)"
model="$(python3 -c '
import json, sys
print(next(e["name"] for e in json.load(open(sys.argv[1]))["models"] if e["company"] == "Anthropic"))
' "${source_dir}/../../backend/app/facts_model/prices.json")"
settings=(KETOCLUB_DIET_PREFERENCES KETOCLUB_FACTS_PROVIDER
  KETOCLUB_PHOTOS_PROVIDER FACTS_ENGINE FACTS_MODEL KETOCLUB_HISTORY_SYNC HISTORY_SYNC)
# agree <what> <settings...>: accepted. differ <what> <why> <settings...>:
# refused, for that reason.
run_check() {
  local name unset=()
  for name in "${settings[@]}"; do unset+=(-u "${name}"); done
  env "${unset[@]}" "$@" "${source_dir}/../check_preferences.sh" >"${work}/out" 2>&1
}
agree() {
  local what="$1"
  shift
  if run_check "$@"; then
    echo "  ok: accepts ${what}"
  else
    echo "  FAILED: refuses ${what}: $(cat "${work}/out")"
    failures=$((failures + 1))
  fi
}
differ() {
  local what="$1" why="$2"
  shift 2
  if run_check "$@"; then
    echo "  FAILED: accepts ${what}"
    failures=$((failures + 1))
  else
    check "refuses ${what}, and says why" "${work}/out" "^::error::${why}"
  fi
}
app=(KETOCLUB_DIET_PREFERENCES=true KETOCLUB_FACTS_PROVIDER=Anthropic)
server=(FACTS_ENGINE=model FACTS_MODEL="${model}")
agree "nothing set"
agree "variables that are there and empty, as GitHub passes them" \
  "${settings[@]/%/=}"
agree "both off, in words" KETOCLUB_DIET_PREFERENCES=false FACTS_ENGINE=off
agree "both on, the model's own company" "${app[@]}" "${server[@]}"
agree "the company in other letters" "${app[@]}" "${server[@]}" \
  KETOCLUB_FACTS_PROVIDER=anthropic
agree "off again, with the two names left behind" \
  KETOCLUB_FACTS_PROVIDER=Anthropic FACTS_MODEL="${model}"
differ "no company named" "KETOCLUB_FACTS_PROVIDER must be Anthropic" \
  KETOCLUB_DIET_PREFERENCES=true "${server[@]}"
differ "another company named" "KETOCLUB_FACTS_PROVIDER must be Anthropic" \
  "${app[@]}" "${server[@]}" KETOCLUB_FACTS_PROVIDER=Google
differ "a model the price table lacks" "FACTS_MODEL must be a name" \
  "${app[@]}" "${server[@]}" FACTS_MODEL=no-such-model
differ "no model" "FACTS_MODEL must be a name" "${app[@]}" FACTS_ENGINE=model
differ "the server on, the app off" "FACTS_ENGINE is model but" "${server[@]}"
differ "the app on, the server off" "KETOCLUB_DIET_PREFERENCES is true but" "${app[@]}"
differ "a value that is neither on nor off" \
  "KETOCLUB_DIET_PREFERENCES must be true" KETOCLUB_DIET_PREFERENCES=yes
differ "an engine that does not exist" "FACTS_ENGINE must be model" FACTS_ENGINE=on
photos=(KETOCLUB_PHOTOS_PROVIDER=Anthropic FACTS_ENGINE=photos FACTS_MODEL="${model}")
agree "photographs in both, no preferences" "${photos[@]}"
agree "photographs and the preferences" "${app[@]}" "${photos[@]}" FACTS_ENGINE=model+photos
differ "photographs on the server only" "FACTS_ENGINE is photos but KETOCLUB_PHOTOS_PROVIDER" \
  FACTS_ENGINE=photos FACTS_MODEL="${model}"
differ "photographs on the server only, with the preferences" \
  "FACTS_ENGINE is model.photos but KETOCLUB_PHOTOS_PROVIDER" \
  "${app[@]}" "${server[@]}" FACTS_ENGINE=model+photos
differ "photographs in the app only" "KETOCLUB_PHOTOS_PROVIDER is 'Anthropic' but" \
  KETOCLUB_PHOTOS_PROVIDER=Anthropic
differ "photographs in the app and dishes on the server" \
  "KETOCLUB_PHOTOS_PROVIDER is 'Anthropic' but FACTS_ENGINE is model," \
  "${app[@]}" "${server[@]}" KETOCLUB_PHOTOS_PROVIDER=Anthropic
differ "another company for the photographs" "KETOCLUB_PHOTOS_PROVIDER must be Anthropic" \
  "${photos[@]}" KETOCLUB_PHOTOS_PROVIDER=Google
differ "a model that was not measured on photographs" "FACTS_MODEL is .*not measured" \
  "${photos[@]}" FACTS_MODEL=gpt-6-luna KETOCLUB_PHOTOS_PROVIDER=OpenAI
differ "the preferences with a server that reads photographs only" \
  "KETOCLUB_DIET_PREFERENCES is true but" "${app[@]}" "${photos[@]}"
agree "the sync on in both" KETOCLUB_HISTORY_SYNC=true HISTORY_SYNC=true
agree "the sync off in words on one side" HISTORY_SYNC=false
agree "all of them on" "${app[@]}" "${server[@]}" \
  KETOCLUB_HISTORY_SYNC=true HISTORY_SYNC=true
differ "the sync in the app only" "KETOCLUB_HISTORY_SYNC .* is true but HISTORY_SYNC" \
  KETOCLUB_HISTORY_SYNC=true
differ "the sync on the server only" "KETOCLUB_HISTORY_SYNC .* is unset but HISTORY_SYNC" \
  HISTORY_SYNC=true
differ "the sync in one half only, with the preferences on" "KETOCLUB_HISTORY_SYNC .* is true but" \
  "${app[@]}" "${server[@]}" KETOCLUB_HISTORY_SYNC=true
differ "a sync that is neither on nor off" "HISTORY_SYNC must be true" HISTORY_SYNC=yes

if ((failures)); then
  echo "${failures} smoke check(s) failed"
  exit 1
fi
echo "All smoke checks passed."
