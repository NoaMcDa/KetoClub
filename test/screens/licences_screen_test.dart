import 'dart:async';

import 'package:flutter/foundation.dart';
// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/l10n/generated/app_localizations_en.dart';
import 'package:ketoclub/l10n/generated/app_localizations_he.dart';
import 'package:ketoclub/screens/licences_screen.dart';
import 'package:ketoclub/theme/app_theme.dart';
import 'package:ketoclub/theme/app_tokens.dart';
import 'package:ketoclub/widgets/content_width.dart';

/// The English strings a test can read expected copy from.
final AppLocalizations _en = AppLocalizationsEn();

/// The Hebrew strings.
final AppLocalizations _he = AppLocalizationsHe();

/// Three invented licences: two for `zeta`, one shared by `alpha` and
/// `Beta`, so the page must group, count and sort them.
Stream<LicenseEntry> _licences() =>
    Stream<LicenseEntry>.fromIterable(const <LicenseEntry>[
      LicenseEntryWithLineBreaks(['zeta'], 'Zeta licence one.'),
      LicenseEntryWithLineBreaks(['alpha', 'Beta'], 'Shared licence text.'),
      LicenseEntryWithLineBreaks(['zeta'], 'Zeta licence two.'),
    ]);

Future<void> _pump(
  WidgetTester tester, {
  Locale locale = const Locale('en'),
  ThemeData? theme,
}) {
  return tester.pumpWidget(
    MaterialApp(
      theme: theme ?? AppTheme.light(),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: locale,
      home: const LicencesScreen(licences: _licences),
    ),
  );
}

void main() {
  group('collectPackageLicences', () {
    test('groups the licences by package, sorted with case ignored', () async {
      // Act
      final packages = await collectPackageLicences(_licences());

      // Assert
      expect(
        [for (final p in packages) (p.package, p.entries.length)],
        [('alpha', 1), ('Beta', 1), ('zeta', 2)],
      );
    });

    test('an empty registry lists nothing', () async {
      // Act
      final packages = await collectPackageLicences(
        const Stream<LicenseEntry>.empty(),
      );

      // Assert
      expect(packages, isEmpty);
    });
  });

  group('LicencesScreen (issue #611)', () {
    testWidgets('is titled as the Settings entry is, with British spelling, '
        'and lists every package with its count', (tester) async {
      // Act
      await _pump(tester);
      await tester.pumpAndSettle();

      // Assert
      expect(
        find.descendant(
          of: find.byType(AppBar),
          matching: find.text(_en.settingsAboutLicences),
        ),
        findsOneWidget,
      );
      expect(find.textContaining('License'), findsNothing);
      expect(find.text('alpha'), findsOneWidget);
      expect(find.text('Beta'), findsOneWidget);
      expect(find.text('zeta'), findsOneWidget);
      expect(find.text(_en.licencesPackageCount(2)), findsOneWidget);
      expect(find.text(_en.licencesPackageCount(1)), findsNWidgets(2));
      expect(_en.licencesPackageCount(2), '2 licences');
      expect(
        tester.getTopLeft(find.text('alpha')).dy,
        lessThan(tester.getTopLeft(find.text('zeta')).dy),
      );
    });

    testWidgets('reads in Hebrew, the package names at the start of the row', (
      tester,
    ) async {
      // Act
      await _pump(tester, locale: const Locale('he'));
      await tester.pumpAndSettle();

      // Assert
      expect(find.text(_he.settingsAboutLicences), findsOneWidget);
      expect(find.text(_he.licencesPackageCount(2)), findsOneWidget);
      final name = find.text('zeta');
      expect(tester.widget<Text>(name).textDirection, TextDirection.ltr);
      expect(tester.widget<Text>(name).textAlign, TextAlign.right);
    });

    for (final dark in [false, true]) {
      testWidgets('uses the app theme, not a white page, '
          '${dark ? 'dark' : 'light'}', (tester) async {
        // Act
        await _pump(tester, theme: dark ? AppTheme.dark() : AppTheme.light());
        await tester.pumpAndSettle();

        // Assert: the page is the app's own background colour.
        final scaffold = tester.widget<Scaffold>(find.byType(Scaffold));
        expect(scaffold.backgroundColor, isNull);
        expect(
          Theme.of(tester.element(find.byType(Scaffold)))
              .scaffoldBackgroundColor,
          dark ? AppTokens.darkBg : AppTokens.lightBg,
        );
        expect(find.byType(LicensePage), findsNothing);
      });
    }

    testWidgets('on a desktop the list is capped to the content column', (
      tester,
    ) async {
      // Arrange
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1440, 900);
      addTearDown(tester.view.reset);

      // Act
      await _pump(tester);
      await tester.pumpAndSettle();

      // Assert
      final tile = find.widgetWithText(ListTile, 'zeta');
      expect(tester.getSize(tile).width, lessThanOrEqualTo(contentMaxWidth));
      expect(find.byType(ContentWidth), findsOneWidget);
    });

    testWidgets('a package opens its licences on a page of its own', (
      tester,
    ) async {
      // Arrange
      await _pump(tester);
      await tester.pumpAndSettle();

      // Act
      await tester.tap(find.text('zeta'));
      await tester.pumpAndSettle();

      // Assert: both of its licences, in order, under its name.
      expect(find.byType(PackageLicencesScreen), findsOneWidget);
      expect(
        find.descendant(of: find.byType(AppBar), matching: find.text('zeta')),
        findsOneWidget,
      );
      expect(find.text('Zeta licence one.'), findsOneWidget);
      expect(find.text('Zeta licence two.'), findsOneWidget);
      expect(find.text('Shared licence text.'), findsNothing);
      expect(
        tester.getTopLeft(find.text('Zeta licence one.')).dy,
        lessThan(tester.getTopLeft(find.text('Zeta licence two.')).dy),
      );
    });

    testWidgets('a licence reads left to right on a Hebrew page', (
      tester,
    ) async {
      // Arrange
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('he'),
          home: const PackageLicencesScreen(
            package: 'zeta',
            entries: <LicenseEntry>[
              LicenseEntryWithLineBreaks(['zeta'], 'Zeta licence one.'),
            ],
          ),
        ),
      );

      // Act
      await tester.pumpAndSettle();

      // Assert
      final paragraph = find.text('Zeta licence one.');
      expect(paragraph, findsOneWidget);
      expect(Directionality.of(tester.element(paragraph)), TextDirection.ltr);
    });

    testWidgets("a package's name keeps its leading underscore first on a "
        'Hebrew page', (tester) async {
      // Act
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('he'),
          home: const PackageLicencesScreen(
            package: '_zeta',
            entries: <LicenseEntry>[],
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Assert
      expect(
        tester.widget<Text>(find.text('_zeta')).textDirection,
        TextDirection.ltr,
      );
    });

    testWidgets('builds nothing of its own before the first frame', (
      tester,
    ) async {
      // Arrange: a registry that never answers.
      final never = StreamController<LicenseEntry>();
      addTearDown(never.close);

      // Act
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: LicencesScreen(licences: () => never.stream),
        ),
      );
      await tester.pump();

      // Assert: the title, and an empty list until the licences arrive.
      expect(find.text(_en.settingsAboutLicences), findsOneWidget);
      expect(find.byType(ListTile), findsNothing);
    });
  });
}
