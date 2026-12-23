// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/models/failures.dart';
import 'package:ketoclub/utils/venue_route.dart';

/// The actions offered for a failed menu fetch, by
/// [MenuFetchFailureReason] (issue #68).
///
/// `fetchFailureMessage` (`widgets/failure_copy.dart`) already explains
/// *why* the fetch failed; this widget is the *way out*. Every page has
/// the same four ways, as far as each exists (issue #623), and the reason
/// picks which comes first, filled:
///
/// - **Try again**, only where asking again can help.
/// - **"Paste or scan a menu"**, the Scan tab (issues #575, #598): a menu
///   no link opens can still be pasted or photographed.
/// - **"Copy link"**, where there is a link to copy (issue #606).
/// - **The way back**, named for where it goes (issues #606, #623): "Back
///   to Explore", or "Back to Scan" when the menu was opened from the
///   Scan tab ([opener]). "Back to Scan" stands in for "Paste or scan a
///   menu" too: both would open the same tab.
///
/// By reason:
///
/// - [MenuFetchFailureReason.offline],
///   [MenuFetchFailureReason.backendUnreachable],
///   [MenuFetchFailureReason.backendUnavailable],
///   [MenuFetchFailureReason.backendRateLimited] and the website reasons
///   that pass ([MenuFetchFailureReason.websiteUnreachable],
///   [MenuFetchFailureReason.websiteRateLimited], and
///   [MenuFetchFailureReason.websitePdfUnread] when [pdfFailure] is a
///   cause that passes, or unknown): retry first. Each may
///   already have cleared by the time the user taps the button; the rest
///   sit beside it, since the server or the site may stay down. **For a
///   website ([website]) the first four put "Paste or scan a menu" first**
///   and Try again beside it: only the server reads a website, so the menu
///   the user has in front of them is the surer way (D73).
/// - [MenuFetchFailureReason.notFound],
///   [MenuFetchFailureReason.platformChanged],
///   [MenuFetchFailureReason.unsupportedSource],
///   [MenuFetchFailureReason.notARestaurant] and
///   [MenuFetchFailureReason.placeMenuUnreadable] (the server's answer for
///   a map restaurant's menu that this build cannot read, issue #736):
///   nothing about retrying the identical request would help — the venue
///   reference, or this build, was the problem — so the way back comes
///   first, to where another can be pasted.
/// - [MenuFetchFailureReason.scanNotSaved]: there is nothing to fetch
///   again and no link, and the way back to the menu is to paste or
///   photograph it once more, so the first action opens the Scan tab
///   (issue #595) through [onOpenScan], or [onBack] when no Scan action
///   is given.
/// - The website reasons that do not pass
///   ([MenuFetchFailureReason.menuNotFound],
///   [MenuFetchFailureReason.disallowedByRobots],
///   [MenuFetchFailureReason.websiteRefused] (issue #617: asking again
///   gets the same refusal),
///   [MenuFetchFailureReason.jsOnlyPage],
///   [MenuFetchFailureReason.websiteTooLarge],
///   [MenuFetchFailureReason.websitePageNotFound] (issue #637), and
///   [MenuFetchFailureReason.websitePdfUnread] when [pdfFailure] says
///   asking again gets the same answer: no dishes in the PDF, no reader
///   on this server, too large, a language Komeet does not read, or no
///   consent (issue #637)),
///   [MenuFetchFailureReason.websiteNoServer] and
///   [MenuFetchFailureReason.websiteNoConsent] (nothing was sent, D73),
///   [MenuFetchFailureReason.platformNotRead] (Wolt and 10bis, read on no
///   device, D61), and a map restaurant's menu the store no longer holds
///   ([MenuFetchFailureReason.placeMenuNotFound]) or a build with no store
///   to ask ([MenuFetchFailureReason.placeMenuNoServer]; issues #736,
///   #738): "Paste or scan a menu" first, since the menu is still there to
///   be copied or photographed.
///
/// "Paste or scan a menu" is offered only when [onOpenScan] is given,
/// "Copy link" only when [onCopyLink] is, and a way back beside another
/// action only when [onBack] is.
///
/// An exhaustive switch with no `default`: adding a reason without adding
/// its action here is a compile error, never a silently missing button
/// (architecture.md §10, "collapsing reasons is a bug" — the same rule
/// `failure_copy.dart` already applies to copy).
class FetchFailureAction extends StatelessWidget {
  /// Creates the actions for [reason]. [onRetry] is read only for a
  /// reason whose action is "retry" — passing it for another is harmless,
  /// since the button that would read it is never built.
  const new({
    required this.reason,
    this.onRetry,
    this.onBack,
    this.onOpenScan,
    this.onCopyLink,
    this.pdfFailure,
    this.opener = VenueOpener.explore,
    this.website = false,
    super.key,
  });

  /// Why the fetch failed.
  final MenuFetchFailureReason reason;

  /// Called by "Try again".
  final VoidCallback? onRetry;

  /// Called by the way back, which [opener] names.
  final VoidCallback? onBack;

  /// Called by "Paste or scan a menu", which opens the Scan tab (issues
  /// #575, #598), and by the Scan action of a scan no longer saved (issue
  /// #595). Null leaves the former out and sends the latter [onBack].
  final VoidCallback? onOpenScan;

  /// Called by "Copy link" (issues #606, #623). Null leaves it out: there
  /// is no link to copy.
  final VoidCallback? onCopyLink;

  /// Why a website's PDF menu could not be read, when [reason] is
  /// [MenuFetchFailureReason.websitePdfUnread] and the cause is known
  /// (issue #637): it decides whether Try again comes first.
  final MenuAnalysisFailureReason? pdfFailure;

  /// Whether asking again may get another answer for a PDF that could not
  /// be read for [cause] (issue #637); an unknown cause may pass.
  static bool pdfRetryMayHelp(MenuAnalysisFailureReason? cause) =>
      switch (cause) {
        null ||
        MenuAnalysisFailureReason.offline ||
        MenuAnalysisFailureReason.timeout ||
        MenuAnalysisFailureReason.rateLimited ||
        MenuAnalysisFailureReason.badResponse ||
        MenuAnalysisFailureReason.unavailable ||
        MenuAnalysisFailureReason.backendUnreachable => true,
        MenuAnalysisFailureReason.notConfigured ||
        MenuAnalysisFailureReason.noDishesFound ||
        MenuAnalysisFailureReason.consentWithheld ||
        MenuAnalysisFailureReason.tooLarge ||
        MenuAnalysisFailureReason.unsupportedLanguage ||
        MenuAnalysisFailureReason.otherLanguage => false,
      };

  /// The tab [onBack] goes to (issue #623): the way back reads "Back to
  /// Explore", "Back to Scan" or "Go to the map" after it.
  final VenueOpener opener;

  /// Whether the menu is a restaurant website's, which only Komeet's
  /// server reads (D73): a server that cannot answer then puts "Paste or
  /// scan a menu" before Try again.
  final bool website;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final toScan = opener == VenueOpener.scan;
    final retry = FilledButton(
      onPressed: onRetry,
      child: Text(l10n.actionRetry),
    );
    // "Back to Scan" already opens the Scan tab.
    final openScan = toScan ? null : onOpenScan;
    final scan = openScan == null
        ? null
        : OutlinedButton(onPressed: openScan, child: Text(l10n.actionOpenScan));
    final copy = onCopyLink == null
        ? null
        : OutlinedButton.icon(
            onPressed: onCopyLink,
            icon: const Icon(Icons.content_copy, size: 18),
            label: Text(l10n.actionCopyLink),
          );
    final backBeside = onBack == null ? null : _back(l10n, filled: false);
    final scanFirst = openScan == null
        ? <Widget>[_back(l10n), ?copy]
        : <Widget>[
            FilledButton(onPressed: openScan, child: Text(l10n.actionOpenScan)),
            ?copy,
            _back(l10n, filled: false),
          ];
    final buttons = switch (reason) {
      // A PDF asking again cannot help with (issue #637).
      MenuFetchFailureReason.websitePdfUnread
          when !pdfRetryMayHelp(pdfFailure) =>
        scanFirst,
      // The server is a website's only reader (D73).
      MenuFetchFailureReason.offline ||
      MenuFetchFailureReason.backendUnreachable ||
      MenuFetchFailureReason.backendUnavailable ||
      MenuFetchFailureReason.backendRateLimited when website => <Widget>[
        scanFirst.first,
        OutlinedButton(onPressed: onRetry, child: Text(l10n.actionRetry)),
        ...scanFirst.skip(1),
      ],
      MenuFetchFailureReason.offline ||
      MenuFetchFailureReason.backendUnreachable ||
      MenuFetchFailureReason.backendUnavailable ||
      MenuFetchFailureReason.backendRateLimited ||
      MenuFetchFailureReason.websiteUnreachable ||
      MenuFetchFailureReason.websiteRateLimited ||
      MenuFetchFailureReason.websitePdfUnread => <Widget>[
        retry,
        ?scan,
        ?copy,
        ?backBeside,
      ],
      MenuFetchFailureReason.notFound ||
      MenuFetchFailureReason.platformChanged ||
      MenuFetchFailureReason.unsupportedSource ||
      MenuFetchFailureReason.notARestaurant ||
      MenuFetchFailureReason.placeMenuUnreadable => <Widget>[
        _back(l10n),
        ?scan,
        ?copy,
      ],
      MenuFetchFailureReason.scanNotSaved => <Widget>[
        FilledButton(
          onPressed: onOpenScan ?? onBack,
          child: Text(l10n.scanTitle),
        ),
        // Beside the Scan tab's own action, never a second one to it.
        if (onOpenScan != null && !toScan) ?backBeside,
      ],
      // The menu is still there to be pasted or photographed, so that way
      // comes first, filled; the link to open elsewhere and the way back
      // beside it, outlined (issue #606).
      MenuFetchFailureReason.menuNotFound ||
      MenuFetchFailureReason.disallowedByRobots ||
      MenuFetchFailureReason.websiteRefused ||
      MenuFetchFailureReason.jsOnlyPage ||
      MenuFetchFailureReason.websiteTooLarge ||
      MenuFetchFailureReason.websitePageNotFound ||
      MenuFetchFailureReason.websiteNoServer ||
      MenuFetchFailureReason.websiteNoConsent ||
      MenuFetchFailureReason.platformNotRead ||
      MenuFetchFailureReason.placeMenuNotFound ||
      MenuFetchFailureReason.placeMenuNoServer => scanFirst,
    };
    if (buttons.length == 1) return buttons.single;
    return Wrap(
      alignment: WrapAlignment.center,
      spacing: 8,
      runSpacing: 8,
      children: buttons,
    );
  }

  /// The way back, named for the tab it goes to: the page's main action
  /// when [filled], else one beside it.
  Widget _back(AppLocalizations l10n, {bool filled = true}) {
    final label = Text(switch (opener) {
      VenueOpener.explore => l10n.actionBackToExplore,
      VenueOpener.scan => l10n.actionBackToScan,
      VenueOpener.map => l10n.notFoundAction,
    });
    return filled
        ? FilledButton(onPressed: onBack, child: label)
        : OutlinedButton(onPressed: onBack, child: label);
  }
}
