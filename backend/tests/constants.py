"""``settings_with``: a test's ``Settings``, and the constants it changes.

Most of the server's numbers are constants beside the code that uses them
(D74). A test that needs another value names it like a setting:
``settings_with(KETON_MAX_DISHES=2)`` puts it in every ``app`` module that
holds the name, until the test ends (``conftest._constants_put_back``), and
hands the rest to ``Settings``. A name neither has is an error, so no test
passes a value that nothing reads.
"""

import importlib
import pkgutil
import sys
from typing import Any

import pytest

import app
from app.config import Settings

_patches: list[pytest.MonkeyPatch] = []


def _holders(name: str) -> list[Any]:
    return [
        module
        for path, module in list(sys.modules.items())
        if path.startswith("app.") and hasattr(module, name)
    ]


def set_constant(name: str, value: object) -> None:
    """Gives the constant ``name`` the value ``value`` until the test ends."""
    holders = _holders(name)
    if not holders:
        for found in pkgutil.walk_packages(app.__path__, "app."):
            importlib.import_module(found.name)
        holders = _holders(name)
    assert holders, f"no setting and no constant is named {name}"
    patch = pytest.MonkeyPatch()
    for module in holders:
        patch.setattr(module, name, value)
    _patches.append(patch)


def put_back() -> None:
    """Gives every changed constant its own value again."""
    while _patches:
        _patches.pop().undo()


def settings_with(**values: Any) -> Settings:
    """``Settings`` over ``values``, its constants set (module docstring)."""
    for name in [name for name in values if name not in Settings.model_fields]:
        if not name.startswith("_"):
            set_constant(name, values.pop(name))
    return Settings(**values)
