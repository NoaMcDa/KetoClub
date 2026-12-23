import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/models/account.dart';
import 'package:ketoclub/services/account/auth_service.dart';

void main() {
  group('providersFor', () {
    test('offers Google only, on every platform, by default (D70)', () {
      for (final platform in TargetPlatform.values) {
        for (final runsInBrowser in <bool>[true, false]) {
          expect(
            providersFor(runsInBrowser: runsInBrowser, platform: platform),
            <SignInProvider>[SignInProvider.google],
            reason: '$platform, browser: $runsInBrowser',
          );
        }
      }
    });

    test('with Apple sign-in on, offers Google everywhere and Apple on iOS, '
        'macOS and the web', () {
      for (final platform in TargetPlatform.values) {
        final providers = providersFor(
          runsInBrowser: false,
          platform: platform,
          appleSignIn: true,
        );
        final apple =
            platform == TargetPlatform.iOS || platform == TargetPlatform.macOS;
        expect(providers.first, SignInProvider.google, reason: '$platform');
        expect(
          providers.contains(SignInProvider.apple),
          apple,
          reason: '$platform',
        );
      }
      expect(
        providersFor(
          runsInBrowser: true,
          platform: TargetPlatform.android,
          appleSignIn: true,
        ),
        <SignInProvider>[SignInProvider.google, SignInProvider.apple],
      );
    });
  });

  group('UnavailableAuthService', () {
    test('offers nothing and answers notConfigured', () async {
      const service = UnavailableAuthService();

      expect(service.isConfigured, isFalse);
      expect(service.providers, isEmpty);
      expect(await service.restore(), isNull);
      await service.prepare();
      final signIn = await service.signIn(SignInProvider.google);
      expect((signIn as SignInFailed).reason, AuthFailureReason.notConfigured);
      final token = await service.idToken();
      expect((token as NoIdToken).reason, AuthFailureReason.notConfigured);
      await service.signOut();
    });
  });

  test('an IdToken never prints its value', () {
    expect(const IdToken('secret-token').toString(), isNot(contains('secret')));
  });
}
