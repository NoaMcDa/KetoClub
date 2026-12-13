import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/models/account.dart';
import 'package:ketoclub/utils/nickname_rules.dart';

void main() {
  group('nicknameProblem', () {
    test('accepts what the backend accepts', () {
      for (final nickname in <String>[
        'Noa',
        '  noa_keto  ',
        'נועה קטו',
        'Keto-Fan.2',
        '7up lover',
        'a' * 24,
      ]) {
        expect(nicknameProblem(nickname), isNull, reason: nickname);
      }
    });

    test('refuses what the backend refuses, with its reason', () {
      const cases = <String, AccountFailureReason>{
        '': AccountFailureReason.nicknameTooShort,
        '  ab  ': AccountFailureReason.nicknameTooShort,
        'aaaaaaaaaaaaaaaaaaaaaaaaa': AccountFailureReason.nicknameTooLong,
        'noa!': AccountFailureReason.nicknameCharacters,
        'noa@mail': AccountFailureReason.nicknameCharacters,
        '_noa': AccountFailureReason.nicknameCharacters,
        '12345': AccountFailureReason.nicknameCharacters,
        'noa  keto': AccountFailureReason.nicknameCharacters,
        'noa😀': AccountFailureReason.nicknameCharacters,
        'KetoClub': AccountFailureReason.nicknameReserved,
        'keto_club': AccountFailureReason.nicknameReserved,
        'Anonymous': AccountFailureReason.nicknameReserved,
        'אנונימי': AccountFailureReason.nicknameReserved,
      };
      for (final MapEntry(key: nickname, value: reason) in cases.entries) {
        expect(nicknameProblem(nickname), reason, reason: nickname);
      }
    });

    test('a letter beyond the BMP counts as one character', () {
      // 3 code points, 6 UTF-16 units: long enough, as Python counts it.
      expect(nicknameProblem('𝒜𝒜𝒜'), isNull);
    });

    test('keeps the same reserved names as the backend', () {
      // Arrange: the backend's RESERVED set, read from its source.
      final source = File('backend/app/accounts/nickname.py')
          .readAsStringSync();
      final block = source.substring(
        source.indexOf('RESERVED: Final = frozenset('),
        source.indexOf('\n)', source.indexOf('RESERVED: Final')),
      );
      final names = RegExp('"([^"]+)"')
          .allMatches(block)
          .map((m) => m.group(1)!)
          .toSet();

      // Assert
      expect(names, isNotEmpty);
      expect(reservedNicknames, names);
    });
  });
}
