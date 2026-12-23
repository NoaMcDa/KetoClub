// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/l10n/generated/app_localizations_en.dart';
import 'package:ketoclub/l10n/generated/app_localizations_he.dart';
import 'package:ketoclub/models/failures.dart';
import 'package:ketoclub/utils/venue_route.dart';
import 'package:ketoclub/widgets/fetch_failure_action.dart';

/// The English strings this test reads expected copy from, computed the
/// same way the widget under test does.
final AppLocalizations _en = AppLocalizationsEn();

/// The Hebrew strings, for the checks made in both languages.
final AppLocalizations _he = AppLocalizationsHe();

/// The reasons asking again can clear: the device, the server or the site
/// may answer the next time.
const _retryable = <MenuFetchFailureReason>[
  MenuFetchFailureReason.offline,
  MenuFetchFailureReason.backendUnreachable,
  MenuFetchFailureReason.backendUnavailable,
  MenuFetchFailureReason.backendRateLimited,
  MenuFetchFailureReason.websiteUnreachable,
  MenuFetchFailureReason.websiteRateLimited,
  MenuFetchFailureReason.websitePdfUnread,
];

/// The reasons that say Komeet's server, a website's only reader, could
/// not answer (D73).
const _serverCannotAnswer = <MenuFetchFailureReason>[
  MenuFetchFailureReason.offline,
  MenuFetchFailureReason.backendUnreachable,
  MenuFetchFailureReason.backendUnavailable,
  MenuFetchFailureReason.backendRateLimited,
];

/// The reasons whose link itself was the problem.
const _wrongLink = <MenuFetchFailureReason>[
  MenuFetchFailureReason.notFound,
  MenuFetchFailureReason.platformChanged,
  MenuFetchFailureReason.unsupportedSource,
  MenuFetchFailureReason.notARestaurant,
  MenuFetchFailureReason.placeMenuUnreadable,
];

/// The reasons no retry clears, whose menu can still be pasted or
/// photographed.
const _scanFirst = <MenuFetchFailureReason>[
  MenuFetchFailureReason.menuNotFound,
  MenuFetchFailureReason.disallowedByRobots,
  MenuFetchFailureReason.websiteRefused,
  MenuFetchFailureReason.jsOnlyPage,
  MenuFetchFailureReason.websiteTooLarge,
  MenuFetchFailureReason.websitePageNotFound,
  MenuFetchFailureReason.websiteNoServer,
  MenuFetchFailureReason.websiteNoConsent,
  MenuFetchFailureReason.platformNotRead,
  MenuFetchFailureReason.placeMenuNotFound,
  MenuFetchFailureReason.placeMenuNoServer,
];

/// Pumps [child] inside a localised [MaterialApp], in [locale].
Future<void> _pump(
  WidgetTester tester,
  Widget child, {
  Locale locale = const Locale('en'),
}) {
  return tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: locale,
      home: Scaffold(body: child),
    ),
  );
}

/// The labels of the buttons on screen, first to last.
List<String> _labels(WidgetTester tester) => [
  for (final text in tester.widgetList<Text>(
    find.descendant(
      of: find.byType(FetchFailureAction),
      matching: find.byType(Text),
    ),
  ))
    text.data!,
];

void main() {
  group('FetchFailureAction', () {
    test('the three groups and scanNotSaved cover every reason once', () {
      expect(<MenuFetchFailureReason>[
        ..._retryable,
        ..._wrongLink,
        ..._scanFirst,
        MenuFetchFailureReason.scanNotSaved,
      ], unorderedEquals(MenuFetchFailureReason.values));
    });

    for (final reason in _retryable) {
      testWidgets('$reason offers Try again first, then the Scan tab, the '
          'link and the way back (issue #623)', (tester) async {
        // Arrange
        final tapped = <String>[];

        // Act
        await _pump(
          tester,
          FetchFailureAction(
            reason: reason,
            onRetry: () => tapped.add('retry'),
            onBack: () => tapped.add('back'),
            onOpenScan: () => tapped.add('scan'),
            onCopyLink: () => tapped.add('copy'),
          ),
        );

        // Assert: one filled action, the rest outlined beside it.
        expect(_labels(tester), [
          _en.actionRetry,
          _en.actionOpenScan,
          _en.actionCopyLink,
          _en.actionBackToExplore,
        ]);
        expect(
          find.widgetWithText(FilledButton, _en.actionRetry),
          findsOneWidget,
        );
        expect(find.byType(FilledButton), findsOneWidget);
        expect(
          find.widgetWithText(OutlinedButton, _en.actionOpenScan),
          findsOneWidget,
        );
        expect(
          find.widgetWithText(OutlinedButton, _en.actionBackToExplore),
          findsOneWidget,
        );

        // Act
        for (final label in _labels(tester)) {
          await tester.tap(find.text(label));
        }
        await tester.pump();

        // Assert
        expect(tapped, ['retry', 'scan', 'copy', 'back']);
      });
    }

    for (final reason in _serverCannotAnswer) {
      testWidgets('$reason, for a website, offers "Paste or scan a menu" '
          'first and Try again beside it: only the server reads a website '
          '(D73)', (tester) async {
        // Arrange
        final tapped = <String>[];

        // Act
        await _pump(
          tester,
          FetchFailureAction(
            reason: reason,
            website: true,
            onRetry: () => tapped.add('retry'),
            onBack: () => tapped.add('back'),
            onOpenScan: () => tapped.add('scan'),
            onCopyLink: () => tapped.add('copy'),
          ),
        );

        // Assert
        expect(_labels(tester), [
          _en.actionOpenScan,
          _en.actionRetry,
          _en.actionCopyLink,
          _en.actionBackToExplore,
        ]);
        expect(
          find.widgetWithText(FilledButton, _en.actionOpenScan),
          findsOneWidget,
        );
        expect(find.byType(FilledButton), findsOneWidget);

        // Act
        for (final label in _labels(tester)) {
          await tester.tap(find.text(label));
        }
        await tester.pump();

        // Assert
        expect(tapped, ['scan', 'retry', 'copy', 'back']);
      });
    }

    testWidgets('a website opened from the Scan tab goes back there first '
        'when the server cannot answer, in Hebrew (D73)', (tester) async {
      // Act
      await _pump(
        tester,
        FetchFailureAction(
          reason: MenuFetchFailureReason.backendUnreachable,
          website: true,
          opener: VenueOpener.scan,
          onRetry: () {},
          onBack: () {},
          onOpenScan: () {},
        ),
        locale: const Locale('he'),
      );

      // Assert
      expect(_labels(tester), [_he.actionBackToScan, _he.actionRetry]);
      expect(
        find.widgetWithText(FilledButton, _he.actionBackToScan),
        findsOneWidget,
      );
    });

    for (final reason in _wrongLink) {
      testWidgets('$reason offers the way back first, never a retry, with '
          'the Scan tab and the link beside it (issue #623)', (tester) async {
        // Arrange
        final tapped = <String>[];

        // Act
        await _pump(
          tester,
          FetchFailureAction(
            reason: reason,
            onRetry: () => tapped.add('retry'),
            onBack: () => tapped.add('back'),
            onOpenScan: () => tapped.add('scan'),
            onCopyLink: () => tapped.add('copy'),
          ),
        );

        // Assert
        expect(_labels(tester), [
          _en.actionBackToExplore,
          _en.actionOpenScan,
          _en.actionCopyLink,
        ]);
        expect(
          find.widgetWithText(FilledButton, _en.actionBackToExplore),
          findsOneWidget,
        );
        expect(find.byType(FilledButton), findsOneWidget);

        // Act
        for (final label in _labels(tester)) {
          await tester.tap(find.text(label));
        }
        await tester.pump();

        // Assert
        expect(tapped, ['back', 'scan', 'copy']);
      });
    }

    for (final reason in _scanFirst) {
      testWidgets('$reason offers "Paste or scan a menu" first, then the '
          'link and the way back, never a retry (issues #575, #606, #617)', (
        tester,
      ) async {
        // Arrange
        final tapped = <String>[];

        // Act
        await _pump(
          tester,
          FetchFailureAction(
            reason: reason,
            onRetry: () => tapped.add('retry'),
            onBack: () => tapped.add('back'),
            onOpenScan: () => tapped.add('scan'),
            onCopyLink: () => tapped.add('copy'),
          ),
        );

        // Assert
        expect(_labels(tester), [
          _en.actionOpenScan,
          _en.actionCopyLink,
          _en.actionBackToExplore,
        ]);
        expect(
          find.widgetWithText(FilledButton, _en.actionOpenScan),
          findsOneWidget,
        );
        expect(find.byType(FilledButton), findsOneWidget);
        expect(
          find.widgetWithText(OutlinedButton, _en.actionBackToExplore),
          findsOneWidget,
        );

        // Act
        for (final label in _labels(tester)) {
          await tester.tap(find.text(label));
        }
        await tester.pump();

        // Assert
        expect(tapped, ['scan', 'copy', 'back']);
      });
    }

    for (final cause in MenuAnalysisFailureReason.values) {
      final passes = FetchFailureAction.pdfRetryMayHelp(cause);
      testWidgets('a PDF that could not be read for $cause offers '
          '${passes ? 'Try again' : '"Paste or scan a menu"'} first '
          '(issue #637)', (tester) async {
        // Act
        await _pump(
          tester,
          FetchFailureAction(
            reason: MenuFetchFailureReason.websitePdfUnread,
            pdfFailure: cause,
            onRetry: () {},
            onBack: () {},
            onOpenScan: () {},
          ),
        );

        // Assert
        final first = passes ? _en.actionRetry : _en.actionOpenScan;
        expect(_labels(tester).first, first);
        expect(find.widgetWithText(FilledButton, first), findsOneWidget);
        expect(find.byType(FilledButton), findsOneWidget);
        expect(
          find.text(_en.actionRetry),
          passes ? findsOneWidget : findsNothing,
        );
      });
    }

    test('a PDF with no dishes, or one no reader on this server reads, is '
        'not worth asking again; a timeout or an unknown cause is (#637)', () {
      // Assert
      expect(
        FetchFailureAction.pdfRetryMayHelp(
          MenuAnalysisFailureReason.noDishesFound,
        ),
        isFalse,
      );
      expect(
        FetchFailureAction.pdfRetryMayHelp(
          MenuAnalysisFailureReason.notConfigured,
        ),
        isFalse,
      );
      expect(
        FetchFailureAction.pdfRetryMayHelp(MenuAnalysisFailureReason.timeout),
        isTrue,
      );
      expect(FetchFailureAction.pdfRetryMayHelp(null), isTrue);
      expect(
        FetchFailureAction.pdfRetryMayHelp(
          MenuAnalysisFailureReason.otherLanguage,
        ),
        isFalse,
        reason: 'a PDF not in Hebrew reads the same on a second try (#632)',
      );
    });

    testWidgets('scanNotSaved opens the Scan tab first, with the way back '
        'beside it and no link (issues #595, #623)', (tester) async {
      // Arrange
      final tapped = <String>[];

      // Act
      await _pump(
        tester,
        FetchFailureAction(
          reason: MenuFetchFailureReason.scanNotSaved,
          onRetry: () => tapped.add('retry'),
          onBack: () => tapped.add('back'),
          onOpenScan: () => tapped.add('scan'),
          onCopyLink: () => tapped.add('copy'),
        ),
      );

      // Assert
      expect(_labels(tester), [_en.scanTitle, _en.actionBackToExplore]);
      expect(find.widgetWithText(FilledButton, _en.scanTitle), findsOneWidget);

      // Act
      await tester.tap(find.text(_en.scanTitle));
      await tester.tap(find.text(_en.actionBackToExplore));
      await tester.pump();

      // Assert
      expect(tapped, ['scan', 'back']);
    });

    testWidgets('scanNotSaved falls back to the way back with no Scan '
        'action', (tester) async {
      // Arrange
      var wentBack = false;

      // Act
      await _pump(
        tester,
        FetchFailureAction(
          reason: MenuFetchFailureReason.scanNotSaved,
          onBack: () => wentBack = true,
        ),
      );
      await tester.tap(find.text(_en.scanTitle));
      await tester.pump();

      // Assert
      expect(wentBack, isTrue);
      expect(_labels(tester), [_en.scanTitle]);
    });

    group('with nothing but its own action given', () {
      testWidgets('a retryable reason shows Try again alone', (tester) async {
        // Act
        await _pump(
          tester,
          FetchFailureAction(
            reason: MenuFetchFailureReason.websiteUnreachable,
            onRetry: () {},
          ),
        );

        // Assert
        expect(_labels(tester), [_en.actionRetry]);
        expect(find.byType(Wrap), findsNothing);
      });

      testWidgets('a reason no retry clears goes back alone, filled', (
        tester,
      ) async {
        for (final reason in [
          MenuFetchFailureReason.menuNotFound,
          MenuFetchFailureReason.websiteNoServer,
          MenuFetchFailureReason.notFound,
        ]) {
          // Act
          await _pump(
            tester,
            FetchFailureAction(reason: reason, onBack: () {}),
          );

          // Assert
          expect(_labels(tester), [_en.actionBackToExplore], reason: '$reason');
          expect(
            find.widgetWithText(FilledButton, _en.actionBackToExplore),
            findsOneWidget,
          );
        }
      });

      testWidgets('no link to copy offers no Copy link', (tester) async {
        for (final reason in MenuFetchFailureReason.values) {
          // Act
          await _pump(
            tester,
            FetchFailureAction(
              reason: reason,
              onRetry: () {},
              onBack: () {},
              onOpenScan: () {},
            ),
          );

          // Assert
          expect(
            find.text(_en.actionCopyLink),
            findsNothing,
            reason: '$reason',
          );
        }
      });
    });

    group('opened from the Scan tab (issue #623)', () {
      for (final reason in MenuFetchFailureReason.values) {
        testWidgets('$reason goes back to Scan and says so, with no second '
            'button to the same tab', (tester) async {
          // Arrange
          var wentBack = 0;
          var openedScan = 0;

          // Act
          await _pump(
            tester,
            FetchFailureAction(
              reason: reason,
              opener: VenueOpener.scan,
              onRetry: () {},
              onBack: () => wentBack++,
              onOpenScan: () => openedScan++,
              onCopyLink: () {},
            ),
          );

          // Assert: Explore is named nowhere, and the Scan tab once.
          final labels = _labels(tester);
          expect(labels, isNot(contains(_en.actionBackToExplore)));
          expect(labels, isNot(contains(_en.actionOpenScan)));
          final toScan = reason == MenuFetchFailureReason.scanNotSaved
              ? _en.scanTitle
              : _en.actionBackToScan;
          expect(labels.where((label) => label == toScan), hasLength(1));
          expect(
            labels.first,
            _retryable.contains(reason) ? _en.actionRetry : toScan,
          );

          // Act
          await tester.tap(find.text(toScan));
          await tester.pump();

          // Assert
          expect(wentBack + openedScan, 1);
        });
      }

      testWidgets('a menu opened from the map goes back to the map', (
        tester,
      ) async {
        // Arrange
        var wentBack = 0;

        // Act
        await _pump(
          tester,
          FetchFailureAction(
            reason: MenuFetchFailureReason.placeMenuNotFound,
            opener: VenueOpener.map,
            onBack: () => wentBack++,
          ),
        );
        await tester.tap(find.text(_en.notFoundAction));

        // Assert: Explore, which the diner never saw, is not named (#792).
        expect(wentBack, 1);
        expect(find.text(_en.actionBackToExplore), findsNothing);
      });

      testWidgets('reads "חזרה לסריקה" in Hebrew, naming the tab', (
        tester,
      ) async {
        // Act
        await _pump(
          tester,
          FetchFailureAction(
            reason: MenuFetchFailureReason.menuNotFound,
            opener: VenueOpener.scan,
            onBack: () {},
            onOpenScan: () {},
          ),
          locale: const Locale('he'),
        );

        // Assert
        expect(
          find.widgetWithText(FilledButton, _he.actionBackToScan),
          findsOneWidget,
        );
        expect(find.text(_he.actionBackToExplore), findsNothing);
        expect(_he.actionBackToScan, contains(_he.navScan));
        expect(_en.actionBackToScan, contains(_en.navScan));
      });
    });

    testWidgets('the Hebrew way back names Explore, not a search (issue '
        '#606)', (tester) async {
      // Act
      await _pump(
        tester,
        FetchFailureAction(
          reason: MenuFetchFailureReason.websiteNoServer,
          onBack: () {},
          onOpenScan: () {},
          onCopyLink: () {},
        ),
        locale: const Locale('he'),
      );

      // Assert
      expect(find.text(_he.actionBackToExplore), findsOneWidget);
      expect(find.text(_he.actionCopyLink), findsOneWidget);
      expect(_he.actionBackToExplore, contains(_he.navExplore));
      expect(_en.actionBackToExplore, contains(_en.navExplore));
    });

    testWidgets('a server error offers the Scan tab and the way back in '
        'Hebrew too (issue #623)', (tester) async {
      // Act
      await _pump(
        tester,
        FetchFailureAction(
          reason: MenuFetchFailureReason.backendUnavailable,
          onRetry: () {},
          onBack: () {},
          onOpenScan: () {},
        ),
        locale: const Locale('he'),
      );

      // Assert
      expect(_labels(tester), [
        _he.actionRetry,
        _he.actionOpenScan,
        _he.actionBackToExplore,
      ]);
    });
  });
}
