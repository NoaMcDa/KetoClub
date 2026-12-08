import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/l10n/generated/app_localizations_en.dart';
import 'package:ketoclub/l10n/generated/app_localizations_he.dart';
import 'package:ketoclub/models/failures.dart';
import 'package:ketoclub/widgets/fetch_failure_action.dart';

/// The English strings this test reads expected copy from, computed the
/// same way the widget under test does.
final AppLocalizations _en = AppLocalizationsEn();

/// The Hebrew strings, for the checks made in both languages.
final AppLocalizations _he = AppLocalizationsHe();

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

void main() {
  group('FetchFailureAction', () {
    for (final reason in [
      MenuFetchFailureReason.offline,
      MenuFetchFailureReason.backendUnreachable,
      MenuFetchFailureReason.backendUnavailable,
      MenuFetchFailureReason.backendRateLimited,
    ]) {
      testWidgets('renders a Retry button that calls onRetry for $reason', (
        tester,
      ) async {
        // Arrange
        var retried = false;
        var wentBack = false;

        // Act
        await _pump(
          tester,
          FetchFailureAction(
            reason: reason,
            onRetry: () => retried = true,
            onBackToExplore: () => wentBack = true,
          ),
        );
        await tester.tap(find.text(_en.actionRetry));
        await tester.pump();

        // Assert
        expect(retried, isTrue);
        expect(wentBack, isFalse);
        expect(find.text(_en.actionBackToExplore), findsNothing);
      });
    }

    for (final reason in [
      MenuFetchFailureReason.notFound,
      MenuFetchFailureReason.platformChanged,
      MenuFetchFailureReason.unsupportedSource,
      MenuFetchFailureReason.notARestaurant,
    ]) {
      testWidgets(
        'renders a Back to Explore button that calls onBackToExplore for '
        '$reason',
        (tester) async {
          // Arrange
          var retried = false;
          var wentBack = false;

          // Act
          await _pump(
            tester,
            FetchFailureAction(
              reason: reason,
              onRetry: () => retried = true,
              onBackToExplore: () => wentBack = true,
            ),
          );
          await tester.tap(
            find.widgetWithText(FilledButton, _en.actionBackToExplore),
          );
          await tester.pump();

          // Assert
          expect(wentBack, isTrue);
          expect(retried, isFalse);
          expect(find.text(_en.actionRetry), findsNothing);
        },
      );
    }

    testWidgets('renders a Scan a menu button that calls onOpenScan for '
        'scanNotSaved (issue #595)', (tester) async {
      // Arrange
      var wentBack = false;
      var openedScan = false;

      // Act
      await _pump(
        tester,
        FetchFailureAction(
          reason: MenuFetchFailureReason.scanNotSaved,
          onBackToExplore: () => wentBack = true,
          onOpenScan: () => openedScan = true,
        ),
      );
      await tester.tap(find.text(_en.scanTitle));
      await tester.pump();

      // Assert
      expect(openedScan, isTrue);
      expect(wentBack, isFalse);
      expect(find.text(_en.actionBackToExplore), findsNothing);
    });

    testWidgets('scanNotSaved falls back to onBackToExplore with no Scan '
        'action', (tester) async {
      // Arrange
      var wentBack = false;

      // Act
      await _pump(
        tester,
        FetchFailureAction(
          reason: MenuFetchFailureReason.scanNotSaved,
          onBackToExplore: () => wentBack = true,
        ),
      );
      await tester.tap(find.text(_en.scanTitle));
      await tester.pump();

      // Assert
      expect(wentBack, isTrue);
    });

    testWidgets('blockedByBrowser offers the Scan tab first, then Copy link '
        'and Back to Explore, never a retry (issues #575, #606)', (
      tester,
    ) async {
      // Arrange
      var scanned = false;
      var copied = false;
      var wentBack = false;
      var retried = false;

      // Act
      await _pump(
        tester,
        FetchFailureAction(
          reason: MenuFetchFailureReason.blockedByBrowser,
          onRetry: () => retried = true,
          onBackToExplore: () => wentBack = true,
          onOpenScan: () => scanned = true,
          onCopyLink: () => copied = true,
        ),
      );

      // Assert: the filled button is the Scan tab's, in that order.
      expect(find.text(_en.actionRetry), findsNothing);
      expect(
        find.widgetWithText(FilledButton, _en.actionOpenScan),
        findsOneWidget,
      );
      expect(
        find.widgetWithText(OutlinedButton, _en.actionCopyLink),
        findsOneWidget,
      );
      expect(
        find.widgetWithText(OutlinedButton, _en.actionBackToExplore),
        findsOneWidget,
      );
      final wrap = tester.widget<Wrap>(find.byType(Wrap));
      expect(wrap.children, hasLength(3));
      expect(wrap.children.first, isA<FilledButton>());

      // Act
      await tester.tap(find.text(_en.actionOpenScan));
      await tester.tap(find.text(_en.actionCopyLink));
      await tester.tap(find.text(_en.actionBackToExplore));
      await tester.pump();

      // Assert
      expect(scanned, isTrue);
      expect(copied, isTrue);
      expect(wentBack, isTrue);
      expect(retried, isFalse);
    });

    testWidgets('blockedByBrowser with no link to copy offers no Copy link', (
      tester,
    ) async {
      // Act
      await _pump(
        tester,
        FetchFailureAction(
          reason: MenuFetchFailureReason.blockedByBrowser,
          onBackToExplore: () {},
          onOpenScan: () {},
        ),
      );

      // Assert
      expect(find.text(_en.actionCopyLink), findsNothing);
      expect(find.text(_en.actionBackToExplore), findsOneWidget);
    });

    testWidgets('blockedByBrowser with no Scan action still goes back to '
        'Explore', (tester) async {
      // Arrange
      var wentBack = false;

      // Act
      await _pump(
        tester,
        FetchFailureAction(
          reason: MenuFetchFailureReason.blockedByBrowser,
          onBackToExplore: () => wentBack = true,
        ),
      );
      await tester.tap(find.text(_en.actionBackToExplore));
      await tester.pump();

      // Assert
      expect(wentBack, isTrue);
      expect(find.text(_en.actionOpenScan), findsNothing);
      expect(find.text(_en.actionRetry), findsNothing);
    });

    testWidgets('the Hebrew way back names Explore, not a search (issue '
        '#606)', (tester) async {
      // Act
      await _pump(
        tester,
        FetchFailureAction(
          reason: MenuFetchFailureReason.blockedByBrowser,
          onBackToExplore: () {},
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

    for (final reason in [
      MenuFetchFailureReason.websiteUnreachable,
      MenuFetchFailureReason.websiteRateLimited,
      MenuFetchFailureReason.websitePdfUnread,
    ]) {
      testWidgets('a website failure that may pass ($reason) offers Retry '
          'and the Scan tab beside it (issue #598)', (tester) async {
        // Arrange
        var scanned = false;

        // Act
        await _pump(
          tester,
          FetchFailureAction(
            reason: reason,
            onRetry: () {},
            onBackToExplore: () {},
            onOpenScan: () => scanned = true,
          ),
        );
        await tester.tap(find.text(_en.actionOpenScan));
        await tester.pump();

        // Assert
        expect(
          find.widgetWithText(FilledButton, _en.actionRetry),
          findsOneWidget,
        );
        expect(
          find.widgetWithText(OutlinedButton, _en.actionOpenScan),
          findsOneWidget,
        );
        expect(scanned, isTrue);
      });
    }

    for (final reason in [
      MenuFetchFailureReason.menuNotFound,
      MenuFetchFailureReason.disallowedByRobots,
      MenuFetchFailureReason.websiteRefused,
      MenuFetchFailureReason.jsOnlyPage,
      MenuFetchFailureReason.websiteTooLarge,
    ]) {
      testWidgets('a website failure that will not pass ($reason) offers '
          '"Paste or scan a menu" first and Back to Explore beside it '
          '(issue #606)', (tester) async {
        // Arrange
        var scanned = false;
        var wentBack = false;

        // Act
        await _pump(
          tester,
          FetchFailureAction(
            reason: reason,
            onRetry: () {},
            onBackToExplore: () => wentBack = true,
            onOpenScan: () => scanned = true,
          ),
        );

        // Assert
        expect(
          find.widgetWithText(FilledButton, _en.actionOpenScan),
          findsOneWidget,
        );
        expect(
          find.widgetWithText(OutlinedButton, _en.actionBackToExplore),
          findsOneWidget,
        );
        final wrap = tester.widget<Wrap>(find.byType(Wrap));
        expect(wrap.children.first, isA<FilledButton>());

        // Act
        await tester.tap(find.text(_en.actionOpenScan));
        await tester.tap(find.text(_en.actionBackToExplore));
        await tester.pump();

        // Assert
        expect(scanned, isTrue);
        expect(wentBack, isTrue);
        // Try again only where asking again can help (issue #617).
        expect(find.text(_en.actionRetry), findsNothing);
      });
    }

    testWidgets('a website failure that will not pass, with no Scan action, '
        'goes back to Explore alone', (tester) async {
      // Act
      await _pump(
        tester,
        FetchFailureAction(
          reason: MenuFetchFailureReason.menuNotFound,
          onBackToExplore: () {},
        ),
      );

      // Assert
      expect(
        find.widgetWithText(FilledButton, _en.actionBackToExplore),
        findsOneWidget,
      );
      expect(find.text(_en.actionOpenScan), findsNothing);
    });

    testWidgets('a failure that is not a website or the browser never '
        'offers the Scan tab or a link', (tester) async {
      // Act
      await _pump(
        tester,
        FetchFailureAction(
          reason: MenuFetchFailureReason.notFound,
          onBackToExplore: () {},
          onOpenScan: () {},
          onCopyLink: () {},
        ),
      );

      // Assert
      expect(find.text(_en.actionOpenScan), findsNothing);
      expect(find.text(_en.actionCopyLink), findsNothing);
    });

    testWidgets('a website failure with no Scan action shows its own action '
        'alone', (tester) async {
      // Act
      await _pump(
        tester,
        FetchFailureAction(
          reason: MenuFetchFailureReason.websiteUnreachable,
          onRetry: () {},
        ),
      );

      // Assert
      expect(find.text(_en.actionRetry), findsOneWidget);
      expect(find.text(_en.actionOpenScan), findsNothing);
    });
  });
}
