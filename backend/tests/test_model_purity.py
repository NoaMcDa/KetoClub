"""``app.model`` stays pure (#522): no module under it imports a web
framework, an HTTP client or the database layer, and only ``runtime.py``
imports ONNX Runtime or the tokenizer, inside its loader."""

import ast
from pathlib import Path

_MODEL = Path(__file__).resolve().parents[1] / "app" / "model"
_FORBIDDEN_ROOTS = {"fastapi", "starlette", "httpx", "sqlalchemy"}
_RUNTIME_ROOTS = {"onnxruntime", "tokenizers"}


def _imports(tree: ast.AST) -> list[str]:
    names: list[str] = []
    for node in ast.walk(tree):
        if isinstance(node, ast.Import):
            names.extend(alias.name for alias in node.names)
        elif isinstance(node, ast.ImportFrom) and node.level == 0 and node.module:
            names.append(node.module)
    return names


def _imported_modules(path: Path) -> list[str]:
    return _imports(ast.parse(path.read_text(encoding="utf-8")))


def _top_level_imports(path: Path) -> list[str]:
    """Imports a module runs when it is itself imported: those outside any
    function body."""
    tree = ast.parse(path.read_text(encoding="utf-8"))
    names: list[str] = []
    for node in tree.body:
        if not isinstance(node, ast.FunctionDef | ast.AsyncFunctionDef):
            names.extend(_imports(node))
    return names


def _modules() -> list[Path]:
    return sorted(_MODEL.rglob("*.py"))


def test_the_model_package_has_modules_to_check() -> None:
    names = {path.name for path in _modules()}
    assert {"runtime.py", "runtime_state.py", "decision.py", "dish_text.py"} <= names


def test_nothing_under_app_model_imports_a_framework_or_the_database() -> None:
    offenders = [
        f"{path.relative_to(_MODEL)}: {name}"
        for path in _modules()
        for name in _imported_modules(path)
        if name.split(".")[0] in _FORBIDDEN_ROOTS
    ]
    assert offenders == []


def test_only_runtime_py_imports_onnxruntime_or_tokenizers() -> None:
    importers = {
        path.relative_to(_MODEL).as_posix()
        for path in _modules()
        for name in _imported_modules(path)
        if name.split(".")[0] in _RUNTIME_ROOTS
    }
    assert importers == {"runtime.py"}


def test_runtime_py_imports_them_only_inside_its_loader() -> None:
    top = _top_level_imports(_MODEL / "runtime.py")
    assert not [name for name in top if name.split(".")[0] in _RUNTIME_ROOTS]


def test_the_scan_catches_every_import_form(tmp_path: Path) -> None:
    module = tmp_path / "bad.py"
    module.write_text(
        "import httpx\nfrom fastapi import APIRouter\n"
        "import sqlalchemy.orm as orm\nfrom . import sibling\n"
        "def load():\n    import onnxruntime\n",
        encoding="utf-8",
    )
    assert _imported_modules(module) == [
        "httpx",
        "fastapi",
        "sqlalchemy.orm",
        "onnxruntime",
    ]
    assert _top_level_imports(module) == ["httpx", "fastapi", "sqlalchemy.orm"]
