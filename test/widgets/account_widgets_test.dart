import 'dart:async';

// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/l10n/generated/app_localizations_en.dart';
import 'package:ketoclub/l10n/generated/app_localizations_he.dart';
import 'package:ketoclub/models/account.dart';
import 'package:ketoclub/services/account/auth_service.dart';
import 'package:ketoclub/state/account_controller.dart';
import 'package:ketoclub/theme/app_theme.dart';
import 'package:ketoclub/widgets/account_failure_copy.dart';
import 'package:ketoclub/widgets/account_panel.dart';
import 'package:ketoclub/widgets/legal_links.dart';
import 'package:ketoclub/widgets/pass_code_sheet.dart';
import 'package:ketoclub/widgets/sign_in_sheet.dart';
import 'package:provider/provider.dart';

import '../fakes/fake_account_client.dart';
import '../fakes/fake_account_hint_store.dart';
import '../fakes/fake_auth_service.dart';

typedef _Rig = ({
  AccountController controller,
  FakeAuthService auth,
  FakeAccountClient client,
});

_Rig _rig({
  bool configured = true,
  List<SignInProvider> providers = const [
    SignInProvider.google,
    SignInProvider.apple,
  ],
}) {
  final auth = FakeAuthService(isConfigured: configured, providers: providers);
  final client = FakeAccountClient();
  return (
    controller: AccountController(
      auth: auth,
      client: client,
      hints: FakeAccountHintStore(),
    ),
    auth: auth,
    client: client,
  );
}

/// Pumps [child] in a localised, themed app over [controller].
Future<void> _pump(
  WidgetTester tester,
  AccountController controller,
  Widget child, {
  Locale locale = const Locale('en'),
}) async {
  await tester.pumpWidget(
    ChangeNotifierProvider<AccountController>.value(
      value: controller,
      child: MaterialApp(
        theme: AppTheme.light(),
        locale: locale,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(body: SingleChildScrollView(child: child)),
      ),
    ),
  );
  await tester.pump();
}

/// A button that asks [requireAccount] and shows what it answered.
class _Contribute extends StatefulWidget {
  const new();

  @override
  State<_Contribute> createState() => _ContributeState();
}

class _ContributeState extends State<_Contribute> {
  bool? _answer;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      TextButton(
        onPressed: () async {
          final answer = await requireAccount(context);
          if (mounted) setState(() => _answer = answer);
        },
        child: const Text('Add a tip'),
      ),
      Text('answer: $_answer'),
    ],
  );
}

void main() {
  group('account failure copy', () {
    for (final l10n in <AppLocalizations>[
      AppLocalizationsEn(),
      AppLocalizationsHe(),
    ]) {
      test('no two reasons share a line (${l10n.localeName})', () {
        final auth = {
          for (final reason in AuthFailureReason.values)
            authFailureCopy(l10n, reason, severalProviders: false),
          authFailureCopy(
            l10n,
            AuthFailureReason.rejected,
            severalProviders: true,
          ),
        };
        final account = {
          for (final reason in AccountFailureReason.values)
            accountFailureCopy(l10n, reason),
        };

        expect(auth, hasLength(AuthFailureReason.values.length + 1));
        expect(account, hasLength(AccountFailureReason.values.length));
        expect(auth.intersection(account), isEmpty);
      });
    }
  });

  group('requireAccount', () {
    testWidgets('answers true at once when someone is signed in', (
      tester,
    ) async {
      final rig = _rig();
      await rig.controller.signIn(SignInProvider.google);
      await _pump(tester, rig.controller, const _Contribute());

      await tester.tap(find.text('Add a tip'));
      await tester.pumpAndSettle();

      expect(find.byType(SignInSheet), findsNothing);
      expect(find.text('answer: true'), findsOneWidget);
    });

    testWidgets('opens the sheet, and answers true once signed in there', (
      tester,
    ) async {
      final rig = _rig();
      await _pump(tester, rig.controller, const _Contribute());

      await tester.tap(find.text('Add a tip'));
      await tester.pumpAndSettle();
      expect(find.text('Sign in to contribute'), findsOneWidget);
      expect(
        find.text(
          'Your contributions show a nickname you choose, or no name at '
          'all. Never your real name or email.',
        ),
        findsOneWidget,
      );
      await tester.tap(find.byKey(signInAppleKey));
      await tester.pumpAndSettle();

      expect(rig.auth.signInCalls, [SignInProvider.apple]);
      expect(find.byType(SignInSheet), findsNothing);
      expect(find.text('answer: true'), findsOneWidget);
    });

    testWidgets('answers false when the sheet is closed with Not now', (
      tester,
    ) async {
      final rig = _rig();
      await _pump(tester, rig.controller, const _Contribute());

      await tester.tap(find.text('Add a tip'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Not now'));
      await tester.pumpAndSettle();

      expect(find.text('answer: false'), findsOneWidget);
      expect(rig.auth.signInCalls, isEmpty);
    });
  });

  group('SignInSheet', () {
    for (final (locale, email, age) in const [
      (Locale('en'), "Google's sign-in service keeps your email", '14'),
      (Locale('he'), 'Google שומר את כתובת האימייל', '14'),
    ]) {
      testWidgets('says who keeps the email and the age, and links to both '
          'texts, above the button (D102, $locale)', (tester) async {
        await _pump(
          tester,
          _rig().controller,
          const SignInSheet(),
          locale: locale,
        );
        final line = find.textContaining(email);
        expect(line, findsOneWidget);
        expect(tester.widget<Text>(line).data, contains(age));
        expect(find.byKey(legalPrivacyLinkKey), findsOneWidget);
        expect(find.byKey(legalTermsLinkKey), findsOneWidget);
        expect(
          tester.getTopLeft(find.byKey(legalTermsLinkKey)).dy,
          lessThan(tester.getTopLeft(find.byKey(signInGoogleKey)).dy),
        );
      });
    }

    for (final (locale, google, notNow) in const [
      (Locale('en'), 'Continue with Google', 'Not now'),
      (Locale('he'), 'המשך עם Google', 'לא עכשיו'),
    ]) {
      testWidgets('by default offers one button, Google, and leaves no gap '
          'for a second (D70, $locale)', (tester) async {
        final rig = _rig(
          providers: providersFor(
            runsInBrowser: true,
            platform: TargetPlatform.iOS,
          ),
        );
        await _pump(
          tester,
          rig.controller,
          const SignInSheet(),
          locale: locale,
        );

        expect(find.widgetWithText(FilledButton, google), findsOneWidget);
        expect(find.byType(FilledButton), findsOneWidget);
        expect(find.byKey(signInAppleKey), findsNothing);
        expect(find.textContaining('Apple'), findsNothing);
        final gap =
            tester.getTopLeft(find.widgetWithText(TextButton, notNow)).dy -
            tester.getBottomLeft(find.byKey(signInGoogleKey)).dy;
        expect(gap, lessThanOrEqualTo(20));
        // Opening the sheet gets the sign-in ready (a browser's pop-up).
        expect(rig.auth.prepareCalls, 1);
      });

      testWidgets('with Apple sign-in on offers both, Google first '
          '($locale)', (tester) async {
        final rig = _rig(
          providers: providersFor(
            runsInBrowser: true,
            platform: TargetPlatform.iOS,
            appleSignIn: true,
          ),
        );
        await _pump(
          tester,
          rig.controller,
          const SignInSheet(),
          locale: locale,
        );

        expect(find.byType(FilledButton), findsNWidgets(2));
        expect(
          tester.getTopLeft(find.byKey(signInGoogleKey)).dy,
          lessThan(tester.getTopLeft(find.byKey(signInAppleKey)).dy),
        );
      });
    }

    testWidgets('a refused sign-in names another provider only when there '
        'is one', (tester) async {
      for (final providers in const [
        [SignInProvider.google],
        [SignInProvider.google, SignInProvider.apple],
      ]) {
        final rig = _rig(providers: providers);
        rig.auth.nextSignIn = const SignInFailed(AuthFailureReason.rejected);
        await _pump(tester, rig.controller, const SignInSheet());
        await tester.tap(find.byKey(signInGoogleKey));
        await tester.pump();
        await tester.pump();

        expect(find.textContaining('was refused'), findsOneWidget);
        expect(
          find.textContaining('other provider'),
          providers.length > 1 ? findsOneWidget : findsNothing,
        );
      }
    });

    testWidgets('says sign-in is not available in a build without it', (
      tester,
    ) async {
      final rig = _rig(configured: false);
      await _pump(tester, rig.controller, const SignInSheet());

      expect(find.text('Signing in is not available yet.'), findsOneWidget);
      expect(find.byKey(signInGoogleKey), findsNothing);
    });

    testWidgets('shows a wait while the window is open, then the reason it '
        'failed', (tester) async {
      final rig = _rig();
      rig.auth
        ..holdSignIn = Completer<void>()
        ..nextSignIn = const SignInFailed(AuthFailureReason.network);
      await _pump(tester, rig.controller, const SignInSheet());

      await tester.tap(find.byKey(signInGoogleKey));
      await tester.pump();
      expect(find.text('Signing in…'), findsOneWidget);
      expect(find.byKey(signInGoogleKey), findsNothing);
      rig.auth.holdSignIn!.complete();
      await tester.pump();
      await tester.pump();

      expect(
        find.text(
          'No connection to the sign-in service. Check your internet and '
          'try again.',
        ),
        findsOneWidget,
      );
      expect(find.byKey(signInGoogleKey), findsOneWidget);
    });

    testWidgets('reads in Hebrew', (tester) async {
      final rig = _rig();
      await _pump(
        tester,
        rig.controller,
        const SignInSheet(),
        locale: const Locale('he'),
      );

      expect(find.text('התחברות כדי לתרום'), findsOneWidget);
      expect(find.text('המשך עם Google'), findsOneWidget);
    });
  });

  group('AccountPanel', () {
    for (final (locale, googleOnly, both) in const [
      (
        Locale('en'),
        'With Google, to contribute to the map',
        'With Google or Apple, to contribute to the map',
      ),
      (
        Locale('he'),
        'עם Google, כדי לתרום למפה',
        'עם Google או Apple, כדי לתרום למפה',
      ),
    ]) {
      testWidgets('the row names only the providers offered (D70, '
          '$locale)', (tester) async {
        final google = _rig(providers: const [SignInProvider.google]);
        await _pump(
          tester,
          google.controller,
          const AccountPanel(),
          locale: locale,
        );
        await tester.pump();
        expect(find.text(googleOnly), findsOneWidget);

        final apple = _rig();
        await _pump(
          tester,
          apple.controller,
          const AccountPanel(key: ValueKey('both')),
          locale: locale,
        );
        await tester.pump();
        expect(find.text(both), findsOneWidget);
      });
    }

    testWidgets('signed out, offers Sign in, which opens the sheet', (
      tester,
    ) async {
      final rig = _rig();
      await _pump(tester, rig.controller, const AccountPanel());
      await tester.pump();

      expect(find.byKey(accountSignInRowKey), findsOneWidget);
      await tester.tap(find.byKey(accountSignInRowKey));
      await tester.pumpAndSettle();
      expect(find.byType(SignInSheet), findsOneWidget);
      await tester.tap(find.byKey(signInGoogleKey));
      await tester.pumpAndSettle();

      expect(find.byType(SignInSheet), findsNothing);
      expect(find.text('Stay anonymous'), findsOneWidget);
      expect(find.text('Your contributions show no name'), findsOneWidget);
    });

    testWidgets('without sign-in the row is off and says why', (tester) async {
      final rig = _rig(configured: false);
      await _pump(tester, rig.controller, const AccountPanel());
      await tester.pump();

      final row = tester.widget<ListTile>(find.byKey(accountSignInRowKey));
      expect(row.enabled, isFalse);
      expect(find.text('Signing in is not available yet.'), findsOneWidget);
    });

    testWidgets('saves a nickname shown by name', (tester) async {
      final rig = _rig();
      await rig.controller.signIn(SignInProvider.google);
      await _pump(tester, rig.controller, const AccountPanel());

      await tester.tap(find.byKey(accountAnonymousSwitchKey));
      await tester.pump();
      await tester.enterText(find.byKey(accountNicknameFieldKey), 'KetoNoa');
      await tester.tap(find.byKey(accountSaveKey));
      await tester.pumpAndSettle();

      expect(rig.client.saves, [('KetoNoa', false)]);
      expect(find.text('Saved.'), findsOneWidget);
      expect(find.text('Your contributions show as KetoNoa'), findsOneWidget);
    });

    testWidgets('shows why a nickname is refused, without sending it', (
      tester,
    ) async {
      final rig = _rig();
      await rig.controller.signIn(SignInProvider.google);
      await _pump(tester, rig.controller, const AccountPanel());

      await tester.tap(find.byKey(accountAnonymousSwitchKey));
      await tester.enterText(find.byKey(accountNicknameFieldKey), 'no!');
      await tester.tap(find.byKey(accountSaveKey));
      await tester.pumpAndSettle();

      expect(rig.client.saves, isEmpty);
      expect(
        find.text(
          'Use letters, digits, spaces, _ - or ., starting with a letter or '
          'a digit.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('a profile that could not be read offers a retry', (
      tester,
    ) async {
      final rig = _rig();
      rig.client.readFailure = AccountFailureReason.backendUnreachable;
      await rig.controller.signIn(SignInProvider.google);
      await _pump(tester, rig.controller, const AccountPanel());

      expect(
        find.text("Komeet's server could not be reached. Try again later."),
        findsOneWidget,
      );
      rig.client.readFailure = null;
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(find.text('Your contributions show no name'), findsOneWidget);
    });

    testWidgets('signs out', (tester) async {
      final rig = _rig();
      await rig.controller.signIn(SignInProvider.google);
      await _pump(tester, rig.controller, const AccountPanel());

      await tester.tap(find.byKey(accountSignOutKey));
      await tester.pumpAndSettle();

      expect(rig.auth.signOutCalls, 1);
      expect(find.byKey(accountSignInRowKey), findsOneWidget);
    });

    testWidgets('deletes the account only after the confirmation', (
      tester,
    ) async {
      final rig = _rig();
      await rig.controller.signIn(SignInProvider.google);
      await _pump(tester, rig.controller, const AccountPanel());

      await tester.tap(find.byKey(accountDeleteKey));
      await tester.pumpAndSettle();
      expect(find.text('Delete your account?'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(rig.client.deletions, 0);

      await tester.tap(find.byKey(accountDeleteKey));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(accountDeleteConfirmKey));
      await tester.pumpAndSettle();

      expect(rig.client.deletions, 1);
      expect(find.text('Your account is deleted.'), findsOneWidget);
      expect(find.byKey(accountSignInRowKey), findsOneWidget);
    });

    testWidgets('says nothing of new menus while they are not counted', (
      tester,
    ) async {
      final rig = _rig();
      await rig.controller.signIn(SignInProvider.google);
      await _pump(tester, rig.controller, const AccountPanel());

      expect(find.byType(MenusLeftTile), findsNothing);
      expect(find.byKey(passCodeRowKey), findsNothing);
    });

    testWidgets('shows the free menus left, and a code opens a pass whose '
        'loss the deletion names (D103)', (tester) async {
      final l10n = AppLocalizationsEn();
      final rig = _rig();
      rig.client.stored = const AccountProfile(
        nickname: null,
        anonymous: true,
        menus: MenusLeft(limit: 2, left: 1),
      );
      await rig.controller.signIn(SignInProvider.google);
      await _pump(tester, rig.controller, const AccountPanel());
      await tester.pumpAndSettle();
      expect(find.text(l10n.menusLeftFree(1)), findsOneWidget);
      expect(find.text(l10n.menusLeftFreeNote), findsOneWidget);

      await tester.tap(find.byKey(accountDeleteKey));
      await tester.pumpAndSettle();
      expect(find.textContaining(l10n.accountDeletePassLost), findsNothing);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(passCodeRowKey));
      await tester.pumpAndSettle();
      rig.client.passFailure = AccountFailureReason.passCodeUsed;
      await tester.enterText(find.byKey(passCodeFieldKey), 'ABCD-EFGH-JKMN');
      await tester.tap(find.byKey(passCodeOpenKey));
      await tester.pumpAndSettle();
      expect(find.text(l10n.accountFailurePassCodeUsed), findsOneWidget);

      rig.client.passFailure = null;
      await tester.tap(find.byKey(passCodeOpenKey));
      await tester.pumpAndSettle();
      expect(find.byType(PassCodeSheet), findsNothing);
      expect(find.text(l10n.menusLeftPass(30)), findsOneWidget);
      expect(
        find.text(l10n.menusLeftPassUntil('Jan 22, 2027')),
        findsOneWidget,
      );

      await tester.tap(find.byKey(accountDeleteKey));
      await tester.pumpAndSettle();
      expect(find.textContaining(l10n.accountDeletePassLost), findsOneWidget);
    });

    testWidgets('says when a pass gives more, and Cancel sends no code', (
      tester,
    ) async {
      final l10n = AppLocalizationsHe();
      final rig = _rig();
      rig.client.stored = AccountProfile(
        nickname: null,
        anonymous: true,
        menus: MenusLeft(
          limit: 30,
          left: 0,
          passUntil: DateTime(2027, 12, 24),
          againOn: DateTime(2027, 1, 23),
        ),
      );
      await rig.controller.signIn(SignInProvider.google);
      await _pump(
        tester,
        rig.controller,
        const AccountPanel(),
        locale: const Locale('he'),
      );
      await tester.pumpAndSettle();
      expect(find.text(l10n.menusLeftPass(0)), findsOneWidget);
      expect(find.textContaining('23'), findsWidgets);

      await tester.tap(find.byKey(passCodeRowKey));
      await tester.pumpAndSettle();
      await tester.tap(find.text(l10n.actionCancel));
      await tester.pumpAndSettle();
      expect(rig.client.codes, isEmpty);
    });

    testWidgets('a failed deletion says why and stays signed in', (
      tester,
    ) async {
      final rig = _rig();
      await rig.controller.signIn(SignInProvider.google);
      rig.client.deleteFailure = AccountFailureReason.identityUnavailable;
      await _pump(tester, rig.controller, const AccountPanel());

      await tester.tap(find.byKey(accountDeleteKey));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(accountDeleteConfirmKey));
      await tester.pumpAndSettle();

      expect(
        find.text(
          "The sign-in service is not answering Komeet's server right "
          'now. Try again later.',
        ),
        findsOneWidget,
      );
      expect(find.byKey(accountSignOutKey), findsOneWidget);
    });
  });
}
