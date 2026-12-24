/// A dish that nobody is sure was read right is never "order as it is"
/// (architecture.md D107).
///
/// The server does the same for the verdicts it gives
/// (`backend/app/keto/unsure.py`).
library;

import 'package:ketoclub/models/analysis.dart';
import 'package:ketoclub/models/menu.dart';

/// [analysis] of [menu] with every [Dish.unsure] dish that is
/// [DishVerdict.orderAsIs] moved to [MenuAnalysed.unclassified], the dishes
/// that were not read: such a verdict would rest on words that may be wrong.
/// Any other verdict stays. [analysis] itself when there is no such dish.
MenuAnalysed withoutUnsureGreens(Menu menu, MenuAnalysed analysis) {
  final unsure = <String>{
    for (final dish in menu.allDishes)
      if (dish.unsure) dish.id,
  };
  bool moved(AnalysedDish dish) =>
      dish.verdict == DishVerdict.orderAsIs && unsure.contains(dish.dishId);
  if (unsure.isEmpty || !analysis.dishes.any(moved)) return analysis;
  return MenuAnalysed(
    dishes: <AnalysedDish>[
      for (final dish in analysis.dishes)
        if (!moved(dish)) dish,
    ],
    unclassified: <String>[
      ...analysis.unclassified,
      for (final dish in analysis.dishes)
        if (moved(dish)) dish.name,
    ],
    engine: analysis.engine,
    analysedAt: analysis.analysedAt,
    options: analysis.options,
    schemaVersion: analysis.schemaVersion,
  );
}
