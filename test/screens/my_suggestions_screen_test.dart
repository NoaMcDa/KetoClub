// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/models/account.dart';
import 'package:ketoclub/models/moderation.dart';
import 'package:ketoclub/models/suggestion.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/screens/my_suggestions_screen.dart';
import 'package:ketoclub/services/community/suggestion_client.dart';
import 'package:ketoclub/state/account_controller.dart';
import 'package:ketoclub/theme/app_theme.dart';
import 'package:ketoclub/widgets/sign_in_sheet.dart';
import 'package:provider/provider.dart';

import '../fakes/fake_account_client.dart';
import '../fakes/fake_account_hint_store.dart';
import '../fakes/fake_auth_service.dart';
import '../fakes/fake_suggestion_client.dart';

final AppLocalizations _en = lookupAppLocalizations(const Locale('en'));

Future<void> _pump(
  WidgetTester tester,
  FakeSuggestionClient client, {
  FakeAuthService? auth,
  bool signedIn = true,
}) async {
  final service = auth ?? FakeAuthService();
  if (signedIn) service.restorable = const AuthUser('uid-fake');
  final account = AccountController(
    auth: service,
    client: FakeAccountClient(),
    hints: FakeAccountHintStore(signedIn: signedIn),
  );
  addTearDown(account.dispose);
  await tester.pumpWidget(
    ChangeNotifierProvider<AccountController>.value(
      value: account,
      child: MaterialApp(
        theme: AppTheme.light(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: MySuggestionsScreen(client: client),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
}

void main() {
  testWidgets('lists each suggestion with where it stands', (tester) async {
    final client = FakeSuggestionClient()
      ..own.addAll(<MySuggestion>[
        MySuggestion(
          id: 'c2',
          kind: SuggestionKind.waiterLine,
          status: ContributionStatus.approved,
          restaurant: const VenueRef(source: MenuSource.scan, platformId: 'p1'),
          content: const <String, Object?>{
            'dish_id': 'd1',
            'dish_name': 'Entrecote',
            'text': 'Salad instead of fries',
          },
          createdAt: DateTime.utc(2026, 12, 15),
        ),
        MySuggestion(
          id: 'c1',
          kind: SuggestionKind.newRestaurant,
          status: ContributionStatus.pending,
          content: const <String, Object?>{
            'name': 'Cafe Keto',
            'city': 'Haifa',
          },
          createdAt: DateTime.utc(2026, 12, 14),
        ),
      ]);

    await _pump(tester, client);

    expect(find.text(_en.suggestKindWaiterLine), findsOneWidget);
    expect(find.text('Entrecote: Salad instead of fries'), findsOneWidget);
    expect(find.text(_en.mySuggestionStatusApproved), findsOneWidget);
    expect(find.text(_en.suggestKindNewRestaurant), findsOneWidget);
    expect(find.text('Cafe Keto, Haifa'), findsOneWidget);
    expect(find.text(_en.mySuggestionStatusPending), findsOneWidget);
    expect(find.text(_en.mySuggestionSent('Dec 15, 2026')), findsOneWidget);
  });

  testWidgets('says when there is nothing yet', (tester) async {
    await _pump(tester, FakeSuggestionClient());

    expect(find.text(_en.mySuggestionsEmpty), findsOneWidget);
  });

  testWidgets('a failure says why and Retry reads again', (tester) async {
    final client = FakeSuggestionClient()
      ..mineFailure = SuggestionFailureReason.timeout;
    await _pump(tester, client);

    expect(find.text(_en.accountFailureTimeout), findsOneWidget);

    client.mineFailure = null;
    await tester.tap(find.text(_en.actionRetry));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text(_en.mySuggestionsEmpty), findsOneWidget);
  });

  testWidgets('has a title (#934)', (tester) async {
    await _pump(tester, FakeSuggestionClient());

    expect(
      find.descendant(
        of: find.byType(AppBar),
        matching: find.text(_en.mySuggestionsTitle),
      ),
      findsOneWidget,
    );
  });

  testWidgets('signed out, it asks to sign in, and shows the suggestions '
      'after it (#934)', (tester) async {
    await _pump(tester, FakeSuggestionClient(), signedIn: false);

    expect(find.text(_en.mySuggestionsSignIn), findsOneWidget);
    expect(find.text(_en.suggestFailureNotConfigured), findsNothing);
    expect(find.text(_en.actionRetry), findsNothing);

    await tester.tap(find.text(_en.accountSignInRow));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(signInGoogleKey));
    await tester.pumpAndSettle();

    expect(find.text(_en.mySuggestionsEmpty), findsOneWidget);
  });

  testWidgets('a build with a server and no sign-in says that sign-in is '
      'missing, not the server (#934)', (tester) async {
    await _pump(
      tester,
      FakeSuggestionClient(),
      auth: FakeAuthService(isConfigured: false),
      signedIn: false,
    );

    expect(find.text(_en.suggestFailureSignInUnavailable), findsOneWidget);
    expect(find.text(_en.suggestFailureNotConfigured), findsNothing);
    expect(find.text(_en.actionRetry), findsNothing);
  });
}
