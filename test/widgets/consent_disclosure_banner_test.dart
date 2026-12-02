import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/l10n/generated/app_localizations_en.dart';
import 'package:ketoclub/l10n/generated/app_localizations_he.dart';
import 'package:ketoclub/models/analysis.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/services/storage/settings_store.dart';
import 'package:ketoclub/widgets/consent_disclosure_banner.dart';

import '../fakes/fake_settings_store.dart';

/// The English strings this test reads expected copy from, computed the
/// same way the widget under test does.
final AppLocalizations _en = AppLocalizationsEn();

/// The Hebrew strings, for the per-build cases in both languages.
final AppLocalizations _he = AppLocalizationsHe();

/// Pumps the [ConsentDisclosureBanner] over [store] (defaulting to a
/// fresh, virgin fake) inside a localised [MaterialApp], and returns
/// the store so the test can inspect what was persisted.
Future<FakeSettingsStore> _pump(
  WidgetTester tester, {
  FakeSettingsStore? store,
  bool backendConfigured = false,
  Locale locale = const Locale('en'),
}) async {
  final backing = store ?? FakeSettingsStore();
  await tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: locale,
      home: Scaffold(
        body: ConsentDisclosureBanner(
          settingsStore: backing,
          backendConfigured: backendConfigured,
        ),
      ),
    ),
  );
  return backing;
}

void main() {
  group('ConsentDisclosureBanner (D16, issue #167)', () {
    testWidgets('shows title, body, OK and Turn off on a fresh install', (
      tester,
    ) async {
      // Act
      await _pump(tester);
      await tester.pumpAndSettle();

      // Assert: a build with no backend, so the on-device text (D32).
      expect(find.text(_en.settingsConsentTitle), findsOneWidget);
      expect(find.text(_en.consentDisclosureBodyOnDevice), findsOneWidget);
      expect(find.text(_en.consentDisclosureOk), findsOneWidget);
      expect(find.text(_en.consentDisclosureTurnOff), findsOneWidget);
    });

    // Each build, in each language, shows its one body and not the other
    // (issue #530, D32): with a backend dish text goes to KetoClub's
    // server; without one nothing leaves the device.
    for (final locale in const <Locale>[Locale('en'), Locale('he')]) {
      final l10n = locale.languageCode == 'he' ? _he : _en;
      final bodies = <String, String>{
        'a build with a backend': l10n.consentDisclosureBody,
        'a build with no backend': l10n.consentDisclosureBodyOnDevice,
      };
      for (final variant in bodies.keys) {
        testWidgets('$variant shows its own body in ${locale.languageCode}', (
          tester,
        ) async {
          // Act
          await _pump(
            tester,
            backendConfigured: variant == 'a build with a backend',
            locale: locale,
          );
          await tester.pumpAndSettle();

          // Assert
          for (final MapEntry(:key, :value) in bodies.entries) {
            expect(
              find.text(value),
              key == variant ? findsOneWidget : findsNothing,
            );
          }
        });
      }
    }

    test('says the same as Settings on each build, but for how to turn it '
        'off (issue #530)', () {
      // Arrange: the sentence each surface ends on differs (a button here,
      // a checkbox in Settings); everything before it is one text.
      String head(String body) => body.substring(0, body.lastIndexOf('. ') + 1);
      final pairs = <(String, String)>[
        for (final l10n in <AppLocalizations>[_en, _he]) ...[
          (l10n.consentDisclosureBody, l10n.settingsConsentBody),
          (
            l10n.consentDisclosureBodyOnDevice,
            l10n.settingsConsentBodyOnDevice,
          ),
        ],
      ];

      // Assert
      for (final (banner, settings) in pairs) {
        expect(head(banner), isNotEmpty);
        expect(head(banner), head(settings));
      }
    });

    test('names no model provider in either language (D32)', () {
      for (final l10n in <AppLocalizations>[_en, _he]) {
        for (final body in <String>[
          l10n.consentDisclosureBody,
          l10n.consentDisclosureBodyOnDevice,
          l10n.settingsConsentBody,
          l10n.settingsConsentBodyOnDevice,
        ]) {
          expect(body.toLowerCase(), isNot(contains('google')));
          expect(body.toLowerCase(), isNot(contains('gemini')));
        }
      }
    });

    testWidgets(
      'renders nothing once disclosureSeen is true — never shown twice on '
      'the same install',
      (tester) async {
        // Arrange
        final store = FakeSettingsStore(
          initial: const AppSettings(disclosureSeen: true),
        );

        // Act
        await _pump(tester, store: store);
        await tester.pumpAndSettle();

        // Assert
        expect(find.text(_en.settingsConsentTitle), findsNothing);
        expect(find.text(_en.consentDisclosureOk), findsNothing);
        expect(find.text(_en.consentDisclosureTurnOff), findsNothing);
      },
    );

    testWidgets(
      'tapping OK acknowledges without changing consent, and hides the '
      'banner',
      (tester) async {
        // Arrange
        final store = await _pump(tester);
        await tester.pumpAndSettle();

        // Act
        await tester.tap(find.text(_en.consentDisclosureOk));
        await tester.pumpAndSettle();

        // Assert: consent stays on (the D16 default), disclosureSeen
        // persists, banner vanishes.
        final stored = await store.read();
        expect(stored.disclosureSeen, isTrue);
        expect(stored.estimationConsentGiven, isTrue);
        expect(find.text(_en.settingsConsentTitle), findsNothing);
      },
    );

    testWidgets('tapping OK after consent was turned off elsewhere keeps it '
        'off, with the venue and filter written since (issue #287)', (
      tester,
    ) async {
      // Arrange: the banner shows on Explore; the user opens a venue, turns
      // AI off in Settings, and comes back.
      final store = await _pump(tester);
      await tester.pumpAndSettle();
      const venue = VenueRef(source: MenuSource.wolt, platformId: 'v1');
      await store.write(
        (await store.read()).copyWith(
          lastVenue: venue,
          lastFilter: MenuFilter.greenOnly,
          estimationConsentGiven: false,
        ),
      );

      // Act
      await tester.tap(find.text(_en.consentDisclosureOk));
      await tester.pumpAndSettle();

      // Assert: only disclosureSeen changed.
      final stored = await store.read();
      expect(stored.estimationConsentGiven, isFalse);
      expect(stored.lastVenue, venue);
      expect(stored.lastFilter, MenuFilter.greenOnly);
      expect(stored.disclosureSeen, isTrue);
      expect(find.text(_en.settingsConsentTitle), findsNothing);
    });

    testWidgets('tapping Turn off sets consent to false, marks the disclosure '
        'seen, and hides the banner', (tester) async {
      // Arrange
      final store = await _pump(tester);
      await tester.pumpAndSettle();

      // Act
      await tester.tap(find.text(_en.consentDisclosureTurnOff));
      await tester.pumpAndSettle();

      // Assert
      final stored = await store.read();
      expect(stored.disclosureSeen, isTrue);
      expect(stored.estimationConsentGiven, isFalse);
      expect(find.text(_en.settingsConsentTitle), findsNothing);
    });
  });
}
