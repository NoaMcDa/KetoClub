"""``app.reading`` stays off the network (#506, D33): no module under it
imports a web framework, an HTTP client, a socket or the database layer, and
the structurer and its words are pure (no process, file or PDF library), so
they can be tested with synthetic boxes alone."""

import ast
from pathlib import Path

_READING = Path(__file__).resolve().parents[1] / "app" / "reading"
_NO_NETWORK = {
    "fastapi",
    "starlette",
    "httpx",
    "sqlalchemy",
    "requests",
    "urllib",
    "http",
    "socket",
    "ssl",
}
_PURE = {"structure.py", "words.py"}
_NOT_PURE = {"subprocess", "os", "pypdfium2", "numpy", "threading", "shutil", "io"}


def _imported_roots(path: Path) -> set[str]:
    tree = ast.parse(path.read_text(encoding="utf-8"))
    names: set[str] = set()
    for node in ast.walk(tree):
        if isinstance(node, ast.Import):
            names.update(alias.name.split(".")[0] for alias in node.names)
        elif isinstance(node, ast.ImportFrom) and node.level == 0 and node.module:
            names.add(node.module.split(".")[0])
    return names


def test_the_reading_package_has_modules_to_check() -> None:
    names = {path.name for path in _READING.glob("*.py")}
    assert {"words.py", "structure.py", "pdf.py", "images.py", "tesseract.py"} <= names


def test_nothing_under_app_reading_reaches_the_network() -> None:
    offenders = [
        f"{path.name}: {name}"
        for path in sorted(_READING.glob("*.py"))
        for name in _imported_roots(path) & _NO_NETWORK
    ]
    assert offenders == []


def test_the_structurer_and_its_words_are_pure() -> None:
    offenders = [
        f"{name}: {root}"
        for name in sorted(_PURE)
        for root in _imported_roots(_READING / name) & _NOT_PURE
    ]
    assert offenders == []


def test_the_scan_catches_every_import_form(tmp_path: Path) -> None:
    module = tmp_path / "bad.py"
    module.write_text(
        "import os.path\nfrom subprocess import run\nimport httpx as h\n"
        "from . import sibling\n",
        encoding="utf-8",
    )
    assert _imported_roots(module) == {"os", "subprocess", "httpx"}
