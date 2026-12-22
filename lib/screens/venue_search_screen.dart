import 'dart:async';

// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/screens/drinks_guide_screen.dart';
import 'package:ketoclub/services/platform/connectivity.dart';
import 'package:ketoclub/services/venue/venue_ref_resolver.dart';
import 'package:ketoclub/state/venue_search_controller.dart';
import 'package:ketoclub/utils/constants.dart';
import 'package:ketoclub/utils/diet_menu.dart';
import 'package:ketoclub/utils/venue_route.dart';
import 'package:ketoclub/widgets/content_direction.dart';
import 'package:ketoclub/widgets/content_width.dart';
import 'package:ketoclub/widgets/diet_preferences_scope.dart';
import 'package:ketoclub/widgets/focus_ring.dart';
import 'package:ketoclub/widgets/offline_banner.dart';
import 'package:ketoclub/widgets/website_keyboard.dart';
import 'package:provider/provider.dart';

/// The launcher icon the logo mark shows (declared in `pubspec.yaml`).
const String _logoAsset = 'assets/icon/icon.png';

/// The logo mark's side, in logical pixels.
const double _logoSize = 28;

/// The widest Explore's content grows, in logical pixels (issue #222):
/// the width its three-column venue grid had before D61 took the list
/// away, kept so the two ways in sit side by side as they did in a
/// browser. Every other screen stops at `contentMaxWidth`'s 680 (issue
/// #221).
const double discoveryMaxWidth = 1080;

/// Explore (issue #40; architecture.md §6.5, D39, D61): the page the
/// map's "More ways to open a menu" link opens, at [exploreRoutePath].
///
/// **It lists no restaurants, on any device (D61).** Until the owner's
/// decision of 2026-12-16 a phone listed Wolt's venues here, around its
/// position, a chosen place or a name; a browser never could (D39, issue
/// #574). Now every device shows what the browser showed: the title, a
/// line saying KetoClub does not open Wolt or 10bis menus, and two cards
/// giving the ways that do work, one control each (issue #607) — a
/// restaurant's website, whose field takes a link (anything else says it
/// is not a website address), and "Paste or scan a menu" (the Scan tab).
/// A wide window sets them side by side. The restaurant map is the list.
///
/// A Wolt or 10bis link typed or pasted into the field still opens the
/// menu route, whose page says KetoClub does not open that platform's
/// menus and offers the Scan tab first (D61).
///
/// Everything it shows comes from a [VenueSearchController], which lives
/// as long as the app (issue #233), so a return to Explore puts back what
/// was typed. The "Continue with {venue}" row (issue #55) and the drinks
/// guide card (issue #257) sit above and below the ways in.
///
/// This screen sits under `AppShell` (`widgets/app_shell.dart`), which
/// supplies the navigation. It was the first tab until the restaurant map
/// took that place (issue #653).
class VenueSearchScreen extends StatefulWidget {
  /// Creates Explore, showing the persistent offline banner (issue #68)
  /// over [connectivity].
  const new({
    required this.connectivity,
    this.autofocusSearch = false,
    super.key,
  });

  /// Backs the persistent offline banner (issue #68). It checks once, on
  /// screen open — see [OfflineBanner]'s own doc comment.
  final Connectivity connectivity;

  /// Whether the website field takes focus as soon as the screen opens.
  /// Off by default everywhere (issue #594): on the desktop web build it
  /// used to take focus on every reload and every return to Explore
  /// (issue #264), putting a caret in the field unasked, raising a phone
  /// browser's keyboard over the screen, and sending a keyboard user's
  /// first Tab past the navigation.
  final bool autofocusSearch;

  @override
  State<VenueSearchScreen> createState() => _VenueSearchScreenState();
}

class _VenueSearchScreenState extends State<VenueSearchScreen> {
  final TextEditingController _field = TextEditingController();
  final FocusNode _fieldFocus = FocusNode();

  /// Whether the field was submitted with text that is not a link (issue
  /// #574): there is no name search to run, so the field says it wants a
  /// website address. Cleared by the next keystroke.
  bool _notAWebsite = false;

  @override
  void initState() {
    super.initState();
    // The controller outlives this screen (issue #233), so a return to
    // Explore puts back what was typed when the user left it.
    _field.text = context.read<VenueSearchController>().input;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(context.read<VenueSearchController>().load());
    });
  }

  @override
  void dispose() {
    _field.dispose();
    _fieldFocus.dispose();
    super.dispose();
  }

  /// Opens [ref]'s menu route. [hint], when the screen already knows the
  /// venue's display name and city (the Continue row) or the link the user
  /// pasted, rides along as the route's arguments (issues #312, #606).
  ///
  /// On the way back, by the Back arrow, the browser's Back or "Back to
  /// Explore", the Continue row is refreshed (issue #636): the menu just
  /// left is the one it should name.
  void _openVenue(VenueRef ref, {VenueOpenHint? hint}) {
    final controller = context.read<VenueSearchController>();
    unawaited(
      Navigator.pushNamed<Object?>(
        context,
        venueRoutePath(ref),
        arguments: hint ?? const VenueOpenHint(),
      ).then((_) => unawaited(controller.load())),
    );
  }

  /// Opens [ref], which the user pasted as [text]: the link rides along, so
  /// a menu that cannot be opened here can offer it to copy (issue #606).
  ///
  /// The field is emptied as the link opens (issue #624): it has been
  /// used, and left in place it met the user again on the way back from a
  /// page that could not open it, where the next address typed was
  /// appended to it.
  void _openPasted(VenueRef ref, String text) {
    final link = VenueRefResolver.parseUrl(text)?.toString();
    _openVenue(ref, hint: link == null ? null : VenueOpenHint(link: link));
    _field.clear();
    context.read<VenueSearchController>().clearSearch();
  }

  /// A link opens, a bare domain included; a word has nothing to be
  /// searched in (issue #574), so the field says it wants an address.
  void _onSubmitted(String value) {
    final controller = context.read<VenueSearchController>();
    final resolved = controller.resolved;
    if (controller.isExplicitLink && resolved != null) {
      _openPasted(resolved, value);
    } else if (value.trim().isNotEmpty) {
      setState(() => _notAWebsite = true);
    }
  }

  /// Switches to the Scan tab, where a menu is pasted, photographed or
  /// chosen as a PDF (issue #574): the same replacement a tab tap makes
  /// (`AppShell`), whose `/scan` route this repeats, since `app.dart`'s
  /// route constants sit above this screen.
  void _openScan() {
    Navigator.of(context)
        .pushNamedAndRemoveUntil<Object?>('/scan', (_) => false);
  }

  /// The field's error: a link that names nothing, or a submitted word
  /// (issue #574).
  String? _fieldError(AppLocalizations l10n, VenueSearchController c) =>
      c.isInvalid || _notAWebsite ? l10n.venueSearchInvalidWeb : null;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final controller = context.watch<VenueSearchController>();
    final lastVenue = controller.lastVenue;
    final textTheme = Theme.of(context).textTheme;
    final profiles = watchDietPreferences(context);

    return Scaffold(
      body: ContentWidth(
        maxWidth: discoveryMaxWidth,
        child: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsetsDirectional.fromSTEB(20, 16, 20, 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                OfflineBanner(connectivity: widget.connectivity),
                const SizedBox(height: 8),
                _logoMark(),
                const SizedBox(height: 8),
                // The artboard's 34px serif heading; the screen's title, so
                // a screen reader can jump to it (issue #594).
                Semantics(
                  header: true,
                  child: Text(
                    l10n.discoveryTitle,
                    style: textTheme.displaySmall?.copyWith(
                      fontSize: 34,
                      height: 1.08,
                    ),
                  ),
                ),
                if (lastVenue != null) ...[
                  const SizedBox(height: 16),
                  _continueRow(context, l10n, lastVenue),
                ],
                const SizedBox(height: 16),
                _ways(context, l10n, _websiteField(l10n, controller)),
                // Found before a menu is open (issue #257). It is about
                // carbs, so it is offered to those who count them (#791).
                if (profiles == null || profiles.any(carbDietProfiles.contains))
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: _drinksGuideCard(context, l10n),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// The website card's field: an address, which reads left to right in
  /// either language (issue #636), with an "open link" arrow while it
  /// holds one (issue #229).
  Widget _websiteField(AppLocalizations l10n, VenueSearchController c) {
    final resolved = c.resolved;
    return TextField(
      controller: _field,
      focusNode: _fieldFocus,
      autofocus: widget.autofocusSearch,
      textInputAction: TextInputAction.go,
      keyboardType: websiteKeyboardType(),
      // An address is not a word to correct, nor to capitalise.
      autocorrect: false,
      // In the Hebrew interface a right-aligned field drew the caret before
      // "www" while typing went on at the other end (issue #636).
      textDirection: TextDirection.ltr,
      onChanged: (value) {
        if (_notAWebsite) setState(() => _notAWebsite = false);
        c.setInput(value);
      },
      onSubmitted: _onSubmitted,
      decoration: InputDecoration(
        prefixIcon: const Icon(Icons.link),
        labelText: l10n.venueSearchLabelWeb,
        hintText: l10n.venueSearchHintWeb,
        hintTextDirection: TextDirection.ltr,
        errorText: _fieldError(l10n, c),
        // The hint after the first sentence is the useful half; at 390px
        // one line cut it off (issue #481).
        errorMaxLines: 3,
        suffixIcon: c.isExplicitLink && resolved != null
            ? IconButton(
                icon: const Icon(Icons.arrow_forward),
                tooltip: l10n.venueSearchOpenLink,
                onPressed: () => _openPasted(resolved, _field.text),
              )
            : null,
      ),
    );
  }

  /// The ways into a menu (issues #574, #607, D61): a line saying what
  /// KetoClub does not open, then one card per way in, each with its one
  /// control — a restaurant's own website, read from [field] in its card,
  /// and a menu pasted, photographed or chosen as a PDF, in the Scan tab
  /// ("Paste or scan a menu"). Nothing on it can be retried, because
  /// nothing on it failed.
  ///
  /// The cards sit side by side, of one height, once the window is
  /// [_waysSideBySideWidth] wide, so a tablet or desktop window is not a
  /// stack of long thin bars (issues #607, #624); one above the other
  /// below that.
  Widget _ways(BuildContext context, AppLocalizations l10n, Widget field) {
    final theme = Theme.of(context);
    Widget cards({required bool sideBySide}) {
      final website = _wayCard(
        context,
        icon: Icons.language,
        title: l10n.discoveryWebWebsiteTitle,
        body: l10n.discoveryWebWebsiteBody,
        action: field,
        fill: sideBySide,
      );
      final scan = _wayCard(
        context,
        icon: Icons.document_scanner_outlined,
        title: l10n.discoveryWebScanTitle,
        body: l10n.discoveryWebScanBody,
        action: Align(
          alignment: AlignmentDirectional.centerStart,
          child: FilledButton(
            onPressed: _openScan,
            child: Text(l10n.actionOpenScan),
          ),
        ),
        fill: sideBySide,
      );
      if (!sideBySide) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [website, const SizedBox(height: 12), scan],
        );
      }
      return IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(child: website),
            const SizedBox(width: 16),
            Expanded(child: scan),
          ],
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          l10n.discoveryWebBody,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 16),
        // The window's width, not the column's: the page's gutters, and
        // the navigation rail of a wider window, are not part of the
        // promise "side by side from 640" (issue #624).
        cards(
          sideBySide: MediaQuery.sizeOf(context).width >= _waysSideBySideWidth,
        ),
      ],
    );
  }

  /// The narrowest window, in logical pixels, that sets the two ways in
  /// side by side (issues #607, #624): each card, 292px of a 640px window,
  /// then still has room for the website field's label and hint.
  static const double _waysSideBySideWidth = 640;

  /// One way into a menu (issue #607): [icon] and [title] as the card's
  /// heading, [body] under it, and [action], its one control, at the
  /// bottom. [fill] pushes [action] to the bottom of a card stretched to
  /// its neighbour's height.
  Widget _wayCard(
    BuildContext context, {
    required IconData icon,
    required String title,
    required String body,
    required Widget action,
    required bool fill,
  }) {
    final theme = Theme.of(context);
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Icon(icon, size: 20, color: theme.colorScheme.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Semantics(
                    header: true,
                    child: Text(title, style: theme.textTheme.titleMedium),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              body,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 12),
            if (fill) const Spacer(),
            action,
          ],
        ),
      ),
    );
  }

  /// A card under the ways in linking to the offline drinks guide
  /// (`/drinks`, issues #216, #257).
  Widget _drinksGuideCard(BuildContext context, AppLocalizations l10n) {
    return _linkCard(
      ListTile(
        leading: const Icon(Icons.local_bar),
        title: Text(l10n.discoveryDrinksGuideCard),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => Navigator.pushNamed(context, drinksRoutePath),
      ),
    );
  }

  /// [tile] on a card that shows focus as the app does (R5 T18): the
  /// focus ring, and a hover and focus tint clipped to the card's rounded
  /// corners rather than a square past them.
  Widget _linkCard(Widget tile) {
    return FocusRing(
      borderRadius: BorderRadius.circular(15),
      child: Card(
        margin: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        child: tile,
      ),
    );
  }

  /// The app's only branding (issue #232): the launcher icon at 28px, read
  /// as [appName] by a screen reader. Decoded at four times its size, not at
  /// the asset's 1024px.
  Widget _logoMark() {
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(7),
        child: Image.asset(
          _logoAsset,
          width: _logoSize,
          height: _logoSize,
          cacheWidth: (_logoSize * 4).round(),
          semanticLabel: appName,
        ),
      ),
    );
  }

  /// The "Continue with {venue}" row (issue #55): tapping it opens
  /// [lastVenue]'s menu route exactly as the open button does, using
  /// [VenueSearchController.lastVenueName] for the venue's display name and
  /// passing [VenueSearchController.lastVenueHint] — the name and city the
  /// visit history or the cache knows, never the fallback — to the route.
  Widget _continueRow(
    BuildContext context,
    AppLocalizations l10n,
    VenueRef lastVenue,
  ) {
    final controller = context.read<VenueSearchController>();
    // A pasted menu's id is a hash, not something to show a person.
    final name =
        controller.lastVenueName ??
        (lastVenue.source == MenuSource.scan
            ? l10n.sourceScanOrPaste
            : unnamedVenueName(lastVenue));
    return _linkCard(
      ListTile(
        leading: const Icon(Icons.history),
        // Two lines at most (issue #624): a long name ends in an ellipsis
        // rather than pushing the page down.
        // The name in an isolate of its own direction (issue #636), so a
        // Hebrew name's closing "…" stays at its end in an English
        // sentence.
        title: Text(
          l10n.venueSearchContinueWith(
            isolateContent(name, Directionality.of(context)),
          ),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        onTap: () => _openVenue(lastVenue, hint: controller.lastVenueHint),
      ),
    );
  }
}
