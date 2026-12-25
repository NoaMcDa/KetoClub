"""A dish that nobody is sure was read right is never "order as it is" (D107).

``Dish.unsure`` marks a dish a model copied off a photograph and was not sure
of, or whose name the server's own reader did not find on the page. Its verdict
is judged as any other, but an "order as it is" would rest on words that may be
wrong, so the dish then counts as not read: it is shown with the dishes nobody
judged, and the app says to check it on the menu itself. A "change" or a "skip"
stays, because a mistake there costs little.

The app does the same for the verdicts it gives itself
(``lib/utils/unsure_dishes.dart``). Pure.
"""

from app.keto.models import Menu, MenuAnalysed


def without_unsure_greens(menu: Menu, analysis: MenuAnalysed) -> MenuAnalysed:
    """``analysis`` of ``menu`` with each unsure dish that is ``orderAsIs``
    moved to ``unclassified``; ``analysis`` itself when there is none."""
    unsure = {dish.id for dish in menu.all_dishes() if dish.unsure}
    if not unsure:
        return analysis
    kept, moved = [], []
    for dish in analysis.dishes:
        if dish.dish_id in unsure and dish.verdict == "orderAsIs":
            moved.append(dish.name)
        else:
            kept.append(dish)
    if not moved:
        return analysis
    return analysis.model_copy(
        update={"dishes": kept, "unclassified": [*analysis.unclassified, *moved]}
    )
