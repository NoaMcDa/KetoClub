"""The menu's language, the kill switch and the source allow-list (#536, D40).

``engine_plan`` decides, in one pure function, whether a menu is in a
language no engine answers yet (``unsupported``, D40), takes the kill
switch (``off``: the rule engine stamped ``notConfigured``, never Gemini,
#557), Keton (``keton``) or the rule engine stamped ``notConfigured`` as a
Keton fallback (``rules``). ``KETON_SOURCES`` is
the set of sources Keton answers.
"""

import pytest

from app.config import Settings
from app.services.classify import (
    KETON_SOURCES,
    UNSERVED_LANGUAGES,
    EnginePlan,
    engine_plan,
)
from tests.constants import settings_with


def _settings(**overrides: object) -> Settings:
    fields: dict[str, object] = {"DATABASE_URL": "sqlite:///:memory:"}
    fields.update(overrides)
    return settings_with(**fields)


# --- the plan: every engine x listed x bundle -------------------------------


@pytest.mark.parametrize(
    ("engine", "listed", "bundle_loaded", "plan"),
    [
        ("off", True, True, "off"),
        ("off", True, False, "off"),
        ("off", False, True, "off"),
        ("off", False, False, "off"),
        ("keton", True, True, "keton"),
        ("keton", True, False, "rules"),
        ("keton", False, True, "rules"),
        ("keton", False, False, "rules"),
    ],
)
def test_the_plan_for_every_combination(
    engine: str, listed: bool, bundle_loaded: bool, plan: EnginePlan
) -> None:
    settings = _settings(CLASSIFIER_ENGINE=engine, KETON_SOURCES=frozenset({"website"}))
    source = "website" if listed else "scan"

    assert (
        engine_plan(settings, source, language="he", bundle_loaded=bundle_loaded)
        == plan
    )


@pytest.mark.parametrize("source", ["wolt", "tenbis", "tabit", "ontopo", "scan"])
def test_an_empty_list_sends_every_source_to_the_rules(source: str) -> None:
    settings = _settings(CLASSIFIER_ENGINE="keton", KETON_SOURCES=frozenset())

    assert engine_plan(settings, source, language="he", bundle_loaded=True) == "rules"


def test_a_listed_source_reaches_keton() -> None:
    settings = _settings(CLASSIFIER_ENGINE="keton", KETON_SOURCES=frozenset({"scan"}))

    assert engine_plan(settings, "scan", language="he", bundle_loaded=True) == "keton"
    assert (
        engine_plan(settings, "website", language="he", bundle_loaded=True) == "rules"
    )


# --- the menu's language (D40) ---------------------------------------------


@pytest.mark.parametrize("engine", ["off", "keton"])
@pytest.mark.parametrize("bundle_loaded", [True, False])
@pytest.mark.parametrize("source", ["wolt", "tenbis", "scan", "website"])
def test_an_english_menu_is_unsupported_whatever_the_engine(
    engine: str, bundle_loaded: bool, source: str
) -> None:
    settings = _settings(CLASSIFIER_ENGINE=engine)

    assert (
        engine_plan(settings, source, language="en", bundle_loaded=bundle_loaded)
        == "unsupported"
    )


@pytest.mark.parametrize("engine", ["off", "keton"])
def test_a_menu_with_no_letters_takes_the_engines_as_hebrew_does(
    engine: str,
) -> None:
    settings = _settings(CLASSIFIER_ENGINE=engine)

    for bundle_loaded in (True, False):
        assert engine_plan(
            settings, "scan", language="unknown", bundle_loaded=bundle_loaded
        ) == engine_plan(settings, "scan", language="he", bundle_loaded=bundle_loaded)


def test_only_english_and_other_languages_are_unserved_today() -> None:
    # The seam Keton-en will plug into: today en is the notice (#579), and
    # so is a menu in neither Hebrew nor English (#632).
    assert frozenset({"en", "other"}) == UNSERVED_LANGUAGES


# --- KETON_SOURCES ------------------------------------------------------------


def test_the_default_is_every_source_with_a_converter() -> None:
    # The owner's decision on #504 (2026-12-03): Keton answers everything
    # for now. The platforms have no converter
    # (``app.model.sources.CONVERTERS``, pinned in test_classify_keton).
    assert frozenset({"scan", "website"}) == KETON_SOURCES
    keton = _settings(CLASSIFIER_ENGINE="keton")
    for source in ("scan", "website"):
        assert engine_plan(keton, source, language="he", bundle_loaded=True) == "keton"
    for source in ("wolt", "tenbis", "tabit", "ontopo"):
        assert engine_plan(keton, source, language="he", bundle_loaded=True) == "rules"
