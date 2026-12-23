import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/models/dish_facts.dart';

typedef _Json = Map<String, Object?>;

/// A salad with feta, as the wire writes it. Which records are refused is
/// replayed from the backend in `diet_rules_parity_test.dart`; this file
/// holds what a replay cannot.
_Json _salad() => {
  'item_type': 'dish',
  'groups': {
    for (final group in FactGroup.values)
      group.wire: group == FactGroup.dairy ? 'removable' : 'none',
  },
  'evidence': {'dairy': 'פטה'},
  'option_exists': ['dairy'],
  'dairy_kind': 'other',
  'sugar_kind': 'none',
  'protein_level': 'medium',
  'carb_load': 'trace',
  'carb_facts': ['keto_core'],
  'carb_flags': ['small_portion', 'gray_keto'],
};

_Json _menu({
  Object? schemaVersion = 3,
  Object? model = 'extractor-1',
  Object? dishes,
  Object? unread = const ['d3'],
}) => {
  'schemaVersion': schemaVersion,
  'model': model,
  'dishes': dishes ?? {'d1': _salad(), 'd2': _salad()},
  'unread': unread,
};

void main() {
  group('DishFacts', () {
    test('reads every fact of a record', () {
      final facts = DishFacts.tryFrom(_salad())!;
      expect(facts.itemType, DishItemType.dish);
      expect(facts.roleOf(FactGroup.dairy), FactRole.removable);
      expect(facts.roleOf(FactGroup.meat), FactRole.none);
      expect(facts.proteinLevel, ProteinLevel.medium);
      expect(facts.carbLoad, CarbLoad.trace);
      expect(facts.carbFacts, {CarbFact.ketoCore});
      expect(facts.carbFlags, {CarbFlag.smallPortion, CarbFlag.grayKeto});
      expect(facts.evidence, {FactGroup.dairy: 'פטה'});
      expect(facts.optionExists, {FactGroup.dairy});
      expect(facts.dairyKind, DairyKind.other);
      expect(facts.sugarKind, SugarKind.none);
    });

    test('writes what it read', () {
      expect(DishFacts.tryFrom(_salad())!.toJson(), _salad());
    });

    test('reads and writes the keys the server adds (D78)', () {
      final record = {
        ..._salad(),
        'also_possible': ['dairy'],
        'also_dairy_kind': 'butter',
        'potato': true,
      };
      final facts = DishFacts.tryFrom(record)!;

      expect(facts.alsoPossible, {FactGroup.dairy});
      expect(facts.alsoDairyKind, DairyKind.butter);
      expect(facts.potato, isTrue);
      expect(facts.toJson(), record);
      expect(DishFacts.tryFrom(record), facts);
      expect(DishFacts.tryFrom(record).hashCode, facts.hashCode);
      expect(facts, isNot(DishFacts.tryFrom(_salad())));
    });

    test('a record without them, or with what this build does not know in '
        'them, still reads', () {
      final plain = DishFacts.tryFrom(_salad())!;
      expect(plain.alsoPossible, isEmpty);
      expect(plain.alsoDairyKind, DairyKind.none);
      expect(plain.potato, isFalse);

      for (final odd in <_Json>[
        {'also_possible': null, 'also_dairy_kind': 7, 'potato': 'yes'},
        // A group the dish does not write, and one nobody knows.
        {
          'also_possible': ['egg', 'alcohol', 3],
          'also_dairy_kind': 'other',
        },
      ]) {
        expect(DishFacts.tryFrom({..._salad(), ...odd}), plain);
      }
      // Dairy of a kind nobody knows is the kind everyone avoids.
      final unknown = DishFacts.tryFrom({
        ..._salad(),
        'also_possible': ['dairy', 'alcohol'],
        'also_dairy_kind': 'whey',
      });
      expect(unknown?.alsoPossible, {FactGroup.dairy});
      expect(unknown?.alsoDairyKind, DairyKind.other);
    });

    test('reads and writes what the server says of the bread and of the '
        "menu's mark (D80)", () {
      final salad = _salad();
      final record = {
        ...salad,
        'groups': {
          ...salad['groups']! as Map<String, Object?>,
          'gluten': 'core',
          'grains': 'core',
        },
        'carb_load': 'high',
        'carb_facts': ['in_bread'],
        'carb_flags': <String>[],
        'bread': 'is_the_dish',
        'ruled_out': ['meat', 'egg'],
      };
      final facts = DishFacts.tryFrom(record)!;

      expect(facts.bread, DishBread.isTheDish);
      expect(facts.ruledOut, {FactGroup.meat, FactGroup.egg});
      expect(facts.toJson(), record);
      expect(DishFacts.tryFrom(record).hashCode, facts.hashCode);
      expect(facts, isNot(DishFacts.tryFrom({...record, 'bread': 'none'})));
      expect(
        facts,
        isNot(DishFacts.tryFrom({...record, 'ruled_out': <String>[]})),
      );
      // A mark is about what is not in the dish.
      expect(
        DishFacts.tryFrom({
          ...record,
          'ruled_out': ['dairy', 'egg', 'alcohol'],
        })?.ruledOut,
        {FactGroup.egg},
      );
    });

    test('bread that the rest of the record denies reads as none', () {
      final plain = DishFacts.tryFrom(_salad())!;
      for (final odd in ['is_the_dish', 'ask_for_plate', 'crust', 7, null]) {
        // The salad is not in bread.
        expect(DishFacts.tryFrom({..._salad(), 'bread': odd}), plain);
      }
      final filled = {
        ..._salad(),
        'carb_facts': ['keto_core', 'in_bread'],
      };
      // Its bread comes off, so it is not the dish.
      expect(
        DishFacts.tryFrom({...filled, 'bread': 'is_the_dish'})?.bread,
        DishBread.none,
      );
      expect(
        DishFacts.tryFrom({...filled, 'bread': 'ask_for_plate'})?.bread,
        DishBread.askForPlate,
      );
    });

    test('a group the constructor is not given is none', () {
      const facts = DishFacts(
        itemType: DishItemType.dish,
        groups: {},
        proteinLevel: ProteinLevel.low,
        carbLoad: CarbLoad.trace,
        carbFacts: {CarbFact.ketoCore},
        carbFlags: {},
      );
      expect(facts.roleOf(FactGroup.egg), FactRole.none);
      final read = DishFacts.tryFrom(facts.toJson());
      expect(read, facts);
      expect(read.hashCode, facts.hashCode);
    });

    test('records that say the same are equal, whatever their order', () {
      final facts = DishFacts.tryFrom(_salad())!;
      final reordered = DishFacts.tryFrom({
        ..._salad(),
        'carb_flags': ['gray_keto', 'small_portion'],
      })!;
      expect(facts, reordered);
      expect(facts.hashCode, reordered.hashCode);
      expect(
        facts,
        isNot(DishFacts.tryFrom({..._salad(), 'dairy_kind': 'butter'})),
      );
      expect(
        facts,
        isNot(DishFacts.tryFrom({..._salad(), 'option_exists': <String>[]})),
      );
      expect('$facts', 'DishFacts(dish, carbs: trace, protein: medium)');
    });
  });

  group('MenuFacts', () {
    test('reads and writes the reply of the backend', () {
      final facts = MenuFacts.tryFrom(_menu())!;
      expect(facts.schemaVersion, 3);
      expect(facts.model, 'extractor-1');
      expect(facts.dishes.keys, ['d1', 'd2']);
      expect(facts.unread, ['d3']);
      expect(facts.toJson(), _menu());

      final again = MenuFacts.tryFrom(
        jsonDecode(jsonEncode(facts.toJson())) as _Json,
      );
      expect(again, facts);
      expect(again.hashCode, facts.hashCode);
      expect('$facts', 'MenuFacts(extractor-1, 2 dishes, 1 unread)');
      expect(facts, isNot(MenuFacts.tryFrom(_menu(model: 'extractor-2'))));
    });

    test('a dish whose record is refused is unread, and costs no other', () {
      final facts = MenuFacts.tryFrom(
        _menu(
          dishes: {
            'd1': _salad(),
            'd2': {..._salad(), 'dairy_kind': 'none'},
            'd4': 'salad',
            'd5': null,
          },
        ),
      )!;
      expect(facts.dishes.keys, ['d1']);
      expect(facts.unread, ['d3', 'd2', 'd4', 'd5']);
    });

    test('a dish both read and unread is unread, once', () {
      final facts = MenuFacts.tryFrom(_menu(unread: ['d1', 'd1']))!;
      expect(facts.dishes.keys, ['d2']);
      expect(facts.unread, ['d1']);
    });

    test('a menu with nothing read is still an answer', () {
      final facts = MenuFacts.tryFrom(_menu(dishes: <String, Object?>{}))!;
      expect(facts.dishes, isEmpty);
      expect(facts.unread, ['d3']);
    });

    test('facts of another version read as none', () {
      for (final version in [2, 4, '3', null]) {
        expect(MenuFacts.tryFrom(_menu(schemaVersion: version)), isNull);
      }
    });

    test('a reply of another shape reads as none', () {
      expect(MenuFacts.tryFrom(const {}), isNull);
      expect(MenuFacts.tryFrom(_menu(model: '')), isNull);
      expect(MenuFacts.tryFrom(_menu(model: 7)), isNull);
      expect(MenuFacts.tryFrom(_menu(dishes: <Object?>[])), isNull);
      expect(MenuFacts.tryFrom(_menu(unread: null)), isNull);
      expect(MenuFacts.tryFrom(_menu(unread: [7])), isNull);
    });
  });
}
