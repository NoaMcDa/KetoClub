import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/models/account.dart';
import 'package:ketoclub/services/account/auth_service.dart';
import 'package:ketoclub/state/account_controller.dart';

import '../fakes/fake_account_client.dart';
import '../fakes/fake_account_hint_store.dart';
import '../fakes/fake_auth_service.dart';

typedef _Rig = ({
  AccountController controller,
  FakeAuthService auth,
  FakeAccountClient client,
  FakeAccountHintStore hints,
});

_Rig _rig({
  bool authConfigured = true,
  bool clientConfigured = true,
  bool remembered = false,
}) {
  final auth = FakeAuthService(isConfigured: authConfigured);
  final client = FakeAccountClient(isConfigured: clientConfigured);
  final hints = FakeAccountHintStore(signedIn: remembered);
  return (
    controller: AccountController(auth: auth, client: client, hints: hints),
    auth: auth,
    client: client,
    hints: hints,
  );
}

void main() {
  group('AccountController.restore', () {
    test('a device that never signed in starts nothing', () async {
      final rig = _rig();

      await rig.controller.restore();

      expect(rig.controller.phase, AccountPhase.signedOut);
      expect(rig.auth.restoreCalls, 0);
      expect(rig.client.reads, 0);
    });

    test('a remembered session is restored and its profile read', () async {
      final rig = _rig(remembered: true);
      rig.auth.restorable = const AuthUser('u1');

      await rig.controller.restore();

      expect(rig.controller.phase, AccountPhase.signedIn);
      expect(rig.controller.user, const AuthUser('u1'));
      expect(rig.controller.profile, AccountProfile.fresh);
      expect(rig.auth.restoreCalls, 1);
    });

    test('a remembered session Firebase no longer has is forgotten', () async {
      final rig = _rig(remembered: true);

      await rig.controller.restore();

      expect(rig.controller.phase, AccountPhase.signedOut);
      expect(rig.hints.signedIn, isFalse);
    });

    test('runs once however often it is asked', () async {
      final rig = _rig(remembered: true);
      rig.auth.restorable = const AuthUser('u1');

      await Future.wait([rig.controller.restore(), rig.controller.restore()]);
      await rig.controller.restore();

      expect(rig.auth.restoreCalls, 1);
    });

    test('a build without sign-in or a backend is signed out', () async {
      for (final rig in [
        _rig(authConfigured: false, remembered: true),
        _rig(clientConfigured: false, remembered: true),
      ]) {
        await rig.controller.restore();

        expect(rig.controller.isAvailable, isFalse);
        expect(rig.controller.providers, isEmpty);
        expect(rig.controller.phase, AccountPhase.signedOut);
        expect(rig.auth.restoreCalls, 0);
      }
    });
  });

  group('AccountController.prepareSignIn', () {
    test('prepares the sign-in only when it is available', () async {
      final available = _rig();
      final unavailable = _rig(authConfigured: false);

      await available.controller.prepareSignIn();
      await unavailable.controller.prepareSignIn();

      expect(available.auth.prepareCalls, 1);
      expect(unavailable.auth.prepareCalls, 0);
    });
  });

  group('AccountController.signIn', () {
    test('signs in, remembers it and reads the profile', () async {
      final rig = _rig();
      final phases = <AccountPhase>[];
      rig.controller.addListener(() => phases.add(rig.controller.phase));

      final signedIn = await rig.controller.signIn(SignInProvider.apple);

      expect(signedIn, isTrue);
      expect(rig.auth.signInCalls, [SignInProvider.apple]);
      expect(rig.hints.signedIn, isTrue);
      expect(rig.controller.profile, AccountProfile.fresh);
      expect(phases, contains(AccountPhase.signingIn));
      expect(rig.controller.phase, AccountPhase.signedIn);
      // A later restore has nothing to do.
      await rig.controller.restore();
      expect(rig.auth.restoreCalls, 0);
    });

    test('a failed sign-in keeps the reason and stays signed out', () async {
      final rig = _rig();
      rig.auth.nextSignIn = const SignInFailed(AuthFailureReason.cancelled);

      final signedIn = await rig.controller.signIn(SignInProvider.google);

      expect(signedIn, isFalse);
      expect(rig.controller.signInFailure, AuthFailureReason.cancelled);
      expect(rig.controller.phase, AccountPhase.signedOut);
      expect(rig.hints.signedIn, isFalse);
    });

    test('signing in while signed in answers true at once', () async {
      final rig = _rig();
      await rig.controller.signIn(SignInProvider.google);

      expect(await rig.controller.signIn(SignInProvider.google), isTrue);
      expect(rig.auth.signInCalls, hasLength(1));
    });

    test('a profile the backend refuses the token for signs out', () async {
      final rig = _rig();
      rig.client.readFailure = AccountFailureReason.signedOut;

      final signedIn = await rig.controller.signIn(SignInProvider.google);

      expect(signedIn, isFalse);
      expect(rig.controller.phase, AccountPhase.signedOut);
      expect(rig.hints.signedIn, isFalse);
      expect(rig.auth.signOutCalls, 1);
    });

    test('a profile read that fails otherwise keeps the reason', () async {
      final rig = _rig();
      rig.client.readFailure = AccountFailureReason.backendUnreachable;

      await rig.controller.signIn(SignInProvider.google);

      expect(rig.controller.isSignedIn, isTrue);
      expect(
        rig.controller.profileFailure,
        AccountFailureReason.backendUnreachable,
      );
      rig.client.readFailure = null;
      await rig.controller.loadProfile();
      expect(rig.controller.profileFailure, isNull);
      expect(rig.controller.profile, AccountProfile.fresh);
    });
  });

  group('AccountController.saveProfile', () {
    test('saves a trimmed nickname shown by name', () async {
      final rig = _rig();
      await rig.controller.signIn(SignInProvider.google);

      final failure = await rig.controller.saveProfile(
        nickname: '  Noa  ',
        anonymous: false,
      );

      expect(failure, isNull);
      expect(rig.client.saves, [('Noa', false)]);
      expect(
        rig.controller.profile,
        const AccountProfile(nickname: 'Noa', anonymous: false),
      );
    });

    test('a blank nickname is sent as none when anonymous', () async {
      final rig = _rig();
      await rig.controller.signIn(SignInProvider.google);

      await rig.controller.saveProfile(nickname: ' ', anonymous: true);

      expect(rig.client.saves, [(null, true)]);
    });

    test('refuses on the device what the backend would refuse', () async {
      final rig = _rig();
      await rig.controller.signIn(SignInProvider.google);

      expect(
        await rig.controller.saveProfile(nickname: '', anonymous: false),
        AccountFailureReason.nicknameRequired,
      );
      expect(
        await rig.controller.saveProfile(nickname: 'ab', anonymous: false),
        AccountFailureReason.nicknameTooShort,
      );
      expect(rig.client.saves, isEmpty);
    });

    test('answers the backend refusal', () async {
      final rig = _rig();
      await rig.controller.signIn(SignInProvider.google);
      rig.client.saveFailure = AccountFailureReason.rateLimited;

      expect(
        await rig.controller.saveProfile(nickname: 'Noa', anonymous: false),
        AccountFailureReason.rateLimited,
      );
      expect(rig.controller.isSignedIn, isTrue);
    });

    test('a refused token signs out', () async {
      final rig = _rig();
      await rig.controller.signIn(SignInProvider.google);
      rig.client.saveFailure = AccountFailureReason.signedOut;

      await rig.controller.saveProfile(nickname: 'Noa', anonymous: false);

      expect(rig.controller.phase, AccountPhase.signedOut);
      // A revoked token (D52): Firebase's session on the device goes too.
      expect(rig.auth.signOutCalls, 1);
    });

    test('signed out there is nothing to save', () async {
      final rig = _rig();

      expect(
        await rig.controller.saveProfile(nickname: 'Noa', anonymous: false),
        AccountFailureReason.signedOut,
      );
    });
  });

  group('AccountController.openPass (D105)', () {
    test('sends the trimmed code and keeps the profile it answers', () async {
      final rig = _rig();
      await rig.controller.signIn(SignInProvider.google);

      final failure = await rig.controller.openPass(' ABCD-EFGH-JKMN ');

      expect(failure, isNull);
      expect(rig.client.codes, ['ABCD-EFGH-JKMN']);
      expect(rig.controller.profile?.menus, rig.client.opened);
      expect(rig.controller.isBusy, isFalse);
    });

    test('a code that opens nothing says why and changes nothing', () async {
      final rig = _rig();
      await rig.controller.signIn(SignInProvider.google);
      rig.client.passFailure = AccountFailureReason.passCodeUsed;

      final failure = await rig.controller.openPass('ABCD-EFGH-JKMN');

      expect(failure, AccountFailureReason.passCodeUsed);
      expect(rig.controller.profile?.menus, isNull);
      expect(rig.controller.isSignedIn, isTrue);
      expect(rig.controller.isBusy, isFalse);
    });

    test('a blank code, or nobody signed in, sends nothing', () async {
      final rig = _rig();
      expect(
        await rig.controller.openPass('ABCD'),
        AccountFailureReason.signedOut,
      );
      await rig.controller.signIn(SignInProvider.google);
      expect(
        await rig.controller.openPass('  '),
        AccountFailureReason.passCodeUnknown,
      );
      expect(rig.client.codes, isEmpty);
    });

    test('a refused token signs out', () async {
      final rig = _rig();
      await rig.controller.signIn(SignInProvider.google);
      rig.client.passFailure = AccountFailureReason.signedOut;

      await rig.controller.openPass('ABCD-EFGH-JKMN');

      expect(rig.controller.isSignedIn, isFalse);
    });
  });

  group('AccountController.signOut and deleteAccount', () {
    test('signing out forgets the user and the hint', () async {
      final rig = _rig();
      await rig.controller.signIn(SignInProvider.google);

      await rig.controller.signOut();

      expect(rig.auth.signOutCalls, 1);
      expect(rig.controller.phase, AccountPhase.signedOut);
      expect(rig.controller.user, isNull);
      expect(rig.controller.profile, isNull);
      expect(rig.hints.signedIn, isFalse);
    });

    test('deleting the account deletes, then signs out', () async {
      final rig = _rig();
      await rig.controller.signIn(SignInProvider.google);

      final failure = await rig.controller.deleteAccount();

      expect(failure, isNull);
      expect(rig.client.deletions, 1);
      expect(rig.auth.signOutCalls, 1);
      expect(rig.controller.phase, AccountPhase.signedOut);
    });

    test('a failed deletion stays signed in to try again', () async {
      final rig = _rig();
      await rig.controller.signIn(SignInProvider.google);
      rig.client.deleteFailure = AccountFailureReason.identityUnavailable;

      final failure = await rig.controller.deleteAccount();

      expect(failure, AccountFailureReason.identityUnavailable);
      expect(rig.controller.isSignedIn, isTrue);
      expect(rig.auth.signOutCalls, 0);
    });

    test('a deletion refused for the token signs out', () async {
      final rig = _rig();
      await rig.controller.signIn(SignInProvider.google);
      rig.client.deleteFailure = AccountFailureReason.signedOut;

      await rig.controller.deleteAccount();

      expect(rig.controller.phase, AccountPhase.signedOut);
      expect(rig.auth.signOutCalls, 1);
    });

    test('signed out there is nothing to delete', () async {
      final rig = _rig();

      expect(
        await rig.controller.deleteAccount(),
        AccountFailureReason.signedOut,
      );
      expect(rig.client.deletions, 0);
    });

    test('a disposed controller ignores late answers', () async {
      final rig = _rig();
      final signingIn = rig.controller.signIn(SignInProvider.google);
      rig.controller.dispose();

      await signingIn;
    });
  });
}
