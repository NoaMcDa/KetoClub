#!/usr/bin/env bash
# The web build for Cloudflare Pages (#707, architecture.md D60): Pages'
# build command. Builds the release web app into build/web and writes its
# _headers (web_headers.py), the page's Content-Security-Policy and security
# headers. docs/DEPLOY_WEB.md is the setup.
#
#   deploy/cloudflare-pages/build.sh
#
# The build's settings come from the environment (Pages: Settings →
# Variables and Secrets, for Production and Preview), each passed to Flutter
# as a --dart-define and read by web_headers.py for the policy:
#   KETOCLUB_BACKEND_URL     required: the backend's https URL
#   KETOCLUB_MAP_TILE_URL, KETOCLUB_MAP_ATTRIBUTION, KETOCLUB_TIP_URL
#   KETOCLUB_FIREBASE_API_KEY, _APP_ID, _SENDER_ID, _PROJECT_ID,
#   _AUTH_DOMAIN, KETOCLUB_FIREBASE_APP_CHECK_SITE_KEY
#   KETOCLUB_DIET_PREFERENCES, KETOCLUB_FACTS_PROVIDER (D64, #812)
#                            sign-in and App Check (docs/ACCOUNTS_SETUP.md)
#   KETOCLUB_CSP_REPORT_ONLY=true  report, do not block (web_headers.py)
#
# Cloudflare's build image has no Flutter: when `flutter` is not on the
# PATH, the release pubspec.yaml names is cloned once into $FLUTTER_HOME
# (default ~/flutter).
set -euo pipefail
cd "$(dirname "$0")/../.."

die() {
  printf 'error: %s\n' "$*" >&2
  exit 1
}

[[ -n "${KETOCLUB_BACKEND_URL:-}" ]] ||
  die "set KETOCLUB_BACKEND_URL to the backend's https URL (docs/DEPLOY_WEB.md)"

if ! command -v flutter >/dev/null; then
  # pubspec.yaml's environment.flutter, ">=3.50.3": the release CI pins.
  version="$(sed -n 's/^  flutter: ">=\([0-9.]*\)"$/\1/p' pubspec.yaml)"
  [[ -n "${version}" ]] || die "no Flutter version in pubspec.yaml"
  home="${FLUTTER_HOME:-${HOME}/flutter}"
  if [[ ! -x "${home}/bin/flutter" ]]; then
    echo "== installing Flutter ${version} into ${home}"
    git clone --quiet --depth 1 --branch "${version}" \
      https://github.com/flutter/flutter.git "${home}"
  fi
  export PATH="${home}/bin:${PATH}"
fi
flutter --version
flutter config --no-analytics >/dev/null

defines=()
for name in KETOCLUB_BACKEND_URL KETOCLUB_MAP_TILE_URL KETOCLUB_MAP_ATTRIBUTION \
  KETOCLUB_TIP_URL KETOCLUB_FIREBASE_API_KEY KETOCLUB_FIREBASE_APP_ID \
  KETOCLUB_FIREBASE_SENDER_ID KETOCLUB_FIREBASE_PROJECT_ID \
  KETOCLUB_FIREBASE_AUTH_DOMAIN KETOCLUB_FIREBASE_APP_CHECK_SITE_KEY \
  KETOCLUB_DIET_PREFERENCES KETOCLUB_FACTS_PROVIDER; do
  if [[ -n "${!name:-}" ]]; then
    defines+=("--dart-define=${name}=${!name}")
  fi
done

echo "== flutter build web"
# --csp: no code generated at run time (no eval). --no-web-resources-cdn:
# CanvasKit is served from the page's own origin, not www.gstatic.com, so
# the policy names one origin fewer for scripts.
flutter build web --release --csp --no-web-resources-cdn "${defines[@]}"

echo "== _headers"
python3 deploy/cloudflare-pages/web_headers.py --out build/web/_headers
