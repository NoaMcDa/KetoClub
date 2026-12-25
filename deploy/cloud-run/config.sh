# shellcheck shell=bash
# The Cloud Run deployment of the Komeet backend and its cost cap (#666).
#
# Sourced by every script in this folder; never run on its own. The values
# that make the instance cap are constants here, in git, and no environment
# variable overrides them: change them only in this file, in a reviewed
# commit. The project, region, names, the budget and the owner's other
# defaults may come from the environment, so the same scripts serve a test
# project. docs/DEPLOY_CLOUD_RUN.md explains each one.

# --- Where ---------------------------------------------------------------------
# The project: $PROJECT_ID, or the one `gcloud config set project` chose.
PROJECT_ID="${PROJECT_ID:-$(gcloud config get-value project 2>/dev/null || true)}"
# me-west1 (Tel Aviv): nearest the app's users, and a Tier 1 region, so the
# free tier is spent at Tier 1 prices (https://cloud.google.com/run/pricing).
REGION="${REGION:-me-west1}"
# The kill switch's region. Any region works: it only calls Google's APIs.
# Not the service's, because a new project may be refused builds in most
# regions; europe-west1 is one that Google's support names as always open
# (docs/DEPLOY_CLOUD_RUN.md, step 7). Tier 1 prices too.
FUNCTION_REGION="${FUNCTION_REGION:-europe-west1}"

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
# Its protection (D52, control 7): delete protection on, and one weekly
# backup kept four weeks (Firestore keeps at most 14). A backup is a full
# copy of the data and its index configuration, not of the rules or the
# TTL policies (docs/DEPLOY_CLOUD_RUN.md, "Restoring Firestore").
readonly FIRESTORE_BACKUP_RETENTION=4w
# The day of the week (UTC) the backup is taken; Google picks the hour.
FIRESTORE_BACKUP_DAY="${FIRESTORE_BACKUP_DAY:-SUN}"
# The server-wide cap on menu-store writes (D56, #705), every client
# together, sized by Firestore's free 20,000 writes a day (the owner's
# choice; D60 amends D56): an upload writes 4 to 6 documents, so 3,300
# uploads are at most 19,800 writes. Constants, as the backend's defaults.
readonly MENU_STORE_WRITES_PER_HOUR=500
readonly MENU_STORE_WRITES_PER_DAY=3300
# The _Default sink's exclusion that keeps Cloud Run's request log (client
# IPs, full URLs) out of storage (#706, D60).
readonly REQUEST_LOG_EXCLUSION=ketoclub-no-request-log

# --- Email alerts (D52, control 8) ---------------------------------------------
# alerts_setup.sh: one email notification channel for the owner, five
# alerting policies and the review queue's daily reminder job (D63). The address itself is never here or anywhere in git:
# it is given to the script as an argument or as $ALERT_EMAIL.
ALERT_CHANNEL_NAME="${ALERT_CHANNEL_NAME:-ketoclub-owner-email}"
ALERT_POLICY_PREFIX="${ALERT_POLICY_PREFIX:-ketoclub}"
# The text of the backend's warning line when an IP is blocked from
# /v1/admin/* (control 4). Matched as a substring of a plain-text line, or
# as a structured line's "event" or "message" field.
readonly ALERT_ADMIN_BLOCK_TEXT="admin blocked"
# More than this many replies of each kind in one window sends an email.
readonly ALERT_429_THRESHOLD=100
readonly ALERT_5XX_THRESHOLD=20
readonly ALERT_WINDOW=300s
# The review queue (D57, D63): the backend's warning line for every report
# (app/routers/reports.py, REPORT_ALERT_TEXT) and its daily line when an item
# waits past 48 hours (app/routers/moderation_reminder.py,
# OVERDUE_ALERT_TEXT). A backend test pins both equal to these.
readonly ALERT_REPORT_TEXT="moderation report received"
readonly ALERT_OVERDUE_TEXT="moderation overdue items"
# The Cloud Scheduler job that asks the backend once a day whether anything
# is overdue (POST /v1/moderation/overdue-check). Cloud Scheduler gives each
# billing account three jobs free; this is the project's only one. The job
# only calls a URL, so its region need not be the service's: europe-west1
# is a long-standing Cloud Scheduler location.
REMINDER_JOB_NAME="${REMINDER_JOB_NAME:-ketoclub-moderation-reminder}"
REMINDER_SCHEDULE="${REMINDER_SCHEDULE:-0 9 * * *}"
REMINDER_TIME_ZONE="${REMINDER_TIME_ZONE:-Asia/Jerusalem}"
SCHEDULER_REGION="${SCHEDULER_REGION:-europe-west1}"

# --- Firebase and App Check (D50, D52, D60) --------------------------------------
# The Firebase project whose sign-in and App Check tokens the backend
# accepts. Firebase is added to this same Google Cloud project
# (docs/ACCOUNTS_SETUP.md, step 1), so it defaults to it. Set it empty
# (FIREBASE_PROJECT_ID= with APP_CHECK_MODE=off) to deploy with no Firebase
# at all: the account routes then answer 503 notConfigured.
FIREBASE_PROJECT_ID="${FIREBASE_PROJECT_ID-${PROJECT_ID}}"
# What the backend does with a write's App Check token (D52, control 3):
# off, monitor or enforce-writes. The owner's decision of 2026-12-16 (D60):
# launch in monitor (count, refuse nothing), and about two weeks later,
# once the missing and invalid counts are near zero, change this default to
# enforce-writes in a reviewed commit and redeploy (docs/DEPLOY_CLOUD_RUN.md,
# "App Check: from monitor to enforce-writes").
APP_CHECK_MODE="${APP_CHECK_MODE:-monitor}"

# --- The map's tiles (D63) ----------------------------------------------------
# What GET /v1/map/config tells the app: switch the map's tile provider
# without an app update. Empty (the default): the app uses its own source
# (OpenStreetMap's tiles). Set both, here or in the deploy workflow's
# repository variables of the same names, and deploy again. The backend
# refuses to start with a template that is not https with {z}, {x} and {y},
# or with no credit. On the web the new host must be in the build's CSP
# first (KETOCLUB_MAP_TILE_ALT_URLS, docs/DEPLOY_WEB.md).
MAP_TILE_URL_TEMPLATE="${MAP_TILE_URL_TEMPLATE:-}"
MAP_TILE_ATTRIBUTION="${MAP_TILE_ATTRIBUTION:-}"

# --- Dish facts from a paid model (D64) ----------------------------------------
# off (the default, and the kill switch) or model: POST /v1/facts then asks
# FACTS_MODEL, a "name" in backend/app/facts_model/prices.json, for money.
# Restaurant dish text leaves the server then. photos: the photographs of a
# scan go to the model marked reads_photos there to be copied, and no dish text
# does (D107); model+photos: both. Photographs need the owner's yes and the privacy text first
# (docs/DEPLOY_CLOUD_RUN.md, section 18). Its key is never here:
# deploy_service.sh mounts it from Secret Manager, from the secret named
# after the variable the price table gives (facts_secret_name in lib.sh),
# and stops when that secret does not exist. A model this project itself
# reaches (google-cloud in the price table) has no key (D75, D81). Set these three
# here or in the deploy workflow's repository variables of the same names,
# and deploy again.
FACTS_ENGINE="${FACTS_ENGINE:-off}"
FACTS_MODEL="${FACTS_MODEL:-}"
# The most the model may cost in a calendar month (UTC), in US dollars. The
# owner's limit is $10 for everything (D65): the model stops at $7, so the
# map and the saved menus keep the rest. deploy_service.sh refuses more than
# this ceiling, whatever the environment says. A model that Google bills in
# this project is inside the budget below as well; one another company bills
# is not, so then lower BUDGET_AMOUNT to 3 and the two still add up to $10.
readonly FACTS_BUDGET_CEILING_USD=7
FACTS_MONTHLY_BUDGET_USD="${FACTS_MONTHLY_BUDGET_USD:-${FACTS_BUDGET_CEILING_USD}}"

# --- The history sync (D104) ---------------------------------------------------
# true or false (the default), here or in the deploy workflow's repository
# variable of the same name. It goes on together with the app's
# KETOCLUB_HISTORY_SYNC, once the privacy text for it is approved, and needs
# FIREBASE_PROJECT_ID (docs/DEPLOY_CLOUD_RUN.md, section 17).
HISTORY_SYNC="${HISTORY_SYNC:-false}"

# --- The web build's origins (Firebase Hosting, D65) ---------------------------
# The browser origins the backend answers (its CORS_ORIGIN_REGEX). The web
# build is on Firebase Hosting in a Google project of its own with no billing
# account, so it can never be charged for: past 10 GB in a month the site
# pauses. That project's id is the site's name, and the site answers at
# https://<WEB_PROJECT>.web.app and https://<WEB_PROJECT>.firebaseapp.com.
# Project ids are unique over all of Google: set this to the one Google gave.
WEB_PROJECT="${WEB_PROJECT:-ketoclub-web}"
# The web build's custom domain, e.g. app.ketoclub.example: a placeholder
# until the owner has one (docs/DEPLOY_WEB.md, "A custom domain"). Empty:
# the two addresses above only.
WEB_DOMAIN="${WEB_DOMAIN:-}"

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
# and queues the rest in the process for up to 45 s (constants in
# backend/app/services/classify.py, D74); the light routes (health, places, website)
# run beside it. 8 bounds the request bodies held in memory: 8 scans of
# 24 MiB are 192 MiB on top of Keton's peak. A scan holds its body or its
# decoded pages, never both, and at most two wait for the reader (#769).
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
# Inside the image: backend/Dockerfile puts the bundle it fetched and
# verified at this fixed path, whatever its version (#540).
BUNDLE_PATH_IN_IMAGE="/srv/bundle/keton"

# --- The budget (the owner's decision of 2026-12-16, architecture.md D60) -------
# $10 a month for everything, the dish facts model included (D65).
# install_cost_cap.sh makes the budget with these, and the kill
# switch shuts the service down when the month's cost reaches it. The
# environment may override them (a test project, a raised cap after the
# switch fired: docs/DEPLOY_CLOUD_RUN.md, section 7); a lasting change of
# the owner's cap belongs here, in a reviewed commit.
BUDGET_AMOUNT="${BUDGET_AMOUNT:-10}"
# A budget is kept in its billing account's currency, so install_cost_cap.sh
# stops when the account bills in another one and asks for the amount in it.
BUDGET_CURRENCY="${BUDGET_CURRENCY:-USD}"

# --- The kill switch ------------------------------------------------------------
# What the kill switch does once the month's cost reaches the budget:
#   close-service    shuts the server down: removes public access to the
#                    service (allUsers loses roles/run.invoker), so every
#                    request is refused by IAM before it starts an instance,
#                    and the service scales to zero (MIN_INSTANCES is 0).
#                    Requests denied by IAM are not billed. Reversible with
#                    reopen_service.sh. Nothing is deleted and billing stays
#                    linked. The default, and the owner's choice (D60).
#   disable-billing  Google's documented pattern: unlinks the project from
#                    its billing account. Stops every paid service in the
#                    project; resources may be deleted irretrievably. The
#                    owner decided against it (D60): it stays only as an
#                    explicit, confirmed override.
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
# The backend's CORS_ORIGIN_REGEX: the web build's two addresses and
# the custom domain, https only. An exported CORS_ORIGIN_REGEX replaces it whole.
web_origins="${WEB_PROJECT}\\.(web\\.app|firebaseapp\\.com)"
if [[ -n "${WEB_DOMAIN}" ]]; then
  web_origins="(${web_origins}|${WEB_DOMAIN//./\\.})"
fi
CORS_ORIGIN_REGEX="${CORS_ORIGIN_REGEX:-^https://${web_origins}\$}"
unset web_origins

# The folder holding these scripts, and the repository's backend/.
DEPLOY_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BACKEND_DIR="$(cd "${DEPLOY_DIR}/../../backend" && pwd)"

export MAX_INSTANCES MIN_INSTANCES CPU MEMORY CONCURRENCY REQUEST_TIMEOUT
export FIRESTORE_BACKUP_RETENTION ALERT_ADMIN_BLOCK_TEXT ALERT_429_THRESHOLD \
  ALERT_5XX_THRESHOLD ALERT_WINDOW ALERT_REPORT_TEXT ALERT_OVERDUE_TEXT \
  REMINDER_JOB_NAME REMINDER_SCHEDULE REMINDER_TIME_ZONE SCHEDULER_REGION \
  MENU_STORE_WRITES_PER_HOUR \
  MENU_STORE_WRITES_PER_DAY REQUEST_LOG_EXCLUSION
export PROJECT_ID REGION FUNCTION_REGION SERVICE REPOSITORY IMAGE_NAME \
  RUNTIME_SA_NAME CAP_SA_NAME BUILDER_SA_NAME BUDGET_TOPIC BUDGET_NAME \
  KILL_SWITCH_FUNCTION ADMIN_TOKEN_SECRET FIRESTORE_DATABASE FIRESTORE_LOCATION \
  FIRESTORE_BACKUP_DAY ALERT_CHANNEL_NAME ALERT_POLICY_PREFIX \
  BUNDLE_VERSION \
  BUNDLE_SHA256 BUNDLE_PATH_IN_IMAGE KILL_SWITCH_MODE KILL_SWITCH_DRY_RUN \
  BUDGET_AMOUNT BUDGET_CURRENCY FIREBASE_PROJECT_ID APP_CHECK_MODE \
  MAP_TILE_URL_TEMPLATE MAP_TILE_ATTRIBUTION \
  FACTS_ENGINE FACTS_MODEL FACTS_MONTHLY_BUDGET_USD \
  HISTORY_SYNC \
  WEB_PROJECT WEB_DOMAIN CORS_ORIGIN_REGEX \
  REGISTRY_HOST IMAGE_REPO RUNTIME_SA CAP_SA BUILDER_SA DEPLOY_DIR BACKEND_DIR
