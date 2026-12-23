// The diet rules on the phone answer exactly what the backend's do (D64).
//
// Python is the source of truth: `backend/tests/test_diet_rules_fixture.py`
// writes the fixture replayed here, says what each part of it holds, and
// fails when it is out of date. If a row fails after a rule changed in
// Python, port the change; never edit the fixture.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/models/diet_profile.dart';
import 'package:ketoclub/models/dish_facts.dart';
import 'package:ketoclub/models/keton_tree.dart';
import 'package:ketoclub/utils/diet_rules.dart';

typedef _Json = Map<String, Object?>;

List<String> _groupNames(List<FactGroup> groups) => [
  for (final group in groups) group.wire,
];

List<String> _noteNames(List<DietNote> notes) => [
  for (final note in notes) note.wire,
];

/// One answer in the fixture's notation.
Object _encoded(DishFacts facts, DietAnswer answer) {
  final actions = [
    for (final action in dietWaiterActions(facts, answer))
      '${action.kind.wire}:${action.group?.wire ?? ''}:${action.evidence}',
  ];
  if (answer.groups.isEmpty && answer.notes.isEmpty && actions.isEmpty) {
    return answer.rule;
  }
  return [
    answer.rule,
    _groupNames(answer.groups),
    _noteNames(answer.notes),
    actions,
  ];
}

/// One combined answer in the fixture's notation.
Object _encodedCombined(CombinedDietAnswer answer) => [
  answer.rule,
  answer.profile.wire,
  _groupNames(answer.groups),
  _noteNames(answer.notes),
];

void main() {
  final fixture = jsonDecode(
    File('test/fixtures/diet/diet_rules.json').readAsStringSync(),
  ) as _Json;
  List<_Json> rowsOf(String key) =>
      (fixture[key]! as List<Object?>).cast<_Json>();
  final verdicts = fixture['verdicts']! as _Json;
  final combinations = rowsOf('combinations');

  test('the record is the version this build reads', () {
    expect(fixture['schemaVersion'], MenuFacts.currentSchemaVersion);
  });

  test('every enum has the names of the backend, in its order', () {
    expect(fixture['names'], {
      'item_type': [for (final v in DishItemType.values) v.wire],
      'group': [for (final v in FactGroup.values) v.wire],
      'role': [for (final v in FactRole.values) v.wire],
      'protein_level': [for (final v in ProteinLevel.values) v.wire],
      'carb_load': [for (final v in CarbLoad.values) v.wire],
      'dairy_kind': [for (final v in DairyKind.values) v.wire],
      'sugar_kind': [for (final v in SugarKind.values) v.wire],
      'bread': [for (final v in DishBread.values) v.wire],
      'carb_facts': [for (final v in CarbFact.values) v.wire],
      'carb_flags': [for (final v in CarbFlag.values) v.wire],
      'profile': [for (final v in DietProfile.values) v.wire],
      'verdict': [for (final v in DietVerdict.values) v.wire],
      'note': [for (final v in DietNote.values) v.wire],
      'action': [for (final v in DietActionKind.values) v.wire],
    });
  });

  group('the tree of Keton over every combination of the facts', () {
    final tree = fixture['tree']! as _Json;
    final codes = (tree['codes']! as List<Object?>).cast<String>();
    final every = [
      for (var mask = 0; mask < 1 << CarbFact.values.length; mask++)
        {
          for (final fact in CarbFact.values)
            if (mask >> fact.index & 1 == 1) fact,
        },
    ];
    (DishItemType, Set<CarbFlag>) tagsOf(_Json table) => (
      DishItemType.values.singleWhere((t) => t.wire == table['item_type']),
      {
        for (final name in table['carb_flags']! as List<Object?>)
          CarbFlag.values.singleWhere((flag) => flag.wire == name),
      },
    );

    test('the rule codes', () {
      for (final table in (tree['rules']! as List<Object?>).cast<_Json>()) {
        final (type, flags) = tagsOf(table);
        final delivery = table['delivery']! as bool;
        final answers = [
          for (final facts in every)
            codes.indexOf(
              ketonDecision(type, facts, flags, delivery: delivery).rule,
            ),
        ];
        expect(
          String.fromCharCodes(answers.map((i) => i + 'A'.codeUnitAt(0))),
          table['answers'],
          reason: '$type $flags delivery: $delivery',
        );
      }
    });

    test('which tags agree', () {
      for (final table in (tree['agrees']! as List<Object?>).cast<_Json>()) {
        final (type, flags) = tagsOf(table);
        expect(
          [
            for (final facts in every)
              if (ketonTagsAgree(type, facts, flags)) '1' else '0',
          ].join(),
          table['answers'],
          reason: '$type $flags',
        );
      }
    });
  });

  for (final part in const ['dishes', 'edges', 'generated']) {
    test('every row of $part gets the answers of the backend', () {
      final rows = rowsOf(part);
      expect(rows, isNotEmpty);
      for (final (number, row) in rows.indexed) {
        final reason = '$part[$number] ${row['dish'] ?? ''}';
        final facts = DishFacts.tryFrom(row['record']! as _Json);
        if (facts == null) fail('$reason: the record reads as null');
        expect(
          DishFacts.tryFrom(jsonDecode(jsonEncode(facts.toJson())) as _Json),
          facts,
          reason: reason,
        );

        expect(
          [
            for (final profile in DietProfile.values)
              if (onlyTheBread(facts, dietVerdict(facts, profile)))
                profile.wire,
          ],
          row['onlyBread'] ?? isEmpty,
          reason: reason,
        );

        final restaurant = row['restaurant']! as List<Object?>;
        final changed = row['delivery']! as List<Object?>;
        for (final delivery in const [false, true]) {
          final answers = [
            for (final profile in DietProfile.values)
              dietVerdict(facts, profile, delivery: delivery),
          ];
          expect(
            [for (final answer in answers) _encoded(facts, answer)],
            delivery
                ? [
                    for (final (i, answer) in changed.indexed)
                      answer ?? restaurant[i],
                  ]
                : restaurant,
            reason: '$reason delivery: $delivery',
          );
          for (final answer in answers) {
            expect(answer.verdict.wire, verdicts[answer.rule], reason: reason);
          }

          for (final entry in row['combined']! as List<Object?>) {
            final expected = entry! as List<Object?>;
            final chosen = combinations[expected[0]! as int];
            List<DietProfile> profiles(String key) => [
              for (final name in chosen[key]! as List<Object?>)
                DietProfile.tryParse(name! as String)!,
            ];
            final answer = combinedDietVerdict(
              facts,
              profiles('profiles'),
              delivery: delivery,
            );
            final why = '$reason $chosen delivery: $delivery';
            expect(
              _encodedCombined(answer),
              expected[delivery ? 2 : 1],
              reason: why,
            );
            expect(answer.verdict.wire, verdicts[answer.rule], reason: why);
            expect(answer.byProfile, [
              for (final profile in profiles('byProfile'))
                answers[profile.index],
            ], reason: why);
            expect(answer.goals, [
              for (final profile in profiles('goals')) answers[profile.index],
            ], reason: why);
          }
        }
      }
    });
  }

  test('a record the backend refuses reads as null', () {
    final rows = rowsOf('invalid');
    expect(rows, isNotEmpty);
    for (final row in rows) {
      expect(
        DishFacts.tryFrom(row['record']! as _Json),
        isNull,
        reason: '${row['why']}\n${jsonEncode(row['record'])}',
      );
    }
  });
}
