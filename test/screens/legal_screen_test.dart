import 'dart:io';

// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/l10n/generated/app_localizations_en.dart';
import 'package:ketoclub/l10n/generated/app_localizations_he.dart';
import 'package:ketoclub/screens/legal_screen.dart';
import 'package:ketoclub/widgets/legal_links.dart';

/// An invented name: the real one is never in the repository.
const String _operator = 'Example Person';

/// The files from disk, as they ship; fails while [broken].
class _Files extends CachingAssetBundle {
  /// Whether every file fails to arrive.
  bool broken = false;

  @override
  Future<ByteData> load(String key) => throw UnimplementedError(key);

  @override
  Future<String> loadString(String key, {bool cache = true}) async {
    if (broken) throw FlutterError('Unable to load asset: $key');
    return File(key).readAsStringSync();
  }
}

/// Pumps [page] and returns the names of the routes opened from it.
Future<List<String?>> _pump(
  WidgetTester tester,
  LegalPage page, {
  Locale locale = const Locale('en'),
  String operatorName = _operator,
  _Files? files,
}) async {
  final pushed = <String?>[];
  await tester.pumpWidget(
    DefaultAssetBundle(
      bundle: files ?? _Files(),
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: locale,
        home: LegalScreen(page: page, operatorName: operatorName),
        onGenerateRoute: (settings) {
          pushed.add(settings.name);
          return MaterialPageRoute<void>(builder: (_) => const Scaffold());
        },
      ),
    ),
  );
  await tester.pumpAndSettle();
  return pushed;
}

void main() {
  group('LegalScreen (D102)', () {
    for (final page in LegalPage.values) {
      for (final (locale, l10n) in <(Locale, AppLocalizations)>[
        (const Locale('en'), AppLocalizationsEn()),
        (const Locale('he'), AppLocalizationsHe()),
      ]) {
        testWidgets('${page.name} in ${locale.languageCode}: the text, with '
            'the name from the build', (tester) async {
          // Act
          await _pump(tester, page, locale: locale);

          // Assert: its own title, the text's first heading, and the name.
          expect(
            find.descendant(
              of: find.byType(AppBar),
              matching: find.text(page.title(l10n)),
            ),
            findsOneWidget,
          );
          final file = File(page.asset(locale.languageCode));
          final heading = file.readAsLinesSync().first.substring(2);
          expect(find.text(heading), findsOneWidget);
          expect(find.textContaining(_operator), findsWidgets);
          expect(find.textContaining('{operator}'), findsNothing);
          expect(find.textContaining(l10n.legalOperatorMissing), findsNothing);
        });
      }
    }

    testWidgets('a build without the name shows a marker, not a gap', (
      tester,
    ) async {
      await _pump(tester, LegalPage.privacy, operatorName: '');
      expect(find.textContaining('[full name]'), findsWidgets);
    });

    testWidgets('a link inside the text opens the contact form, and one in '
        'the terms the privacy policy', (tester) async {
      // Arrange
      final pushed = await _pump(tester, LegalPage.terms);
      final en = AppLocalizationsEn();
      final line = find.textContaining(_operator).first;

      // Act
      await tester.tapOnText(
        find.textRange.ofSubstring(en.legalPrivacyLink, descendentOf: line),
      );
      await tester.pumpAndSettle();
      Navigator.of(tester.element(find.byType(Scaffold))).pop();
      await tester.pumpAndSettle();
      await tester.tapOnText(
        find.textRange.ofSubstring(en.legalContactLink, descendentOf: line),
      );
      await tester.pumpAndSettle();

      // Assert
      expect(pushed, [privacyRoutePath, contactRoutePath]);
    });

    testWidgets('the foot links to the other pages, not to itself', (
      tester,
    ) async {
      // Arrange
      final pushed = await _pump(tester, LegalPage.privacy);
      expect(find.byKey(legalPrivacyLinkKey), findsNothing);
      expect(find.byKey(legalContactLinkKey), findsOneWidget);

      // Act
      await tester.ensureVisible(find.byKey(legalTermsLinkKey));
      await tester.tap(find.byKey(legalTermsLinkKey));
      await tester.pumpAndSettle();

      // Assert
      expect(pushed, [termsRoutePath]);
    });

    testWidgets('a text that did not arrive says so, and Retry loads it', (
      tester,
    ) async {
      // Arrange
      final en = AppLocalizationsEn();
      final files = _Files()..broken = true;
      await _pump(tester, LegalPage.terms, files: files);
      expect(find.text(en.legalLoadFailed), findsOneWidget);

      // Act
      files.broken = false;
      await tester.tap(find.text(en.actionRetry));
      await tester.pumpAndSettle();

      // Assert
      expect(find.text(en.legalLoadFailed), findsNothing);
      expect(find.text('Komeet terms of use'), findsOneWidget);
    });

    testWidgets('a heading of the text is one to a screen reader', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await _pump(tester, LegalPage.privacy);
      expect(
        tester.getSemantics(find.text('In short')),
        isSemantics(label: 'In short', isHeader: true),
      );
      handle.dispose();
    });
  });
}
