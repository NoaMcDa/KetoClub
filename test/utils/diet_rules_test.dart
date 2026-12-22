import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/models/diet_profile.dart';
import 'package:ketoclub/models/dish_facts.dart';
import 'package:ketoclub/utils/diet_rules.dart';

/// A steak with butter on top. What the rules answer for whole dishes is
/// `diet_rules_parity_test.dart`'s; this file holds what a replay cannot.
const _steak = DishFacts(
  itemType: DishItemType.dish,
  groups: {FactGroup.meat: FactRole.core, FactGroup.dairy: FactRole.removable},
  proteinLevel: ProteinLevel.high,
  carbLoad: CarbLoad.trace,
  carbFacts: {CarbFact.ketoCore},
  carbFlags: {},
  evidence: {FactGroup.dairy: 'חמאת שום'},
  dairyKind: DairyKind.butter,
);

void main() {
  test('no preference chosen is an error', () {
    expect(() => combinedDietVerdict(_steak, const []), throwsArgumentError);
  });

  test('a preference chosen twice counts once', () {
    final answer = combinedDietVerdict(_steak, const [
      DietProfile.dairyFree,
      DietProfile.keto,
      DietProfile.dairyFree,
    ]);
    expect(answer.byProfile.map((a) => a.profile), [
      DietProfile.keto,
      DietProfile.dairyFree,
    ]);
    expect(answer.profile, DietProfile.dairyFree);
  });

  test('restaurant mode is the default', () {
    expect(dietVerdict(_steak, DietProfile.dairyFree).rule, 'M1');
    expect(
      combinedDietVerdict(_steak, const [DietProfile.dairyFree]).rule,
      'M1',
    );
  });

  test('an answer equals one that says the same', () {
    final answer = dietVerdict(_steak, DietProfile.dairyFree);
    // Built at run time, so that identity cannot make them equal.
    final same = DietAnswer(
      profile: DietProfile.dairyFree,
      verdict: DietVerdict.modifiable,
      rule: 'M1',
      groups: [FactGroup.dairy].toList(),
      notes: [DietNote.dairyCookingFat].toList(),
    );
    expect(answer, same);
    expect(answer.hashCode, same.hashCode);
    expect(answer, isNot(dietVerdict(_steak, DietProfile.vegan)));
    expect('$answer', 'DietAnswer(dairy_free, modifiable, M1)');
  });

  test('a combined answer equals one that says the same', () {
    const chosen = [DietProfile.paleo, DietProfile.dairyFree];
    final answer = combinedDietVerdict(_steak, chosen);
    final same = combinedDietVerdict(_steak, chosen.reversed);
    expect(answer, same);
    expect(answer.hashCode, same.hashCode);
    expect(
      answer,
      isNot(combinedDietVerdict(_steak, const [DietProfile.dairyFree])),
    );
    expect('$answer', 'CombinedDietAnswer(modifiable, M1, dairy_free)');
  });

  test('a waiter action equals one that says the same', () {
    final actions = dietWaiterActions(
      _steak,
      dietVerdict(_steak, DietProfile.dairyFree),
    );
    const same = DietWaiterAction(
      DietActionKind.without,
      group: FactGroup.dairy,
      evidence: 'חמאת שום',
    );
    expect(actions, [same]);
    expect(actions.single.hashCode, same.hashCode);
    expect(actions.single, isNot(const DietWaiterAction(DietActionKind.ask)));
    expect('$same', 'DietWaiterAction(without, dairy)');
  });
}
