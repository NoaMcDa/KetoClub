import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/models/diet_profile.dart';

void main() {
  test('every wire name reads back as its own profile', () {
    for (final profile in DietProfile.values) {
      expect(DietProfile.tryParse(profile.wire), profile);
    }
  });

  test('a name no profile has reads as null', () {
    expect(DietProfile.tryParse('kosher'), isNull);
    expect(DietProfile.tryParse('lowCarb'), isNull);
  });

  test('the profiles and their order match the backend', () {
    final source = File('backend/app/facts/names.py').readAsStringSync();
    final body = source
        .split('class Profile(StrEnum):')[1]
        .split('\nclass ')[0];
    final names = [
      for (final match in RegExp(
        r'^    [A-Z_]+ = "(\w+)"$',
        multiLine: true,
      ).allMatches(body))
        match.group(1),
    ];
    expect([for (final p in DietProfile.values) p.wire], names);
  });
}
