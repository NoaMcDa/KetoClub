#!/usr/bin/env bash
# The web build for Firebase Hosting (#707, architecture.md D65). Builds the
# release web app into build/web and writes build/firebase.json beside it
# (web_headers.py): the page's Content-Security-Policy, the security headers
# and the rewrite path URLs need. It uploads nothing. docs/DEPLOY_WEB.md is
# the setup.
#
#   deploy/firebase-hosting/build.sh
#
# The build's settings come from the environment (in GitHub, repository
# variables of the same names), each passed to Flutter as a --dart-define
# and read by web_headers.py for the policy:
#   KETOCLUB_BACKEND_URL     required: the backend's https URL
#   KETOCLUB_OPERATOR_NAME   required: the full name of the person who runs
#                            Komeet, for the privacy policy and the terms
#                            (D102). A repository secret, so that no log of
#                            this public repository shows it
#   WEB_PROJECT_ID           required: the web app's project, which holds the
#                            contact form's messages (D102)
#   KETOCLUB_CONTACT_URL     the form's address, when it is another one
#   KETOCLUB_MAP_TILE_URL, KETOCLUB_MAP_ATTRIBUTION, KETOCLUB_TIP_URL
#   KETOCLUB_FIREBASE_API_KEY, _APP_ID, _SENDER_ID, _PROJECT_ID,
#   _AUTH_DOMAIN, KETOCLUB_FIREBASE_APP_CHECK_SITE_KEY
#                            sign-in and App Check (docs/ACCOUNTS_SETUP.md)
#   KETOCLUB_APPLE_SIGN_IN=true  Apple sign-in too; unset: Google only (D70)
#   KETOCLUB_DIET_PREFERENCES, KETOCLUB_FACTS_PROVIDER (D64, #812)
#   KETOCLUB_PHOTOS_PROVIDER the company that receives photographs of menus,
#                            with the server's FACTS_ENGINE. Only once the
#                            privacy text says so (D107)
#   KETOCLUB_HISTORY_SYNC=true  offers the history sync, with the server's
#                            HISTORY_SYNC. Only once its privacy text is
#                            approved (D104)
#   MAP_FILE                 the file backend/tools/export_map_file.py made
#                            (D72): shipped as /map_restaurants.json, which
#                            the app is told to read. Unset: no file. Not a
#                            --dart-define itself
#   KETOCLUB_CSP_REPORT_ONLY=true  report, do not block (web_headers.py)
#   KETOCLUB_CANVASKIT_CDN=true  Google's own address serves CanvasKit, more
#                            than half of a first visit, so the free 10 GB a
#                            month last for more people. Read "Room for more
#                            visitors" in docs/DEPLOY_WEB.md first: the
#                            privacy policy has to say so. Not a --dart-define
set -euo pipefail
cd "$(dirname "$0")/../.."

die() {
  printf 'error: %s\n' "$*" >&2
  exit 1
}

[[ -n "${KETOCLUB_BACKEND_URL:-}" ]] ||
  die "set KETOCLUB_BACKEND_URL to the backend's https URL (docs/DEPLOY_WEB.md)"

# The two legal texts are published with the app (D102).
[[ -n "${KETOCLUB_OPERATOR_NAME:-}" ]] ||
  die "set KETOCLUB_OPERATOR_NAME to the full name of the person who runs Komeet (docs/DEPLOY_WEB.md)"
if open_places="$(grep -noE '\[[^]]*\]' assets/legal/*.md)"; then
  printf '%s\n' "${open_places}" >&2
  die "the privacy policy or the terms still have a place to fill in (above)"
fi
for page in privacy_he privacy_en terms_he terms_en; do
  [[ -s "assets/legal/${page}.md" ]] || die "assets/legal/${page}.md is missing"
done
[[ -n "${KETOCLUB_CONTACT_URL:-}" || -n "${WEB_PROJECT_ID:-}" ]] ||
  die "set WEB_PROJECT_ID to the web app's project: the contact form writes there (docs/DEPLOY_WEB.md)"
export KETOCLUB_CONTACT_URL="${KETOCLUB_CONTACT_URL:-https://firestore.googleapis.com/v1/projects/${WEB_PROJECT_ID:-}/databases/(default)/documents}"
# The privacy policy names the company that receives the dishes.
if [[ -n "${KETOCLUB_FACTS_PROVIDER:-}" ]] &&
  ! grep -qiF -- "${KETOCLUB_FACTS_PROVIDER}" assets/legal/privacy_en.md; then
  die "the privacy policy does not name ${KETOCLUB_FACTS_PROVIDER}, the company in KETOCLUB_FACTS_PROVIDER"
fi
# And, in a build that says photographs go to a company, it must name that
# company and no longer say that they go to nobody (D107).
if [[ -n "${KETOCLUB_PHOTOS_PROVIDER:-}" ]]; then
  grep -qiF -- "${KETOCLUB_PHOTOS_PROVIDER}" assets/legal/privacy_en.md ||
    die "the privacy policy does not name ${KETOCLUB_PHOTOS_PROVIDER}, the company in KETOCLUB_PHOTOS_PROVIDER"
  if grep -qF "does not send them to anyone" assets/legal/privacy_en.md ||
    grep -qF "ולא שולח אותם לאף אחד" assets/legal/privacy_he.md; then
    die "the privacy policy still says that photographs are sent to nobody, but KETOCLUB_PHOTOS_PROVIDER is set (docs/decisions/D107.md)"
  fi
fi

case "${KETOCLUB_DIET_PREFERENCES:-false}" in
true)
  # The privacy text must say who receives the dishes (#812, #842).
  [[ -n "${KETOCLUB_FACTS_PROVIDER:-}" ]] ||
    die "KETOCLUB_DIET_PREFERENCES=true needs KETOCLUB_FACTS_PROVIDER, the company that receives the dishes (docs/DEPLOY_CLOUD_RUN.md, section 18)"
  ;;
false) ;;
*) die "KETOCLUB_DIET_PREFERENCES must be true, false or unset" ;;
esac

case "${KETOCLUB_HISTORY_SYNC:-false}" in
true | false) ;;
*) die "KETOCLUB_HISTORY_SYNC must be true, false or unset" ;;
esac

canvaskit=(--no-web-resources-cdn)
case "${KETOCLUB_CANVASKIT_CDN:-false}" in
true) canvaskit=() ;;
false) ;;
*) die "KETOCLUB_CANVASKIT_CDN must be true, false or unset" ;;
esac

command -v flutter >/dev/null || die "flutter is not on the PATH"
flutter --version
flutter config --no-analytics >/dev/null

defines=()
for name in KETOCLUB_BACKEND_URL KETOCLUB_MAP_TILE_URL KETOCLUB_MAP_ATTRIBUTION \
  KETOCLUB_TIP_URL KETOCLUB_FIREBASE_API_KEY KETOCLUB_FIREBASE_APP_ID \
  KETOCLUB_FIREBASE_SENDER_ID KETOCLUB_FIREBASE_PROJECT_ID \
  KETOCLUB_FIREBASE_AUTH_DOMAIN KETOCLUB_FIREBASE_APP_CHECK_SITE_KEY \
  KETOCLUB_APPLE_SIGN_IN KETOCLUB_DIET_PREFERENCES KETOCLUB_FACTS_PROVIDER \
  KETOCLUB_PHOTOS_PROVIDER KETOCLUB_HISTORY_SYNC KETOCLUB_OPERATOR_NAME KETOCLUB_CONTACT_URL; do
  if [[ -n "${!name:-}" ]]; then
    defines+=("--dart-define=${name}=${!name}")
  fi
done

if [[ -n "${MAP_FILE:-}" ]]; then
  [[ -f "${MAP_FILE}" ]] || die "MAP_FILE names no file: ${MAP_FILE}"
  defines+=("--dart-define=KETOCLUB_MAP_FILE_URL=/map_restaurants.json")
fi

echo "== flutter build web"
# --csp: no code generated at run time (no eval). --no-web-resources-cdn:
# CanvasKit is served from the page's own origin, not www.gstatic.com, so
# the policy names one origin fewer for scripts. KETOCLUB_CANVASKIT_CDN=true
# leaves it out.
flutter build web --release --csp "${canvaskit[@]}" "${defines[@]}"

if [[ -n "${MAP_FILE:-}" ]]; then
  echo "== the map's restaurants"
  cp "${MAP_FILE}" build/web/map_restaurants.json
fi

echo "== firebase.json"
python3 deploy/firebase-hosting/web_headers.py --out build/firebase.json
