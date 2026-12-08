"""Keton's decisions as the app's analysis: ``AnalysedDish``, ``MenuAnalysed`` (#524).

Keton answers per dish with a colour, a rule code, an item type, facts and
flags (:class:`app.model.decision.Decision`, #517). The app renders none of
that; it renders an :class:`~app.keto.models.AnalysedDish`. This module maps
one onto the other, with the texts of :mod:`app.model.templates` (#523), so a
Keton result shows on the dish card and the waiter card with no new UI.

Per dish (:func:`compose_dish`), reading only the decision's result:

* **Colour to verdict.** ``orderAsIs``, ``modifiable`` and ``nonKeto`` are
  the verdict; a ``notADish`` gives no ``AnalysedDish`` at all. Keton
  gives no carb estimate.
* **Hidden carbs.** Each kitchen-check flag is one ``HiddenCarb``,
  ``certainty: "suspected"``, in :data:`app.model.templates.CHECK_FLAG_ORDER`.
  A ``nonKeto`` dish carries none. ``small_portion`` and ``gray_keto`` add
  nothing and never change the colour.
* **Three hidden-carb rules**: a green with a hidden carb is
  ``modifiable``; a yellow with no script line takes the first hidden
  carb's waiter question as its modification; no hidden carb on a
  ``nonKeto`` dish.
* **Modification.** A ``modifiable`` dish's script lines joined with
  ``\\n``; with none, the first waiter question; with neither, the fallback
  kitchen question. So every ``modifiable`` dish has one, and no other
  verdict does (the ``AnalysedDish`` invariant: one bad dish discards the
  whole analysis on the client).
* **A named keto choice** (#525). When the dish has a mandatory carb
  choice, :func:`app.model.keto_choice.keto_choice` may name its keto
  values; that line takes the place of the generic ``carb_choice`` (or,
  for a sauce choice, ``sweet_sauce_separable``) line, and the other lines
  do not change. With no safe line, the generic one stays.
* **Unsure** (a green the guard demoted, ``Decision.unsure``): a plain
  ``modifiable`` whose modification is the fallback question and whose
  ``why`` is the unsure sentence, with ``unsure: true``. Its check flags are
  still listed as hidden carbs. Nothing else marks it.
* **The Keton fields** ``ruleCode``, ``facts``, ``flags``, ``confidence``
  and ``unsure`` are the decision's own, unchanged.

**The ``why`` never loses a dish.** :func:`app.model.templates.keton_texts`
raises for a rule code with no sentence, and the heads are independent, so
the rule head's code can name another colour than the final verdict (a
yellow head with ``R1``, a green demoted for a hidden carb with ``G1``, a
delivery card's ``R7``). The sentence is taken from the first code that has
one and whose letter is the verdict's colour: the rule head's code, then the
owner's tree (:func:`app.model.decision.derive`, restaurant mode) over the
decision's type, facts and flags, then :data:`DEFAULT_WHY_CODE`. ``ruleCode``
on the wire is still the rule head's code. A fact or flag name the templates
do not know (impossible while the decision and template name lists are
equal, which a test pins) is left out of the texts and kept on the wire.

**The word that explains it** (#548). :func:`app.model.word_bank.named_words`
looks for up to two bank words in the dish's own text that agree with
Keton's colour, the ``why`` code and the dish's facts and flags; when it
finds some, :func:`app.model.word_bank.named_why` names them ("Comes with
mashed potato"), and when it finds none, or the result would pass 300
UTF-16 units, the ``why`` is the template sentence alone. A green (by
Keton's own colour) or unsure dish never gets a word. The script and the
hidden carbs do not change.

**The reason in the app's language** (#601, D41). The ``why`` is written
in the dish's language, and again in every interface language
(``why_by_language``, keyed by :data:`app.keto.language.REASON_LANGUAGES`),
each with the same named words as the menu wrote them and each held to the
300-unit cap on its own. The app shows the reason in its own language; the
script and the hidden carbs stay in the dish's, being read to the waiter.

Per menu (:func:`compose_menu`): dishes in menu order, a ``notADish`` named
in ``unclassified`` only when :func:`app.keto.dish_kind.dish_kinds_of` calls
it food, the caller's options and ``analysed_at`` unchanged,
:data:`app.keto.models.ANALYSIS_SCHEMA_VERSION` and the stamp of
:func:`keton_engine`.

**The options are recorded, never applied** (#526). The three dietary
toggles and the net-carb limit of the request's
:class:`~app.keto.models.AnalysisOptionsSnapshot` change no Keton verdict,
``why``, script or ``unclassified`` name: Keton gives no carb estimate, and
the owner decided the toggles do not apply to a Keton result (and that
nothing in the app says so). The snapshot is still written to
``MenuAnalysed.options`` unchanged, so the reuse checks that compare it
exactly (``_fits`` in :mod:`app.services.classify`,
``ClassificationOptions.matches`` on the client) accept the analysis. When
the rule engine answers instead of Keton, the toggles apply as before.

Pure Python over ``app.keto`` and ``app.model``: no web, HTTP, database,
clock or I/O.
"""

from collections.abc import Mapping, Sequence
from typing import Any, Final

from app.keto.dish_kind import DishKind, dish_kinds_of
from app.keto.models import (
    ANALYSIS_SCHEMA_VERSION,
    AnalysedDish,
    AnalysisOptionsSnapshot,
    Dish,
    HiddenCarb,
    Menu,
    MenuAnalysed,
    ModelEngine,
    Verdict,
)
from app.model import templates, word_bank
from app.model.decision import CardError, Decision, derive
from app.model.keto_choice import keto_choice

KETON_MODEL: Final = "keton"
"""The ``model`` of Keton's engine stamp."""

_VERDICTS: Final[Mapping[str, Verdict]] = {
    "orderAsIs": "orderAsIs",
    "modifiable": "modifiable",
    "nonKeto": "nonKeto",
}
"""The three colours that are a verdict; ``notADish`` is not one."""

_VERDICT_LETTER: Final[Mapping[str, str]] = {
    "orderAsIs": "G",
    "modifiable": "Y",
    "nonKeto": "R",
}

DEFAULT_WHY_CODE: Final[Mapping[str, str]] = {
    "orderAsIs": "G1",
    "modifiable": "Y6",
    "nonKeto": "R1",
}
"""The rule code whose sentence a verdict takes when neither the rule head's
code nor the owner's tree gives one of its colour."""


def keton_engine(card: Mapping[str, Any]) -> ModelEngine:
    """Keton's engine stamp, ``model`` ``keton`` and the card's ``version``.

    ``card`` is the parsed ``model_card.json`` of the bundle (#515). Raises
    :class:`app.model.decision.CardError` when ``version`` is missing, not a
    string or blank.
    """
    version = card.get("version")
    if not isinstance(version, str) or not version.strip():
        raise CardError(f"version is missing or not a non-blank string: {version!r}")
    return ModelEngine(model=KETON_MODEL, version=version)


def _why_code(
    decision: Decision, verdict: str, facts: list[str], flags: list[str]
) -> str:
    letter = _VERDICT_LETTER[verdict]
    tree_code = derive(decision.item_type, facts, flags, False)[1]
    for code in (decision.rule_code, tree_code):
        if code in templates.RULE_CODES and code.startswith(letter):
            return code
    return DEFAULT_WHY_CODE[verdict]


def _script_lines(
    dish: Dish, facts: list[str], texts: templates.KetonTexts
) -> tuple[str, ...]:
    """``texts``' script lines, with the generic ``carb_choice`` or
    ``sweet_sauce_separable`` line replaced by the named keto choice of
    :func:`app.model.keto_choice.keto_choice` when it gives one (#525)."""
    choice = keto_choice(dish, facts)
    if choice is None:
        return texts.script_lines
    order = [fact for fact in templates.SCRIPT_FACT_ORDER if fact in facts]
    lines = list(texts.script_lines)
    lines[order.index(choice.fact)] = choice.line
    return tuple(lines)


def compose_dish(dish: Dish, decision: Decision) -> AnalysedDish | None:
    """``dish``'s ``AnalysedDish`` from its Keton ``decision``.

    None for a ``notADish``: such an item is never given a verdict (where it
    goes instead is :func:`compose_menu`'s job). The result always passes
    ``AnalysedDish`` validation: a ``modifiable`` dish has a non-empty
    modification and no other verdict has one.
    """
    if decision.colour == "notADish":
        return None
    facts = [f for f in decision.facts if f in templates.FACTS]
    flags = [f for f in decision.flags if f in templates.FLAGS]
    hidden = decision.colour != "nonKeto"

    verdict: Verdict = _VERDICTS[decision.colour]
    if verdict == "orderAsIs" and set(flags) & set(templates.CHECK_FLAG_ORDER):
        verdict = "modifiable"

    why_code = _why_code(decision, verdict, facts, flags)
    texts = templates.keton_texts(
        dish,
        rule_code=why_code,
        facts=facts,
        flags=flags,
        unsure=decision.unsure,
    )
    words = word_bank.named_words(
        dish,
        colour=decision.colour,
        rule_code=why_code,
        facts=facts,
        flags=flags,
        unsure=decision.unsure,
    )
    # The reason in every interface language (#601), naming the same words
    # as the menu wrote them; ``why`` is the dish's own language's.
    why_by_language = {
        language: word_bank.named_why(
            template, words, rule_code=why_code, hebrew=language == "he"
        )
        for language, template in texts.why_by_language.items()
    }
    why = why_by_language["he" if texts.is_hebrew else "en"]
    hidden_carbs = (
        [
            HiddenCarb(
                source=text.source,
                certainty="suspected",
                waiter_question=text.waiter_question,
            )
            for text in texts.hidden_carbs
        ]
        if hidden
        else []
    )

    modification: str | None = None
    if decision.unsure:
        verdict = "modifiable"
        modification = texts.fallback_question
    elif verdict == "modifiable":
        script_lines = _script_lines(dish, facts, texts)
        if script_lines:
            modification = "\n".join(script_lines)
        elif hidden_carbs:
            modification = hidden_carbs[0].waiter_question
        else:
            modification = texts.fallback_question

    return AnalysedDish(
        dish_id=dish.id,
        name=dish.name,
        verdict=verdict,
        why=why,
        why_by_language=why_by_language,
        modification=modification,
        hidden_carbs=hidden_carbs,
        rule_code=decision.rule_code,
        facts=list(decision.facts),
        flags=list(decision.flags),
        confidence=decision.confidence,
        unsure=decision.unsure,
    )


def compose_menu(
    menu: Menu,
    decisions: Sequence[Decision | None],
    *,
    engine: ModelEngine,
    options: AnalysisOptionsSnapshot | None,
    analysed_at: str,
) -> MenuAnalysed:
    """The whole menu's ``MenuAnalysed`` from one decision per dish.

    ``decisions`` is parallel to ``menu.all_dishes()`` (category order, a
    dish listed twice counted twice); its length must match, or
    :class:`ValueError`. A ``None`` entry is a dish Keton did not decide (its
    input failed validation, #527): it is left out of both lists for the
    caller to fill. A ``notADish`` is left out of ``dishes`` and its name is
    added to ``unclassified`` only when its kind is food; a drink, an extra
    or a notice called ``notADish`` is in neither list. ``options``,
    ``analysed_at`` and ``engine`` (from :func:`keton_engine`) are stamped
    unchanged, with :data:`app.keto.models.ANALYSIS_SCHEMA_VERSION`.
    """
    all_dishes = menu.all_dishes()
    if len(decisions) != len(all_dishes):
        raise ValueError(
            f"{len(decisions)} decisions for a menu of {len(all_dishes)} dishes"
        )
    kinds = dish_kinds_of(menu)
    dishes: list[AnalysedDish] = []
    unclassified: list[str] = []
    for dish, decision in zip(all_dishes, decisions, strict=True):
        if decision is None:
            continue
        analysed = compose_dish(dish, decision)
        if analysed is not None:
            dishes.append(analysed)
        elif kinds[dish.id] is DishKind.FOOD:
            unclassified.append(dish.name)
    return MenuAnalysed(
        dishes=dishes,
        unclassified=unclassified,
        engine=engine,
        analysed_at=analysed_at,
        options=options,
        schema_version=ANALYSIS_SCHEMA_VERSION,
    )
