// Flow test (FLOW_TEST_CONVENTIONS.md, architecture.md §18.4, D102): a person
// with no account reads the privacy policy, follows it to the contact form,
// and sends a request. The first try does not get through, and what was
// typed is still there for the second. The app's own client runs over a
// scripted database.

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:integration_test/integration_test.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/l10n/generated/app_localizations_en.dart';
import 'package:ketoclub/models/contact_message.dart';
import 'package:ketoclub/screens/contact_screen.dart';
import 'package:ketoclub/screens/legal_screen.dart';
import 'package:ketoclub/screens/settings_screen.dart';
import 'package:ketoclub/services/contact/contact_client.dart';
import 'package:ketoclub/widgets/legal_links.dart';

import 'flow_support.dart';

final AppLocalizations _en = AppLocalizationsEn();

/// Brings [finder] into view, then taps it.
Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tapAndSettle(tester, finder);
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  group('Contact form flow (D102)', () {
    testWidgets('from the privacy policy to a message that arrives', (
      tester,
    ) async {
      // Setup: a database that is full for the first try.
      final bodies = <String>[];
      final fakes = FakeAppDependencies()
        ..contactClient = DatabaseContactClient(
          client: MockClient((request) async {
            bodies.add(utf8.decode(request.bodyBytes));
            return bodies.length == 1
                ? http.Response('{}', 429)
                : http.Response('{"commitTime":"2026-01-01T00:00:00Z"}', 200);
          }),
          inbox: Uri.parse(
            'https://form.example/v1/projects/example-web'
            '/databases/(default)/documents',
          ),
        );
      await pumpApp(tester, fakes);

      // Act: Settings → About → Privacy policy → Contact us.
      await tapAndSettle(tester, navDestination(_en.navSettings));
      await _tap(tester, find.byKey(aboutPrivacyKey));
      expect(find.byType(LegalScreen), findsOneWidget);
      expect(find.text('Komeet privacy policy'), findsOneWidget);
      await _tap(tester, find.byKey(legalContactLinkKey));

      // Act: a request about a restaurant, with an address for the reply.
      await _tap(tester, find.byKey(contactKindKey(ContactKind.restaurant)));
      await tester.ensureVisible(find.byKey(contactMessageKey));
      await tester.enterText(find.byKey(contactMessageKey), 'Example grill');
      await tester.ensureVisible(find.byKey(contactReplyKey));
      await tester.enterText(find.byKey(contactReplyKey), 'a@example.com');
      await tester.pumpAndSettle();
      await _tap(tester, find.byKey(contactSendKey));

      // Assert: it says that it was not sent, and keeps the words.
      expect(find.text(_en.contactFailureFull), findsOneWidget);
      expect(find.text('Example grill'), findsOneWidget);

      // Act: again.
      await _tap(tester, find.byKey(contactSendKey));

      // Assert: it arrived, once, with what was typed.
      expect(find.text(_en.contactSent), findsOneWidget);
      expect(bodies, hasLength(2));
      expect(bodies.last, contains('Example grill'));
      expect(bodies.last, contains('a@example.com'));
    });
  });
}
