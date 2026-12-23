/// Keton's carbohydrate tags and the owner's tree over them, on the phone
/// (D31, D64).
///
/// A port of `derive` and `consistency` in `backend/app/model/decision.py`,
/// branch for branch: Python is the source of truth, and
/// `test/utils/diet_rules_parity_test.dart` replays the tree over every
/// combination of the twelve facts. It lives in `models/` because a fact
/// record is only valid when its tags agree with this tree
/// (`dish_facts.dart`).
library;

/// What kind of menu line a dish is, in Keton's terms.
enum DishItemType {
  /// An ordinary dish.
  dish('dish'),

  /// A dip or a spread.
  dip('dip'),

  /// A drink.
  drink('drink'),

  /// Several dishes sold as one.
  deal('deal'),

  /// A line that is not food: cutlery, a notice.
  notADish('not_a_dish');

  /// Creates an item type sent as [wire].
  new(this.wire);

  /// The name on the wire.
  final String wire;
}

/// One of Keton's twelve carbohydrate facts.
enum CarbFact {
  /// The body of the dish is keto: meat, fish, eggs, salad, cheese.
  ketoCore('keto_core'),

  /// The body of the dish is a carbohydrate.
  carbBody('carb_body'),

  /// The dish is coated in crumbs, batter or flour.
  coated('coated'),

  /// Sugar or starch is cooked into the dish.
  sweetOrStarchCookedIn('sweet_or_starch_cooked_in'),

  /// The dish is served in or with bread.
  inBread('in_bread'),

  /// A carbohydrate side comes with the dish.
  fixedCarbSide('fixed_carb_side'),

  /// A choice of sides includes a carbohydrate.
  carbChoice('carb_choice'),

  /// A starchy base or topping can be left off.
  carbBaseOrTopping('carb_base_or_topping'),

  /// A sweet sauce can be left off.
  sweetSauceSeparable('sweet_sauce_separable'),

  /// A drink that can be ordered without its sugar.
  adjustableDrink('adjustable_drink'),

  /// The menu itself offers a keto version.
  ketoOptionExists('keto_option_exists'),

  /// The menu does not say what the dish holds.
  missingInfo('missing_info');

  /// Creates a fact sent as [wire].
  new(this.wire);

  /// The name on the wire.
  final String wire;
}

/// One of Keton's five flags: something to check, or a remark.
enum CarbFlag {
  /// Ask whether crumbs or flour bind the dish.
  checkBinder('check_binder'),

  /// Ask whether the dish is coated.
  checkCoating('check_coating'),

  /// Ask whether sugar or starch is in the dish.
  checkSugarOrStarch('check_sugar_or_starch'),

  /// The dish is a small portion.
  smallPortion('small_portion'),

  /// Keto guides disagree about the dish.
  grayKeto('gray_keto');

  /// Creates a flag sent as [wire].
  new(this.wire);

  /// The name on the wire.
  final String wire;
}

/// What Keton's tree says of a dish.
enum KetonLabel {
  /// Keto as printed.
  orderAsIs,

  /// Keto with a change, or after a question.
  modifiable,

  /// Not keto.
  nonKeto,

  /// Not food.
  notADish,
}

/// The flags that send the diner to the kitchen with a question.
const _checks = <CarbFlag>{
  CarbFlag.checkBinder,
  CarbFlag.checkCoating,
  CarbFlag.checkSugarOrStarch,
};

/// Keton's tree: an item type, its true [facts] and raised [flags] to a
/// label and the rule code that decided it (`G1` to `G3`, `Y1` to `Y6`,
/// `R1` to `R7`, `N1`).
///
/// [delivery] is delivery mode, in which nobody can be asked for a change:
/// a dish that needs one is `R7` unless the menu offers a keto version.
({KetonLabel label, String rule}) ketonDecision(
  DishItemType type,
  Set<CarbFact> facts,
  Set<CarbFlag> flags, {
  bool delivery = false,
}) {
  final rule = _ruleOf(type, facts, flags, delivery: delivery);
  // The first letter of a code is its label.
  final label = switch (rule.substring(0, 1)) {
    'G' => KetonLabel.orderAsIs,
    'Y' => KetonLabel.modifiable,
    'R' => KetonLabel.nonKeto,
    _ => KetonLabel.notADish,
  };
  return (label: label, rule: rule);
}

String _ruleOf(
  DishItemType type,
  Set<CarbFact> facts,
  Set<CarbFlag> flags, {
  required bool delivery,
}) {
  final has = facts.contains;
  if (type == DishItemType.notADish) return 'N1';
  if (has(CarbFact.carbBody)) return type == DishItemType.dip ? 'R5' : 'R1';
  if (has(CarbFact.coated)) return 'R2';
  if (has(CarbFact.sweetOrStarchCookedIn)) return 'R3';
  if (has(CarbFact.inBread) && !has(CarbFact.ketoCore)) return 'R4';
  if (type == DishItemType.deal && !has(CarbFact.ketoCore)) return 'R6';
  if (has(CarbFact.missingInfo)) return 'Y5';
  String? change;
  if (has(CarbFact.inBread)) {
    change = 'Y2';
  } else if (has(CarbFact.fixedCarbSide) || has(CarbFact.carbChoice)) {
    change = 'Y1';
  } else if (has(CarbFact.carbBaseOrTopping) ||
      has(CarbFact.sweetSauceSeparable)) {
    change = 'Y3';
  } else if (has(CarbFact.adjustableDrink)) {
    change = 'Y4';
  }
  if (change != null) {
    return delivery && !has(CarbFact.ketoOptionExists) ? 'R7' : change;
  }
  if (flags.any(_checks.contains)) return 'Y6';
  return switch (type) {
    DishItemType.dip => 'G2',
    DishItemType.drink => 'G3',
    _ => 'G1',
  };
}

/// Whether the tags of one dish can all be true together: Keton's own
/// checks (`consistency` in `decision.py`).
///
/// Its three checks for unknown names have no counterpart here: an enum
/// holds no unknown name.
bool ketonTagsAgree(
  DishItemType type,
  Set<CarbFact> facts,
  Set<CarbFlag> flags,
) {
  final has = facts.contains;
  if (type == DishItemType.notADish) return facts.isEmpty && flags.isEmpty;
  if (has(CarbFact.carbBody) && has(CarbFact.ketoCore)) return false;
  if (has(CarbFact.adjustableDrink) && type != DishItemType.drink) {
    return false;
  }
  if (has(CarbFact.inBread) &&
      type != DishItemType.dish &&
      type != DishItemType.deal) {
    return false;
  }
  if (has(CarbFact.coated) && flags.contains(CarbFlag.checkCoating)) {
    return false;
  }
  return !has(CarbFact.missingInfo) ||
      !(has(CarbFact.carbBody) ||
          has(CarbFact.coated) ||
          has(CarbFact.sweetOrStarchCookedIn));
}
