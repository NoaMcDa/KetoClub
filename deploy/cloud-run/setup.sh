#!/usr/bin/env bash
# One-time project setup for the backend on Cloud Run (#666): the APIs, the
# image repository with a cleanup policy, and the service's own identity.
# Safe to run again. Run from Cloud Shell after choosing the project:
#
#   gcloud config set project <PROJECT_ID>
#   deploy/cloud-run/setup.sh
set -euo pipefail
# shellcheck source=lib.sh
source "$(dirname "$0")/lib.sh"
require_project

account="$(billing_account)"
[[ -n "${account}" ]] ||
  die "project ${PROJECT_ID} has no billing account; link one first (docs/DEPLOY_CLOUD_RUN.md, step 1)"

say "enabling the APIs (a minute or two the first time)"
gcloud services enable --project "${PROJECT_ID}" \
  run.googleapis.com \
  artifactregistry.googleapis.com \
  secretmanager.googleapis.com \
  cloudbilling.googleapis.com \
  billingbudgets.googleapis.com \
  pubsub.googleapis.com \
  cloudfunctions.googleapis.com \
  cloudbuild.googleapis.com \
  eventarc.googleapis.com \
  iam.googleapis.com

say "image repository ${REPOSITORY} in ${REGION}"
if gcloud artifacts repositories describe "${REPOSITORY}" \
  --project "${PROJECT_ID}" --location "${REGION}" >/dev/null 2>&1; then
  echo "repository exists"
else
  gcloud artifacts repositories create "${REPOSITORY}" \
    --project "${PROJECT_ID}" --location "${REGION}" \
    --repository-format docker \
    --description "KetoClub backend images"
fi
# Keep the two newest images and delete the rest after a day. Artifact
# Registry's free tier is 0.5 GB and one image with the bundle is about
# 0.6 GB compressed; two images with the same bundle share its layer.
policy="$(mktemp)"
trap 'rm -f "${policy}"' EXIT
cat >"${policy}" <<'JSON'
[
  {
    "name": "keep-two-newest",
    "action": {"type": "Keep"},
    "mostRecentVersions": {"keepCount": 2}
  },
  {
    "name": "delete-older",
    "action": {"type": "Delete"},
    "condition": {"tagState": "any", "olderThan": "1d"}
  }
]
JSON
gcloud artifacts repositories set-cleanup-policies "${REPOSITORY}" \
  --project "${PROJECT_ID}" --location "${REGION}" \
  --policy "${policy}" --no-dry-run --format none

say "the service's identity (its one project role, Firestore's, is firestore_setup.sh's)"
ensure_service_account "${RUNTIME_SA_NAME}" "KetoClub backend (Cloud Run)"

say "done; next: deploy/cloud-run/firestore_setup.sh"
