// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/models/moderation.dart';
import 'package:ketoclub/models/suggestion.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/screens/my_suggestions_screen.dart';
import 'package:ketoclub/services/community/suggestion_client.dart';
import 'package:ketoclub/theme/app_theme.dart';

import '../fakes/fake_suggestion_client.dart';

final AppLocalizations _en = lookupAppLocalizations(const Locale('en'));

Future<void> _pump(WidgetTester tester, FakeSuggestionClient client) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.light(),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(body: MySuggestionsScreen(client: client)),
    ),
  );
  await tester.pump();
  await tester.pump();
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
      ..mineFailure = SuggestionFailureReason.signedOut;
    await _pump(tester, client);

    expect(find.text(_en.suggestFailureSignedOut), findsOneWidget);

    client.mineFailure = null;
    await tester.tap(find.text(_en.actionRetry));
    await tester.pump();
    await tester.pump();

    expect(find.text(_en.mySuggestionsEmpty), findsOneWidget);
  });
}
