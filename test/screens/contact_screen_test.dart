// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/l10n/generated/app_localizations_en.dart';
import 'package:ketoclub/l10n/generated/app_localizations_he.dart';
import 'package:ketoclub/models/contact_message.dart';
import 'package:ketoclub/screens/contact_screen.dart';
import 'package:ketoclub/services/contact/contact_client.dart';
import 'package:ketoclub/state/contact_controller.dart';
import 'package:ketoclub/widgets/contact_failure_copy.dart';
import 'package:provider/provider.dart';

import '../fakes/fake_contact_client.dart';

final AppLocalizations _en = AppLocalizationsEn();
final AppLocalizations _he = AppLocalizationsHe();

/// Pumps the form over [client].
Future<void> _pump(
  WidgetTester tester,
  FakeContactClient client, {
  Locale locale = const Locale('en'),
}) async {
  await tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: locale,
      home: ChangeNotifierProvider<ContactController>(
        create: (_) => ContactController(client),
        child: const ContactScreen(),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

/// Brings the widget keyed [key] into view and taps it.
Future<void> _tap(WidgetTester tester, Key key) async {
  await tester.ensureVisible(find.byKey(key));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(key));
  await tester.pumpAndSettle();
}

void main() {
  group('ContactScreen (D102)', () {
    testWidgets('sends what was chosen and typed, in the language of the '
        'app', (tester) async {
      // Arrange
      final client = FakeContactClient();
      await _pump(tester, client, locale: const Locale('he'));

      // Act
      await _tap(tester, contactKindKey(ContactKind.restaurant));
      expect(find.text(_he.contactHintRestaurant), findsOneWidget);
      await tester.enterText(find.byKey(contactMessageKey), 'שלום');
      await tester.enterText(find.byKey(contactReplyKey), 'a@example.com');
      await _tap(tester, contactSendKey);

      // Assert
      final sent = client.sent.single;
      expect(sent.kind, ContactKind.restaurant);
      expect(sent.text, 'שלום');
      expect(sent.replyTo, 'a@example.com');
      expect(sent.language, 'he');
      expect(find.text(_he.contactSent), findsOneWidget);
      expect(find.byKey(contactSendKey), findsNothing);
    });

    testWidgets('says what is kept before anything is sent, and that no '
        'address means no answer', (tester) async {
      await _pump(tester, FakeContactClient());
      expect(find.text(_en.contactKept), findsOneWidget);
      expect(find.text(_en.contactReplyHint), findsOneWidget);
      await tester.enterText(find.byKey(contactMessageKey), 'Hello');
      await _tap(tester, contactSendKey);
      expect(find.text(_en.contactSentNoReply), findsOneWidget);
    });

    testWidgets('a failure says so and keeps what was typed', (tester) async {
      // Arrange
      final client = FakeContactClient()
        ..result = const ContactFailed(ContactFailureReason.unreachable);
      await _pump(tester, client);

      // Act
      await tester.enterText(find.byKey(contactMessageKey), 'Hello');
      await _tap(tester, contactSendKey);

      // Assert
      expect(find.text(_en.contactFailureUnreachable), findsOneWidget);
      expect(find.text('Hello'), findsOneWidget);
    });

    testWidgets('an empty message is asked for, not sent', (tester) async {
      final client = FakeContactClient();
      await _pump(tester, client);
      await _tap(tester, contactSendKey);
      expect(find.text(_en.contactProblemEmpty), findsOneWidget);
      expect(client.sent, isEmpty);
    });

    testWidgets('a build with no form says so and shows none', (tester) async {
      await _pump(tester, FakeContactClient(isConfigured: false));
      expect(find.text(_en.contactUnavailable), findsOneWidget);
      expect(find.byKey(contactMessageKey), findsNothing);
      expect(find.byKey(contactSendKey), findsNothing);
    });

    test('every reason, problem and subject has words of its own', () {
      for (final l10n in [_en, _he]) {
        final all = [
          for (final r in ContactFailureReason.values)
            contactFailureCopy(l10n, r),
          for (final p in ContactProblem.values) contactProblemCopy(l10n, p),
          for (final k in ContactKind.values) ...[
            contactKindLabel(l10n, k),
            contactKindHint(l10n, k),
          ],
        ];
        expect(all.toSet(), hasLength(all.length));
      }
    });
  });
}
