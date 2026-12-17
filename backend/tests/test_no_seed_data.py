"""The seed's restaurant lists and the menus it reads stay out of the
repository (owner, 2026-12-16; #646, #715). They live in the seed-data
folder on the operator's machine (docs/SEED_FROM_WEBSITES.md)."""

import shutil
import subprocess
from pathlib import Path, PurePosixPath

import pytest

_REPOSITORY = Path(__file__).resolve().parents[2]

# Folders whose files are seed data: the hand-made lists and a work folder
# (downloaded places, menus read, reports, upload bodies).
_SEED_FOLDERS = {"seed_sources", "seed_work", "uploads", "menus"}


def _tracked(*roots: str) -> list[str]:
    git = shutil.which("git")
    if git is None or not (_REPOSITORY / ".git").exists():
        pytest.skip("not a git checkout")
    listed = subprocess.run(
        [git, "ls-files", "-z", "--", *roots],
        cwd=_REPOSITORY,
        capture_output=True,
        check=True,
    ).stdout.decode("utf-8")
    return [path for path in listed.split("\0") if path]


def is_seed_data(path: str) -> bool:
    """Whether a tracked path looks like a seed list or a read menu."""
    parts = PurePosixPath(path)
    if parts.suffix.lower() in {".csv", ".tsv"}:
        return True
    if _SEED_FOLDERS & set(parts.parts[:-1]):
        return True
    name = parts.name.lower()
    return name.startswith("tel_aviv") or name == "candidates.json"


def test_no_seed_csv_or_menu_file_is_tracked_under_backend_or_tool() -> None:
    found = [path for path in _tracked("backend", "tool") if is_seed_data(path)]

    assert found == [], (
        "seed data is kept outside the repository "
        f"(docs/SEED_FROM_WEBSITES.md): {found}"
    )


@pytest.mark.parametrize(
    ("path", "seed"),
    [
        ("backend/tools/seed_sources/tel_aviv.csv", True),
        ("tool/places.csv", True),
        ("backend/seed_work/menus/abc.json", True),
        ("backend/seed_work/candidates.json", True),
        ("backend/tests/fixtures/seed/hebrew_menu.html", False),
        ("backend/tests/test_seed_sources.py", False),
    ],
)
def test_what_counts_as_seed_data(path: str, seed: bool) -> None:
    assert is_seed_data(path) is seed
