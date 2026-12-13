# shellcheck shell=bash
# The Cloud Run deployment of the KetoClub backend and its cost cap (#666).
#
# Sourced by every script in this folder; never run on its own. The values
# that make the cap are constants here, in git, and no environment variable
# overrides them: change them only in this file, in a reviewed commit.
# The project, region and names may come from the environment, so the same
# scripts serve a test project. docs/DEPLOY_CLOUD_RUN.md explains each one.

# --- Where ---------------------------------------------------------------------
# The project: $PROJECT_ID, or the one `gcloud config set project` chose.
PROJECT_ID="${PROJECT_ID:-$(gcloud config get-value project 2>/dev/null || true)}"
# me-west1 (Tel Aviv): nearest the app's users, and a Tier 1 region, so the
# free tier is spent at Tier 1 prices (https://cloud.google.com/run/pricing).
REGION="${REGION:-me-west1}"
# The kill switch's region. Same as the service unless Cloud Run functions
# refuses it there; any region works, it only calls Google's APIs.
FUNCTION_REGION="${FUNCTION_REGION:-$REGION}"

# --- Names -------------------------------------------------------------------
SERVICE="${SERVICE:-ketoclub-backend}"
REPOSITORY="${REPOSITORY:-ketoclub}"
IMAGE_NAME="${IMAGE_NAME:-backend}"
RUNTIME_SA_NAME="${RUNTIME_SA_NAME:-ketoclub-backend}"
CAP_SA_NAME="${CAP_SA_NAME:-ketoclub-cost-cap}"
BUILDER_SA_NAME="${BUILDER_SA_NAME:-ketoclub-fn-builder}"
BUDGET_TOPIC="${BUDGET_TOPIC:-ketoclub-budget}"
BUDGET_NAME="${BUDGET_NAME:-ketoclub-monthly-cap}"
KILL_SWITCH_FUNCTION="${KILL_SWITCH_FUNCTION:-ketoclub-cost-cap}"
# Secret Manager secret names. Each is optional: a secret that does not
# exist is simply not mounted, and the setting keeps its default.
ADMIN_TOKEN_SECRET="${ADMIN_TOKEN_SECRET:-ketoclub-admin-token}"

# --- Firestore (D47) -------------------------------------------------------------
# The backend's store: the shared menus, the restaurants, the map's tiles,
# the analysis cache and Keton's prediction log. firestore_setup.sh creates
# the database, its rules (deny every client), its index exemptions and the
# TTL policies (firestore.rules, firestore.indexes.json).
FIRESTORE_DATABASE="${FIRESTORE_DATABASE:-(default)}"
# me-west1, beside the service: no cross-region traffic, and Firestore's
# free tier (50,000 reads, 20,000 writes a day) applies in it.
FIRESTORE_LOCATION="${FIRESTORE_LOCATION:-${REGION}}"

# --- The cap (constants; #666) ------------------------------------------------
# At most one instance: the worst month is one instance busy every second
# of it (docs/DEPLOY_CLOUD_RUN.md, "What the cap costs at worst"). One
# instance also keeps the in-memory rate limiters and the Keton bundle
# single (#537).
readonly MAX_INSTANCES=1
# Nothing runs, and nothing is billed, while no request is being served.
readonly MIN_INSTANCES=0
# 1 vCPU and 2 GiB: Keton peaks at about 1.1 GiB resident and 1.8 GiB
# committed (docs/KETON_HOSTING_FIT.md). More than 1 GiB needs 1 vCPU.
readonly CPU=1
readonly MEMORY=2Gi
# Requests one instance takes at once. Keton itself runs one menu at a time
# (MODEL_MAX_CONCURRENT_INFERENCES=1) and queues the rest in the process
# until KETON_DEADLINE_SECONDS; the light routes (health, places, website)
# run beside it. 8 bounds the request bodies held in memory: 8 scans of
# 24 MiB are 192 MiB on top of Keton's peak.
readonly CONCURRENCY=8
# Cloud Run's default. The app gives up after 120 s and reads the menu on
# the device (backendMenuTimeout, llmRequestTimeout).
readonly REQUEST_TIMEOUT=300

# --- Keton --------------------------------------------------------------------
# The serving bundle (docs/KETON_0_5_1.md) and its pin: the sha256 of its
# model_card.json, as backend/.env.example lists it. A release or rollback
# changes these two lines (#538) and rebuilds the image.
BUNDLE_VERSION="${BUNDLE_VERSION:-0.5.1}"
BUNDLE_SHA256="${BUNDLE_SHA256:-c4d2655581b2bd19a6d7be3ddd2a5d850c0412437585e7ba662171b93111ed8f}"
# Inside the image (deploy/cloud-run/Dockerfile copies bundle/ to /srv/bundle).
BUNDLE_PATH_IN_IMAGE="/srv/bundle/keton-${BUNDLE_VERSION}"

# --- The kill switch ------------------------------------------------------------
# What the kill switch does once the month's cost reaches the budget:
#   close-service    removes public access to the service (allUsers loses
#                    roles/run.invoker). Requests are refused by IAM, and
#                    requests denied by IAM are not billed. Reversible with
#                    reopen_service.sh. Nothing is deleted. The default.
#   disable-billing  Google's documented pattern: unlinks the project from
#                    its billing account. Stops every paid service in the
#                    project; resources may be deleted irretrievably.
KILL_SWITCH_MODE="${KILL_SWITCH_MODE:-close-service}"
# true: the switch only logs what it would do. install_cost_cap.sh refuses
# disable-billing with this false until it has been tested once.
KILL_SWITCH_DRY_RUN="${KILL_SWITCH_DRY_RUN:-false}"

# --- Derived -------------------------------------------------------------------
REGISTRY_HOST="${REGION}-docker.pkg.dev"
IMAGE_REPO="${REGISTRY_HOST}/${PROJECT_ID}/${REPOSITORY}/${IMAGE_NAME}"
RUNTIME_SA="${RUNTIME_SA_NAME}@${PROJECT_ID}.iam.gserviceaccount.com"
CAP_SA="${CAP_SA_NAME}@${PROJECT_ID}.iam.gserviceaccount.com"
BUILDER_SA="${BUILDER_SA_NAME}@${PROJECT_ID}.iam.gserviceaccount.com"

# The folder holding these scripts, and the repository's backend/.
DEPLOY_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BACKEND_DIR="$(cd "${DEPLOY_DIR}/../../backend" && pwd)"

export MAX_INSTANCES MIN_INSTANCES CPU MEMORY CONCURRENCY REQUEST_TIMEOUT
export PROJECT_ID REGION FUNCTION_REGION SERVICE REPOSITORY IMAGE_NAME \
  RUNTIME_SA_NAME CAP_SA_NAME BUILDER_SA_NAME BUDGET_TOPIC BUDGET_NAME \
  KILL_SWITCH_FUNCTION ADMIN_TOKEN_SECRET FIRESTORE_DATABASE FIRESTORE_LOCATION \
  BUNDLE_VERSION \
  BUNDLE_SHA256 BUNDLE_PATH_IN_IMAGE KILL_SWITCH_MODE KILL_SWITCH_DRY_RUN \
  REGISTRY_HOST IMAGE_REPO RUNTIME_SA CAP_SA BUILDER_SA DEPLOY_DIR BACKEND_DIR
