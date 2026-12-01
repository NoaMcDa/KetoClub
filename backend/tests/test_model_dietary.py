"""Keton ignores the dietary toggles and the carb limit (#526).

The owner decided that the three dietary toggles of Settings and the net-carb
limit change nothing in a Keton result, and that the app does not say so. The
composer (:mod:`app.model.compose`) still records the request's options
snapshot unchanged, so the exact-match reuse check (``_fits``) accepts the
analysis. The rule engine keeps applying the toggles when it answers.
"""

import itertools

import pytest

from app.keto.heuristic import classify_heuristic
from app.keto.models import (
    AnalysisOptionsSnapshot,
    Dish,
    DishOption,
    Menu,
    MenuAnalysed,
    MenuCategory,
    VenueRef,
)
from app.keto.vocabulary import vocabulary
from app.model import decision
from app.model.compose import compose_menu, keton_engine
from app.model.decision import Decision
from app.services.classify import _fits

_PROMPT = vocabulary().prompt
_TOGGLES = (
    _PROMPT.seed_oil_free_prompt_fragment,
    _PROMPT.dairy_free_prompt_fragment,
    _PROMPT.carnivore_only_prompt_fragment,
)
_ANALYSED_AT = "2026-12-01T10:00:01.000"


def _decision(
    colour: str,
    rule_code: str,
    *,
    facts: tuple[str, ...] = (),
    flags: tuple[str, ...] = (),
    item_type: str = "dish",
    unsure: bool = False,
) -> Decision:
    head = "orderAsIs" if unsure else colour
    return Decision(
        colour_probabilities={
            label: 0.7 if label == head else 0.1 for label in decision.LABELS
        },
        facts=facts,
        flags=flags,
        item_type=item_type,
        rule_code=rule_code,
        head_colour=head,
        colour="modifiable" if unsure else colour,
        confidence=0.7,
        unsure=unsure,
    )


def _menu() -> Menu:
    """Dishes each toggle's rule-engine triggers would name: butter and
    cream (dairy), fried in canola oil (seed oil), a salad (carnivore)."""
    return Menu(
        venue_ref=VenueRef(source="wolt", platform_id="v"),
        currency="ILS",
        fetched_at="2026-12-01T10:00:00.000",
        categories=[
            MenuCategory(
                id="c1",
                name="Mains",
                dishes=[
                    Dish(
                        id="d1",
                        name="Steak in butter with fries",
                        description="Fried in canola oil, cream sauce",
                        price=90,
                        options=[
                            DishOption(
                                name="Side",
                                values=["Fries", "Green salad"],
                                required=True,
                            )
                        ],
                    ),
                    Dish(
                        id="d2",
                        name="סלט ירקות עם גבינת פטה",
                        description="עגבניה, מלפפון, שמן קנולה",
                        price=48,
                        options=[],
                    ),
                    Dish(id="d3", name="Gift card", price=100, options=[]),
                    Dish(
                        id="d4",
                        name="Chicken breast",
                        description="With cream and vegetables",
                        price=62,
                        options=[],
                    ),
                ],
            ),
        ],
    )


def _decisions() -> list[Decision | None]:
    return [
        _decision(
            "modifiable",
            "Y1",
            facts=("keto_core", "fixed_carb_side", "carb_choice"),
            flags=("check_sugar_or_starch",),
        ),
        _decision("orderAsIs", "G1", facts=("keto_core",)),
        _decision("notADish", "N1", item_type="not_a_dish"),
        _decision("orderAsIs", "G1", facts=("keto_core",), unsure=True),
    ]


def _compose(options: AnalysisOptionsSnapshot | None) -> MenuAnalysed:
    return compose_menu(
        _menu(),
        _decisions(),
        engine=keton_engine({"version": "0.5"}),
        options=options,
        analysed_at=_ANALYSED_AT,
    )


def _every_toggle_set() -> list[list[str]]:
    return [
        list(chosen)
        for size in range(len(_TOGGLES) + 1)
        for chosen in itertools.combinations(_TOGGLES, size)
    ]


def test_the_three_toggles_are_the_vocabulary_fragments() -> None:
    assert len(set(_TOGGLES)) == 3
    assert all(fragment.strip() for fragment in _TOGGLES)


@pytest.mark.parametrize("constraints", _every_toggle_set())
def test_no_toggle_changes_the_dishes_or_unclassified(
    constraints: list[str],
) -> None:
    baseline = _compose(AnalysisOptionsSnapshot(net_carb_limit_grams=6))
    options = AnalysisOptionsSnapshot(
        net_carb_limit_grams=6, dietary_constraints=constraints
    )

    found = _compose(options)

    assert found.dishes == baseline.dishes
    assert found.unclassified == baseline.unclassified
    assert found.options == options
    assert found.options is not None
    assert found.options.dietary_constraints == constraints
    assert found.options.net_carb_limit_grams == 6


@pytest.mark.parametrize("limit", [2, 6, 25])
def test_no_carb_limit_changes_the_dishes(limit: int) -> None:
    baseline = _compose(None)
    options = AnalysisOptionsSnapshot(
        net_carb_limit_grams=limit, dietary_constraints=list(_TOGGLES)
    )

    found = _compose(options)

    assert found.dishes == baseline.dishes
    assert found.unclassified == baseline.unclassified
    assert found.options == options
    assert found.options is not None
    assert found.options.net_carb_limit_grams == limit
    assert found.options.dietary_constraints == list(_TOGGLES)
    assert all(dish.net_carbs_estimate is None for dish in found.dishes)


def test_only_the_options_differ_between_two_requests() -> None:
    plain = _compose(AnalysisOptionsSnapshot(net_carb_limit_grams=6))
    strict = _compose(
        AnalysisOptionsSnapshot(
            net_carb_limit_grams=2, dietary_constraints=list(_TOGGLES)
        )
    )

    assert plain.model_copy(update={"options": None}) == strict.model_copy(
        update={"options": None}
    )
    assert plain.options != strict.options


@pytest.mark.parametrize("constraints", _every_toggle_set())
@pytest.mark.parametrize("limit", [2, 6, 25])
def test_the_reuse_check_accepts_the_recorded_options(
    constraints: list[str], limit: int
) -> None:
    options = AnalysisOptionsSnapshot(
        net_carb_limit_grams=limit, dietary_constraints=constraints
    )
    found = _compose(options)

    assert _fits(found, _menu(), options)
    other = AnalysisOptionsSnapshot(
        net_carb_limit_grams=limit + 1, dietary_constraints=constraints
    )
    assert not _fits(found, _menu(), other)


def test_the_rule_engine_still_applies_the_toggles() -> None:
    menu = _menu()
    plain = classify_heuristic(
        menu, AnalysisOptionsSnapshot(net_carb_limit_grams=6), analysed_at=_ANALYSED_AT
    )
    toggled = classify_heuristic(
        menu,
        AnalysisOptionsSnapshot(
            net_carb_limit_grams=6, dietary_constraints=list(_TOGGLES)
        ),
        analysed_at=_ANALYSED_AT,
    )

    assert plain.dishes != toggled.dishes
