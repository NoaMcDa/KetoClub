import 'package:flutter/material.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/models/failures.dart';

/// The actions offered for a failed menu fetch, by
/// [MenuFetchFailureReason] (issue #68).
///
/// `fetchFailureMessage` (`widgets/failure_copy.dart`) already explains
/// *why* the fetch failed; this widget is the *way out* — retrying the
/// same fetch, going back to paste a different link, or pasting or
/// photographing the menu in the Scan tab:
///
/// - [MenuFetchFailureReason.offline],
///   [MenuFetchFailureReason.backendUnreachable] and
///   [MenuFetchFailureReason.backendRateLimited]: retry. Each may already
///   have cleared by the time the user taps the button.
/// - The website reasons that pass
///   ([MenuFetchFailureReason.websiteUnreachable],
///   [MenuFetchFailureReason.websiteRateLimited],
///   [MenuFetchFailureReason.websitePdfUnread]): retry, and beside it
///   "Paste or scan a menu" (issue #598), since the site may stay down.
/// - [MenuFetchFailureReason.notFound],
///   [MenuFetchFailureReason.platformChanged],
///   [MenuFetchFailureReason.unsupportedSource] and
///   [MenuFetchFailureReason.notARestaurant]: nothing about retrying the
///   identical request would help — the venue reference itself was the
///   problem — so the action goes back to paste a different one.
/// - [MenuFetchFailureReason.scanNotSaved]: there is nothing to fetch
///   again, and the way back to the menu is to paste or photograph it
///   once more, so the action opens the Scan tab (issue #595) through
///   [onOpenScan], or [onBackToSearch] when no Scan action is given.
/// - The website reasons that do not pass
///   ([MenuFetchFailureReason.menuNotFound],
///   [MenuFetchFailureReason.disallowedByRobots],
///   [MenuFetchFailureReason.websiteRefused] (issue #617: asking again
///   gets the same refusal),
///   [MenuFetchFailureReason.jsOnlyPage],
///   [MenuFetchFailureReason.websiteTooLarge]): back to search, and beside
///   it "Paste or scan a menu" (issue #598): the menu is still there to be
///   copied or photographed.
/// - [MenuFetchFailureReason.blockedByBrowser]: no retry, since none on
///   this platform will ever succeed. "Paste or scan a menu" first, the
///   way that works in a browser, then back to search (issue #575).
///
/// "Paste or scan a menu" is offered only when [onOpenScan] is given; for
/// [MenuFetchFailureReason.scanNotSaved] its absence falls back to
/// [onBackToSearch].
///
/// An exhaustive switch with no `default`: adding a reason without adding
/// its action here is a compile error, never a silently missing button
/// (architecture.md §10, "collapsing reasons is a bug" — the same rule
/// `failure_copy.dart` already applies to copy).
class FetchFailureAction extends StatelessWidget {
  /// Creates the actions for [reason]. [onRetry] is read only for a
  /// reason whose action is "retry"; [onBackToSearch] only for one whose
  /// action is "back to search"; [onOpenScan] only for one that offers
  /// the Scan tab — passing the wrong one for a given [reason] is
  /// harmless, since the button that would read it is never built.
  const new({
    required this.reason,
    this.onRetry,
    this.onBackToSearch,
    this.onOpenScan,
    super.key,
  });

  /// Why the fetch failed.
  final MenuFetchFailureReason reason;

  /// Called when [reason]'s action is "retry".
  final VoidCallback? onRetry;

  /// Called when [reason]'s action is "back to search".
  final VoidCallback? onBackToSearch;

  /// Called by "Paste or scan a menu", which opens the Scan tab (issues
  /// #575, #598), and by the Scan action of a scan no longer saved (issue
  /// #595). Null leaves the former out and sends the latter back to search.
  final VoidCallback? onOpenScan;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final retry = FilledButton(
      onPressed: onRetry,
      child: Text(l10n.actionRetry),
    );
    final back = FilledButton(
      onPressed: onBackToSearch,
      child: Text(l10n.actionBackToSearch),
    );
    final scan = onOpenScan == null
        ? null
        : OutlinedButton(
            onPressed: onOpenScan,
            child: Text(l10n.actionOpenScan),
          );
    final buttons = switch (reason) {
      MenuFetchFailureReason.offline ||
      MenuFetchFailureReason.backendUnreachable ||
      MenuFetchFailureReason.backendRateLimited => <Widget>[retry],
      MenuFetchFailureReason.websiteUnreachable ||
      MenuFetchFailureReason.websiteRateLimited ||
      MenuFetchFailureReason.websitePdfUnread => <Widget>[retry, ?scan],
      MenuFetchFailureReason.notFound ||
      MenuFetchFailureReason.platformChanged ||
      MenuFetchFailureReason.unsupportedSource ||
      MenuFetchFailureReason.notARestaurant => <Widget>[back],
      MenuFetchFailureReason.scanNotSaved => <Widget>[
        FilledButton(
          onPressed: onOpenScan ?? onBackToSearch,
          child: Text(l10n.scanTitle),
        ),
      ],
      MenuFetchFailureReason.menuNotFound ||
      MenuFetchFailureReason.disallowedByRobots ||
      MenuFetchFailureReason.websiteRefused ||
      MenuFetchFailureReason.jsOnlyPage ||
      MenuFetchFailureReason.websiteTooLarge => <Widget>[back, ?scan],
      // The way that works in a browser comes first, filled; back to
      // search beside it, outlined.
      MenuFetchFailureReason.blockedByBrowser =>
        onOpenScan == null
            ? <Widget>[back]
            : <Widget>[
                FilledButton(
                  onPressed: onOpenScan,
                  child: Text(l10n.actionOpenScan),
                ),
                OutlinedButton(
                  onPressed: onBackToSearch,
                  child: Text(l10n.actionBackToSearch),
                ),
              ],
    };
    if (buttons.length == 1) return buttons.single;
    return Wrap(
      alignment: WrapAlignment.center,
      spacing: 8,
      runSpacing: 8,
      children: buttons,
    );
  }
}
