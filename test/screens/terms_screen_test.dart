// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/l10n/generated/app_localizations_en.dart';
import 'package:ketoclub/l10n/generated/app_localizations_he.dart';
import 'package:ketoclub/screens/terms_screen.dart';

/// The English strings a test reads expected copy from.
final AppLocalizations _en = AppLocalizationsEn();

/// The Hebrew strings.
final AppLocalizations _he = AppLocalizationsHe();

/// Pumps the terms page for one build in [locale].
Future<void> _pump(
  WidgetTester tester, {
  required bool backendConfigured,
  required bool runsInBrowser,
  Locale locale = const Locale('en'),
}) async {
  await tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: locale,
      home: TermsScreen(
        backendConfigured: backendConfigured,
        runsInBrowser: runsInBrowser,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

/// The text of every [Text] in the page's body, top to bottom.
List<String?> _texts(WidgetTester tester) => tester
    .widgetList<Text>(
      find.descendant(
        of: find.byType(SingleChildScrollView),
        matching: find.byType(Text),
      ),
    )
    .map((t) => t.data)
    .toList();

void main() {
  group('TermsScreen (issue #604, D42)', () {
    for (final locale in const [Locale('en'), Locale('he')]) {
      final l10n = locale.languageCode == 'he' ? _he : _en;
      for (final backend in [true, false]) {
        for (final browser in [true, false]) {
          final build =
              '${backend ? 'with' : 'without'} a backend, '
              '${browser ? 'in a browser' : 'on a phone'}, '
              'in ${locale.languageCode}';
          testWidgets('shows exactly the paragraphs of its build: $build', (
            tester,
          ) async {
            // Act
            await _pump(
              tester,
              backendConfigured: backend,
              runsInBrowser: browser,
              locale: locale,
            );

            // Assert: the title, then the intro and each section in order.
            expect(
              find.descendant(
                of: find.byType(AppBar),
                matching: find.text(l10n.termsTitle),
              ),
              findsOneWidget,
            );
            expect(_texts(tester), [
              l10n.termsIntro,
              l10n.termsMenusHeading,
              ...termsMenuParagraphs(l10n, backendConfigured: backend),
              l10n.termsLocationHeading,
              ...termsLocationParagraphs(
                l10n,
                backendConfigured: backend,
                runsInBrowser: browser,
              ),
            ]);
          });
        }
      }
    }

    test('a build with a backend says what is sent, what is kept, the '
        'install id and how to turn analysis off', () {
      expect(termsMenuParagraphs(_en, backendConfigured: true), [
        _en.termsMenusServer,
        _en.termsMenusKept,
        _en.termsMenusInstallId,
        _en.termsMenusTurnOff(_en.settingsAiPrivacy),
      ]);
    });

    test('a build with no backend says only that menus stay on the device', () {
      expect(termsMenuParagraphs(_en, backendConfigured: false), [
        _en.termsMenusOnDevice,
      ]);
    });

    test('a phone names Wolt and the street search of its build; a browser '
        'sends no position', () {
      expect(
        termsLocationParagraphs(
          _en,
          backendConfigured: true,
          runsInBrowser: false,
        ),
        [_en.termsLocationPhone, _en.termsStreetSearchServer],
      );
      expect(
        termsLocationParagraphs(
          _en,
          backendConfigured: false,
          runsInBrowser: false,
        ),
        [_en.termsLocationPhone, _en.termsStreetSearchDirect],
      );
      for (final backend in [true, false]) {
        expect(
          termsLocationParagraphs(
            _en,
            backendConfigured: backend,
            runsInBrowser: true,
          ),
          [_en.termsLocationWeb],
        );
      }
    });

    for (final l10n in <AppLocalizations>[_en, _he]) {
      test('the ${l10n.localeName} wording holds the facts each build '
          'relies on', () {
        // The phone's nearby search asks Wolt; a browser asks no one.
        expect(l10n.termsLocationPhone, contains('Wolt'));
        expect(l10n.termsLocationWeb, isNot(contains('Wolt')));
        // The street search names where the typed text goes.
        expect(l10n.termsStreetSearchServer, contains('Photon'));
        expect(l10n.termsStreetSearchDirect, contains('Photon'));
        expect(l10n.termsStreetSearchDirect, isNot(contains('KetoClub')));
        // Turning analysis off names the Settings section it is in.
        expect(
          l10n.termsMenusTurnOff(l10n.settingsAiPrivacy),
          contains(l10n.settingsAiPrivacy),
        );
        // No outside model and no unreleased app is promised.
        for (final text in [
          l10n.termsIntro,
          l10n.termsMenusServer,
          l10n.termsMenusKept,
          l10n.termsMenusInstallId,
          l10n.termsMenusTurnOff(l10n.settingsAiPrivacy),
          l10n.termsMenusOnDevice,
          l10n.termsLocationPhone,
          l10n.termsLocationWeb,
        ]) {
          expect(text, isNot(contains('Google')));
          expect(text.toLowerCase(), isNot(contains('phone app')));
        }
      });
    }

    testWidgets('the two section headings are headings to a screen reader', (
      tester,
    ) async {
      // Arrange
      final handle = tester.ensureSemantics();
      await _pump(tester, backendConfigured: true, runsInBrowser: false);

      // Assert: a heading, wherever the page has scrolled to.
      for (final heading in [_en.termsMenusHeading, _en.termsLocationHeading]) {
        expect(
          tester.getSemantics(find.text(heading)),
          isSemantics(label: heading, isHeader: true),
        );
      }
      handle.dispose();
    });
  });
}
