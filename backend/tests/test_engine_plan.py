"""The menu's language, the kill switch and the source allow-list (#536, D40).

``engine_plan`` decides, in one pure function, whether a menu is in a
language no engine answers yet (``unsupported``, D40), takes the kill
switch (``off``: the rule engine stamped ``notConfigured``, never Gemini,
#557), Keton (``keton``) or the rule engine stamped ``notConfigured`` as a
Keton fallback (``rules``). ``KETON_SOURCES`` is parsed into the
set of sources Keton answers, and an unknown name fails at startup.
"""

import pytest
from pydantic import ValidationError

from app.config import Settings, parse_sources
from app.services.classify import UNSERVED_LANGUAGES, EnginePlan, engine_plan


def _settings(**overrides: object) -> Settings:
    fields: dict[str, object] = {"DATABASE_URL": "sqlite:///:memory:"}
    fields.update(overrides)
    return Settings(**fields)  # type: ignore[arg-type]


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
    settings = _settings(CLASSIFIER_ENGINE=engine, KETON_SOURCES="wolt")
    source = "wolt" if listed else "tenbis"

    assert (
        engine_plan(settings, source, language="he", bundle_loaded=bundle_loaded)
        == plan
    )


@pytest.mark.parametrize("source", ["wolt", "tenbis", "tabit", "ontopo", "scan"])
def test_an_empty_list_sends_every_source_to_the_rules(source: str) -> None:
    settings = _settings(CLASSIFIER_ENGINE="keton", KETON_SOURCES="")

    assert engine_plan(settings, source, language="he", bundle_loaded=True) == "rules"


def test_a_listed_source_other_than_wolt_reaches_keton() -> None:
    settings = _settings(CLASSIFIER_ENGINE="keton", KETON_SOURCES="tenbis")

    assert engine_plan(settings, "tenbis", language="he", bundle_loaded=True) == "keton"
    assert engine_plan(settings, "wolt", language="he", bundle_loaded=True) == "rules"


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
    # for now. tabit and ontopo have no converter
    # (``app.model.sources.CONVERTERS``, pinned in test_classify_keton).
    settings = _settings()

    assert settings.KETON_SOURCES == "wolt,tenbis,scan,website"
    assert settings.keton_sources == frozenset({"wolt", "tenbis", "scan", "website"})
    keton = _settings(CLASSIFIER_ENGINE="keton")
    for source in ("wolt", "tenbis", "scan", "website"):
        assert engine_plan(keton, source, language="he", bundle_loaded=True) == "keton"
    for source in ("tabit", "ontopo"):
        assert engine_plan(keton, source, language="he", bundle_loaded=True) == "rules"


@pytest.mark.parametrize(
    ("raw", "parsed"),
    [
        ("wolt", {"wolt"}),
        ("wolt,tenbis", {"wolt", "tenbis"}),
        (" wolt , tenbis ", {"wolt", "tenbis"}),
        ("wolt,,scan,", {"wolt", "scan"}),
        ("wolt,wolt, wolt", {"wolt"}),
        ("", set()),
        ("  ", set()),
        (" , ", set()),
        (
            "wolt,tenbis,tabit,ontopo,scan,website",
            {"wolt", "tenbis", "tabit", "ontopo", "scan", "website"},
        ),
    ],
    ids=[
        "one",
        "two",
        "spaces",
        "empty_entries",
        "repeated",
        "empty",
        "blank",
        "only_commas",
        "every_name",
    ],
)
def test_the_list_is_parsed(raw: str, parsed: set[str]) -> None:
    assert parse_sources(raw) == frozenset(parsed)
    assert _settings(KETON_SOURCES=raw).keton_sources == frozenset(parsed)


def test_the_parsed_list_is_frozen() -> None:
    assert isinstance(_settings().keton_sources, frozenset)


@pytest.mark.parametrize(
    ("raw", "named"),
    [
        ("paste", "paste"),
        ("wolt,10bis", "10bis"),
        ("Wolt", "Wolt"),
        ("wolt tenbis", "wolt tenbis"),
    ],
)
def test_an_unknown_name_fails_at_startup_and_is_named(
    raw: str, named: str, monkeypatch: pytest.MonkeyPatch
) -> None:
    monkeypatch.setenv("KETON_SOURCES", raw)
    with pytest.raises(ValidationError) as raised:
        Settings()

    assert named in str(raised.value)
    with pytest.raises(ValueError, match=named):
        parse_sources(raw)


def test_the_environment_value_is_read_as_a_plain_string(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    # pydantic-settings would decode a list field as JSON; this one is not.
    monkeypatch.setenv("KETON_SOURCES", "wolt, scan")

    assert Settings().keton_sources == frozenset({"wolt", "scan"})
