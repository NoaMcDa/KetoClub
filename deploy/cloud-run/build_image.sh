#!/usr/bin/env bash
# Builds the backend image (backend/Dockerfile, #171) with the verified
# Keton bundle inside and pushes it to Artifact Registry (#666). Run from
# Cloud Shell, after setup.sh.
#
#   deploy/cloud-run/build_image.sh            # fetch, verify, build, push
#   NO_PUSH=1 deploy/cloud-run/build_image.sh  # build only (a local check)
#   NO_BUNDLE=1 ...                            # no bundle: the server answers
#                                              # with its rules (Keton off)
#
# The build itself fetches the bundle from the private Hugging Face
# repository (#540): backend/tools/fetch_model_bundle.py runs inside it and
# verifies the bundle against BUNDLE_VERSION and BUNDLE_SHA256 (config.sh),
# and any mismatch stops the build. It needs MODEL_BUNDLE_URL and, for a
# private repository, MODEL_BUNDLE_TOKEN in the environment; the token is
# asked for when it is not set. It reaches the build as a build secret
# (--secret ...,env=MODEL_BUNDLE_TOKEN), so it is on no command line and in
# no file, image layer or history. Docker's build cache keeps each verified
# bundle, so a rebuild with the same pin downloads nothing.
set -euo pipefail
# shellcheck source=lib.sh
source "$(dirname "$0")/lib.sh"

command -v docker >/dev/null || die "docker is not installed (Cloud Shell has it)"
if [[ -z "${NO_PUSH:-}" ]]; then
  require_project
fi

build_args=()
if [[ -z "${NO_BUNDLE:-}" ]]; then
  [[ -n "${MODEL_BUNDLE_URL:-}" ]] ||
    die "export MODEL_BUNDLE_URL (backend/.env.example shows its form), or set NO_BUNDLE=1"
  if [[ -z "${MODEL_BUNDLE_TOKEN:-}" ]]; then
    read -r -s -p "Hugging Face read token (not shown, not saved): " MODEL_BUNDLE_TOKEN
    echo
  fi
  export MODEL_BUNDLE_TOKEN
  build_args=(
    --build-arg "MODEL_BUNDLE_URL=${MODEL_BUNDLE_URL}"
    --build-arg "MODEL_BUNDLE_VERSION=${BUNDLE_VERSION}"
    --build-arg "MODEL_BUNDLE_SHA256=${BUNDLE_SHA256}"
    --secret "id=model_bundle_token,env=MODEL_BUNDLE_TOKEN"
  )
fi

revision="$(git -C "${DEPLOY_DIR}" rev-parse --short HEAD 2>/dev/null || echo local)"
if [[ -n "${NO_BUNDLE:-}" ]]; then
  tag="${revision}-nobundle"
else
  tag="${revision}-keton-${BUNDLE_VERSION}"
fi
if [[ -n "${PROJECT_ID}" ]]; then
  image="${IMAGE_REPO}:${tag}"
else
  image="ketoclub-backend-local:${tag}" # NO_PUSH with no project chosen
fi

# The context is backend/; backend/.dockerignore admits only what the image
# needs, so no .env, database, data/ or local bundle can reach a layer.
say "building ${image}"
# --provenance=false: one push is then one version. Otherwise Docker may add
# two small ones, and the repository's "keep the two newest" would count them.
docker build --platform linux/amd64 -f "${BACKEND_DIR}/Dockerfile" \
  --provenance=false \
  "${build_args[@]}" -t "${image}" "${BACKEND_DIR}" ||
  die "the image did not build; with a bundle, the line above names the digest expected and the one found"
docker image inspect "${image}" --format 'image size: {{.Size}} bytes'

if [[ -n "${NO_PUSH:-}" ]]; then
  say "built ${image} (not pushed: NO_PUSH is set)"
  exit 0
fi

say "pushing to Artifact Registry"
gcloud auth configure-docker "${REGISTRY_HOST}" --quiet
docker push "${image}"
echo "${image}" >"${DEPLOY_DIR}/.last_image"
say "pushed ${image}; deploy it with deploy/cloud-run/deploy_service.sh"
