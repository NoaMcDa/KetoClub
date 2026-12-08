import 'package:flutter/material.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/models/failures.dart';

/// The actions offered for a failed menu fetch, by
/// [MenuFetchFailureReason] (issue #68).
///
/// `fetchFailureMessage` (`widgets/failure_copy.dart`) already explains
/// *why* the fetch failed; this widget is the *way out* — retrying the
/// same fetch, going back to Explore, or pasting or photographing the menu
/// in the Scan tab:
///
/// - [MenuFetchFailureReason.offline],
///   [MenuFetchFailureReason.backendUnreachable],
///   [MenuFetchFailureReason.backendUnavailable] and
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
///   problem — so the action goes back to Explore, where another can be
///   pasted.
/// - [MenuFetchFailureReason.scanNotSaved]: there is nothing to fetch
///   again, and the way back to the menu is to paste or photograph it
///   once more, so the action opens the Scan tab (issue #595) through
///   [onOpenScan], or [onBackToExplore] when no Scan action is given.
/// - The website reasons that do not pass
///   ([MenuFetchFailureReason.menuNotFound],
///   [MenuFetchFailureReason.disallowedByRobots],
///   [MenuFetchFailureReason.websiteRefused] (issue #617: asking again
///   gets the same refusal),
///   [MenuFetchFailureReason.jsOnlyPage],
///   [MenuFetchFailureReason.websiteTooLarge]): "Paste or scan a menu"
///   first, since the menu is still there to be copied or photographed,
///   then back to Explore (issues #598, #606).
/// - [MenuFetchFailureReason.blockedByBrowser]: no retry, since none on
///   this platform will ever succeed. "Paste or scan a menu" first, the
///   way that works in a browser (issue #575), then "Copy link", to open
///   the link elsewhere, and back to Explore (issue #606).
///
/// "Paste or scan a menu" is offered only when [onOpenScan] is given, and
/// "Copy link" only when [onCopyLink] is; for
/// [MenuFetchFailureReason.scanNotSaved] the absence of [onOpenScan] falls
/// back to [onBackToExplore]. The back action always names Explore (issue
/// #606): web Explore has no search, and the Scan tab's website mode
/// opens this page too.
///
/// An exhaustive switch with no `default`: adding a reason without adding
/// its action here is a compile error, never a silently missing button
/// (architecture.md §10, "collapsing reasons is a bug" — the same rule
/// `failure_copy.dart` already applies to copy).
class FetchFailureAction extends StatelessWidget {
  /// Creates the actions for [reason]. [onRetry] is read only for a
  /// reason whose action is "retry"; [onBackToExplore] only for one whose
  /// action is "back to Explore"; [onOpenScan] only for one that offers
  /// the Scan tab; [onCopyLink] only for
  /// [MenuFetchFailureReason.blockedByBrowser] — passing the wrong one for
  /// a given [reason] is harmless, since the button that would read it is
  /// never built.
  const new({
    required this.reason,
    this.onRetry,
    this.onBackToExplore,
    this.onOpenScan,
    this.onCopyLink,
    super.key,
  });

  /// Why the fetch failed.
  final MenuFetchFailureReason reason;

  /// Called when [reason]'s action is "retry".
  final VoidCallback? onRetry;

  /// Called when [reason]'s action is "back to Explore".
  final VoidCallback? onBackToExplore;

  /// Called by "Paste or scan a menu", which opens the Scan tab (issues
  /// #575, #598), and by the Scan action of a scan no longer saved (issue
  /// #595). Null leaves the former out and sends the latter back to
  /// Explore.
  final VoidCallback? onOpenScan;

  /// Called by "Copy link" on the page saying a browser cannot open this
  /// platform's menus (issue #606). Null leaves it out: there is no link
  /// to copy.
  final VoidCallback? onCopyLink;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final retry = FilledButton(
      onPressed: onRetry,
      child: Text(l10n.actionRetry),
    );
    final scan = onOpenScan == null
        ? null
        : OutlinedButton(
            onPressed: onOpenScan,
            child: Text(l10n.actionOpenScan),
          );
    final copy = onCopyLink == null
        ? null
        : OutlinedButton.icon(
            onPressed: onCopyLink,
            icon: const Icon(Icons.content_copy, size: 18),
            label: Text(l10n.actionCopyLink),
          );
    final buttons = switch (reason) {
      MenuFetchFailureReason.offline ||
      MenuFetchFailureReason.backendUnreachable ||
      MenuFetchFailureReason.backendUnavailable ||
      MenuFetchFailureReason.backendRateLimited => <Widget>[retry],
      MenuFetchFailureReason.websiteUnreachable ||
      MenuFetchFailureReason.websiteRateLimited ||
      MenuFetchFailureReason.websitePdfUnread => <Widget>[retry, ?scan],
      MenuFetchFailureReason.notFound ||
      MenuFetchFailureReason.platformChanged ||
      MenuFetchFailureReason.unsupportedSource ||
      MenuFetchFailureReason.notARestaurant => <Widget>[_back(l10n)],
      MenuFetchFailureReason.scanNotSaved => <Widget>[
        FilledButton(
          onPressed: onOpenScan ?? onBackToExplore,
          child: Text(l10n.scanTitle),
        ),
      ],
      // The menu is still there to be pasted or photographed, so that way
      // comes first, filled, and the way back beside it (issue #606).
      MenuFetchFailureReason.menuNotFound ||
      MenuFetchFailureReason.disallowedByRobots ||
      MenuFetchFailureReason.websiteRefused ||
      MenuFetchFailureReason.jsOnlyPage ||
      MenuFetchFailureReason.websiteTooLarge =>
        onOpenScan == null
            ? <Widget>[_back(l10n)]
            : <Widget>[_scanFirst(l10n), _back(l10n, filled: false)],
      // The way that works in a browser comes first, filled; the link to
      // open elsewhere and the way back beside it, outlined.
      MenuFetchFailureReason.blockedByBrowser =>
        onOpenScan == null
            ? <Widget>[_back(l10n), ?copy]
            : <Widget>[_scanFirst(l10n), ?copy, _back(l10n, filled: false)],
    };
    if (buttons.length == 1) return buttons.single;
    return Wrap(
      alignment: WrapAlignment.center,
      spacing: 8,
      runSpacing: 8,
      children: buttons,
    );
  }

  /// "Paste or scan a menu" as the page's main action.
  Widget _scanFirst(AppLocalizations l10n) =>
      FilledButton(onPressed: onOpenScan, child: Text(l10n.actionOpenScan));

  /// "Back to Explore": the page's main action when [filled], else one
  /// beside it.
  Widget _back(AppLocalizations l10n, {bool filled = true}) {
    final label = Text(l10n.actionBackToExplore);
    return filled
        ? FilledButton(onPressed: onBackToExplore, child: label)
        : OutlinedButton(onPressed: onBackToExplore, child: label);
  }
}
