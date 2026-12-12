#!/usr/bin/env bash
# Builds the backend image with the verified Keton bundle inside and pushes
# it to Artifact Registry (#666). Run from Cloud Shell, after setup.sh.
#
#   deploy/cloud-run/build_image.sh            # fetch, verify, build, push
#   NO_PUSH=1 deploy/cloud-run/build_image.sh  # build only (a local check)
#   NO_BUNDLE=1 ...                            # no bundle: the server answers
#                                              # with its rules (Keton off)
#
# The bundle comes from the private Hugging Face repository through
# backend/tools/fetch_model_bundle.py, which verifies it against
# BUNDLE_SHA256 (config.sh). It needs MODEL_BUNDLE_URL and, for a private
# repository, MODEL_BUNDLE_TOKEN in the environment; the token is asked for
# when it is not set. It is never written to a file or an image layer.
# A bundle already in backend/bundle/keton-<version> is verified and reused.
set -euo pipefail
# shellcheck source=lib.sh
source "$(dirname "$0")/lib.sh"

command -v docker >/dev/null || die "docker is not installed (Cloud Shell has it)"
if [[ -z "${NO_PUSH:-}" ]]; then
  require_project
fi

bundle_dir="${BACKEND_DIR}/bundle/keton-${BUNDLE_VERSION}"
if [[ -z "${NO_BUNDLE:-}" ]]; then
  command -v uv >/dev/null ||
    die "uv is not installed: run 'pip install --user uv' (or see https://docs.astral.sh/uv/)"
  if [[ ! -f "${bundle_dir}/model.onnx" && -z "${MODEL_BUNDLE_URL:-}" ]]; then
    die "no bundle at ${bundle_dir}: export MODEL_BUNDLE_URL (backend/.env.example shows its form)"
  fi
  if [[ ! -f "${bundle_dir}/model.onnx" && -z "${MODEL_BUNDLE_TOKEN:-}" ]]; then
    read -r -s -p "Hugging Face read token (not shown, not saved): " MODEL_BUNDLE_TOKEN
    echo
    export MODEL_BUNDLE_TOKEN
  fi
  say "fetching and verifying keton-${BUNDLE_VERSION}"
  (
    cd "${BACKEND_DIR}"
    MODEL_BUNDLE_PATH="${bundle_dir}" \
      MODEL_BUNDLE_VERSION="${BUNDLE_VERSION}" \
      MODEL_BUNDLE_SHA256="${BUNDLE_SHA256}" \
      uv run --no-dev python tools/fetch_model_bundle.py
  ) || die "the bundle is not in place and verified; nothing was built"
fi

# A staged context: only what the image needs, so nothing else can leak in.
context="$(mktemp -d)"
trap 'rm -rf "${context}"' EXIT
cp "${BACKEND_DIR}/pyproject.toml" "${BACKEND_DIR}/uv.lock" "${context}/"
cp -R "${BACKEND_DIR}/app" "${context}/app"
find "${context}/app" -name '__pycache__' -type d -prune -exec rm -rf {} +
mkdir -p "${context}/bundle"
if [[ -z "${NO_BUNDLE:-}" ]]; then
  mkdir -p "${context}/bundle/keton-${BUNDLE_VERSION}"
  for file in model.onnx tokenizer.json model_card.json; do
    cp "${bundle_dir}/${file}" "${context}/bundle/keton-${BUNDLE_VERSION}/"
  done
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

say "building ${image}"
docker build --platform linux/amd64 -f "${DEPLOY_DIR}/Dockerfile" -t "${image}" "${context}"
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
