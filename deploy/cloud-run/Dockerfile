# syntax=docker/dockerfile:1
#
# The KetoClub backend's image for Google Cloud Run (#666).
#
# Built by deploy/cloud-run/build_image.sh from a staged context that holds
# only pyproject.toml, uv.lock, app/ and bundle/ (the verified Keton bundle,
# or nothing): no .env, no database, no ml/ and no token can reach a layer.
# It is a stopgap until #171 (the host-neutral Dockerfile) and #540 (the
# bundle fetched by the build) land; then build_image.sh should build theirs.
#
# One process, one uvicorn worker: every rate limiter is in memory and the
# bundle is loaded once per process (#537).

# Docker Hub's official image through Google's mirror of it, which Cloud
# Shell reaches without Docker Hub's anonymous pull limit.
FROM mirror.gcr.io/library/python:3.12-slim-bookworm

# Tesseract 5 with Hebrew and English, so /v1/scan can read photographs
# (D33). Debian's tessdata_fast models, the documented default.
RUN apt-get update \
    && apt-get install -y --no-install-recommends \
        tesseract-ocr tesseract-ocr-heb tesseract-ocr-eng \
    && rm -rf /var/lib/apt/lists/*

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    UV_COMPILE_BYTECODE=1 \
    UV_LINK_MODE=copy \
    UV_PYTHON_DOWNLOADS=never \
    UV_PROJECT_ENVIRONMENT=/srv/.venv

RUN pip install --no-cache-dir uv==0.11.32

WORKDIR /srv

# Dependencies first: this layer changes only with uv.lock.
COPY pyproject.toml uv.lock ./
RUN uv sync --locked --no-dev --no-install-project \
    && /srv/.venv/bin/python -c "import importlib.util as u, sys; \
bad = [m for m in ('torch', 'transformers') if u.find_spec(m)]; \
sys.exit('training-only packages in the image: ' + ', '.join(bad) if bad else 0)"

# The bundle next, in its own layer: an application change does not upload
# 570 MiB again, and two images with the same bundle share the layer in
# Artifact Registry.
COPY bundle/ /srv/bundle/

COPY app/ /srv/app/

# Not root. /tmp holds the SQLite file (in memory on Cloud Run).
RUN useradd --system --uid 10001 --no-create-home ketoclub
USER ketoclub

ENV PATH="/srv/.venv/bin:${PATH}" \
    PORT=8080 \
    DATABASE_URL=sqlite:////tmp/ketoclub.db \
    TESSERACT_CMD=tesseract

EXPOSE 8080

# Cloud Run sets PORT; 8080 is its default and this image's.
CMD ["sh", "-c", "exec uvicorn app.main:app --host 0.0.0.0 --port \"${PORT:-8080}\" --workers 1"]
