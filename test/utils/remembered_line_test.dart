import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/models/analysis.dart';
import 'package:ketoclub/models/diet_profile.dart';
import 'package:ketoclub/utils/remembered_line.dart';

AnalysedDish _dish(DishVerdict verdict, {String? script}) => AnalysedDish(
  dishId: 'salad',
  name: 'Salad',
  verdict: verdict,
  why: 'Why.',
  modification: script,
);

void main() {
  const keto = DietProfile.keto;
  const glutenFree = DietProfile.glutenFree;
  const vegan = DietProfile.vegan;

  RememberedOrder order(
    Set<DietProfile>? writtenFor,
    Set<DietProfile> now, [
    AnalysedDish? verdict,
  ]) => rememberedOrder(
    line: 'No croutons.',
    writtenFor: writtenFor,
    now: now,
    verdict: verdict,
  );

  group('rememberedOrder', () {
    test('the line stands under the same preferences, or fewer', () {
      const kept = (safe: true, line: 'No croutons.');

      expect(order({keto, glutenFree}, {glutenFree, keto}), kept);
      expect(order({keto, glutenFree}, {keto}), kept);
    });

    test('a line nobody knows the preferences of stands for keto alone', () {
      expect(order(null, {keto}).line, 'No croutons.');
      expect(order(null, {vegan}), (safe: false, line: null));
    });

    test("another preference gets the dish's own line of today", () {
      expect(
        order(
          {keto, glutenFree},
          {vegan},
          _dish(DishVerdict.modifiable, script: 'No parmesan.'),
        ),
        (safe: true, line: 'No parmesan.'),
      );
      expect(order({keto}, {keto, vegan}, _dish(DishVerdict.orderAsIs)), (
        safe: true,
        line: null,
      ));
    });

    test('a dish that does not suit it, or was not judged, is not one to '
        'order unseen', () {
      for (final verdict in [
        null,
        _dish(DishVerdict.nonKeto),
        _dish(DishVerdict.modifiable),
      ]) {
        expect(order({keto}, {vegan}, verdict), (safe: false, line: null));
      }
    });
  });
}
