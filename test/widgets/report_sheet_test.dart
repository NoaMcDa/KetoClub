import 'dart:async';

// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/l10n/generated/app_localizations_en.dart';
import 'package:ketoclub/l10n/generated/app_localizations_he.dart';
import 'package:ketoclub/models/moderation.dart';
import 'package:ketoclub/services/community/moderation_client.dart';
import 'package:ketoclub/services/community/report_client.dart';
import 'package:ketoclub/theme/app_theme.dart';
import 'package:ketoclub/widgets/moderation_copy.dart';
import 'package:ketoclub/widgets/report_sheet.dart';

/// Pumps a button that opens the report sheet over [send] and shows what
/// [showReportSheet] answered.
Future<void> _pump(
  WidgetTester tester,
  Future<ReportResult> Function(ReportReason reason) send,
) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.light(),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(body: _Opener(send: send)),
    ),
  );
}

class _Opener extends StatefulWidget {
  const new({required this.send});

  final Future<ReportResult> Function(ReportReason reason) send;

  @override
  State<_Opener> createState() => _OpenerState();
}

class _OpenerState extends State<_Opener> {
  bool? _sent;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      TextButton(
        onPressed: () async {
          final sent = await showReportSheet(context, send: widget.send);
          setState(() => _sent = sent);
        },
        child: const Text('open'),
      ),
      Text('sent: $_sent'),
    ],
  );
}

void main() {
  final en = AppLocalizationsEn();

  testWidgets('sends the chosen reason once and closes', (tester) async {
    final sent = <ReportReason>[];
    await _pump(tester, (reason) async {
      sent.add(reason);
      return const ReportSent();
    });
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    // Nothing can be sent before a reason is chosen.
    final send = find.byKey(reportSendKey);
    expect(tester.widget<FilledButton>(send).onPressed, isNull);

    await tester.tap(find.text(en.reportReasonClosed));
    await tester.pump();
    await tester.tap(send);
    await tester.pumpAndSettle();

    expect(sent, <ReportReason>[ReportReason.closed]);
    expect(find.byType(ReportSheet), findsNothing);
    expect(find.text('sent: true'), findsOneWidget);
  });

  testWidgets('a failure stays on the sheet in its own words', (tester) async {
    await _pump(
      tester,
      (_) async => const ReportFailed(ReportFailureReason.rateLimited),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(en.reportReasonSpam));
    await tester.pump();
    await tester.tap(find.byKey(reportSendKey));
    await tester.pumpAndSettle();

    expect(find.byType(ReportSheet), findsOneWidget);
    expect(find.text(en.reportFailureRateLimited), findsOneWidget);
  });

  testWidgets('closing the sheet sends nothing and answers false', (
    tester,
  ) async {
    var calls = 0;
    await _pump(tester, (_) async {
      calls++;
      return const ReportSent();
    });
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();

    expect(calls, 0);
    expect(find.text('sent: false'), findsOneWidget);
  });

  testWidgets('the Send button is off while the report is on its way', (
    tester,
  ) async {
    final answer = Completer<ReportResult>();
    await _pump(tester, (_) => answer.future);
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(en.reportReasonOther));
    await tester.pump();
    await tester.tap(find.byKey(reportSendKey));
    await tester.pump();

    expect(
      tester.widget<FilledButton>(find.byKey(reportSendKey)).onPressed,
      isNull,
    );
    answer.complete(const ReportSent());
    await tester.pumpAndSettle();
  });

  group('copy', () {
    for (final MapEntry(key: language, value: l10n)
        in <String, AppLocalizations>{
          'en': AppLocalizationsEn(),
          'he': AppLocalizationsHe(),
        }.entries) {
      test('every report failure has its own copy in $language', () {
        final messages = [
          for (final reason in ReportFailureReason.values)
            reportFailureCopy(l10n, reason),
        ];
        expect(messages, everyElement(isNotEmpty));
        expect(messages.toSet(), hasLength(messages.length));
      });

      test('every moderation failure has its own copy in $language', () {
        final messages = [
          for (final reason in ModerationFailureReason.values)
            moderationFailureCopy(l10n, reason),
        ];
        expect(messages, everyElement(isNotEmpty));
        expect(messages.toSet(), hasLength(messages.length));
      });

      test('every report reason has its own label in $language', () {
        final labels = [
          for (final reason in ReportReason.values)
            reportReasonLabel(l10n, reason),
        ];
        expect(labels.toSet(), hasLength(labels.length));
      });
    }

    test('a reason the backend names is labelled, an unknown one kept', () {
      expect(reportReasonWireLabel(en, 'spam'), en.reportReasonSpam);
      expect(reportReasonWireLabel(en, 'future'), 'future');
    });

    test('a kind is labelled, an unknown one named', () {
      expect(
        moderationKindLabel(en, restaurantReportKind),
        en.moderationKindRestaurantReport,
      );
      expect(moderationKindLabel(en, 'waiterLine'), en.suggestKindWaiterLine);
      expect(moderationKindLabel(en, 'somethingNew'), contains('somethingNew'));
    });
  });
}
