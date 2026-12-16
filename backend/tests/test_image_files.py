"""The container image's inputs (#171, #540), checked without Docker.

``tools/check_image_build.sh`` builds and runs the image (CI's "Backend
image" job). These checks run in the backend gate on every machine: the
bundle stage copies exactly the files the fetch tool imports, the context
leaves out what must never reach a layer, and the Dockerfile keeps the
settings the issues fixed.
"""

import os
import re
import shutil
import subprocess
import sys
from pathlib import Path

BACKEND = Path(__file__).resolve().parents[1]
DOCKERFILE = BACKEND / "Dockerfile"
DOCKERIGNORE = BACKEND / ".dockerignore"


def _stage(name: str) -> list[str]:
    """The Dockerfile's lines from ``FROM … AS <name>`` to the next FROM."""
    lines = DOCKERFILE.read_text(encoding="utf-8").splitlines()
    start = next(
        i
        for i, line in enumerate(lines)
        if re.fullmatch(rf"FROM \S+ AS {name}", line.strip())
    )
    end = next(
        (i for i in range(start + 1, len(lines)) if lines[i].startswith("FROM ")),
        len(lines),
    )
    return lines[start:end]


def _bundle_stage_copies() -> list[tuple[str, str]]:
    """Each (source, destination folder) the bundle stage copies."""
    pairs = []
    for line in _stage("bundle"):
        parts = line.split()
        if parts and parts[0] == "COPY" and not parts[1].startswith("--"):
            *sources, destination = parts[1:]
            pairs += [(source, destination) for source in sources]
    return pairs


def test_the_bundle_stage_copies_what_the_fetch_tool_imports(tmp_path: Path) -> None:
    # Lay the copied files out as the image does, then run the tool as the
    # image runs it, with no bundle configured: it must import and answer.
    copies = _bundle_stage_copies()
    assert ("tools/fetch_model_bundle.py", "/srv/tools/") in copies
    for source, destination in copies:
        target = tmp_path / destination.removeprefix("/srv/")
        target.mkdir(parents=True, exist_ok=True)
        shutil.copy2(BACKEND / source, target / Path(source).name)
    env = {
        key: value
        for key, value in os.environ.items()
        if not key.startswith("MODEL_BUNDLE_")
    }
    env["PYTHONPATH"] = str(tmp_path)
    result = subprocess.run(
        [sys.executable, "tools/fetch_model_bundle.py"],
        cwd=tmp_path,
        env=env,
        capture_output=True,
        text=True,
        timeout=60,
        check=False,
    )
    assert result.returncode == 1, result.stderr  # notConfigured, not an error
    assert result.stdout == "notConfigured: no bundle is configured\n", (
        "the bundle stage of backend/Dockerfile lacks a file the fetch tool "
        f"imports:\n{result.stderr}"
    )


def test_the_context_leaves_out_what_must_never_reach_a_layer() -> None:
    patterns = {
        line.strip()
        for line in DOCKERIGNORE.read_text(encoding="utf-8").splitlines()
        if line.strip() and not line.startswith("#")
    }
    # An allow-list: everything out, then only the image's own inputs in.
    assert "*" in patterns
    admitted = {p[1:] for p in patterns if p.startswith("!")}
    assert admitted == {
        "pyproject.toml",
        "uv.lock",
        "app",
        "tools/fetch_model_bundle.py",
    }
    # The paths #540 names, listed even though "*" already leaves them out.
    for never in ("**/.env", "**/*.db", ".venv/", "data/", "bundle/", "ml/"):
        assert never in patterns


def test_the_image_takes_its_bundle_only_from_build_inputs() -> None:
    text = DOCKERFILE.read_text(encoding="utf-8")
    bundle = "\n".join(_stage("bundle"))
    # The bundle's address and pin are arguments, empty by default (no
    # bundle); the read token is only ever a build secret.
    for argument in ("MODEL_BUNDLE_URL", "MODEL_BUNDLE_VERSION", "MODEL_BUNDLE_SHA256"):
        assert f'ARG {argument}=""' in bundle
    assert "ARG MODEL_BUNDLE_TOKEN" not in text
    assert "--mount=type=secret,id=model_bundle_token" in bundle
    # The bundle's settings are set only when a bundle was fetched.
    assert "MODEL_BUNDLE_PATH=${MODEL_BUNDLE_URL:+/srv/bundle/keton}" in text
    assert "CLASSIFIER_ENGINE=${KETON_BUNDLED:-off}" in text


def test_the_image_runs_one_worker_as_a_user_with_its_health_route() -> None:
    runtime = "\n".join(_stage("runtime"))
    users = re.findall(r"^USER (\S+)$", runtime, flags=re.MULTILINE)
    assert users and users[-1].split(":")[0] not in ("0", "root")
    assert 'CMD ["python", "-m", "app.healthcheck"]' in runtime
    assert "--workers 1" in runtime
    assert "tesseract-ocr-heb" in runtime
    assert "uv sync --locked --no-dev" in "\n".join(_stage("deps"))
    assert '("torch", "transformers")' in "\n".join(_stage("deps"))


def test_the_base_and_uv_are_pinned_to_their_bytes() -> None:
    # docs/SECURITY.md: a tag can be moved and a package index can serve
    # other bytes, so the base is pinned by digest and uv by its hashes.
    text = DOCKERFILE.read_text(encoding="utf-8")
    base = re.search(r"^ARG PYTHON_IMAGE=(\S+)$", text, flags=re.MULTILINE)
    assert base is not None
    assert re.fullmatch(r"\S+:3\.12-slim-bookworm@sha256:[0-9a-f]{64}", base[1])
    deps = "\n".join(_stage("deps"))
    assert "--require-hashes" in deps
    assert re.search(r"^uv==\d+\.\d+\.\d+ \\$", deps, flags=re.MULTILINE)
    assert len(re.findall(r"--hash=sha256:[0-9a-f]{64}", deps)) == 2
    assert not re.search(r"pip install [^\n]*\buv==", deps)
