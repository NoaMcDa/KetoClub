import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/models/account.dart';

void main() {
  group('AccountProfile.tryFrom', () {
    test('reads the route body', () {
      expect(
        AccountProfile.tryFrom(<String, Object?>{
          'nickname': 'Noa',
          'anonymous': false,
          'created_at': '2026-12-13T09:30:00Z',
        }),
        const AccountProfile(nickname: 'Noa', anonymous: false),
      );
      expect(
        AccountProfile.tryFrom(<String, Object?>{
          'nickname': null,
          'anonymous': true,
        }),
        AccountProfile.fresh,
      );
    });

    test('answers null for another shape', () {
      expect(AccountProfile.tryFrom(null), isNull);
      expect(AccountProfile.tryFrom(<Object?>[]), isNull);
      expect(
        AccountProfile.tryFrom(<String, Object?>{'nickname': 'Noa'}),
        isNull,
      );
      expect(
        AccountProfile.tryFrom(<String, Object?>{
          'nickname': 7,
          'anonymous': true,
        }),
        isNull,
      );
    });

    test('equality and hash follow the values', () {
      const a = AccountProfile(nickname: 'Noa', anonymous: false);
      const b = AccountProfile(nickname: 'Noa', anonymous: false);

      expect(a, b);
      expect(a.hashCode, b.hashCode);
      expect(a, isNot(AccountProfile.fresh));
    });
  });

  test('AuthUser compares by uid', () {
    expect(const AuthUser('u1'), const AuthUser('u1'));
    expect(const AuthUser('u1').hashCode, const AuthUser('u1').hashCode);
    expect(const AuthUser('u1'), isNot(const AuthUser('u2')));
  });
}
