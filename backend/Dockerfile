# syntax=mirror.gcr.io/docker/dockerfile:1.29.0@sha256:572cebbc2b15e6f84c077742952674889cb63cd5e9b80abdffcbe587b6f19183
#
# The KetoClub backend's container image (#171), with the pinned Keton
# bundle fetched and verified by the build (#540) and Tesseract with the
# tessdata_best models, pinned by sha256 (#571). Host-neutral: it runs on
# any host that starts a Linux container and sets PORT; Cloud Run's
# deploy/cloud-run/build_image.sh builds this file.
#
# The build context is backend/, and backend/.dockerignore admits only
# pyproject.toml, uv.lock, app/ and tools/fetch_model_bundle.py, so no .env,
# database, data/, bundle/ or .venv/ can reach a layer.
#
#   docker build -t ketoclub-backend backend          # no bundle: Keton off
#
#   docker build -t ketoclub-backend \
#     --build-arg MODEL_BUNDLE_URL=https://huggingface.co/<account>/keton/resolve/keton-0.5.1 \
#     --build-arg MODEL_BUNDLE_VERSION=0.5.1 \
#     --build-arg MODEL_BUNDLE_SHA256=<the pin, backend/.env.example> \
#     --secret id=model_bundle_token,env=MODEL_BUNDLE_TOKEN \
#     backend
#
# backend/README.md, "The container image", explains every input and the
# size budget; backend/tools/check_image_build.sh checks the build end to end.

# The first line, the Dockerfile frontend the build runs, is pinned the
# same way as the base below, and comes from the same mirror: the build
# pulls nothing from Docker Hub. CI's hosted runners carry a Docker Hub
# login that Docker Hub refused from 2026-12-16 (actions/runner-images
# #15549), which failed every build that named docker/dockerfile there.
# To move to a newer frontend, replace the version and the digest together.
#
# The base is pinned by digest as well as tag (docs/SECURITY.md): the tag
# says which image it is, the digest makes every build use the same bytes.
# The digest is the multi-platform index's, looked up on 2026-12-16; to move
# to a newer patch release, read the index's Docker-Content-Digest for the
# tag and replace it here.
ARG PYTHON_IMAGE=mirror.gcr.io/library/python:3.12-slim-bookworm@sha256:44cf1793efa7c7a476bb0f2cff81443f4a072c90c1cb127e2924933daa3e8c64

# --- base: Python, shared by every stage ---------------------------------
# Docker Hub's official image through Google's mirror of it, which Cloud
# Shell reaches without Docker Hub's anonymous pull limit.
FROM ${PYTHON_IMAGE} AS base
ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    VIRTUAL_ENV=/srv/.venv \
    PATH="/srv/.venv/bin:${PATH}"
WORKDIR /srv

# --- deps: the locked runtime dependencies, without the dev group --------
FROM base AS deps
ENV UV_COMPILE_BYTECODE=1 \
    UV_LINK_MODE=copy \
    UV_PYTHON_DOWNLOADS=never \
    UV_PROJECT_ENVIRONMENT=/srv/.venv
# uv lives in this stage only; the image that runs never holds it. Its
# wheels are checked against PyPI's sha256 for uv 0.11.32 on Linux x86-64
# and aarch64 (docs/SECURITY.md); pip refuses anything else.
COPY <<'REQ' /tmp/uv-requirements.txt
uv==0.11.32 \
    --hash=sha256:3da76cd4e2697de30928b8a8524bd39183ac1e08cb7e72833807c022b7cba6c4 \
    --hash=sha256:be0799f1ad70c755d10de5aaf46af94199d4f16a992f90278f2662350cd3f4fe
REQ
RUN pip install --no-cache-dir --root-user-action=ignore --require-hashes \
      --only-binary=:all: --no-deps -r /tmp/uv-requirements.txt \
 && rm /tmp/uv-requirements.txt
COPY pyproject.toml uv.lock ./
RUN --mount=type=cache,id=ketoclub-uv,target=/root/.cache/uv \
    uv sync --locked --no-dev --no-install-project
# Keton's runtime is onnxruntime, tokenizers and numpy (#522); torch and
# transformers train it and never belong in the image (#540).
RUN python - <<'PY'
import importlib.util
import sys

found = [name for name in ("torch", "transformers") if importlib.util.find_spec(name)]
if found:
    sys.exit("training-only packages in the image: " + ", ".join(found))
print("neither torch nor transformers is installed")
PY

# --- bundle: the pinned Keton bundle, fetched and verified (#540) ---------
FROM deps AS bundle
# Only the files tools/fetch_model_bundle.py imports, so a change to the
# rest of app/ never runs this stage again. tests/test_image_files.py
# imports the tool from exactly these files: add a file here when it fails.
COPY app/__init__.py app/config.py /srv/app/
COPY app/keto/__init__.py app/keto/models.py app/keto/dart_text.py /srv/app/keto/
COPY app/model/__init__.py app/model/bundle_pin.py /srv/app/model/
COPY app/services/__init__.py app/services/admin_guard.py app/services/model_bundle.py /srv/app/services/
COPY tools/fetch_model_bundle.py /srv/tools/
# Where the bundle comes from and what it must be: all three empty (the
# default) builds an image with no bundle. A change to any of them fetches
# the bundle again; nothing else does.
ARG MODEL_BUNDLE_URL=""
ARG MODEL_BUNDLE_VERSION=""
ARG MODEL_BUNDLE_SHA256=""
# The read token for a private repository is a build secret, never an
# argument: a secret is mounted for this one step and kept in no layer and
# no history. model_bundle_ca, also optional, is a CA certificate to trust
# for the bundle's host (check_image_build.sh's local server, or a private
# mirror) in place of the public ones. The cache keeps each verified
# version between builds, so a rebuild of this step verifies the bundle
# there (no download) and copies it out.
RUN --mount=type=secret,id=model_bundle_token \
    --mount=type=secret,id=model_bundle_ca \
    --mount=type=cache,id=ketoclub-keton-bundles,target=/var/cache/keton,sharing=locked \
    <<'SH'
set -eu
mkdir -p /srv/bundle
if [ -z "${MODEL_BUNDLE_URL}" ]; then
  echo "no MODEL_BUNDLE_URL: the image holds no Keton bundle (CLASSIFIER_ENGINE=off)"
  exit 0
fi
case "${MODEL_BUNDLE_VERSION}" in
  "" | *[!0-9A-Za-z._-]*)
    echo "error: MODEL_BUNDLE_VERSION must be a version such as 0.5.1" >&2
    exit 1
    ;;
esac
if [ -s /run/secrets/model_bundle_ca ]; then
  export SSL_CERT_FILE=/run/secrets/model_bundle_ca
fi
MODEL_BUNDLE_TOKEN=""
if [ -s /run/secrets/model_bundle_token ]; then
  MODEL_BUNDLE_TOKEN="$(cat /run/secrets/model_bundle_token)"
fi
export MODEL_BUNDLE_TOKEN
cached="/var/cache/keton/keton-${MODEL_BUNDLE_VERSION}"
if ! MODEL_BUNDLE_PATH="${cached}" PYTHONPATH=/srv python tools/fetch_model_bundle.py; then
  echo "error: no verified Keton bundle, so no image: expected keton-${MODEL_BUNDLE_VERSION} with model_card.json sha256 ${MODEL_BUNDLE_SHA256}; the line above says what was found" >&2
  exit 1
fi
cp -a "${cached}" /srv/bundle/keton
# The fetch leaves its folder readable by root alone (a temporary folder
# moved into place); the server's user reads it, and nobody writes it.
chmod -R u=rwX,go=rX /srv/bundle/keton
SH

# --- runtime: the image that runs ----------------------------------------
FROM base AS runtime
# Tesseract 5, so /v1/scan reads photographs (D33), and the user the server
# runs as: not root, no home, no shell. Photographs are read with the
# tessdata_best models only (below), so a dpkg filter keeps out Debian's
# own: tesseract-ocr depends on tessdata_fast's eng and on osd, which
# psm 3 never loads (15 MB).
RUN echo 'path-exclude=/usr/share/tesseract-ocr/*/tessdata/*.traineddata' \
        > /etc/dpkg/dpkg.cfg.d/ketoclub-tessdata \
    && apt-get update \
    && apt-get install -y --no-install-recommends tesseract-ocr \
    && rm -rf /var/lib/apt/lists/* \
    && groupadd --system --gid 10001 ketoclub \
    && useradd --system --uid 10001 --gid 10001 --no-create-home \
        --home-dir /nonexistent --shell /usr/sbin/nologin ketoclub \
    && mkdir -m 755 /srv/tessdata_best
# The tessdata_best models for Hebrew and English (#571; the owner's
# decision of 2026-12-16, architecture.md D36): 18 MiB from one commit of
# github.com/tesseract-ocr/tessdata_best (Apache-2.0), each refused unless
# its sha256 is the pin in app/reading/tessdata.py (tests/test_image_files.py
# keeps the two equal). /srv/tessdata_best is the folder the server reads
# when TESSDATA_DIR is empty. A layer that changes only with the pins. The
# folder is made above, readable by all: ADD --chmod gives a folder it
# creates the files' 644, which no one but root can open files in.
ADD --chmod=644 \
    --checksum=sha256:dbaa827aea6bc21215638447f17783a1004987c2d0bf5573d111fee397abdae5 \
    https://raw.githubusercontent.com/tesseract-ocr/tessdata_best/e2aad9b983032bb1beff9133104a67cdbb87ca4d/heb.traineddata \
    /srv/tessdata_best/heb.traineddata
ADD --chmod=644 \
    --checksum=sha256:8280aed0782fe27257a68ea10fe7ef324ca0f8d85bd2fd145d1c2b560bcb66ba \
    https://raw.githubusercontent.com/tesseract-ocr/tessdata_best/e2aad9b983032bb1beff9133104a67cdbb87ca4d/eng.traineddata \
    /srv/tessdata_best/eng.traineddata
# The bundle first, in a layer of its own: it changes only when the pin
# does, so a new dependency or an application change neither fetches nor
# uploads its 570 MiB again. Empty when the build had no bundle.
COPY --from=bundle /srv/bundle/ /srv/bundle/
COPY --from=deps /srv/.venv/ /srv/.venv/
COPY app/ /srv/app/
# Compiled once here, so a cold start does not compile app/ every time.
RUN python -m compileall -q /srv/app

# The bundle's settings, only when the build fetched one; otherwise empty,
# which is each setting's default (no bundle, Keton off). The deployment's
# own environment overrides any of them. STORE_IN_MEMORY=false: a container
# keeps its data in Firestore, and one that cannot reach it does not start
# (D84). To try the image with no cloud, run it with STORE_IN_MEMORY=true.
ARG MODEL_BUNDLE_URL=""
ARG MODEL_BUNDLE_VERSION=""
ARG MODEL_BUNDLE_SHA256=""
ENV KETON_BUNDLED=${MODEL_BUNDLE_URL:+keton}
ENV MODEL_BUNDLE_PATH=${MODEL_BUNDLE_URL:+/srv/bundle/keton} \
    MODEL_BUNDLE_VERSION=${MODEL_BUNDLE_URL:+$MODEL_BUNDLE_VERSION} \
    MODEL_BUNDLE_SHA256=${MODEL_BUNDLE_URL:+$MODEL_BUNDLE_SHA256} \
    CLASSIFIER_ENGINE=${KETON_BUNDLED:-off} \
    TESSERACT_CMD=tesseract \
    STORE_IN_MEMORY=false \
    PORT=8080

USER 10001:10001
EXPOSE 8080
# Docker's own check (Cloud Run ignores it and probes the port): GET
# /v1/health on this container, with a Host that ALLOWED_HOSTS admits.
HEALTHCHECK --interval=30s --timeout=5s --start-period=120s --start-interval=2s --retries=3 \
    CMD ["python", "-m", "app.healthcheck"]
# One process, one uvicorn worker: every rate limiter is in memory and the
# bundle is loaded once per process (#537). PORT is the host's (Cloud Run
# sets it); 8080 otherwise.
CMD ["/bin/sh", "-c", "exec uvicorn app.main:app --host 0.0.0.0 --port \"${PORT:-8080}\" --workers 1"]
