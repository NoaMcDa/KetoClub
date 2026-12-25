"""Pydantic mirrors of the Dart wire models (architecture.md D25, #321).

Each class here is the Python twin of one Dart model in ``lib/models/``:
``menu.dart`` (``Menu``, ``MenuCategory``, ``Dish``, ``DishOption``),
``analysis.dart`` (``MenuAnalysed``, ``AnalysedDish``, ``HiddenCarb``,
``RulesEngine``/``ModelEngine``, ``AnalysisOptionsSnapshot``) and
``venue.dart`` (``VenueRef``). The contract is that
``to_json(Model.model_validate(x)) == x`` for every ``x`` a Dart ``toJson``
wrote, down to key order and ``json.dumps`` bytes:

* **Field order is key order.** Fields are declared in the order the Dart
  ``toJson`` map literal writes them, and pydantic dumps in declaration
  order. Reordering a field here is a wire change.
* **No key is ever omitted.** Every Dart ``toJson`` in these files writes
  every key, null or not (``Dish.page``, ``Menu.venueName``,
  ``AnalysedDish.modification``, ``MenuAnalysed.options``), so ``to_json``
  never passes ``exclude_none``. The named exceptions are the five
  optional Keton fields of ``AnalysedDish`` (#514), which both sides write
  only when set, after ``hiddenCarbs``, ``Dish.unsure`` and ``Dish.copied`` (D107),
  written only when true, and its ``whyByLanguage`` (#601),
  written only when set, after ``why``; ``AnalysedDish`` drops them itself.
* **Doubles stay doubles.** Dart fields typed ``double`` (``Dish.price``)
  are ``float`` here:
  an incoming ``5`` is read as ``5.0`` and written back as ``5.0``. That is
  what the Dart VM writes too (``jsonEncode(5.0)`` is ``"5.0"``); only a
  Dart web build writes ``5``, and both Dart readers accept either, since
  they read ``num``. A JSON
  integer in a ``double`` position therefore does not round-trip byte for
  byte; its value does. Nor does a non-zero double under ``1e-4`` in
  magnitude, or one of at least ``1e16``: Python's ``repr`` switches to an
  exponent there (``1e-05``) where Dart's ``toString`` does not
  (``0.00001``), so the same value is spelled differently. No price falls
  in that range.
* **Timestamps stay strings.** ``Menu.fetchedAt`` and
  ``MenuAnalysed.analysedAt`` are kept exactly as the Dart
  ``DateTime.toIso8601String()`` wrote them (checked to parse, never
  re-rendered), so a round trip cannot change their precision or zone.

Reading mirrors each Dart ``tryFrom``: the same fields are required, the
same are non-empty, and the same few are read tolerantly (a missing or
malformed ``Dish.page`` reads as null, a missing
``hiddenCarbs`` as empty with malformed entries dropped, a missing or
non-int ``schemaVersion`` as 0). Types are strict, as Dart's ``is`` checks
are: ``"5"`` is not a number and ``true`` is not an int. The one deliberate
difference is ``extra="forbid"``: a Dart ``tryFrom`` ignores unknown keys,
but on this wire an unknown key means the two sides have drifted, and that
should fail loudly here rather than be dropped. The one key accepted and
dropped is ``Dish.imageUrl``, which app builds from before D39 still send.

Python names are snake_case; the camelCase JSON names come from the
``to_camel`` alias generator rather than a per-field ``alias=``, because a
type checker reads an explicit ``alias`` as the ``__init__`` keyword (PEP
681) and would make ``Menu(venueName=...)`` the only spelling mypy accepts.
Both ``Menu(venue_name=...)`` and ``Menu.model_validate({"venueName": ...})``
work at runtime.
"""

import math
import operator
from datetime import datetime
from typing import Annotated, Any, Final, Literal, assert_never

from pydantic import (
    BaseModel,
    ConfigDict,
    Field,
    SerializerFunctionWrapHandler,
    StrictInt,
    ValidationError,
    ValidationInfo,
    field_validator,
    model_serializer,
    model_validator,
)
from pydantic.alias_generators import to_camel

from app.keto.dart_text import dart_trim

WIRE_CONFIG: Final = ConfigDict(
    alias_generator=to_camel,
    validate_by_name=True,
    validate_by_alias=True,
    serialize_by_alias=True,
    extra="forbid",
    strict=True,
    allow_inf_nan=False,
    frozen=True,
)
"""The configuration every wire model shares, request and response bodies in
``app.schemas`` included: camelCase on the wire, snake_case in Python,
unknown keys refused, Dart-strict types, no NaN or Infinity (which
``jsonEncode`` cannot write either), and immutable like the Dart models."""


class WireModel(BaseModel):
    """Base class of every camelCase wire model (``WIRE_CONFIG``)."""

    model_config = WIRE_CONFIG


def to_json(model: BaseModel) -> dict[str, Any]:
    """``model`` as the JSON object the matching Dart ``toJson`` writes.

    Camel-case keys in declaration order, every null kept, ``float`` fields
    as floats. ``json.dumps(to_json(m))`` is the byte form.
    """
    return model.model_dump(by_alias=True, mode="json")


NonEmptyStr = Annotated[str, Field(min_length=1)]
"""A string Dart's ``tryFrom`` rejects when empty (``isEmpty``)."""

MenuSourceName = Literal["wolt", "tenbis", "tabit", "ontopo", "scan", "website"]
"""The Dart ``MenuSource`` names, matched by string as ``tryParse`` does."""

Verdict = Literal["orderAsIs", "modifiable", "nonKeto"]
"""The Dart ``DishVerdict`` names."""

Certainty = Literal["suspected", "likely"]
"""The Dart ``HiddenCarbCertainty`` names."""

FailureReason = Literal[
    "notConfigured",
    "offline",
    "timeout",
    "rateLimited",
    "badResponse",
    "noDishesFound",
    "backendUnreachable",
    "consentWithheld",
    "apiKeyMissing",
    "apiKeyRejected",
    "unavailable",
    "tooLarge",
]
"""The Dart ``MenuAnalysisFailureReason`` names: a ``RulesEngine.reason``."""


def _iso_timestamp(value: str) -> str:
    """``value`` unchanged when it parses as an ISO-8601 timestamp.

    Mirrors the Dart ``DateTime.tryParse`` check in ``Menu.tryFrom`` and
    ``MenuAnalysed.tryFrom``; the string itself is never re-rendered.
    """
    datetime.fromisoformat(value)
    return value


def _is_int(value: object) -> bool:
    """Whether ``value`` is what Dart's ``is int`` accepts: never a bool."""
    return isinstance(value, int) and not isinstance(value, bool)


# --- menu.dart ----------------------------------------------------------------


class VenueRef(WireModel):
    """Dart ``VenueRef``: ``{source, platformId}``."""

    source: MenuSourceName
    platform_id: NonEmptyStr

    @property
    def cache_key(self) -> str:
        """``source/platformId``, the Dart ``VenueRef.cacheKey``."""
        return f"{self.source}/{self.platform_id}"


class DishOption(WireModel):
    """Dart ``DishOption``: ``{name, values, required, paid}``.

    ``required`` (whether the diner must choose from the group) and ``paid``
    (whether each value costs extra, parallel to ``values``) are facts only
    Wolt supplied (#516), until D69; every other source leaves both null. Both are
    read tolerantly, as Dart does: ``required`` is null unless it is a bool,
    ``paid`` is null unless it is a list of bools as long as ``values``. A
    wrong type never fails the entry, and an entry written before these
    fields existed reads with both null. Both are always written, null
    included.
    """

    name: NonEmptyStr
    values: list[str]
    required: bool | None = None
    paid: list[bool] | None = None

    @field_validator("required", mode="before")
    @classmethod
    def _tolerant_required(cls, value: object) -> object:
        return value if isinstance(value, bool) else None

    @field_validator("paid", mode="before")
    @classmethod
    def _tolerant_paid(cls, value: object, info: ValidationInfo) -> object:
        values = info.data.get("values")
        if not isinstance(value, list) or not isinstance(values, list):
            return None
        if len(value) != len(values):
            return None
        if not all(isinstance(entry, bool) for entry in value):
            return None
        return value


class Dish(WireModel):
    """Dart ``Dish``: ``{id, name, description, price, options, page, unsure?,
    copied?}``.

    ``description`` is ``""`` (never null) when absent or null. ``page`` is
    read tolerantly, as Dart does: anything but an int of at least 1 reads
    as null. It is always written, null included. ``unsure`` marks a dish of a
    photograph that may have been misread (D107), and ``copied`` every dish a
    model copied off one; each is written only when true, and anything else
    reads as false.

    A dish carries no photo (architecture.md D39). An ``imageUrl`` key, which
    app builds from before D39 send, is accepted and dropped, as Dart's
    ``Dish.tryFrom`` ignores it; any other unknown key is still refused.
    """

    id: NonEmptyStr
    name: NonEmptyStr
    description: str = ""
    price: Annotated[float, Field(ge=0)]
    options: list[DishOption]
    page: Annotated[int, Field(ge=1)] | None = None
    unsure: bool = Field(default=False, exclude_if=operator.not_)
    copied: bool = Field(default=False, exclude_if=operator.not_)

    @field_validator("unsure", "copied", mode="before")
    @classmethod
    def _tolerant_mark(cls, value: object) -> object:
        return value is True

    @field_validator("description", mode="before")
    @classmethod
    def _null_description_is_empty(cls, value: object) -> object:
        return "" if value is None else value

    @model_validator(mode="before")
    @classmethod
    def _drop_retired_image_url(cls, value: object) -> object:
        if isinstance(value, dict) and "imageUrl" in value:
            return {key: item for key, item in value.items() if key != "imageUrl"}
        return value

    @field_validator("page", mode="before")
    @classmethod
    def _tolerant_page(cls, value: object) -> object:
        if isinstance(value, int) and not isinstance(value, bool) and value >= 1:
            return value
        return None


class MenuCategory(WireModel):
    """Dart ``MenuCategory``: ``{id, name, dishes}``."""

    id: NonEmptyStr
    name: NonEmptyStr
    dishes: list[Dish]


class Menu(WireModel):
    """Dart ``Menu``: ``{venueRef, currency, fetchedAt, categories, venueName}``.

    ``fetched_at`` is the Dart ``toIso8601String()`` text, kept verbatim.
    ``venue_name`` may be absent or null (both read as null) and is always
    written.
    """

    venue_ref: VenueRef
    currency: NonEmptyStr
    fetched_at: str
    categories: list[MenuCategory]
    venue_name: str | None = None

    @field_validator("fetched_at")
    @classmethod
    def _fetched_at_is_iso(cls, value: str) -> str:
        return _iso_timestamp(value)

    def all_dishes(self) -> list[Dish]:
        """Every dish, flattened, category order kept: Dart ``allDishes``."""
        return [dish for category in self.categories for dish in category.dishes]


# --- analysis.dart -------------------------------------------------------------


class HiddenCarb(WireModel):
    """Dart ``HiddenCarb``: ``{source, certainty, waiterQuestion}``.

    ``source`` and ``waiter_question`` must be non-blank, as Dart's
    ``trim().isEmpty`` check requires.
    """

    source: str
    certainty: Certainty
    waiter_question: str

    @field_validator("source", "waiter_question")
    @classmethod
    def _not_blank(cls, value: str) -> str:
        # Dart's trim, not Python's strip: U+001C-U+001F are not blank in
        # Dart, so a flag Dart wrote must read back here.
        if not dart_trim(value):
            raise ValueError("must not be blank")
        return value


_KETON_DISH_FIELDS: Final = ("rule_code", "facts", "flags", "confidence", "unsure")
"""The five optional Keton fields of ``AnalysedDish`` (#514), in wire order."""

_OPTIONAL_DISH_FIELDS: Final = ("why_by_language", *_KETON_DISH_FIELDS)
"""The fields of ``AnalysedDish`` written only when set: ``why_by_language``
(#601) and the five Keton fields.

The named exception to "no key is ever omitted": each is written only when
set, as Dart's ``toJson`` does, so a dish without them keeps the bytes it had
before they existed (the goldens and every cached analysis)."""


def _reason_map_or_none(value: object) -> dict[str, str] | None:
    """``value`` when it is a non-empty map of non-empty strings by non-empty
    key, else None (Dart ``_tryReasonMap``, #601)."""
    if not isinstance(value, dict) or not value:
        return None
    for key, text in value.items():
        if not isinstance(key, str) or not key:
            return None
        if not isinstance(text, str) or not text:
            return None
    return dict(value)


def _string_list_or_none(value: object) -> list[str] | None:
    """``value`` when it is a list of strings, else None (Dart
    ``_tryStringList``)."""
    if isinstance(value, list) and all(isinstance(entry, str) for entry in value):
        return value
    return None


class AnalysedDish(WireModel):
    """Dart ``AnalysedDish``: ``{dishId, name, verdict, why, whyByLanguage,
    modification, hiddenCarbs}``, then the optional Keton fields
    ``{ruleCode, facts, flags, confidence, unsure}`` (#514).

    ``why`` is the reason in the menu's language. ``why_by_language`` (#601,
    D41) is the same reason in each interface language, keyed by language
    code (:data:`app.keto.language.REASON_LANGUAGES`); the app shows the one
    it is displayed in. Both engines set it on every dish they write; it is
    None on a dish written before #601.

    ``modification`` is a non-empty string exactly when ``verdict`` is
    ``modifiable`` and null otherwise, the invariant Dart's ``tryFrom``
    enforces. ``hidden_carbs`` reads absent, null or non-list as empty and
    drops each malformed entry silently, as Dart does.

    The five Keton fields are read tolerantly, as Dart does: a malformed
    value (an empty ``ruleCode``, a list with a non-string entry, a
    ``confidence`` that is not a finite number from 0 to 1, an ``unsure``
    that is not a bool) reads as None and the dish is kept. Each is left out
    of ``to_json`` when None (``_KETON_DISH_FIELDS``). ``why_by_language``
    is read the same way: a value that is not a non-empty map of non-empty
    strings reads as None, and it is left out when None.
    """

    dish_id: NonEmptyStr
    name: NonEmptyStr
    verdict: Verdict
    why: NonEmptyStr
    why_by_language: dict[str, str] | None = None
    modification: str | None = None
    hidden_carbs: list[HiddenCarb] = Field(default_factory=list)
    rule_code: str | None = None
    facts: list[str] | None = None
    flags: list[str] | None = None
    confidence: float | None = None
    unsure: bool | None = None

    @field_validator("why_by_language", mode="before")
    @classmethod
    def _tolerant_why_by_language(cls, value: object) -> object:
        return _reason_map_or_none(value)

    @field_validator("rule_code", mode="before")
    @classmethod
    def _tolerant_rule_code(cls, value: object) -> object:
        return value if isinstance(value, str) and value else None

    @field_validator("facts", "flags", mode="before")
    @classmethod
    def _tolerant_name_list(cls, value: object) -> object:
        return _string_list_or_none(value)

    @field_validator("confidence", mode="before")
    @classmethod
    def _tolerant_confidence(cls, value: object) -> object:
        if isinstance(value, bool) or not isinstance(value, int | float):
            return None
        if not math.isfinite(value) or not 0 <= value <= 1:
            return None
        return float(value)

    @field_validator("unsure", mode="before")
    @classmethod
    def _tolerant_unsure(cls, value: object) -> object:
        return value if isinstance(value, bool) else None

    @model_serializer(mode="wrap")
    def _omit_unset_optional_fields(
        self, handler: SerializerFunctionWrapHandler
    ) -> dict[str, Any]:
        data: dict[str, Any] = handler(self)
        for name in _OPTIONAL_DISH_FIELDS:
            if getattr(self, name) is None:
                data.pop(to_camel(name), None)
                data.pop(name, None)
        return data

    @field_validator("hidden_carbs", mode="before")
    @classmethod
    def _tolerant_hidden_carbs(cls, value: object) -> list[HiddenCarb]:
        if not isinstance(value, list):
            return []
        kept: list[HiddenCarb] = []
        for entry in value:
            if isinstance(entry, HiddenCarb):
                kept.append(entry)
                continue
            if not isinstance(entry, dict):
                continue
            try:
                kept.append(HiddenCarb.model_validate(entry))
            except ValidationError:
                continue
        return kept

    @model_validator(mode="after")
    def _modification_matches_verdict(self) -> "AnalysedDish":
        if self.verdict == "modifiable":
            if not self.modification:
                raise ValueError("a modifiable dish needs a modification")
        elif self.modification is not None:
            raise ValueError("only a modifiable dish carries a modification")
        return self


class RulesEngine(WireModel):
    """Dart ``RulesEngine``: ``{kind: "rules", reason}``."""

    kind: Literal["rules"] = "rules"
    reason: FailureReason


class ModelEngine(WireModel):
    """Dart ``ModelEngine``: ``{kind: "model", model, version}`` (#514).

    Komeet's own trained dish classifier, Keton:
    ``{"kind": "model", "model": "keton", "version": "0.4"}``.
    """

    kind: Literal["model"] = "model"
    model: NonEmptyStr
    version: NonEmptyStr


AnalysisEngine = Annotated[RulesEngine | ModelEngine, Field(discriminator="kind")]
"""Dart's sealed ``AnalysisEngine``, told apart by ``kind``. Any other kind
(an analysis an engine this server no longer has wrote) fails validation."""


def counts_as_analysis(engine: RulesEngine | ModelEngine) -> bool:
    """Dart ``AnalysisEngine.countsAsAnalysis`` (#518).

    Whether a result from ``engine`` counts as an analysis: served from the
    analysis cache and stored in the shared menu store. True for a Keton
    result; a rules result never counts (D24, D25). Exhaustive: a third
    engine kind fails mypy here.
    """
    match engine:
        case RulesEngine():
            return False
        case ModelEngine():
            return True
        case _:
            assert_never(engine)


class AnalysisOptionsSnapshot(WireModel):
    """Dart ``AnalysisOptionsSnapshot``: ``{netCarbLimitGrams,
    dietaryConstraints}``. An absent or null ``dietaryConstraints`` reads as
    empty. For a Keton result (#526) the snapshot records what was asked,
    not what was applied: no toggle and no carb limit changes its dishes."""

    net_carb_limit_grams: StrictInt
    dietary_constraints: list[str] = Field(default_factory=list)

    @field_validator("dietary_constraints", mode="before")
    @classmethod
    def _null_constraints_are_none(cls, value: object) -> object:
        return [] if value is None else value


ANALYSIS_SCHEMA_VERSION: Final = 1
"""The schema version of every analysis this server writes: Dart
``MenuAnalysed.currentSchemaVersion`` (#213), pinned to it by the golden
vocabulary's ``caps.analysisSchemaVersion``. A cached analysis at another
version is never reused."""


class MenuAnalysed(WireModel):
    """Dart ``MenuAnalysed``: ``{dishes, unclassified, engine, analysedAt,
    options, schemaVersion}``.

    ``analysed_at`` is kept verbatim like ``Menu.fetched_at``. ``options``
    may be absent or null (an analysis cached before #57). ``schema_version``
    reads absent, null or non-int as 0 and is always written.
    """

    dishes: list[AnalysedDish]
    unclassified: list[str]
    engine: AnalysisEngine
    analysed_at: str
    options: AnalysisOptionsSnapshot | None = None
    schema_version: int = 0

    @field_validator("analysed_at")
    @classmethod
    def _analysed_at_is_iso(cls, value: str) -> str:
        return _iso_timestamp(value)

    @field_validator("schema_version", mode="before")
    @classmethod
    def _tolerant_schema_version(cls, value: object) -> object:
        return value if _is_int(value) else 0
