#!/usr/bin/env bash
# Builds and runs the backend image (backend/Dockerfile) against a stand-in
# Keton bundle served over https from a local folder (#540, #171). CI's
# "Backend image" job runs it; so can anyone with Docker:
#
#   backend/tools/check_image_build.sh
#
# It needs Docker with BuildKit, uv (CHECK_PYTHON=<python> to use another
# interpreter with the backend's dev dependencies), openssl and python3. It
# reaches no network but mirror.gcr.io (the base image and the Dockerfile
# frontend; never Docker Hub, #740), Debian's mirror, PyPI and GitHub's raw
# files (the pinned tessdata_best models, #571): the bundle
# is a few-kilobyte stand-in (tests/keton_bundle.py) on 127.0.0.1, and
# every container runs with no network at all.
#
# What it checks:
#   1. With no bundle the build succeeds and the container answers
#      /v1/health with Keton not configured, as today's backend does.
#   2. A wrong pin, a cut-short graph, no token for a private repository and
#      an unreachable host each fail the build, and the message names the
#      expected digest (and the actual one when bytes were hashed).
#   3. With the right pin and token the build fetches and verifies the
#      bundle, and the container, started with no network, answers with
#      Keton configured and the bundle's version.
#   4. An application change neither downloads the bundle again nor
#      rebuilds its layer.
#   5. The image runs as a user, holds Tesseract with the pinned
#      tessdata_best models for Hebrew and English and no other model (the
#      folder the server reads by default, #571), neither torch nor
#      transformers nor uv, no token in any file, its history or its
#      settings, and fits its size budget.
#
# KEEP_IMAGES=1 keeps the images it built (ketoclub-image-check:*).
set -euo pipefail

backend="$(cd "$(dirname "$0")/.." && pwd)"
run_id="$(date +%s)-$$"
repo="ketoclub-image-check"
# The budget of the image with no bundle (backend/README.md, "Size budget"):
# 555 MiB and 190 MiB compressed were measured on 2026-12-16 with the
# tessdata_best models (#571; 551 and 181 before), so these leave about a
# tenth for growth. The bundle adds its own 570 MiB (502 MiB compressed) to
# the image built with it.
budget_mib="${IMAGE_BUDGET_MIB:-600}"
budget_compressed_mib="${IMAGE_BUDGET_COMPRESSED_MIB:-210}"

work="$(mktemp -d)"
images=()
containers=()
server_pid=""
failures=0

cleanup() {
  local name
  for name in "${containers[@]}"; do
    docker rm -f "${name}" >/dev/null 2>&1 || true
  done
  if [[ -n "${server_pid}" ]]; then
    kill "${server_pid}" 2>/dev/null || true
  fi
  if [[ -z "${KEEP_IMAGES:-}" && ${#images[@]} -gt 0 ]]; then
    docker image rm -f "${images[@]}" >/dev/null 2>&1 || true
  fi
  rm -rf "${work}"
}
trap cleanup EXIT

say() { printf '\n== %s\n' "$*"; }
ok() { echo "  ok: $*"; }
fail() {
  echo "  FAILED: $*"
  failures=$((failures + 1))
}
die() {
  echo "error: $*" >&2
  exit 1
}

for tool in docker openssl python3; do
  command -v "${tool}" >/dev/null || die "${tool} is not installed"
done
if [[ -n "${CHECK_PYTHON:-}" ]]; then
  py=("${CHECK_PYTHON}")
else
  command -v uv >/dev/null || die "uv is not installed (or set CHECK_PYTHON)"
  py=(uv run --locked python)
fi

# --- the stand-in bundle, a cut copy of it, and a host serving both ---------
say "a stand-in bundle, served over https on 127.0.0.1"
# A version of its own each run: the build keeps verified bundles by version
# in its cache, and a cached one would hide the failures this run expects.
version="check-${run_id}"
site="${work}/site"
pin="$(
  cd "${backend}"
  "${py[@]}" - "${site}/good" "${version}" <<'PY'
import sys
from pathlib import Path

from tests.keton_bundle import MAX_LENGTH, build_bundle, example_card, seal_bundle

card = example_card()
card["max_length"] = MAX_LENGTH
card["version"] = sys.argv[2]
folder = build_bundle(Path(sys.argv[1]), card=card)
print(seal_bundle(folder))
PY
)"
[[ "${pin}" =~ ^[0-9a-f]{64}$ ]] || die "the stand-in bundle has no pin: ${pin}"
mkdir -p "${site}/cut"
cp "${site}/good/model_card.json" "${site}/good/tokenizer.json" "${site}/cut/"
graph_bytes="$(wc -c <"${site}/good/model.onnx")"
head -c "$((graph_bytes / 2))" "${site}/good/model.onnx" >"${site}/cut/model.onnx"
echo "keton-${version}, pinned by ${pin}"

mkdir -p "${work}/tls"
cat >"${work}/tls/req.cnf" <<'CNF'
[req]
prompt = no
distinguished_name = dn
x509_extensions = ext
[dn]
CN = 127.0.0.1
[ext]
subjectAltName = IP:127.0.0.1
basicConstraints = critical,CA:TRUE
subjectKeyIdentifier = hash
authorityKeyIdentifier = keyid:always
CNF
openssl req -x509 -newkey rsa:2048 -nodes -days 1 -config "${work}/tls/req.cnf" \
  -keyout "${work}/tls/key.pem" -out "${work}/tls/cert.pem" 2>/dev/null ||
  die "openssl could not make the stand-in host's certificate"

# The repository is private: every file needs this token, as Hugging Face's
# does. It must reach the bundle step and nothing else.
token="check-token-${run_id}-not-a-real-one"
export MODEL_BUNDLE_TOKEN="${token}"
python3 - "${site}" "${work}/tls/cert.pem" "${work}/tls/key.pem" \
  "${work}/port" "${token}" "${work}/requests.log" <<'PY' &
import http.server
import ssl
import sys

root, cert, key, port_file, token, log_path = sys.argv[1:7]


class Handler(http.server.SimpleHTTPRequestHandler):
    def __init__(self, *args, **kwargs):
        super().__init__(*args, directory=root, **kwargs)

    def do_GET(self):
        with open(log_path, "a", encoding="utf-8") as log:
            log.write(self.path + "\n")
        if self.headers.get("Authorization") != f"Bearer {token}":
            self.send_error(401)
            return
        super().do_GET()

    def log_message(self, *args):
        pass


httpd = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Handler)
context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
context.load_cert_chain(cert, key)
httpd.socket = context.wrap_socket(httpd.socket, server_side=True)
with open(port_file + ".tmp", "w", encoding="utf-8") as handle:
    handle.write(str(httpd.server_address[1]))
import os

os.replace(port_file + ".tmp", port_file)
httpd.serve_forever()
PY
server_pid=$!
for _ in $(seq 1 50); do
  [[ -s "${work}/port" ]] && break
  sleep 0.1
done
[[ -s "${work}/port" ]] || die "the stand-in host did not start"
port="$(cat "${work}/port")"
closed_port="$(python3 -c 'import socket; s = socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1]); s.close()')"
host="https://127.0.0.1:${port}"
: >"${work}/requests.log"
downloads() { grep -c "^/good/model.onnx$" "${work}/requests.log" || true; }

# --- building ---------------------------------------------------------------
# A staged copy of the context, so the application change in step 4 never
# touches the repository.
context="${work}/context"
mkdir -p "${context}/tools"
cp "${backend}/Dockerfile" "${backend}/.dockerignore" "${backend}/pyproject.toml" \
  "${backend}/uv.lock" "${context}/"
cp -R "${backend}/app" "${context}/app"
cp "${backend}/tools/fetch_model_bundle.py" "${context}/tools/"

# build <name> <url> <sha256> [docker build options...]: the log is
# ${work}/build-<name>.log; succeeds when the build does. A build that a
# registry turned away with 429 (mirror.gcr.io's per-minute quota, say) is
# built again after a wait, up to three times: that refusal is the
# registry's, not the image's. Any other failure is final.
build() {
  local name="$1" url="$2" sha="$3"
  shift 3
  local image="${repo}:${name}-${run_id}"
  local log="${work}/build-${name}.log" attempt
  images+=("${image}")
  echo "  building ${name}"
  for attempt in 1 2 3 4; do
    docker build --network host --progress plain \
      --build-arg "MODEL_BUNDLE_URL=${url}" \
      --build-arg "MODEL_BUNDLE_VERSION=${url:+${version}}" \
      --build-arg "MODEL_BUNDLE_SHA256=${sha}" \
      --secret "id=model_bundle_ca,src=${work}/tls/cert.pem" \
      "$@" -t "${image}" "${context}" >"${log}" 2>&1 && return 0
    grep -qE "429 Too Many Requests|toomanyrequests" "${log}" && ((attempt < 4)) || return 1
    echo "  a registry answered 429; building ${name} again in $((attempt * 30)) s"
    sleep $((attempt * 30))
  done
}
with_token=(--secret "id=model_bundle_token,env=MODEL_BUNDLE_TOKEN")
log_has() { grep -qF -- "$2" "${work}/build-$1.log"; }
show_log() { tail -n 40 "${work}/build-$1.log" | sed 's/^/    | /'; }

say "1. no bundle"
if build nobundle "" ""; then
  ok "the build succeeds with no bundle URL"
  log_has nobundle "no MODEL_BUNDLE_URL" && ok "the bundle step says it skipped" ||
    fail "the bundle step did not say it skipped"
else
  show_log nobundle
  die "the image does not build with no bundle"
fi

say "2. builds that must fail"
expect_failure() { # <name> <what> <text the log must hold>...
  local name="$1" what="$2"
  shift 2
  if build "${name}" "$@"; then
    fail "${what}: the build succeeded"
    return
  fi
  ok "${what}: the build fails"
}
must_say() { # <name> <text>
  if log_has "$1" "$2"; then ok "  it says: ${2}"; else
    fail "the ${1} build's log lacks: ${2}"
    show_log "$1"
  fi
}
wrong="$(printf '%064d' 0)"
expect_failure wrongpin "a wrong pin" "${host}/good" "${wrong}" "${with_token[@]}"
must_say wrongpin "model_card.json does not match MODEL_BUNDLE_SHA256 (expected sha256 ${wrong}, actual ${pin})"
expect_failure cut "a cut-short graph" "${host}/cut" "${pin}" "${with_token[@]}"
must_say cut "model.onnx does not match the checksum in its card (expected sha256 "
must_say cut "expected keton-${version} with model_card.json sha256 ${pin}"
expect_failure notoken "no token for the private repository" "${host}/good" "${pin}"
must_say notoken "accessDenied: model_card.json: the host answered 401"
expect_failure unreachable "an unreachable host" "https://127.0.0.1:${closed_port}/good" "${pin}" "${with_token[@]}"
must_say unreachable "downloadFailed: model_card.json"
must_say unreachable "expected keton-${version} with model_card.json sha256 ${pin}"
[[ "$(downloads)" == 0 ]] && ok "nothing was taken from the good folder yet" ||
  fail "the failing builds downloaded the good graph"

say "3. the right pin"
if build bundled "${host}/good" "${pin}" "${with_token[@]}"; then
  ok "the build succeeds with the right pin and token"
  must_say bundled "ready: the pinned bundle is downloaded and verified"
else
  show_log bundled
  die "the image does not build with its bundle"
fi
[[ "$(downloads)" == 1 ]] && ok "the graph was downloaded once" ||
  fail "the graph was downloaded $(downloads) times"

say "4. an application change"
echo "# an application change (check_image_build.sh)" >>"${context}/app/main.py"
if build appchange "${host}/good" "${pin}" "${with_token[@]}"; then
  ok "the build succeeds"
else
  show_log appchange
  die "the image does not build after an application change"
fi
[[ "$(downloads)" == 1 ]] && ok "the bundle was not downloaded again" ||
  fail "an application change downloaded the bundle again"
layers() { docker image inspect -f '{{range .RootFS.Layers}}{{println .}}{{end}}' "$1" | sed '/^$/d'; }
before="$(layers "${repo}:bundled-${run_id}")"
after="$(layers "${repo}:appchange-${run_id}")"
count="$(wc -l <<<"${before}")"
# Only the last two layers hold app/ (its files and their bytecode).
if [[ "$(head -n "$((count - 2))" <<<"${before}")" == "$(head -n "$((count - 2))" <<<"${after}")" ]] &&
  [[ "${before}" != "${after}" ]]; then
  ok "every layer but app/'s is reused, the bundle's included"
else
  fail "an application change rebuilt more than app/'s layers"
fi
echo "# a change to a file the fetch tool imports" >>"${context}/app/config.py"
if build configchange "${host}/good" "${pin}" "${with_token[@]}"; then
  must_say configchange "ready: the pinned bundle is already in place"
  [[ "$(downloads)" == 1 ]] && ok "a change to config.py verifies the cached bundle, no download" ||
    fail "a change to config.py downloaded the bundle again"
else
  show_log configchange
  fail "the image does not build after a change to config.py"
fi

say "5. the containers, with no network"
# start <name> <image>: runs it detached, with no network, as the
# container ${repo}-<name>-${run_id}. The image's own setting is Firestore
# (D84), which needs a network, so these keep their data in memory.
start() {
  local name="${repo}-$1-${run_id}"
  containers+=("${name}")
  docker run -d --name "${name}" --network none -e STORE_IN_MEMORY=true "$2" >/dev/null
}
# health <container>: the health check's line once it passes and Keton's load
# is over (D88), 90 s at most.
health() {
  local line
  for _ in $(seq 1 90); do
    if line="$(docker exec "$1" python -m app.healthcheck 2>/dev/null)" &&
      [[ "${line}" != *'"model_loading":true'* ]]; then
      echo "${line}"
      return 0
    fi
    sleep 1
  done
  docker logs "$1" 2>&1 | tail -n 30 | sed 's/^/    | /' >&2
  return 1
}
docker_health() { # <container>: Docker's own status, once it settles
  local status=""
  for _ in $(seq 1 60); do
    status="$(docker inspect -f '{{.State.Health.Status}}' "$1")"
    [[ "${status}" == "starting" ]] || break
    sleep 1
  done
  echo "${status}"
}

start nobundle "${repo}:nobundle-${run_id}"
plain="${repo}-nobundle-${run_id}"
if line="$(health "${plain}")"; then
  echo "  ${line}"
  [[ "${line}" == *'"model_configured":false'* ]] && ok "no bundle: Keton is not configured" ||
    fail "no bundle, yet Keton is configured"
else
  fail "the image with no bundle never answered /v1/health"
fi
[[ "$(docker_health "${plain}")" == "healthy" ]] && ok "Docker's health check passes" ||
  fail "Docker's health check is $(docker_health "${plain}")"

start bundled "${repo}:bundled-${run_id}"
keton="${repo}-bundled-${run_id}"
if line="$(health "${keton}")"; then
  echo "  ${line}"
  if [[ "${line}" == *'"model_configured":true'* && "${line}" == *"\"model_version\":\"${version}\""* ]]; then
    ok "with the bundle, and no network: Keton ${version} is configured"
  else
    fail "with the bundle, Keton is not configured"
    docker logs "${keton}" 2>&1 | tail -n 20 | sed 's/^/    | /'
  fi
else
  fail "the image with the bundle never answered /v1/health"
fi

image="${repo}:bundled-${run_id}"
env_of() { docker image inspect -f '{{range .Config.Env}}{{println .}}{{end}}' "$1"; }
for setting in "CLASSIFIER_ENGINE=keton" "MODEL_BUNDLE_PATH=/srv/bundle/keton" \
  "MODEL_BUNDLE_VERSION=${version}" "MODEL_BUNDLE_SHA256=${pin}"; do
  grep -qxF "${setting}" <<<"$(env_of "${image}")" && ok "with the bundle: ${setting}" ||
    fail "the image with the bundle lacks ${setting}"
done
for setting in "CLASSIFIER_ENGINE=off" "MODEL_BUNDLE_PATH=" "MODEL_BUNDLE_SHA256="; do
  grep -qxF "${setting}" <<<"$(env_of "${repo}:nobundle-${run_id}")" && ok "no bundle: ${setting}" ||
    fail "the image with no bundle lacks ${setting}"
done
inside() { docker run --rm --network none "${image}" "$@"; }
[[ "$(inside ls /srv/bundle/keton | tr '\n' ' ')" == "model.onnx model_card.json tokenizer.json " ]] &&
  ok "the server's user reads the bundle's three files" || fail "the bundle cannot be read: $(inside ls -la /srv/bundle 2>&1)"
[[ "$(inside id -u)" == "10001" ]] && ok "it runs as uid 10001, not root" || fail "it runs as $(inside id -u)"
# The models (#571): the server's own choice of folder, the files there
# against the server's pins, Tesseract's languages from that folder, and no
# other model anywhere Tesseract looks by itself.
models="$(inside python -c 'from app.reading.tesseract import models_folder; print(models_folder(""))' 2>&1 || true)"
[[ "${models}" == "/srv/tessdata_best" ]] && ok "with TESSDATA_DIR empty the server reads /srv/tessdata_best" ||
  fail "with TESSDATA_DIR empty the server reads: ${models}"
pins="$(inside python -c '
import hashlib
from app.reading.tessdata import BEST_MODELS, DEFAULT_DIR
for name, pin in BEST_MODELS.items():
    actual = hashlib.sha256((DEFAULT_DIR / name).read_bytes()).hexdigest()
    print(name, "matches" if actual == pin else "differs")
' 2>&1 || true)"
[[ "${pins}" == $'heb.traineddata matches\neng.traineddata matches' ]] &&
  ok "heb and eng are tessdata_best, by the server's sha256 pins" || fail "the models: ${pins}"
langs="$(inside tesseract --tessdata-dir /srv/tessdata_best --list-langs 2>&1 || true)"
[[ "${langs}" == *heb* && "${langs}" == *eng* ]] && ok "Tesseract reads Hebrew and English" ||
  fail "Tesseract lacks a language: ${langs}"
others="$(docker run --rm --user 0 --network none "${image}" \
  find / -xdev -name '*.traineddata' -not -path '/srv/tessdata_best/*' 2>&1 || true)"
[[ -z "${others}" ]] && ok "no other Tesseract model (Debian's tessdata_fast is kept out)" ||
  fail "other models in the image: ${others}"
inside python -c "import importlib.util as u, sys; sys.exit(any(u.find_spec(m) for m in ('torch', 'transformers')))" &&
  ok "neither torch nor transformers" || fail "torch or transformers is in the image"
inside sh -c 'command -v uv' >/dev/null && fail "uv is in the image" || ok "uv is not in the image"
[[ "$(inside ls -A /srv | tr '\n' ' ')" == ".venv app bundle tessdata_best " ]] &&
  ok "/srv holds only .venv, app, bundle and tessdata_best" ||
  fail "/srv holds $(inside ls -A /srv | tr '\n' ' ')"
[[ "$(docker run --rm --network none "${repo}:nobundle-${run_id}" ls -A /srv/bundle)" == "" ]] &&
  ok "the image with no bundle has an empty /srv/bundle" || fail "the image with no bundle holds a bundle"
if inside sh -c "grep -rlF '${token}' / --exclude-dir=proc --exclude-dir=sys --exclude-dir=dev 2>/dev/null" |
  grep -q .; then
  fail "the token is in a file of the image"
else
  ok "the token is in no file of the image"
fi
if docker history --no-trunc "${image}" | grep -qF "${token}" ||
  docker image inspect "${image}" | grep -qF "${token}"; then
  fail "the token is in the image's history or settings"
else
  ok "the token is in neither the history nor the settings"
fi

say "6. size"
# Uncompressed: every file of the image's own file system, as root so no
# folder is skipped. Compressed: the saved image through gzip, about what a
# registry stores (a layer saved already compressed barely shrinks again).
# Docker's own .Size means one or the other depending on its image store.
size_of() { docker run --rm --user 0 --network none "$1" du -sxk / | awk '{print $1 * 1024}'; }
mib() { echo $(($1 / 1048576)); }
plain_bytes="$(size_of "${repo}:nobundle-${run_id}")"
plain_gz="$(docker save "${repo}:nobundle-${run_id}" | gzip -c | wc -c)"
echo "  no bundle: $(mib "${plain_bytes}") MiB (${plain_bytes} bytes) uncompressed, $(mib "${plain_gz}") MiB (${plain_gz} bytes) compressed"
echo "  Docker's own size of it: $(docker image inspect -f '{{.Size}}' "${repo}:nobundle-${run_id}") bytes"
echo "  what takes the room (MiB):"
docker run --rm --user 0 --network none "${repo}:nobundle-${run_id}" sh -c '
  du -sxk /usr/local /usr/lib /usr/share /usr/bin /var /etc /srv/.venv /srv/app 2>/dev/null
  du -sk /srv/.venv/lib/python3.12/site-packages/* 2>/dev/null | sort -rn | head -n 12
' | awk '{printf "    %6.1f  %s\n", $1 / 1024, $2}'
echo "  the real bundle adds 570 MiB (597,525,643 bytes) uncompressed, 502 MiB (526,676,896 bytes) gzipped"
(($(mib "${plain_bytes}") <= budget_mib)) && ok "within ${budget_mib} MiB" ||
  fail "over the budget of ${budget_mib} MiB"
(($(mib "${plain_gz}") <= budget_compressed_mib)) && ok "within ${budget_compressed_mib} MiB gzipped" ||
  fail "over the budget of ${budget_compressed_mib} MiB gzipped"

if ((failures)); then
  echo
  echo "${failures} image check(s) failed"
  exit 1
fi
echo
echo "All image checks passed."
