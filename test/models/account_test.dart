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

  group('MenusLeft (D105)', () {
    test('is read with the profile, its days as days', () {
      final profile = AccountProfile.tryFrom(<String, Object?>{
        'nickname': null,
        'anonymous': true,
        'menus': <String, Object?>{
          'limit': 30,
          'left': 0,
          'pass_until': '2027-12-24',
          'again_on': '2027-01-23',
        },
      });

      final menus = MenusLeft(
        limit: 30,
        left: 0,
        passUntil: DateTime(2027, 12, 24),
        againOn: DateTime(2027, 1, 23),
      );
      expect(profile?.menus, menus);
      expect(profile?.menus.hashCode, menus.hashCode);
      expect(profile, isNot(AccountProfile.fresh));
    });

    test('a backend that counts nothing, or another shape, is null', () {
      expect(AccountProfile.fresh.menus, isNull);
      expect(MenusLeft.tryFrom(null), isNull);
      expect(MenusLeft.tryFrom(<String, Object?>{'limit': 2}), isNull);
      expect(
        MenusLeft.tryFrom(<String, Object?>{
          'limit': 2,
          'left': 1,
          'pass_until': 'soon',
        }),
        const MenusLeft(limit: 2, left: 1),
      );
    });
  });

  test('AuthUser compares by uid', () {
    expect(const AuthUser('u1'), const AuthUser('u1'));
    expect(const AuthUser('u1').hashCode, const AuthUser('u1').hashCode);
    expect(const AuthUser('u1'), isNot(const AuthUser('u2')));
  });
}
