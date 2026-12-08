import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/l10n/generated/app_localizations_en.dart';
import 'package:ketoclub/models/failures.dart';
import 'package:ketoclub/widgets/fetch_failure_action.dart';

/// The English strings this test reads expected copy from, computed the
/// same way the widget under test does.
final AppLocalizations _en = AppLocalizationsEn();

/// Pumps [child] inside a localised [MaterialApp].
Future<void> _pump(WidgetTester tester, Widget child) {
  return tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(body: child),
    ),
  );
}

void main() {
  group('FetchFailureAction', () {
    for (final reason in [
      MenuFetchFailureReason.offline,
      MenuFetchFailureReason.backendUnreachable,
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
            onBackToSearch: () => wentBack = true,
          ),
        );
        await tester.tap(find.text(_en.actionRetry));
        await tester.pump();

        // Assert
        expect(retried, isTrue);
        expect(wentBack, isFalse);
        expect(find.text(_en.actionBackToSearch), findsNothing);
      });
    }

    for (final reason in [
      MenuFetchFailureReason.notFound,
      MenuFetchFailureReason.platformChanged,
      MenuFetchFailureReason.unsupportedSource,
    ]) {
      testWidgets(
        'renders a Back to search button that calls onBackToSearch for '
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
              onBackToSearch: () => wentBack = true,
            ),
          );
          await tester.tap(find.text(_en.actionBackToSearch));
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
          onBackToSearch: () => wentBack = true,
          onOpenScan: () => openedScan = true,
        ),
      );
      await tester.tap(find.text(_en.scanTitle));
      await tester.pump();

      // Assert
      expect(openedScan, isTrue);
      expect(wentBack, isFalse);
      expect(find.text(_en.actionBackToSearch), findsNothing);
    });

    testWidgets('scanNotSaved falls back to onBackToSearch with no Scan '
        'action', (tester) async {
      // Arrange
      var wentBack = false;

      // Act
      await _pump(
        tester,
        FetchFailureAction(
          reason: MenuFetchFailureReason.scanNotSaved,
          onBackToSearch: () => wentBack = true,
        ),
      );
      await tester.tap(find.text(_en.scanTitle));
      await tester.pump();

      // Assert
      expect(wentBack, isTrue);
    });

    testWidgets('blockedByBrowser offers the Scan tab first and back to '
        'search beside it, never a retry (issue #575)', (tester) async {
      // Arrange
      var scanned = false;
      var wentBack = false;
      var retried = false;

      // Act
      await _pump(
        tester,
        FetchFailureAction(
          reason: MenuFetchFailureReason.blockedByBrowser,
          onRetry: () => retried = true,
          onBackToSearch: () => wentBack = true,
          onOpenScan: () => scanned = true,
        ),
      );

      // Assert: the filled button is the Scan tab's.
      expect(find.text(_en.actionRetry), findsNothing);
      expect(
        find.widgetWithText(FilledButton, _en.actionOpenScan),
        findsOneWidget,
      );
      expect(
        find.widgetWithText(OutlinedButton, _en.actionBackToSearch),
        findsOneWidget,
      );

      // Act
      await tester.tap(find.text(_en.actionOpenScan));
      await tester.tap(find.text(_en.actionBackToSearch));
      await tester.pump();

      // Assert
      expect(scanned, isTrue);
      expect(wentBack, isTrue);
      expect(retried, isFalse);
    });

    testWidgets('blockedByBrowser with no Scan action still goes back to '
        'search', (tester) async {
      // Arrange
      var wentBack = false;

      // Act
      await _pump(
        tester,
        FetchFailureAction(
          reason: MenuFetchFailureReason.blockedByBrowser,
          onBackToSearch: () => wentBack = true,
        ),
      );
      await tester.tap(find.text(_en.actionBackToSearch));
      await tester.pump();

      // Assert
      expect(wentBack, isTrue);
      expect(find.text(_en.actionOpenScan), findsNothing);
      expect(find.text(_en.actionRetry), findsNothing);
    });

    for (final (reason, first) in [
      (MenuFetchFailureReason.websiteUnreachable, _en.actionRetry),
      (MenuFetchFailureReason.websiteRateLimited, _en.actionRetry),
      (MenuFetchFailureReason.websitePdfUnread, _en.actionRetry),
      (MenuFetchFailureReason.menuNotFound, _en.actionBackToSearch),
      (MenuFetchFailureReason.disallowedByRobots, _en.actionBackToSearch),
      (MenuFetchFailureReason.websiteRefused, _en.actionBackToSearch),
      (MenuFetchFailureReason.jsOnlyPage, _en.actionBackToSearch),
      (MenuFetchFailureReason.websiteTooLarge, _en.actionBackToSearch),
    ]) {
      testWidgets('a website failure ($reason) offers "$first" and the Scan '
          'tab beside it (issue #598)', (tester) async {
        // Arrange
        var scanned = false;

        // Act
        await _pump(
          tester,
          FetchFailureAction(
            reason: reason,
            onRetry: () {},
            onBackToSearch: () {},
            onOpenScan: () => scanned = true,
          ),
        );
        await tester.tap(find.text(_en.actionOpenScan));
        await tester.pump();

        // Assert
        expect(find.widgetWithText(FilledButton, first), findsOneWidget);
        expect(
          find.widgetWithText(OutlinedButton, _en.actionOpenScan),
          findsOneWidget,
        );
        expect(scanned, isTrue);
        // Try again only where asking again can help (issue #617).
        if (first != _en.actionRetry) {
          expect(find.text(_en.actionRetry), findsNothing);
        }
      });
    }

    testWidgets('a failure that is not a website or the browser never '
        'offers the Scan tab', (tester) async {
      // Act
      await _pump(
        tester,
        FetchFailureAction(
          reason: MenuFetchFailureReason.notFound,
          onBackToSearch: () {},
          onOpenScan: () {},
        ),
      );

      // Assert
      expect(find.text(_en.actionOpenScan), findsNothing);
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
