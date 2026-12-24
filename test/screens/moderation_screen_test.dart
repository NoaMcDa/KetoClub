// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/l10n/generated/app_localizations_en.dart';
import 'package:ketoclub/models/moderation.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/screens/moderation_screen.dart';
import 'package:ketoclub/services/community/moderation_client.dart';
import 'package:ketoclub/state/moderation_controller.dart';
import 'package:ketoclub/theme/app_theme.dart';
import 'package:provider/provider.dart';

import '../fakes/fake_moderation_client.dart';

final AppLocalizationsEn _en = AppLocalizationsEn();

Future<ModerationController> _pump(
  WidgetTester tester,
  FakeModerationClient client,
) async {
  final controller = ModerationController(client: client);
  addTearDown(controller.dispose);
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.light(),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: ChangeNotifierProvider<ModerationController>.value(
        value: controller,
        child: const ModerationScreen(),
      ),
    ),
  );
  return controller;
}

Future<void> _unlock(WidgetTester tester, String token) async {
  await tester.enterText(find.byKey(moderationTokenKey), token);
  await tester.tap(find.byKey(moderationUnlockKey));
  await tester.pumpAndSettle();
}

void main() {
  late FakeModerationClient client;

  setUp(() {
    client = FakeModerationClient()
      ..items = <ModerationItem>[
        fakeModerationItem(id: 'r1', overdue: true, reports: 2),
        fakeModerationItem(
          id: 'c1',
          kind: 'waiterLine',
          author: 'Noa',
          fromAccount: true,
          reports: 0,
        ),
      ];
  });

  testWidgets('shows nothing but the token form until a token is accepted', (
    tester,
  ) async {
    await _pump(tester, client);

    expect(find.byKey(moderationTokenKey), findsOneWidget);
    expect(find.text('Hamosad'), findsNothing);
    expect(client.tokens, isEmpty);
    final field = tester.widget<TextField>(find.byKey(moderationTokenKey));
    expect(field.obscureText, isTrue);
    expect(field.enableSuggestions, isFalse);
  });

  testWidgets('a refused token says so and opens nothing', (tester) async {
    await _pump(tester, client);

    await _unlock(tester, 'wrong');

    expect(find.text(_en.moderationFailureTokenRejected), findsOneWidget);
    expect(find.text('Hamosad'), findsNothing);
    expect(find.byKey(moderationTokenKey), findsOneWidget);
    // The field does not keep what was typed.
    expect(find.text('wrong'), findsNothing);
  });

  testWidgets('an accepted token shows the queue, oldest first, with due '
      'times and authors', (tester) async {
    await _pump(tester, client);

    await _unlock(tester, fakeOperatorToken);

    expect(find.byKey(moderationTokenKey), findsNothing);
    expect(find.text(_en.moderationWaiting(2)), findsOneWidget);
    expect(find.text(_en.moderationOverdueCount(1)), findsOneWidget);
    expect(find.text(_en.moderationReviewWithin(48)), findsOneWidget);
    expect(find.text(_en.moderationKindRestaurantReport), findsOneWidget);
    expect(find.text(_en.moderationOverdue), findsOneWidget);
    expect(find.text(_en.moderationReports(2)), findsOneWidget);
    expect(find.text(_en.moderationNoAccount), findsOneWidget);
    expect(find.text(_en.moderationAuthor('Noa')), findsOneWidget);
    expect(find.text(_en.moderationActionTakeDown), findsOneWidget);
    expect(find.text(_en.moderationActionDismiss), findsOneWidget);
    expect(find.text(_en.moderationActionApprove), findsOneWidget);
    expect(find.text(_en.moderationActionRemove), findsOneWidget);
  });

  testWidgets('taking a restaurant down asks first, warns, and sends the '
      'note', (tester) async {
    await _pump(tester, client);
    await _unlock(tester, fakeOperatorToken);

    await tester.tap(
      find.byKey(const ValueKey<String>('moderation-approve-r1')),
    );
    await tester.pumpAndSettle();
    expect(find.text(_en.moderationTakeDownWarning), findsOneWidget);
    await tester.enterText(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      ),
      'a test pin',
    );
    await tester.tap(find.byKey(moderationConfirmKey));
    await tester.pumpAndSettle();

    expect(client.reviews.single, (
      id: 'r1',
      action: ReviewAction.approve,
      note: 'a test pin',
    ));
    expect(find.text('Hamosad'), findsOneWidget, reason: 'c1 has a name too');
    expect(find.text(_en.moderationWaiting(1)), findsOneWidget);
    expect(find.text(_en.moderationDone), findsOneWidget);
  });

  testWidgets('a dish report shows the dish, what the app showed and what '
      'was said, and confirming it changes nothing (issue #543)', (
    tester,
  ) async {
    client.items = <ModerationItem>[
      fakeModerationItem(
        id: 'd1',
        kind: dishReportKind,
        reports: 3,
        reason: 'unsuitable',
        content: const <String, Object?>{
          'name': 'Hamosad',
          'dish_name': 'Salad',
          'description': 'Leaves and walnuts',
          'shown': <String, Object?>{'orderAsIs': 2, 'unread': 1},
          'contains': <String, Object?>{'dairy': 2, 'mystery': 1},
        },
      ),
    ];
    await _pump(tester, client);
    await _unlock(tester, fakeOperatorToken);

    expect(find.text(_en.moderationKindDishReport), findsOneWidget);
    expect(find.text(_en.moderationForDish('Salad')), findsOneWidget);
    expect(find.text('Leaves and walnuts'), findsOneWidget);
    expect(find.text('${_en.dishReportUnsuitable} (3)'), findsOneWidget);
    expect(
      find.text(
        _en.moderationDishShown(
          '${_en.dietVerdictSuitable} (2) · ${_en.unclassifiedBadge} (1)',
        ),
      ),
      findsOneWidget,
    );
    expect(
      find.text(
        _en.moderationDishContains('${_en.dishContentDairy} (2) · mystery (1)'),
      ),
      findsOneWidget,
    );
    expect(find.text(_en.moderationActionRemove), findsNothing);
    expect(find.text(_en.moderationActionDismiss), findsOneWidget);

    await tester.tap(find.text(_en.moderationActionUphold));
    await tester.pumpAndSettle();
    expect(find.text(_en.moderationUpholdNote), findsOneWidget);
  });

  testWidgets('a suggestion shows what it says, and approving a '
      'correction warns that it changes the map (issue #662)', (tester) async {
    client.items = <ModerationItem>[
      ModerationItem(
        id: 's1',
        kind: 'waiterLine',
        status: ContributionStatus.pending,
        restaurant: const VenueRef(source: MenuSource.scan, platformId: 'p1'),
        content: const <String, Object?>{
          'dish_id': 'd1',
          'dish_name': 'Entrecote',
          'text': 'Salad instead of fries',
        },
        author: null,
        fromAccount: true,
        reports: 0,
        reportReasons: const <String, int>{},
        queuedAt: DateTime.utc(2026, 12, 14, 9),
        dueAt: DateTime.utc(2026, 12, 16, 9),
        overdue: false,
      ),
      fakeModerationItem(
        id: 's2',
        kind: 'placeCorrection',
        fromAccount: true,
        reports: 0,
      ),
    ];
    await _pump(tester, client);
    await _unlock(tester, fakeOperatorToken);

    expect(find.text(_en.suggestKindWaiterLine), findsOneWidget);
    expect(find.text(_en.moderationForDish('Entrecote')), findsOneWidget);
    expect(find.text('Salad instead of fries'), findsOneWidget);
    expect(find.text(_en.suggestKindPlaceCorrection), findsOneWidget);

    await tester.ensureVisible(
      find.byKey(const ValueKey<String>('moderation-approve-s2')),
    );
    await tester.tap(
      find.byKey(const ValueKey<String>('moderation-approve-s2')),
    );
    await tester.pumpAndSettle();

    expect(find.text(_en.moderationCorrectionWarning), findsOneWidget);
  });

  testWidgets('cancelling the dialog sends nothing', (tester) async {
    await _pump(tester, client);
    await _unlock(tester, fakeOperatorToken);

    await tester.tap(
      find.byKey(const ValueKey<String>('moderation-reject-c1')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text(_en.actionCancel));
    await tester.pumpAndSettle();

    expect(client.reviews, isEmpty);
    expect(find.text(_en.moderationWaiting(2)), findsOneWidget);
  });

  testWidgets('a failed action is shown in its own words', (tester) async {
    await _pump(tester, client);
    await _unlock(tester, fakeOperatorToken);
    client.reviewFailure = ModerationFailureReason.alreadyDecided;

    await tester.tap(
      find.byKey(const ValueKey<String>('moderation-remove-c1')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(moderationConfirmKey));
    await tester.pumpAndSettle();

    expect(find.text(_en.moderationFailureAlreadyDecided), findsOneWidget);
  });

  testWidgets('an empty queue says so', (tester) async {
    client.items = <ModerationItem>[];
    await _pump(tester, client);

    await _unlock(tester, fakeOperatorToken);

    expect(find.text(_en.moderationEmpty), findsOneWidget);
  });

  testWidgets('a queue that cannot be read offers a retry', (tester) async {
    client.queueFailure = ModerationFailureReason.backendUnreachable;
    await _pump(tester, client);
    await _unlock(tester, fakeOperatorToken);

    expect(find.text(_en.moderationFailureBackendUnreachable), findsOneWidget);
    client.queueFailure = null;
    await tester.tap(find.text(_en.actionRetry));
    await tester.pumpAndSettle();

    expect(find.text(_en.moderationWaiting(2)), findsOneWidget);
  });

  testWidgets('the log shows every action, and Lock forgets the token', (
    tester,
  ) async {
    client.entries = <ModerationLogEntry>[
      ModerationLogEntry(
        contributionId: 'r1',
        kind: restaurantReportKind,
        action: 'approved',
        fromStatus: 'pending',
        toStatus: 'approved',
        at: DateTime.utc(2026, 12, 15, 10),
        note: 'a test pin',
      ),
    ];
    final controller = await _pump(tester, client);
    await _unlock(tester, fakeOperatorToken);

    await tester.tap(find.byTooltip(_en.moderationShowLog));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('approved · ${_en.moderationKindRestaurantReport}'),
      findsOneWidget,
    );
    expect(find.textContaining('a test pin'), findsOneWidget);

    await tester.tap(find.byTooltip(_en.moderationLock));
    await tester.pumpAndSettle();
    expect(find.byKey(moderationTokenKey), findsOneWidget);
    expect(controller.queue, isNull);
  });

  testWidgets('an empty log, and one that cannot be read, say so', (
    tester,
  ) async {
    await _pump(tester, client);
    await _unlock(tester, fakeOperatorToken);
    await tester.tap(find.byTooltip(_en.moderationShowLog));
    await tester.pumpAndSettle();
    expect(find.text(_en.moderationLogEmpty), findsOneWidget);

    client.logFailure = ModerationFailureReason.timeout;
    await tester.tap(find.byTooltip(_en.moderationRefresh));
    await tester.pumpAndSettle();
    expect(
      find.text(_en.moderationLogFailed(_en.moderationFailureTimeout)),
      findsOneWidget,
    );

    await tester.tap(find.byTooltip(_en.moderationShowQueue));
    await tester.pumpAndSettle();
    expect(find.text(_en.moderationWaiting(2)), findsOneWidget);
  });

  testWidgets('a menu replacement shows its restaurant and dish count, and '
      'the owner marks and unmarks its sender trusted (D62)', (tester) async {
    client.items = <ModerationItem>[
      fakeModerationItem(
        id: 'm1',
        kind: menuReplacementKind,
        author: 'Noa',
        fromAccount: true,
        reports: 0,
        content: const <String, Object?>{
          'venue_name': 'Hamosad',
          'dish_count': 12,
        },
      ),
    ];
    await _pump(tester, client);
    await _unlock(tester, fakeOperatorToken);

    expect(find.text(_en.moderationKindMenuReplacement), findsOneWidget);
    expect(find.text('Hamosad'), findsOneWidget);
    expect(find.text(_en.moderationDishCount(12)), findsOneWidget);
    expect(find.text(_en.moderationTrusted), findsNothing);

    final trust = find.byKey(const ValueKey<String>('moderation-trust-m1'));
    await tester.ensureVisible(trust);
    await tester.tap(trust);
    await tester.pumpAndSettle();

    expect(client.trustChanges.single, (target: 'm1', trusted: true));
    expect(find.text(_en.moderationTrusted), findsOneWidget);

    final section = find.byKey(const ValueKey<String>('moderation-trusted'));
    await tester.ensureVisible(section);
    await tester.tap(find.text(_en.moderationTrustedTitle));
    await tester.pumpAndSettle();
    final row = find.byKey(
      const ValueKey<String>('moderation-trusted-handle-m1'),
    );
    expect(row, findsOneWidget);

    await tester.ensureVisible(row);
    await tester.tap(
      find.descendant(of: row, matching: find.text(_en.moderationUntrust)),
    );
    await tester.pumpAndSettle();

    expect(client.trusted, isEmpty);
    expect(find.text(_en.moderationTrustedEmpty), findsOneWidget);
  });

  testWidgets('makes a code for a pass and shows it once (D105)', (
    tester,
  ) async {
    await _pump(tester, client);
    await _unlock(tester, fakeOperatorToken);
    await tester.scrollUntilVisible(
      find.byKey(moderationPassCodesKey),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text(_en.moderationPassTitle));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text(_en.moderationPassYear));
    await tester.tap(find.text(_en.moderationPassYear));
    await tester.pumpAndSettle();

    expect(client.passCodes, [PassKind.year]);
    expect(find.text('ABCD-EFGH-JKM2'), findsOneWidget);
    expect(find.text(_en.moderationPassOnce), findsOneWidget);

    client.passCodeFailure = ModerationFailureReason.passesOff;
    await tester.ensureVisible(find.text(_en.moderationPassDays30));
    await tester.tap(find.text(_en.moderationPassDays30));
    await tester.pumpAndSettle();

    expect(find.text('ABCD-EFGH-JKM2'), findsNothing);
    expect(find.text(_en.moderationFailurePassesOff), findsOneWidget);
  });

  testWidgets('a report has no sender to trust (D62)', (tester) async {
    await _pump(tester, client);
    await _unlock(tester, fakeOperatorToken);

    expect(
      find.byKey(const ValueKey<String>('moderation-trust-r1')),
      findsNothing,
    );
  });

  testWidgets('a reported contribution still shown says so and is kept '
      'with no warning (D63)', (tester) async {
    client.items = <ModerationItem>[
      fakeModerationItem(
        id: 'c1',
        kind: 'placeCorrection',
        status: ContributionStatus.approved,
        flagged: true,
        content: const <String, Object?>{'name': 'Hamosad'},
      ),
    ];
    await _pump(tester, client);
    await _unlock(tester, fakeOperatorToken);

    expect(find.text(_en.moderationStillShown), findsOneWidget);
    expect(find.text(_en.moderationActionKeep), findsOneWidget);
    expect(find.text(_en.moderationActionApprove), findsNothing);

    await tester.tap(
      find.byKey(const ValueKey<String>('moderation-approve-c1')),
    );
    await tester.pumpAndSettle();
    expect(find.text(_en.moderationCorrectionWarning), findsNothing);
    await tester.tap(find.byKey(moderationConfirmKey));
    await tester.pumpAndSettle();

    expect(client.reviews.single.action, ReviewAction.approve);
  });
}
