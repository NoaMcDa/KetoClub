"""No ``isinstance`` test on ``ModelEngine`` under ``app/`` (#518).

Whether a result counts as an analysis is asked through
``app.keto.models.counts_as_analysis``, so a new engine kind is decided in
one place, as the Dart ``AnalysisEngine`` predicates do.
"""

import ast
from pathlib import Path

_APP = Path(__file__).resolve().parents[1] / "app"


def _model_engine_isinstance_lines(path: Path) -> list[int]:
    """The lines of ``path`` holding an ``isinstance(...)`` call that names
    ``ModelEngine`` anywhere in its arguments."""
    tree = ast.parse(path.read_text(encoding="utf-8"))
    lines: list[int] = []
    for node in ast.walk(tree):
        if (
            isinstance(node, ast.Call)
            and isinstance(node.func, ast.Name)
            and node.func.id == "isinstance"
            and any(
                (isinstance(name, ast.Name) and name.id == "ModelEngine")
                or (isinstance(name, ast.Attribute) and name.attr == "ModelEngine")
                for arg in node.args
                for name in ast.walk(arg)
            )
        ):
            lines.append(node.lineno)
    return sorted(lines)


def test_the_app_package_has_modules_to_check() -> None:
    assert (_APP / "keto" / "models.py").is_file()


def test_nothing_under_app_type_tests_model_engine() -> None:
    offenders = [
        f"{path.relative_to(_APP)}:{line}"
        for path in sorted(_APP.rglob("*.py"))
        for line in _model_engine_isinstance_lines(path)
    ]
    assert offenders == []


def test_the_scan_catches_every_spelling(tmp_path: Path) -> None:
    module = tmp_path / "bad.py"
    module.write_text(
        "isinstance(e, ModelEngine)\n"
        "isinstance(e, (ModelEngine, RulesEngine))\n"
        "isinstance(e, models.ModelEngine)\n"
        "isinstance(e, RulesEngine)\n"
        "counts_as_analysis(e)\n",
        encoding="utf-8",
    )
    assert _model_engine_isinstance_lines(module) == [1, 2, 3]
