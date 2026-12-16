import 'dart:async';

// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/screens/drinks_guide_screen.dart';
import 'package:ketoclub/services/location/location_service.dart';
import 'package:ketoclub/services/platform/connectivity.dart';
import 'package:ketoclub/services/venue/venue_ref_resolver.dart';
import 'package:ketoclub/services/venue/venue_search_service.dart';
import 'package:ketoclub/state/venue_search_controller.dart';
import 'package:ketoclub/utils/constants.dart';
import 'package:ketoclub/utils/venue_route.dart';
import 'package:ketoclub/widgets/content_direction.dart';
import 'package:ketoclub/widgets/content_width.dart';
import 'package:ketoclub/widgets/failure_copy.dart';
import 'package:ketoclub/widgets/focus_ring.dart';
import 'package:ketoclub/widgets/keto_loader.dart';
import 'package:ketoclub/widgets/location_picker_sheet.dart';
import 'package:ketoclub/widgets/offline_banner.dart';
import 'package:ketoclub/widgets/skeletons.dart';
import 'package:ketoclub/widgets/venue_card.dart';
import 'package:ketoclub/widgets/venue_grid.dart';
import 'package:ketoclub/widgets/website_keyboard.dart';
import 'package:provider/provider.dart';

/// The launcher icon the logo mark shows (declared in `pubspec.yaml`).
const String _logoAsset = 'assets/icon/icon.png';

/// The logo mark's side, in logical pixels.
const double _logoSize = 28;

/// How far past each edge of the screen the Discovery page keeps its venue
/// rows built, in logical pixels (issue #446): about three rows of cards.
/// More than the framework's default 250, so a card just below the fold
/// already has its photo when it scrolls in; bounded, so a list of
/// hundreds still builds a couple of dozen cards, not all of them.
const double _listCacheExtent = 1200;

/// The Discovery screen (issue #40; architecture.md §6.5, §6.6, D13;
/// `phase2_discovery_research.md` §6; `.design/Discovery.dc.html`): a
/// "Looking around" header with a location button, the search field, the
/// filter chips and the venue cards.
///
/// Everything it shows comes from a [VenueSearchController]; this screen
/// does no work of its own beyond passing the UI language — the one
/// [Localizations] resolved, whether from Settings or the device — into
/// each search.
///
/// **The paste path is unchanged.** The field still accepts a Wolt link,
/// a slug or a 10bis id, and the open button below it still pushes
/// `/venue/{source}/{id}` for whatever [VenueSearchController.resolved]
/// holds, as does submitting a pasted link from the keyboard. Anything
/// else typed is a name, searched after a short pause.
///
/// **No location prompt on open.** The permission prompt appears only
/// when the user taps the location button or "Use my location", so it is
/// always something they asked for; until then the screen explains the
/// three ways in (location, name, link).
///
/// **The header's place name** is the nearest result's street address,
/// or "Your location" when the results carry none. The artboard's
/// "Rothschild 22" is the user's own street, which needs reverse
/// geocoding that no anonymous Wolt endpoint provides
/// (`phase2_discovery_research.md` §6) — deferred, not dropped.
///
/// **A place of the user's own choosing (issue #443).** "Choose a
/// location", beside the location button and on the denied and
/// unavailable cards, opens `LocationPickerSheet`: the device's position,
/// or a city from a bundled list. A chosen city is looked around exactly
/// as a position is, names the header, needs no permission, and is
/// restored on the next launch. Since issue #449 the picker also finds a
/// street, on an explicit tap only (D28), and a chosen street is looked
/// around, named and restored the same way. Once there is a position of
/// any kind,
/// the chip row starts with the distance filter, "Any distance" or
/// "Within N km".
///
/// **Card numbers follow D13 as amended by D39**: a score and counts from
/// an analysis cached on the device, for a menu the user opened. No menu
/// is fetched for a card. The *Keto 8+* chip is enabled once some card has
/// numbers, and rules-only numbers carry the rules engine's marker.
///
/// A permanently denied permission (issue #40) also offers "Open Settings",
/// which deep-links to the platform's own permission page through
/// [LocationService.openSettings]; a location service that is off offers
/// "Turn on location", the same call with `servicesOff: true`.
///
/// This screen sits under `AppShell` (`widgets/app_shell.dart`), which
/// supplies the bottom navigation. It was the first tab until the
/// restaurant map took that place (issue #653); it is now a page under the
/// Map tab at [exploreRoutePath], linked from the map's List view and its
/// empty states.
///
/// **The venue list is lazy (issue #446).** The page is one
/// [CustomScrollView]: the header, field and chips in a box sliver, then
/// the cards in a [SliverVenueGrid], which builds only the rows on or near
/// the screen. It was a [Column] of every card, on the assumption that a
/// search answers a few dozen venues; a nearby search answers hundreds,
/// and building, laying out and painting them all — again on every
/// chip tap and keystroke — froze the page for
/// seconds. So a card far below the fold is not in the element tree: a
/// test scrolls to it first, as on the menu screen.
///
/// **In a web browser there is no list (D39, issue #574).** While
/// [VenueSearchController.canListVenues] is false the screen promises
/// nothing a browser cannot do: no location header, picker or chips, and
/// no name search. A line under the title says so, and two cards give the
/// ways that do work, one control each (issue #607): a restaurant's
/// website, whose field takes a link (anything else says it is not a
/// website address), and "Paste or scan a menu" (the Scan tab). A wide
/// window sets them side by side.
class VenueSearchScreen extends StatefulWidget {
  /// Creates the Discovery screen, showing the persistent offline banner
  /// (issue #68) over [connectivity], and reaching the platform's own
  /// settings (issue #40) through [locationService].
  const new({
    required this.connectivity,
    required this.locationService,
    this.backendConfigured = false,
    this.autofocusSearch = false,
    super.key,
  });

  /// Backs the persistent offline banner (issue #68). It checks once, on
  /// screen open — see [OfflineBanner]'s own doc comment.
  final Connectivity connectivity;

  /// Opens the platform's own settings on a permanent denial or a location
  /// service that is off (issue #40). The same instance
  /// `VenueSearchController` reads a position from — `di.dart` and the
  /// tests both pass one [LocationService] to both.
  final LocationService locationService;

  /// Whether this build has a KetoClub backend (issues #330, #331), which
  /// picks the location picker's caption for a street search: what was
  /// typed goes to KetoClub's server and Photon, or to Photon alone (D28).
  /// Explore shows no consent banner (D42, issue #604): using the app
  /// accepts the terms in Settings → About.
  final bool backendConfigured;

  /// Whether the search field takes focus as soon as the screen opens.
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

  /// Whether the field was submitted, in a browser, with text that is not
  /// a link (issue #574): there is no name search to run, so the field
  /// says it wants a website address. Cleared by the next keystroke.
  bool _notAWebsite = false;

  @override
  void initState() {
    super.initState();
    // The controller outlives this screen (issue #233), so a return to the
    // Explore tab puts back what was typed when the user left it.
    _field.text = context.read<VenueSearchController>().input;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      // The cache may have changed since the list arrived: a menu analysed
      // or cleared on another tab (issue #288).
      unawaited(context.read<VenueSearchController>().refreshNumbers());
      // With the language, so the first load can list the venues around a
      // place saved by an earlier launch (issue #443).
      unawaited(
        context.read<VenueSearchController>().load(language: _language),
      );
    });
  }

  @override
  void dispose() {
    _field.dispose();
    _fieldFocus.dispose();
    super.dispose();
  }

  /// The UI language code every search is made in.
  String get _language => Localizations.localeOf(context).languageCode;

  /// Opens [ref]'s menu route. [hint], when the screen already knows the
  /// venue's display name and city (a venue card, the Continue row), rides
  /// along as the route's arguments so the menu header can show them and
  /// the visit history can record them (issue #312): no documented menu
  /// payload names the venue, so without it the header falls back to the
  /// slug.
  ///
  /// On the way back, by the Back arrow, the browser's Back or "Back to
  /// Explore", the numbers are refreshed and so is the Continue row (issue
  /// #636): the menu just left is the one it should name, and it named
  /// none, or the one before, until the tab was left and re-entered.
  void _openVenue(VenueRef ref, {VenueOpenHint? hint}) {
    final controller = context.read<VenueSearchController>();
    unawaited(
      Navigator.pushNamed<Object?>(
        context,
        venueRoutePath(ref),
        arguments: hint ?? const VenueOpenHint(),
      ).then((_) {
        unawaited(controller.refreshNumbers());
        unawaited(controller.load());
      }),
    );
  }

  /// Asks the device where it is and lists the venues around it.
  ///
  /// A refusal or a failure normally shows as a card in the body. While a
  /// list is on screen — typically one around a chosen place (issue #443)
  /// — that card has no room, so a snack bar says why nothing changed
  /// rather than leaving the tap silent.
  Future<void> _locate() async {
    final controller = context.read<VenueSearchController>();
    final result = await controller.locate(language: _language);
    if (mounted && controller.input.isEmpty) _field.clear();
    if (!mounted || !controller.hasSearched) return;
    final l10n = AppLocalizations.of(context)!;
    final message = switch (result) {
      LocationDenied() => l10n.discoveryLocationDeniedTitle,
      LocationUnavailable() => l10n.discoveryLocationUnavailableTitle,
      LocationFound() || null => null,
    };
    if (message == null) return;
    ScaffoldMessenger.maybeOf(context)
        ?.showSnackBar(SnackBar(content: Text(message)));
  }

  /// Opens the location picker (issue #443) and acts on the answer: the
  /// device's own position through [_locate], or the venues around the
  /// place picked from the list or the street a street search found
  /// (issue #449).
  Future<void> _chooseLocation() async {
    final controller = context.read<VenueSearchController>();
    final language = _language;
    final pick = await showLocationPickerSheet(
      context,
      selected: controller.chosenPlace,
      searchStreets: controller.canSearchStreets
          ? (query) => controller.searchStreets(query, language: language)
          : null,
      streetSearchThroughBackend: widget.backendConfigured,
    );
    if (pick == null || !mounted) return;
    switch (pick) {
      case LocationPickDevice():
        await _locate();
      case LocationPickPlace(:final place):
        await controller.choosePlace(place, language: _language);
      case LocationPickStreet(:final street):
        await controller.chooseStreet(street, language: _language);
    }
  }

  /// Opens [ref], which the user pasted as [text]: the link rides along, so
  /// a menu that cannot be opened here can offer it to copy (issue #606).
  ///
  /// In a browser the field is emptied as the link opens (issue #624): it
  /// has been used, and left in place it met the user again on the way
  /// back from a page that could not open it, where the next address
  /// typed was appended to it. Where venues are listed the field is the
  /// search, and keeps what was typed.
  void _openPasted(VenueRef ref, String text) {
    final link = VenueRefResolver.parseUrl(text)?.toString();
    _openVenue(ref, hint: link == null ? null : VenueOpenHint(link: link));
    if (!context.read<VenueSearchController>().canListVenues) _clearSearch();
  }

  void _onSubmitted(String value) {
    final controller = context.read<VenueSearchController>();
    final resolved = controller.resolved;
    if (!controller.canListVenues) {
      // A browser (issue #574): a link opens, a bare domain included; a
      // name has nothing to be searched in.
      if (controller.isExplicitLink && resolved != null) {
        _openPasted(resolved, value);
      } else if (value.trim().isNotEmpty) {
        setState(() => _notAWebsite = true);
      }
      return;
    }
    if (controller.isPaste && resolved != null) {
      _openPasted(resolved, value);
      return;
    }
    controller.search(value, language: _language, immediate: true);
  }

  /// Opens the platform's own settings (issue #40) — the app's permission
  /// page for `servicesOff: false`, the device's location toggle for
  /// `servicesOff: true`. Nothing is shown when the page opens, whether
  /// the user then grants access or backs out again; when it could not be
  /// opened at all — always the case in a browser, which has no settings
  /// page to deep-link to — a snack bar says where to go instead, so the
  /// tap is never silently a no-op (found by the visual audit).
  Future<void> _openSettings({required bool servicesOff}) async {
    final opened = await widget.locationService.openSettings(
      servicesOff: servicesOff,
    );
    if (opened || !mounted) return;
    final l10n = AppLocalizations.of(context)!;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(content: Text(l10n.discoveryOpenSettingsUnavailable)),
    );
  }

  void _clearSearch() {
    _field.clear();
    context.read<VenueSearchController>().clearSearch();
  }

  /// Switches to the Scan tab, where a menu is pasted, photographed or
  /// chosen as a PDF (issue #574): the same replacement a tab tap makes
  /// (`AppShell`), whose `/scan` route this repeats, since `app.dart`'s
  /// route constants sit above this screen.
  void _openScan() {
    Navigator.of(context)
        .pushNamedAndRemoveUntil<Object?>('/scan', (_) => false);
  }

  /// The field's error: in a browser, a link that names nothing or a
  /// submitted name (issue #574); elsewhere, a link that names nothing.
  String? _fieldError(AppLocalizations l10n, VenueSearchController c) {
    if (c.canListVenues) return c.isInvalid ? l10n.venueSearchInvalid : null;
    return c.isInvalid || _notAWebsite ? l10n.venueSearchInvalidWeb : null;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final controller = context.watch<VenueSearchController>();

    return Scaffold(
      body: ContentWidth(
        maxWidth: discoveryMaxWidth,
        child: SafeArea(
          // Slivers, so the venue list builds lazily (issue #446); the
          // page still scrolls as one. Each sliver carries the page's 20px
          // gutters itself.
          child: CustomScrollView(
            scrollCacheExtent: const ScrollCacheExtent.pixels(_listCacheExtent),
            slivers: [
              SliverPadding(
                padding: const EdgeInsetsDirectional.fromSTEB(20, 16, 20, 0),
                sliver: SliverToBoxAdapter(
                  child: _top(context, l10n, controller),
                ),
              ),
              for (final sliver in _body(context, l10n, controller))
                SliverPadding(
                  padding: const EdgeInsetsDirectional.only(start: 20, end: 20),
                  sliver: sliver,
                ),
              const SliverPadding(padding: EdgeInsets.only(bottom: 24)),
            ],
          ),
        ),
      ),
    );
  }

  /// Everything above the list: the offline banner, the header, the logo and
  /// title, the Continue row, the search field, the drinks card and the
  /// chips. One box, built whole: it is a screenful at most.
  Widget _top(
    BuildContext context,
    AppLocalizations l10n,
    VenueSearchController controller,
  ) {
    final resolved = controller.resolved;
    final lastVenue = controller.lastVenue;
    final textTheme = Theme.of(context).textTheme;
    // A browser lists nothing (D39, issue #574): no location header, and
    // the field takes a restaurant's website.
    final listsVenues = controller.canListVenues;
    final field = TextField(
      controller: _field,
      focusNode: _fieldFocus,
      autofocus: widget.autofocusSearch,
      textInputAction: listsVenues
          ? TextInputAction.search
          : TextInputAction.go,
      keyboardType: listsVenues ? TextInputType.text : websiteKeyboardType(),
      // An address is not a word to correct, nor to capitalise.
      autocorrect: listsVenues,
      // In a browser the field holds only an address, which reads left to
      // right in either language (issue #636): in the Hebrew interface it
      // was right-aligned, with the caret drawn before "www" while typing
      // went on at the other end. Where venues are listed it is a name
      // search too, and a Hebrew name keeps the page's direction.
      textDirection: listsVenues ? null : TextDirection.ltr,
      onChanged: (value) {
        if (_notAWebsite) setState(() => _notAWebsite = false);
        controller.search(value, language: _language);
      },
      onSubmitted: _onSubmitted,
      decoration: InputDecoration(
        prefixIcon: Icon(listsVenues ? Icons.search : Icons.link),
        labelText: listsVenues
            ? l10n.venueSearchLabel
            : l10n.venueSearchLabelWeb,
        hintText: listsVenues ? l10n.venueSearchHint : l10n.venueSearchHintWeb,
        hintTextDirection: listsVenues ? null : TextDirection.ltr,
        errorText: _fieldError(l10n, controller),
        // The hint after the first sentence is the useful half; at
        // 390px one line cut it off (issue #481).
        errorMaxLines: 3,
        suffixIcon: controller.isExplicitLink && resolved != null
            ? IconButton(
                icon: const Icon(Icons.arrow_forward),
                tooltip: l10n.venueSearchOpenLink,
                onPressed: () => _openPasted(resolved, _field.text),
              )
            : null,
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Re-checked whenever a search fails or a new one starts, so going
        // offline mid-session shows the banner beside the failure (#700).
        OfflineBanner(
          connectivity: widget.connectivity,
          recheckToken: controller.failure ?? 0,
        ),
        if (listsVenues) ...[
          _header(context, l10n, controller),
          const SizedBox(height: 12),
        ] else
          const SizedBox(height: 8),
        _logoMark(),
        const SizedBox(height: 8),
        // The artboard's 34px serif heading; the screen's title, so a
        // screen reader can jump to it (issue #594).
        Semantics(
          header: true,
          child: Text(
            l10n.discoveryTitle,
            style: textTheme.displaySmall?.copyWith(fontSize: 34, height: 1.08),
          ),
        ),
        if (lastVenue != null) ...[
          const SizedBox(height: 16),
          _continueRow(context, l10n, lastVenue),
        ],
        if (listsVenues) ...[
          const SizedBox(height: 20),
          field,
        ] else ...[
          const SizedBox(height: 16),
          _browserWays(context, l10n, field),
        ],
        // Found before a menu is open (issue #257); hidden while a locate
        // or search is loading so it never sits between the field and the
        // skeletons.
        if (controller.phase == DiscoveryPhase.idle) ...[
          const SizedBox(height: 12),
          _drinksGuideCard(context, l10n),
        ],
        const SizedBox(height: 24),
        if (controller.phase == DiscoveryPhase.idle &&
            controller.failure == null &&
            controller.results.isNotEmpty) ...[
          _chips(l10n, controller),
          const SizedBox(height: 16),
        ],
      ],
    );
  }

  /// What a browser can do instead of a restaurant list (issues #574,
  /// #607): a line saying what it cannot, then one card per way in, each
  /// with its one control — a restaurant's own website, read from [field]
  /// in its card, and a menu pasted, photographed or chosen as a PDF, in
  /// the Scan tab ("Paste or scan a menu"). Nothing on it can be retried,
  /// because nothing on it failed.
  ///
  /// The cards sit side by side, of one height, once the window is
  /// [_waysSideBySideWidth] wide, so a tablet or desktop window is not a
  /// stack of long thin bars (issues #607, #624); one above the other
  /// below that.
  Widget _browserWays(
    BuildContext context,
    AppLocalizations l10n,
    Widget field,
  ) {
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

  /// The narrowest window, in logical pixels, that sets the browser's two
  /// ways in side by side (issues #607, #624): each card, 292px of a 640px
  /// window, then still has room for the website field's label and hint.
  static const double _waysSideBySideWidth = 640;

  /// One way into a menu in a browser (issue #607): [icon] and [title] as
  /// the card's heading, [body] under it, and [action], its one control,
  /// at the bottom. [fill] pushes [action] to the bottom of a card
  /// stretched to its neighbour's height.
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

  /// A card under the search field linking to the offline drinks guide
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

  /// The header: "Looking around {place}" with the location button at its
  /// end once a position exists; before one, an invitation to tap instead
  /// of a "Location not set" that reads as an error (issue #228).
  ///
  /// Beside it sits "Choose a location" (issue #443), which opens the
  /// picker; once a position exists the place name is a second target for
  /// the same sheet.
  ///
  /// The page carries each location action once. While the body shows a
  /// denied or unavailable card, that card owns the retry and the picker
  /// (see [_bodyOwnsLocate]), so the header steps aside rather than repeat
  /// them.
  Widget _header(
    BuildContext context,
    AppLocalizations l10n,
    VenueSearchController controller,
  ) {
    final textTheme = Theme.of(context).textTheme;
    final locating = controller.phase == DiscoveryPhase.locating;
    final invited = controller.position == null;
    if (invited && _bodyOwnsLocate(controller)) return const SizedBox.shrink();
    // Two ways to say where to look (issue #443): the device's position,
    // the filled button, and a place of the user's own choosing beside it.
    final button = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          tooltip: l10n.discoveryChooseLocation,
          icon: const Icon(Icons.edit_location_alt_outlined),
          onPressed: locating ? null : _chooseLocation,
        ),
        // Its own focus overlay is a faint tint on the green fill, so the
        // keyboard focus gets a ring too (issue #699), drawn in the ink
        // colour: one in the theme's primary would vanish into the fill.
        FocusRing(
          borderRadius: BorderRadius.circular(999),
          color: Theme.of(context).colorScheme.onSurface,
          child: IconButton.filled(
            tooltip: l10n.discoveryUseLocation,
            icon: const Icon(Icons.my_location),
            onPressed: locating ? null : _locate,
          ),
        ),
      ],
    );
    if (invited) {
      // The words are a second target for the same tap, hidden from
      // assistive technology so the button is the one named action.
      return Row(
        children: [
          Expanded(
            child: ExcludeSemantics(
              child: InkWell(
                onTap: locating ? null : _locate,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Text(
                    l10n.discoveryLocationInvite,
                    style: textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ),
          ),
          button,
        ],
      );
    }
    // The place is a second target for "Choose a location". Its text is
    // still read out, since it says where the list is from; only the tap
    // is left out of the semantics, so the button is the one named action.
    return Row(
      children: [
        Expanded(
          child: InkWell(
            onTap: locating ? null : _chooseLocation,
            excludeFromSemantics: true,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  // Presentational upper case, as in the artboard; a no-op
                  // on the Hebrew string, which has no case.
                  l10n.discoveryLookingAround.toUpperCase(),
                  style: textTheme.labelSmall?.copyWith(letterSpacing: 1),
                ),
                const SizedBox(height: 2),
                Text(
                  _place(l10n, controller),
                  style: textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        ),
        button,
      ],
    );
  }

  /// Whether [_body] is showing a denied or unavailable card, which
  /// carries its own retry or settings action.
  bool _bodyOwnsLocate(VenueSearchController controller) {
    if (controller.phase != DiscoveryPhase.idle ||
        controller.failure != null ||
        controller.hasSearched) {
      return false;
    }
    final outcome = controller.locationOutcome;
    return outcome is LocationDenied || outcome is LocationUnavailable;
  }

  /// The header's place once a position exists: the chosen place's name
  /// in the UI language (issue #443), or the chosen street's label as the
  /// geocoder wrote it (issue #449), else the address of the nearest venue
  /// of the nearby list, or "Your location" without one. Never a by-name
  /// result's address: that venue may be across town (issue #288).
  String _place(AppLocalizations l10n, VenueSearchController controller) {
    final chosen = controller.chosenPlace;
    if (chosen != null) return chosen.nameFor(_language);
    final street = controller.chosenStreet;
    if (street != null) return street.label;
    for (final venue in controller.nearbyVenues) {
      final address = venue.address;
      if (address != null && address.trim().isNotEmpty) return address;
    }
    return l10n.discoveryAroundYou;
  }

  /// The chip row: *Keto 8+* (always there, disabled with a tooltip until a
  /// card has numbers, D13), *Open now* and the one most common cuisine,
  /// when there is one. The chips combine (issue #231); "Nearby" is the
  /// default order, so it is not one. A horizontally scrollable [Row], as
  /// `CategoryChips` is.
  Widget _chips(AppLocalizations l10n, VenueSearchController controller) {
    final cuisine = controller.topCuisine;
    final active = controller.activeChips;
    final chips = <(DiscoveryChip, String, bool)>[
      (
        DiscoveryChip.ketoEightPlus,
        l10n.discoveryChipKetoEightPlus,
        controller.hasAnyNumbers,
      ),
      (DiscoveryChip.openNow, l10n.discoveryChipOpenNow, true),
      if (cuisine != null)
        (DiscoveryChip.cuisine, VenueCard.cuisineLabel(cuisine), true),
    ];
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          // Distance needs somewhere to measure from (issue #443).
          if (controller.position != null)
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 8),
              child: _distanceChip(l10n, controller),
            ),
          for (final (chip, label, enabled) in chips)
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 8),
              child: _chipWithHint(
                l10n,
                enabled: enabled,
                chip: FilterChip(
                  label: Text(label),
                  selected: enabled && active.contains(chip),
                  onSelected: enabled
                      ? (_) => controller.toggleChip(chip)
                      : null,
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// The distance filter (issue #443): a chip reading "Any distance" or
  /// "Within N km" that opens a menu of [discoveryRadiusOptionsKm], shown
  /// selected while a distance is picked. A menu rather than one chip per
  /// distance, so the row stays short; the choice goes to
  /// [VenueSearchController.setRadius].
  Widget _distanceChip(
    AppLocalizations l10n,
    VenueSearchController controller,
  ) {
    final radius = controller.radiusKm;
    Widget item(int? km) => MenuItemButton(
      // Kept in the layout when unticked, so the labels stay aligned.
      leadingIcon: Visibility.maintain(
        visible: km == radius,
        child: const Icon(Icons.check),
      ),
      onPressed: () => controller.setRadius(km),
      child: Text(
        km == null
            ? l10n.discoveryChipAnyDistance
            : l10n.discoveryChipWithinKm(km),
      ),
    );
    return MenuAnchor(
      menuChildren: [
        item(null),
        for (final km in discoveryRadiusOptionsKm) item(km),
      ],
      builder: (context, menu, _) => FilterChip(
        tooltip: l10n.discoveryChipDistanceTooltip,
        label: Text(
          radius == null
              ? l10n.discoveryChipAnyDistance
              : l10n.discoveryChipWithinKm(radius),
        ),
        selected: radius != null,
        onSelected: (_) => menu.isOpen ? menu.close() : menu.open(),
      ),
    );
  }

  /// [chip] as it is when [enabled]; otherwise wrapped in the tooltip that
  /// says why *Keto 8+* cannot be used yet (the only chip ever disabled).
  Widget _chipWithHint(
    AppLocalizations l10n, {
    required bool enabled,
    required Widget chip,
  }) {
    if (enabled) return chip;
    return Tooltip(message: l10n.discoveryChipKetoEightPlusHint, child: chip);
  }

  /// Everything below the chips, as slivers of the page's scroll view: one
  /// box for any state that is not the list ([_stateBox]), else the
  /// venue cards.
  ///
  /// The cards go in a [SliverVenueGrid], which builds only the rows on or
  /// near the screen (issue #446). A nearby search answers hundreds of
  /// venues; built all at once they froze the page for seconds, and again
  /// on every chip tap and keystroke, since each of those rebuilds this
  /// screen.
  List<Widget> _body(
    BuildContext context,
    AppLocalizations l10n,
    VenueSearchController controller,
  ) {
    // A browser has no list and no state of one: the notice above says
    // what works instead (issue #574).
    if (!controller.canListVenues) return const <Widget>[];
    final around = _nameSearchAround(context, l10n, controller);
    final box = _stateBox(context, l10n, controller);
    if (box != null) {
      return [
        if (around != null) SliverToBoxAdapter(child: around),
        SliverToBoxAdapter(child: box),
      ];
    }
    final visible = controller.visibleResults;
    return [
      if (around != null) SliverToBoxAdapter(child: around),
      SliverVenueGrid(
        itemCount: visible.length,
        itemBuilder: (context, i, photoAspectRatio) => VenueCard(
          venue: visible[i],
          numbers: controller.cardNumbers(visible[i]),
          distanceKm: controller.distanceKmTo(visible[i]),
          photoAspectRatio: photoAspectRatio,
          onTap: () => _openVenue(
            visible[i].ref,
            hint: VenueOpenHint(name: visible[i].name, city: visible[i].city),
          ),
        ),
      ),
    ];
  }

  /// Where a search by name with no location was made (issue #466), above
  /// its results or its "no restaurants" message, with the picker one tap
  /// away; null when there is a position, or no such search on screen.
  Widget? _nameSearchAround(
    BuildContext context,
    AppLocalizations l10n,
    VenueSearchController controller,
  ) {
    final place = controller.nameSearchPlace;
    if (place == null ||
        controller.phase != DiscoveryPhase.idle ||
        controller.failure != null ||
        !controller.hasSearched) {
      return null;
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: InkWell(
        onTap: _chooseLocation,
        child: Text(
          l10n.discoveryNameSearchAround(place.nameFor(_language)),
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ),
    );
  }

  /// What stands in place of the list, by precedence: work in flight, a
  /// failed search, a location that could not be read, the untouched
  /// starting state, no results, or no result passing the filters. Null
  /// when there are cards to show.
  Widget? _stateBox(
    BuildContext context,
    AppLocalizations l10n,
    VenueSearchController controller,
  ) {
    switch (controller.phase) {
      case DiscoveryPhase.locating:
        return _skeletons(l10n.discoveryLocating);
      case DiscoveryPhase.searching:
        return _skeletons(l10n.discoverySearching);
      case DiscoveryPhase.idle:
        break;
    }

    final failure = controller.failure;
    if (failure != null) {
      // A browser's refusal is no network fault and no retry clears it
      // (issue #574): its way out is the Scan tab.
      final inBrowser = failure == VenueSearchFailureReason.blockedByBrowser;
      return _message(
        context,
        icon: inBrowser ? Icons.public : Icons.cloud_off,
        body: venueSearchFailureMessage(failure, l10n),
        actions: [
          if (inBrowser)
            OutlinedButton(
              onPressed: _openScan,
              child: Text(l10n.actionOpenScan),
            )
          else
            OutlinedButton(
              onPressed: () => unawaited(controller.retry()),
              child: Text(l10n.actionRetry),
            ),
        ],
      );
    }

    if (!controller.hasSearched) {
      final outcome = controller.locationOutcome;
      if (outcome is LocationDenied) return _denied(context, l10n, outcome);
      if (outcome is LocationUnavailable) {
        return _unavailable(context, l10n, outcome.reason);
      }
      return _message(
        context,
        icon: Icons.travel_explore,
        title: l10n.discoveryEmptyTitle,
        body: l10n.discoveryEmptyBody,
      );
    }

    if (controller.results.isEmpty) {
      return _message(
        context,
        icon: Icons.search_off,
        title: l10n.discoveryNoResultsTitle,
        body: l10n.discoveryNoResultsBody,
        actions: [
          OutlinedButton(
            onPressed: _clearSearch,
            child: Text(l10n.discoveryClearSearch),
          ),
        ],
      );
    }

    if (controller.visibleResults.isEmpty) {
      return _message(
        context,
        icon: Icons.filter_alt_off,
        body: l10n.discoveryNoChipResults,
      );
    }

    return null;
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

  Widget _denied(
    BuildContext context,
    AppLocalizations l10n,
    LocationDenied outcome,
  ) {
    return _message(
      context,
      icon: Icons.location_disabled,
      title: l10n.discoveryLocationDeniedTitle,
      body: outcome.permanently
          ? l10n.discoveryLocationDeniedForeverBody
          : l10n.discoveryLocationDeniedBody,
      actions: [
        TextButton(
          onPressed: _fieldFocus.requestFocus,
          child: Text(l10n.discoveryTypeNameInstead),
        ),
        TextButton(
          onPressed: _chooseLocation,
          child: Text(l10n.discoveryChooseLocation),
        ),
        if (outcome.permanently)
          OutlinedButton(
            onPressed: () => unawaited(_openSettings(servicesOff: false)),
            child: Text(l10n.discoveryOpenSettings),
          )
        else
          OutlinedButton(onPressed: _locate, child: Text(l10n.actionRetry)),
      ],
    );
  }

  Widget _unavailable(
    BuildContext context,
    AppLocalizations l10n,
    LocationUnavailableReason reason,
  ) {
    final (body, canRetry) = switch (reason) {
      LocationUnavailableReason.servicesOff => (
        l10n.discoveryLocationServicesOff,
        true,
      ),
      LocationUnavailableReason.insecureContext => (
        l10n.discoveryLocationInsecureContext,
        false,
      ),
      LocationUnavailableReason.timeout => (
        l10n.discoveryLocationTimeout,
        true,
      ),
      LocationUnavailableReason.unsupported => (
        l10n.discoveryLocationUnsupported,
        false,
      ),
    };
    return _message(
      context,
      icon: Icons.location_off,
      title: l10n.discoveryLocationUnavailableTitle,
      body: body,
      actions: [
        TextButton(
          onPressed: _fieldFocus.requestFocus,
          child: Text(l10n.discoveryTypeNameInstead),
        ),
        TextButton(
          onPressed: _chooseLocation,
          child: Text(l10n.discoveryChooseLocation),
        ),
        if (reason == LocationUnavailableReason.servicesOff)
          OutlinedButton(
            onPressed: () => unawaited(_openSettings(servicesOff: true)),
            child: Text(l10n.discoveryTurnOnLocation),
          ),
        if (canRetry)
          OutlinedButton(onPressed: _locate, child: Text(l10n.actionRetry)),
      ],
    );
  }

  /// A locate or a search in flight (issues #63, #450, #451): the orbit —
  /// a steak, an egg and a lettuce leaf going round — saying [label], with
  /// a line of kitchen talk under it, over three [VenueCardSkeleton]s
  /// shaped like the cards about to load, a light sweeping across them.
  ///
  /// A screen reader hears [label] once, from the [KetoLoader]; the cards
  /// are decoration. Laid out in the cards' own [VenueGrid] (issue #222),
  /// so a wide window shows a row of them.
  Widget _skeletons(String label) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Center(child: KetoLoader(status: label)),
        const SizedBox(height: 24),
        ExcludeSemantics(
          child: VenueGrid(
            itemCount: 3,
            itemBuilder: (context, i, photoAspectRatio) =>
                VenueCardSkeleton(photoAspectRatio: photoAspectRatio),
          ),
        ),
      ],
    );
  }

  /// An icon, an optional [title], [body] and a row of [actions]: the
  /// shape of every non-list state on this screen.
  Widget _message(
    BuildContext context, {
    required IconData icon,
    required String body,
    String? title,
    List<Widget> actions = const <Widget>[],
  }) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 40, color: theme.colorScheme.onSurfaceVariant),
        const SizedBox(height: 12),
        if (title != null) ...[
          Text(title, style: theme.textTheme.titleMedium),
          const SizedBox(height: 6),
        ],
        Text(body, style: theme.textTheme.bodyMedium),
        if (actions.isNotEmpty) ...[
          const SizedBox(height: 12),
          Wrap(spacing: 8, runSpacing: 8, children: actions),
        ],
      ],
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
