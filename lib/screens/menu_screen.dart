import 'dart:async';

// `MenuController` also names a widget in Flutter's own menu-anchor API;
// hidden here so this file's own `MenuController` (state/menu_controller.dart)
// resolves without ambiguity.
// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart' hide MenuController;
import 'package:flutter/services.dart';
import 'package:intl/intl.dart' hide TextDirection;
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/models/analysis.dart';
import 'package:ketoclub/models/diet_profile.dart';
import 'package:ketoclub/models/dish_report.dart';
import 'package:ketoclub/models/failures.dart';
import 'package:ketoclub/models/menu.dart';
import 'package:ketoclub/models/menu_facts_failure.dart';
import 'package:ketoclub/models/place.dart';
import 'package:ketoclub/models/scanned_menu.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/screens/diet_preferences_screen.dart';
import 'package:ketoclub/screens/name_place_screen.dart';
import 'package:ketoclub/screens/waiter_card_sheet.dart';
import 'package:ketoclub/services/community/report_client.dart';
import 'package:ketoclub/services/platform/connectivity.dart';
import 'package:ketoclub/services/platform/external_link_opener.dart';
import 'package:ketoclub/services/platform/menu_sharer.dart';
import 'package:ketoclub/services/platform/screen_brightness.dart';
import 'package:ketoclub/services/venue/venue_ref_resolver.dart';
import 'package:ketoclub/state/account_controller.dart';
import 'package:ketoclub/state/diet_preferences_controller.dart';
import 'package:ketoclub/state/dish_confirmation_controller.dart';
import 'package:ketoclub/state/menu_controller.dart';
import 'package:ketoclub/state/name_place_controller.dart';
import 'package:ketoclub/state/place_memory_controller.dart';
import 'package:ketoclub/state/scan_improvement_watcher.dart';
import 'package:ketoclub/state/scanned_pages_registry.dart';
import 'package:ketoclub/theme/app_typography.dart';
import 'package:ketoclub/theme/verdict_colors.dart';
import 'package:ketoclub/utils/constants.dart';
import 'package:ketoclub/utils/dish_cap.dart';
import 'package:ketoclub/utils/menu_name.dart' show ScanOrigin;
import 'package:ketoclub/utils/menu_share_text.dart';
import 'package:ketoclub/utils/remembered_line.dart';
import 'package:ketoclub/utils/text_normaliser.dart';
import 'package:ketoclub/utils/venue_route.dart';
import 'package:ketoclub/widgets/analysis_progress_row.dart';
import 'package:ketoclub/widgets/app_notice.dart';
import 'package:ketoclub/widgets/app_sheet.dart';
import 'package:ketoclub/widgets/category_chips.dart';
import 'package:ketoclub/widgets/content_direction.dart';
import 'package:ketoclub/widgets/content_width.dart';
import 'package:ketoclub/widgets/control_semantics.dart';
import 'package:ketoclub/widgets/diet_menu_copy.dart';
import 'package:ketoclub/widgets/diet_menu_widgets.dart';
import 'package:ketoclub/widgets/diet_profile_copy.dart';
import 'package:ketoclub/widgets/dish_card.dart';
import 'package:ketoclub/widgets/dish_confirmation_copy.dart';
import 'package:ketoclub/widgets/dish_feedback_sheet.dart';
import 'package:ketoclub/widgets/dish_report_sheet.dart';
import 'package:ketoclub/widgets/engine_chip.dart';
import 'package:ketoclub/widgets/failure_copy.dart';
import 'package:ketoclub/widgets/fetch_failure_action.dart';
import 'package:ketoclub/widgets/keto_loader.dart';
import 'package:ketoclub/widgets/keto_score_badge.dart';
import 'package:ketoclub/widgets/keyboard_menu_focus.dart';
import 'package:ketoclub/widgets/menu_filters_row.dart';
import 'package:ketoclub/widgets/menu_name_copy.dart';
import 'package:ketoclub/widgets/menu_search_field.dart';
import 'package:ketoclub/widgets/note_editor_sheet.dart';
import 'package:ketoclub/widgets/offline_banner.dart';
import 'package:ketoclub/widgets/pass_code_sheet.dart';
import 'package:ketoclub/widgets/rename_menu_dialog.dart';
import 'package:ketoclub/widgets/restaurant_notices_row.dart';
import 'package:ketoclub/widgets/rules_reason_banner.dart';
import 'package:ketoclub/widgets/scanned_page_chips.dart';
import 'package:ketoclub/widgets/scanned_page_header.dart';
import 'package:ketoclub/widgets/scanned_pages_sheet.dart';
import 'package:ketoclub/widgets/sign_in_sheet.dart';
import 'package:ketoclub/widgets/skeletons.dart';
import 'package:ketoclub/widgets/verdict_counter_tiles.dart';
import 'package:provider/provider.dart';

/// The narrowest window, in logical pixels, at which a loaded menu is laid
/// out in two panes: the header, the tiles, the Filters row and the
/// category chips pinned beside a dish list that scrolls on its own
/// (issue #225, architecture.md §6.6). The same width Explore stops
/// growing at (`discoveryMaxWidth`).
const double menuTwoPaneMinWidth = 1080;

/// The widest the two-pane menu grows (issue #225): the [ContentWidth] cap
/// the menu route passes in place of [contentMaxWidth] at
/// [menuTwoPaneMinWidth] and above.
const double menuTwoPaneMaxWidth = 1200;

/// How old a cached copy must be before the menu screen says it is
/// "Showing the menu saved on …" (issue #486). Younger copies are what any
/// fetch would show, and the source line already gives their age; a
/// failed refresh shows the line whatever the age.
const Duration cachedNoticeMinAge = Duration(hours: 1);

/// How long Try again on a page that could not open the menu shows the
/// loader at least (issue #637), so a failure that returns at once still
/// reads as a fresh attempt.
const Duration fetchRetryMinimumWait = Duration(milliseconds: 500);

/// The bucketed "time ago" phrase for [fetchedAt] relative to [now]
/// (issue #29's persistent source line): "just now" under a minute, then
/// the coarsest whole unit that fits — minutes, then hours, then days —
/// the way a person reads a timestamp rather than as raw seconds. [now] is
/// a parameter, not `DateTime.now()` read internally, purely so a caller
/// (or a test) controls it explicitly; this file still injects no `Clock`
/// dependency anywhere, matching `MenuController`'s own choice not to.
///
/// A [fetchedAt] slightly in the future — clock skew, not a real case —
/// reads as "just now" rather than a negative duration, since
/// [Duration.inMinutes] on a negative difference is itself negative and
/// so already less than 1.
String _ageLabel(DateTime fetchedAt, DateTime now, AppLocalizations l10n) {
  final elapsed = now.difference(fetchedAt);
  if (elapsed.inMinutes < 1) return l10n.ageJustNow;
  if (elapsed.inHours < 1) return l10n.ageMinutes(elapsed.inMinutes);
  if (elapsed.inDays < 1) return l10n.ageHours(elapsed.inHours);
  return l10n.ageDays(elapsed.inDays);
}

/// The definition text of one [verdictDefinitionsFor] line, stripped of
/// its leading `verdictName — ` prefix. Returns the whole line, trimmed,
/// when no em dash is present, rather than failing — this is display
/// text, not a value anything downstream depends on being exact.
String _definitionTextFrom(String line) {
  final dashIndex = line.indexOf('—');
  return dashIndex == -1 ? line.trim() : line.substring(dashIndex + 1).trim();
}

/// The menu header's title (issue #609): the one name the menu goes by,
/// the same the tab, the app bar and the Recent list show.
const Key menuHeaderTitleKey = ValueKey<String>('menuHeaderTitle');

/// How many lines the menu header's title may take (issue #625): a name
/// made of a pasted menu's first two dishes ran to four lines of the 28px
/// title type on a phone. Past two it ends in an ellipsis.
const int menuHeaderTitleMaxLines = 2;

/// The classified menu screen: a header naming the venue and its keto
/// score, the persistent "{platform} · {age}" source line, the three
/// verdict counter tiles that double as the filter, a collapsed Filters
/// row over the search and the legend (issue #234), the
/// engine chip, dish cards, and the unclassified section (architecture.md
/// §6.6, issue #29).
///
/// Reads its [MenuController] from `provider` and loads [ref] once, after
/// the first frame, so the initial build never itself triggers I/O. A
/// failed fetch leaves the raw menu unrendered and offers a retry; a
/// failed analysis never does — the raw menu is still shown, per
/// architecture.md §6.6's "a failed analysis must not cost the user the
/// menu".
///
/// The app bar carries the Settings action once a menu is on screen: the
/// analysis notices on this screen may name Settings as the way out, so it
/// must be reachable from here without first going back. A page that
/// could not open the menu carries no actions at all (issue #606).
class MenuScreen extends StatefulWidget {
  /// Creates a screen that loads and classifies the menu for [ref].
  const new({
    required this.ref,
    required this.screenBrightness,
    required this.connectivity,
    required this.externalLinkOpener,
    required this.menuSharer,
    this.hint,
    this.scannedPages,
    this.namePlaceServices,
    this.reportClient = const NoReportClient(),
    super.key,
  });

  /// What the "Which restaurant is this?" step searches and checks with
  /// (issue #651). With them, a scanned, pasted or website menu that this
  /// build could put on the map shows a card that opens the step; null
  /// offers no step.
  final NamePlaceServices? namePlaceServices;

  /// Sends a report that a dish was marked wrong (issue #543); one that is
  /// not configured hides the flag on every dish.
  final ReportClient reportClient;

  /// Which venue, on which platform, to load a menu for.
  final VenueRef ref;

  /// What the screen that opened this one already knew about the venue
  /// (the Continue row, a Recent row, a map card; issue #312),
  /// or null on a deep link.
  ///
  /// Its name is shown in the header when the menu itself names no venue
  /// — which no documented Wolt payload does — ahead of the name the visit
  /// history remembers and the slug in words ([unnamedVenueName]). Its city
  /// joins the source line. [MenuController.open] records both in the
  /// visit history.
  final VenueOpenHint? hint;

  /// Raises the screen brightness while the Waiter Card is open, so the
  /// card stays readable across a restaurant table, and restores it on
  /// close. A no-op on web, chosen in `di.dart` (architecture.md §6.6).
  final ScreenBrightness screenBrightness;

  /// Backs the persistent offline banner (issue #68).
  final Connectivity connectivity;

  /// Opens the venue's own page on its platform when the "open on
  /// {platform}" action beside the source line is tapped (issue #53).
  final ExternalLinkOpener externalLinkOpener;

  /// Shares [MenuShareText.build]'s summary of the green and yellow
  /// dishes when the app bar's share action is tapped (issue #54).
  final MenuSharer menuSharer;

  /// The pages recent scans were read from, in memory only (issue #89).
  /// When it holds pages for a [MenuSource.scan] [ref], the header names
  /// the menu as read from those pages and offers "View pages";
  /// otherwise — a pasted menu, a scan from an earlier run, or null — the
  /// header reads as a pasted menu, as it did before scanning existed.
  final ScannedPagesRegistry? scannedPages;

  @override
  State<MenuScreen> createState() => _MenuScreenState();
}

/// The entries of the menu app bar's overflow menu (issue #238).
enum _MenuOverflowAction {
  /// Shares the menu's green and yellow dishes as text.
  share,

  /// Names a scanned menu (issue #315).
  rename,
}

class _MenuScreenState extends State<MenuScreen> {
  /// Whether the verdict legend (issue #17, §"WHAT TO BUILD" item 5) is
  /// expanded.
  ///
  /// Local UI state, not persisted and not part of [MenuController]: it
  /// says nothing about the menu itself, only about this screen's
  /// disclosure widget — the same reasoning that kept the collapsed red
  /// group's expansion flag local before issue #29 replaced that group
  /// with [MenuFilter.redOnly].
  bool _legendExpanded = false;

  /// Whether the Filters row (issue #234) — the search field and the
  /// legend — is expanded. Local UI state for the same
  /// reason as [_legendExpanded]; collapsed by default so the first dish
  /// card is on screen when the menu opens.
  bool _filtersExpanded = false;

  /// Whether the restaurant's own notices (issue #445) are shown
  /// under their one line. Local UI state, as [_filtersExpanded];
  /// collapsed by default, since a notice is not a dish.
  bool _restaurantNoticesExpanded = false;

  /// Bumped on every retry action on this screen — the failed-fetch
  /// retry, the [RulesReasonBanner] retry, and pull-to-refresh — so the
  /// [OfflineBanner] above the body re-checks connectivity exactly when
  /// this screen makes a fresh attempt (issue #68). [Connectivity
  /// .isOnline] is a one-shot check, not a stream, so nothing else would
  /// tell that banner a retry just happened.
  int _recheckToken = 0;

  /// Whether the fetch-failure page's Try again is still holding the
  /// loader up (issue #637): a failure that comes back at once left the
  /// page identical a frame later, so the button looked dead. Set for
  /// [fetchRetryMinimumWait] by [_holdRetry].
  bool _retryHeld = false;

  /// Ends [_retryHeld]; cancelled when the screen goes.
  Timer? _retryHold;

  /// Scrolls the loaded-menu list for [_scrollToCategory] (issue #51).
  final ScrollController _scrollController = ScrollController();

  /// The loaded-menu list's top padding, above [_header].
  static const double _listTopPadding = 8;

  /// Whether the loaded-menu list has scrolled the [_header] out from
  /// under the app bar, so the bar shows the venue name as its title
  /// (issue #237). A notifier rather than a [State] field, so crossing
  /// that line rebuilds the title alone, not the whole dish list.
  final ValueNotifier<bool> _headerScrolledPast = ValueNotifier<bool>(false);

  /// Wraps [_header], so [_updateHeaderScrolledPast] can read its height.
  final GlobalKey _headerKey = GlobalKey();

  /// Whether the last build laid the loaded menu out in two panes (issue
  /// #225); kept so [_updateHeaderScrolledPast] can tell.
  bool _twoPane = false;

  /// The side pane's width in the two-pane layout (issue #225): the
  /// 390px artboard's column, so the header, the tiles and the chips keep
  /// the proportions they were drawn at.
  static const double _sidePaneWidth = 380;

  /// The stable [GlobalKey] for each category header currently or
  /// previously shown, keyed by category name and which header of that
  /// name it is — see [_categoryKeyFor] (issues #51, #286).
  final Map<(String, int), GlobalKey> _categoryKeys =
      <(String, int), GlobalKey>{};

  /// The watcher of the open menu's better answer and the controller it
  /// tells whether the rest of the dishes are still being checked
  /// ([_syncSecondPass], issue #605); null until the first frame, and
  /// when no watcher is provided.
  ScanImprovementWatcher? _secondPassWatcher;
  MenuController? _secondPassController;

  /// What the person keeps about this restaurant on the device (issue
  /// #655): the like, the marked dishes, the usual order. Read in [build];
  /// null when no [PlaceMemoryController] is provided, which hides all of
  /// it.
  PlaceMemoryController? _memory;

  /// How many diners each dish worked for, shared through Komeet's
  /// backend (issue #656). Read in [build]; null when no
  /// [DishConfirmationController] is provided, which hides the counts and
  /// the share switch.
  DishConfirmationController? _confirmations;

  /// The dishes reported from this screen (issue #543), by id: each once.
  /// Kept while the menu is open only.
  final Set<String> _reportedDishes = <String>{};

  /// What a card's flag calls, or null when nothing can be sent.
  ValueChanged<DishRow>? get _onReportDish => widget.reportClient.isConfigured
      ? (row) => unawaited(_reportDish(row))
      : null;

  /// Opens the report sheet for [row]. The restaurant is named only for a
  /// menu on the map ([confirmationTarget]): one the person kept to
  /// themselves is reported by the dish's words alone (D103).
  Future<void> _reportDish(DishRow row) async {
    final messenger = ScaffoldMessenger.of(context);
    final l10n = AppLocalizations.of(context)!;
    final menu = context.read<MenuController>();
    final restaurant = confirmationTarget(
      menu.ref,
      place: menu.place,
      placeShared: menu.placeShared,
    );
    final sent = await showDishReportSheet(
      context,
      row: row,
      send: (reason, contains) => widget.reportClient.reportDish(
        DishReport.ofRow(
          row,
          reason: reason,
          restaurant: restaurant,
          contains: contains,
        ),
      ),
    );
    if (!sent || !mounted) return;
    setState(() => _reportedDishes.add(row.dish.id));
    messenger.showSnackBar(SnackBar(content: Text(l10n.reportSent)));
  }

  /// The menu and the confirmations [_syncConfirmationTarget] keeps in
  /// step; null until the first frame.
  MenuController? _confirmationsMenu;
  DishConfirmationController? _confirmationsFollower;

  /// Heard directly, not only through the menu: a menu still being judged
  /// says nothing when the choice changes.
  DietPreferencesController? _confirmationsDiet;

  /// Tells the [DishConfirmationController] which stored menu the open one
  /// is ([confirmationTarget], issue #656), whenever the menu, its place or
  /// whether it is shared changes. The same target again reads nothing.
  ///
  /// The counts are keto's alone (D110): under any other preferences there is
  /// no target, so none is asked for, shown or added to.
  void _syncConfirmationTarget() {
    final menu = _confirmationsMenu;
    final confirmations = _confirmationsFollower;
    if (menu == null || confirmations == null) return;
    unawaited(
      confirmations.follow(
        menu.judgedByPreferences
            ? null
            : confirmationTarget(
                menu.ref,
                place: menu.place,
                placeShared: menu.placeShared,
              ),
      ),
    );
  }

  /// Tells the controller whether the job judging the dishes past the
  /// server's limit is still followed (D38, issue #605), so the tiles and
  /// the score leave out the verdicts it may change, and the dish cards
  /// mark them, by one rule ([MenuController.checkingRest]).
  void _syncSecondPass() {
    final watcher = _secondPassWatcher;
    _secondPassController?.followSecondPass(
      following: watcher != null && watcher.improving,
    );
  }

  @override
  void dispose() {
    _retryHold?.cancel();
    _secondPassWatcher?.removeListener(_syncSecondPass);
    _confirmationsMenu?.removeListener(_syncConfirmationTarget);
    _confirmationsDiet?.removeListener(_syncConfirmationTarget);
    _scrollController
      ..removeListener(_updateHeaderScrolledPast)
      ..dispose();
    _headerScrolledPast.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_updateHeaderScrolledPast);
    // Deferred to after the first frame, so building this screen never
    // itself starts the fetch — a widget's build method must stay free of
    // side effects.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final controller = context.read<MenuController>();
      final watcher = context.read<ScanImprovementWatcher?>();
      // On the device only (issue #655); nothing to fetch.
      unawaited(context.read<PlaceMemoryController?>()?.load(widget.ref));
      _secondPassController = controller;
      _secondPassWatcher = watcher?..addListener(_syncSecondPass);
      // Counts only of a menu on the map (issue #656); nothing is asked
      // until the open menu is one.
      _confirmationsFollower = context.read<DishConfirmationController?>();
      if (_confirmationsFollower != null) {
        _confirmationsMenu = controller..addListener(_syncConfirmationTarget);
        _confirmationsDiet = context.read<DietPreferencesController?>()
          ?..addListener(_syncConfirmationTarget);
      }
      unawaited(
        controller.open(widget.ref, hint: widget.hint).then((_) {
          // Once the first answer is on screen, follow the job judging the
          // dishes past the server's limit, if any (D38).
          final ref = controller.ref;
          if (!mounted || watcher == null) return;
          if (ref == null || controller.menu == null) return;
          unawaited(
            watcher.watch(
              ref,
              onImproved: controller.adoptImprovement,
              dishesJob: controller.dishesJob,
            ),
          );
        }),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final controller = context.watch<MenuController>();
    _memory = context.watch<PlaceMemoryController?>();
    _confirmations = context.watch<DishConfirmationController?>();
    // The share action needs at least one green or yellow dish to build a
    // non-empty summary from (issue #54); a failed or not-yet-run analysis
    // — where every count below reads 0 — hides it rather than sharing an
    // empty card.
    // Any green or yellow dish, drinks included: the counts are food only
    // (D21), but a card of safe drinks is still worth sharing.
    final analysis = controller.analysis;
    final shareMenu = controller.menu;
    final canShare =
        analysis is MenuAnalysed &&
        shareMenu != null &&
        MenuShareText.hasContent(shareMenu, analysis);
    return Scaffold(
      // Over the column, not at the window's edges: on a desktop the Back
      // button and the actions sat 1200px apart (issue #593).
      appBar: ContentAppBar(
        maxWidthFor: (width) =>
            _columnWidth(twoPane: _isTwoPane(width, controller)),
        appBar: _appBar(context, l10n, controller, canShare: canShare),
      ),
      // The window's width, not the capped column's, decides the layout:
      // the cap itself depends on it (issue #225).
      body: LayoutBuilder(
        builder: (context, constraints) {
          final twoPane = _isTwoPane(constraints.maxWidth, controller);
          _syncTwoPane(twoPane);
          return ContentWidth(
            maxWidth: _columnWidth(twoPane: twoPane),
            child: Column(
              children: [
                OfflineBanner(
                  connectivity: widget.connectivity,
                  // A failed fetch re-checks too (issue #700): the device
                  // may have gone offline after this screen opened.
                  recheckToken: (_recheckToken, controller.fetchFailure),
                  // The column has no side padding of its own; inset as
                  // the menu's content is (R5 T19).
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 4),
                ),
                Expanded(
                  child: _body(context, l10n, controller, twoPane: twoPane),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  /// Whether a window [width] wide lays a loaded menu out in two panes
  /// (issue #225): the body and the app bar above it ask the same question.
  static bool _isTwoPane(double width, MenuController controller) =>
      width >= menuTwoPaneMinWidth && controller.totalDishCount > 0;

  /// The column the body is capped at, and the app bar lined up with.
  static double _columnWidth({required bool twoPane}) =>
      twoPane ? menuTwoPaneMaxWidth : contentMaxWidth;

  /// The menu's app bar: the venue name once the header has scrolled under
  /// it, the Settings action and the overflow.
  ///
  /// With no menu there are no actions (issue #606): a page that could
  /// not open the menu has nothing to share or rename, and Settings
  /// changes nothing about why it could not. It is titled here instead,
  /// by what went wrong ([fetchFailureTitle], issue #623).
  AppBar _appBar(
    BuildContext context,
    AppLocalizations l10n,
    MenuController controller, {
    required bool canShare,
  }) {
    final failure = controller.fetchFailure;
    final failureTitle =
        controller.menu == null && failure != null && !_retryHeld
        ? fetchFailureTitle(failure, l10n)
        : null;
    return AppBar(
      // The venue name, once the body header has scrolled under the bar
      // (issue #237); the theme's `scrolledUnderElevation: 0` still
      // keeps the bar flat over the list (audit G2).
      title: controller.menu == null
          ? (failureTitle == null ? null : Text(failureTitle))
          : ValueListenableBuilder<bool>(
              valueListenable: _headerScrolledPast,
              builder: (context, scrolledPast, _) => scrolledPast
                  ? _appBarName(context, _displayName(controller, l10n))
                  : const SizedBox.shrink(),
            ),
      actions: [
        if (controller.menu != null && _memory != null)
          _likeButton(l10n, controller, _memory!),
        if (controller.menu != null)
          IconButton(
            icon: const Icon(Icons.settings),
            tooltip: l10n.actionOpenSettings,
            onPressed: () => Navigator.pushNamed(context, '/settings'),
          ),
        // The overflow holds "Share" (since the drinks guide moved to
        // Explore, issue #257) and, for a scanned menu, "Rename" (issue
        // #315), so with neither it is hidden rather than opening an
        // empty menu.
        //
        // Opened from the keyboard, its first item takes the focus (R5
        // T13), so a screen reader announces it and the arrow keys move.
        if (controller.menu != null && (canShare || controller.canRename))
          KeyboardMenuFocus(
            builder: (context, focusFirst) =>
                PopupMenuButton<_MenuOverflowAction>(
                  tooltip: l10n.actionMoreMenuOptions,
                  onSelected: (action) => switch (action) {
                    _MenuOverflowAction.share => unawaited(
                      _shareMenu(controller),
                    ),
                    _MenuOverflowAction.rename => unawaited(
                      _renameMenu(context, controller),
                    ),
                  },
                  itemBuilder: (context) => [
                    if (canShare)
                      PopupMenuItem(
                        value: _MenuOverflowAction.share,
                        child: focusFirst(Text(l10n.actionShareMenu)),
                      ),
                    if (controller.canRename)
                      PopupMenuItem(
                        value: _MenuOverflowAction.rename,
                        child: canShare
                            ? Text(l10n.menuRenameAction)
                            : focusFirst(Text(l10n.menuRenameAction)),
                      ),
                  ],
                ),
          ),
      ],
    );
  }

  /// The heart in the app bar (issue #655): likes this restaurant, or
  /// stops liking it, on the device only. Filled and in the red verdict's
  /// colour while liked, and announced as a toggle.
  Widget _likeButton(
    AppLocalizations l10n,
    MenuController controller,
    PlaceMemoryController memory,
  ) {
    final liked = memory.liked;
    final label = liked ? l10n.myPlacesUnlikeAction : l10n.myPlacesLikeAction;
    void toggle() => unawaited(
      memory.toggleLiked(
        name: _realName(controller),
        city: controller.historyCity ?? widget.hint?.city,
      ),
    );
    return ControlSemantics(
      label: label,
      toggled: liked,
      onTap: toggle,
      child: IconButton(
        icon: Icon(
          liked ? Icons.favorite : Icons.favorite_border,
          color: liked ? VerdictColors.of(context).red.ink : null,
        ),
        tooltip: label,
        onPressed: toggle,
      ),
    );
  }

  /// The restaurant's own name, when anything names it: the menu, the
  /// visit history or the opener; null for a menu called only by its
  /// first dishes or its address, which My places names its own way.
  String? _realName(MenuController controller) =>
      controller.venueName ?? controller.historyName ?? widget.hint?.name;

  /// The menu's [name] in the app bar, on one line (issue #237).
  ///
  /// Laid out in the name's own direction, as the body header's is (issue
  /// #638): a Hebrew name in the English UI is cut after the last word
  /// shown, with the dots there, not before its first word.
  ///
  /// At 20px, not the bar's own 30: beside three icons on a phone that cut
  /// a 16-letter name after its second word (#799).
  static Widget _appBarName(BuildContext context, String name) => Text(
    name,
    maxLines: 1,
    style: AppTypography.displayStyle(
      size: 20,
      color: Theme.of(context).colorScheme.onSurface,
    ),
    overflow: TextOverflow.ellipsis,
    textDirection: contentDirection(name, Directionality.of(context)),
  );

  /// Records whether the body is laid out in two panes (issue #225) and,
  /// when that just changed, re-derives [_headerScrolledPast] after the
  /// frame: the list it was measured on is not the list now shown.
  void _syncTwoPane(bool twoPane) {
    if (twoPane == _twoPane) return;
    _twoPane = twoPane;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _updateHeaderScrolledPast();
    });
  }

  /// Sets [_headerScrolledPast] from the list's offset: past once the
  /// list's top padding and the whole [_header] are above the viewport.
  ///
  /// A [ListView] builds lazily, so a header scrolled far enough away has
  /// no render box left to measure; any offset above zero then means it
  /// is gone.
  ///
  /// Always false in two panes (issue #225): the header is pinned in the
  /// side pane there and never scrolls under the bar.
  void _updateHeaderScrolledPast() {
    if (_twoPane) {
      _headerScrolledPast.value = false;
      return;
    }
    if (!_scrollController.hasClients) return;
    final offset = _scrollController.offset;
    final box = _headerKey.currentContext?.findRenderObject();
    _headerScrolledPast.value = box is RenderBox && box.hasSize
        ? offset >= _listTopPadding + box.size.height
        : offset > 0;
  }

  /// Builds [MenuShareText.build]'s summary of [controller]'s current
  /// green and yellow dishes and hands it to `widget.menuSharer` (issue
  /// #54).
  ///
  /// Where no share sheet can be shown ([ShareOutcome.unavailable], a
  /// browser with no Web Share, say), the summary is copied to the
  /// clipboard instead and a snack bar says so, or says that copying failed
  /// too (issue #586): a Share that does nothing visible reads as broken.
  /// A dismissed sheet is the user's choice and gets nothing.
  ///
  /// A no-op when [MenuController.menu] or [MenuController.analysis] is
  /// not in the shape [build]'s `canShare` check already requires before
  /// this action is even shown — defensive only, since a listener could in
  /// principle rebuild between that check and a tap reaching here, but no
  /// test exercises it. The venue name follows the same fallback [_header]
  /// uses, so the shared text names the venue exactly as the header does.
  ///
  /// The preferences and the safety wording go with it (#930), in the menu's
  /// language as the rest of the text: whoever reads it sees no screen.
  Future<void> _shareMenu(MenuController controller) async {
    final menu = controller.menu;
    final analysis = controller.analysis;
    if (menu == null || analysis is! MenuAnalysed) return;
    final l10n = AppLocalizations.of(context)!;
    final messenger = ScaffoldMessenger.of(context);
    final menuL10n = lookupAppLocalizations(
      Locale(MenuShareText.languageOf(menu)),
    );
    final text = MenuShareText.build(
      venueName: _displayName(controller, l10n),
      menu: menu,
      analysis: analysis,
      preferences: <String>[
        for (final profile in controller.dietProfiles)
          dietProfileName(menuL10n, profile),
      ],
      safety: _safetyText(menuL10n, controller),
    );
    final outcome = await widget.menuSharer.shareText(text);
    if (outcome != ShareOutcome.unavailable) return;
    var copied = true;
    try {
      await Clipboard.setData(ClipboardData(text: text));
    } on Exception {
      copied = false;
    }
    messenger.showSnackBar(
      SnackBar(
        content: Text(copied ? l10n.menuShareCopied : l10n.menuShareFailed),
      ),
    );
  }

  /// The screen body for the controller's current state: loading, a
  /// failed fetch, or a loaded menu (architecture.md §6.6).
  ///
  /// [twoPane] lays a loaded menu out in two panes (issue #225).
  Widget _body(
    BuildContext context,
    AppLocalizations l10n,
    MenuController controller, {
    required bool twoPane,
  }) {
    final menu = controller.menu;
    if (menu == null) {
      final failure = controller.fetchFailure;
      if (failure == null || _retryHeld) return _fetchingSkeleton(l10n);
      return _fetchFailureView(context, l10n, controller, failure);
    }
    return _loadedView(context, l10n, controller, menu, twoPane: twoPane);
  }

  /// [LoadPhase.fetching] (issues #63, #451): a [KetoLoaderStrip] saying
  /// [l10n]'s `menuLoading` ("Reading the menu…"), the small loader and a
  /// line of kitchen talk beside it, over three [DishCardSkeleton]s shaped
  /// like the dishes about to load, a light sweeping across them.
  ///
  /// A screen reader hears `menuLoading` once, from the strip; the cards
  /// are decoration.
  Widget _fetchingSkeleton(AppLocalizations l10n) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          KetoLoaderStrip(status: l10n.menuLoading),
          const SizedBox(height: 12),
          const ExcludeSemantics(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                DishCardSkeleton(),
                SizedBox(height: 12),
                DishCardSkeleton(),
                SizedBox(height: 12),
                DishCardSkeleton(),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// A failed fetch: an icon, the restaurant's name when anything names
  /// it, [fetchFailureMessage], and the ways out [failure] calls for — a
  /// [FetchFailureAction] retries the same fetch where that can help,
  /// opens the Scan tab, offers the link to copy when there is one
  /// ([_failureLink]) and goes back to the tab the menu was opened from,
  /// Explore or Scan (issues #68, #575, #598, #606, #623).
  ///
  /// The page's title, what went wrong, sits in the app bar ([_appBar]);
  /// the name here is a heading under it.
  Widget _fetchFailureView(
    BuildContext context,
    AppLocalizations l10n,
    MenuController controller,
    MenuFetchFailureReason failure,
  ) {
    final theme = Theme.of(context);
    final message = fetchFailureMessage(
      failure,
      l10n,
      platform: _sourceName(l10n, controller),
      statusCode: controller.fetchStatusCode,
      pdfFailure: controller.fetchPdfFailure,
    );
    final name = _failureName(controller);
    final link = _failureLink();
    final opener = widget.hint?.opener ?? VenueOpener.explore;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              _failureIcon(failure),
              size: 48,
              color: theme.colorScheme.onSurfaceVariant,
            ),
            const SizedBox(height: 16),
            if (name != null) ...[
              Semantics(
                header: true,
                child: Text(
                  name,
                  style: theme.textTheme.titleLarge,
                  textAlign: TextAlign.center,
                ),
              ),
              const SizedBox(height: 8),
            ],
            Text(message, textAlign: TextAlign.center),
            const SizedBox(height: 16),
            FetchFailureAction(
              reason: failure,
              pdfFailure: controller.fetchPdfFailure,
              opener: opener,
              // A map restaurant's website menu comes from the store, not
              // from the site, so asking again comes first there.
              website:
                  widget.ref.source == MenuSource.website &&
                  !isPlaceRef(widget.ref),
              // The open clears the failure at once, so this view gives
              // way to the loading skeleton; the guard covers a second tap
              // landing before that frame (issue #287).
              onRetry: () {
                if (controller.isLoading || _retryHeld) return;
                _holdRetry();
                _retry(
                  () => controller.open(
                    widget.ref,
                    forceRefresh: true,
                    hint: widget.hint,
                  ),
                );
              },
              // To the tab the menu was opened from, which the button
              // names (issue #623).
              onBack: () => switch (opener) {
                VenueOpener.explore => _backToExplore(context),
                VenueOpener.scan => _backToScan(context),
                VenueOpener.map => _backToTab(context, '/'),
              },
              // Pasting or photographing the menu (issues #575, #598), or a
              // scan no longer saved pasted or photographed again (#595).
              onOpenScan: () => _backToScan(context),
              onCopyLink: link == null
                  ? null
                  : () => unawaited(_copyLink(link)),
            ),
          ],
        ),
      ),
    );
  }

  /// The restaurant a failed fetch was for, as far as anything names it
  /// (issue #606): the name the opener or the visit history knows, else
  /// what the link says ([VenueRefResolver.nameFromLink]); null when
  /// nothing does, as for a 10bis id or an unnamed scan.
  String? _failureName(MenuController controller) =>
      controller.venueName ??
      (controller.isOpened ? controller.historyName : widget.hint?.name) ??
      VenueRefResolver.nameFromLink(widget.ref);

  /// The link a page that could not open the menu offers to copy (issues
  /// #606, #623), to open it elsewhere: the one the user pasted; else a
  /// website's own address, which is the reference itself; else, in a
  /// browser, this page's own address ([appLinkFor]). Null when there is
  /// none. Never an address built for a platform: a Wolt address names a
  /// city, and a reference carries none.
  String? _failureLink() =>
      widget.hint?.link ??
      (widget.ref.source == MenuSource.website
          ? VenueRefResolver.platformUrl(widget.ref)?.toString()
          : null) ??
      appLinkFor(widget.ref, Uri.base);

  /// The icon over a failed fetch's message (issue #606): what kind of
  /// trouble it is, at a glance.
  static IconData _failureIcon(MenuFetchFailureReason failure) =>
      switch (failure) {
        MenuFetchFailureReason.offline ||
        MenuFetchFailureReason.backendUnreachable ||
        MenuFetchFailureReason.websiteUnreachable => Icons.cloud_off,
        MenuFetchFailureReason.backendUnavailable ||
        MenuFetchFailureReason.backendRateLimited ||
        MenuFetchFailureReason.websiteRateLimited => Icons.hourglass_empty,
        MenuFetchFailureReason.websiteNoServer ||
        MenuFetchFailureReason.websiteNoConsent => Icons.public_off,
        MenuFetchFailureReason.platformNotRead => Icons.link_off,
        MenuFetchFailureReason.scanNotSaved => Icons.history_toggle_off,
        MenuFetchFailureReason.placeMenuNoServer => Icons.map_outlined,
        MenuFetchFailureReason.notFound ||
        MenuFetchFailureReason.menuNotFound ||
        MenuFetchFailureReason.websitePageNotFound ||
        MenuFetchFailureReason.notARestaurant ||
        MenuFetchFailureReason.placeMenuNotFound => Icons.search_off,
        MenuFetchFailureReason.disallowedByRobots ||
        MenuFetchFailureReason.websiteRefused => Icons.block,
        MenuFetchFailureReason.platformChanged ||
        MenuFetchFailureReason.unsupportedSource ||
        MenuFetchFailureReason.jsOnlyPage ||
        MenuFetchFailureReason.websiteTooLarge ||
        MenuFetchFailureReason.websitePdfUnread ||
        MenuFetchFailureReason.placeMenuUnreadable => Icons.menu_book,
      };

  /// Puts [link] on the clipboard and says so, or says that it could not
  /// (issue #606): a browser may refuse.
  Future<void> _copyLink(String link) async {
    final l10n = AppLocalizations.of(context)!;
    final messenger = ScaffoldMessenger.of(context);
    var copied = true;
    try {
      await Clipboard.setData(ClipboardData(text: link));
    } on Exception {
      copied = false;
    }
    messenger.showSnackBar(
      SnackBar(content: Text(copied ? l10n.linkCopied : l10n.linkCopyFailed)),
    );
  }

  /// Shows the loader for at least [fetchRetryMinimumWait] after Try
  /// again on the fetch-failure page (issue #637), however soon the same
  /// failure comes back, so the tap visibly did something.
  void _holdRetry() {
    _retryHold?.cancel();
    setState(() => _retryHeld = true);
    _retryHold = Timer(fetchRetryMinimumWait, () {
      if (mounted) setState(() => _retryHeld = false);
    });
  }

  /// Bumps [_recheckToken] — so the [OfflineBanner] above re-checks
  /// connectivity — then runs [attempt] (issue #68). Every retry action
  /// on this screen goes through this one place.
  void _retry(Future<void> Function() attempt) {
    setState(() => _recheckToken++);
    unawaited(attempt());
  }

  /// Returns to the tab at [path] (`/` for Explore, issue #606; `/scan`,
  /// issues #598, #623):
  /// pops down to it when this menu was opened from it, so it is as the
  /// user left it, or, when the menu was opened from anywhere else (another
  /// tab, a deep link with nothing under it), opens it afresh as the only
  /// route, as a tab tap does.
  void _backToTab(BuildContext context, String path) {
    final navigator = Navigator.of(context);
    var found = false;
    navigator.popUntil((route) {
      found = found || route.settings.name == path;
      return found || route.isFirst;
    });
    if (!found) navigator.pushNamedAndRemoveUntil(path, (_) => false);
  }

  /// A menu that was fetched, whether or not it was analysed
  /// successfully and whether or not it came from cache.
  ///
  /// [twoPane] (issue #225, a window at least [menuTwoPaneMinWidth] wide)
  /// pins the header, the tiles, the source line, the Filters row and the
  /// category chips in a side pane of their own, and scrolls only the
  /// notices and the dishes beside it. Otherwise everything is one list.
  Widget _loadedView(
    BuildContext context,
    AppLocalizations l10n,
    MenuController controller,
    Menu menu, {
    required bool twoPane,
  }) {
    final banners = _banners(context, l10n, controller);
    // The header and the source line name the venue and when its menu was
    // read; neither depends on a successful analysis, so both render for
    // an empty menu and for a failed analysis alike.
    final header = _header(context, l10n, controller);
    final sourceLine = _sourceLine(context, l10n, controller);
    final improvement = context.watch<ScanImprovementWatcher?>();
    final improvementLine = _improvementLine(l10n, improvement, controller);

    if (controller.totalDishCount == 0) {
      return _refreshable(
        controller,
        ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
          children: [
            header,
            const SizedBox(height: 4),
            ?sourceLine,
            const SizedBox(height: 12),
            ?improvementLine,
            ...banners,
            if (controller.restaurantNotices.isNotEmpty)
              RestaurantNoticesRow(
                notices: controller.restaurantNotices,
                expanded: _restaurantNoticesExpanded,
                onToggle: () => setState(
                  () =>
                      _restaurantNoticesExpanded = !_restaurantNoticesExpanded,
                ),
              ),
            Center(
              child: Padding(
                padding: const EdgeInsets.only(top: 24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(l10n.menuEmpty, textAlign: TextAlign.center),
                    const SizedBox(height: 12),
                    OutlinedButton(
                      // Disabled while a load runs (issue #287).
                      onPressed: controller.isLoading
                          ? null
                          : () => _retry(controller.refresh),
                      child: Text(l10n.actionRefreshMenu),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      );
    }

    // The tiles, the "Showing" label, the legend and the engine chip all
    // key off a verdict that exists only once the analysis succeeded, so
    // they are hidden without one. The dish list itself is not:
    // MenuController.visibleRows already returns every dish unjudged in that
    // case, so a failed analysis never costs the user the menu (§6.6).
    final analysed = controller.analysis is MenuAnalysed;
    final localeTag = Localizations.localeOf(context).toLanguageTag();
    final rows = controller.visibleRows;
    final paging = _pagingFor(controller);

    // Header, tiles, category chips, then dishes (issue #234): the
    // search and the legend sit behind one collapsed Filters row, so the
    // first dish card fits on a phone screen.
    final lastTime = _lastTimeBox(context, l10n);
    final sharedDiners = _confirmations?.restaurantDiners ?? 0;
    final top = <Widget>[
      KeyedSubtree(key: _headerKey, child: header),
      const SizedBox(height: 4),
      if (sharedDiners > 0) _sharedDinersLine(context, l10n, sharedDiners),
      if (lastTime != null) ...[const SizedBox(height: 8), lastTime],
      if (analysed) ...[
        const SizedBox(height: 8),
        VerdictCounterTiles(
          greenCount: controller.greenCount,
          yellowCount: controller.yellowCount,
          redCount: controller.redCount,
          byPreferences: controller.answeredFromFacts,
          filter: controller.filter,
          onFilterChanged: controller.setFilter,
        ),
        const SizedBox(height: 10),
      ],
      // A scan read from several pages is filtered by page right under
      // the tiles (issue #296), so in two panes it sits in the side pane.
      if (paging != null) ...[
        ScannedPageChips(
          pageCount: paging.pageCount,
          hasUnknown: controller.hasUnattributedDishes,
          selected: controller.pageFilter,
          onSelected: controller.setPageFilter,
          wrap: twoPane,
        ),
        const SizedBox(height: 10),
      ],
      // A Wrap, not a Row (issue #245): the source line sits at the end
      // of the label's line when both fit, and drops to a line of its
      // own with the whole width when a long website host would not.
      Wrap(
        alignment: WrapAlignment.spaceBetween,
        spacing: 8,
        children: [
          if (analysed)
            Text(
              _showingLabel(
                l10n,
                controller,
                // What the list shows (issue #286): the rows the filter,
                // the search and the page leave, and the unclassified
                // section's cards below them.
                shown: <DishRow>[...rows, ...controller.unclassifiedRows],
              ),
              style: Theme.of(context).textTheme.labelMedium,
            )
          else
            const SizedBox.shrink(),
          ?sourceLine,
        ],
      ),
      _filtersRow(context, l10n, controller, analysed: analysed),
      // The restaurant's own notices (issue #445) are not dish cards: they
      // sit behind one quiet line, shown only when the menu carries any.
      if (controller.restaurantNotices.isNotEmpty)
        RestaurantNoticesRow(
          notices: controller.restaurantNotices,
          expanded: _restaurantNoticesExpanded,
          onToggle: () => setState(
            () => _restaurantNoticesExpanded = !_restaurantNoticesExpanded,
          ),
        ),
    ];
    final notices = <Widget>[
      AnalysisProgressRow(phase: controller.phase),
      ?improvementLine,
      ...banners,
      ?_factsFailureNotice(l10n, controller),
      ?_dietSafetyNotice(l10n, controller),
      ?_namePlaceCard(l10n, controller),
      if (controller.engine != null) ...[
        RulesReasonBanner(
          engine: controller.engine!,
          onRetry: () => _retry(controller.reanalyse),
        ),
        // A rules result is explained by the banner above, so the chip
        // is shown only for a result that counts as an analysis, a Keton
        // one (audit M14, issues #236, #518).
        // Aligned rather than stretched: a ListView child is forced to
        // the full width, which drew this pill as a full-width bar.
        if (controller.engine!.countsAsAnalysis) ...[
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: EngineChip(engine: controller.engine!),
          ),
          const SizedBox(height: 12),
        ],
      ],
    ];
    final chips = <Widget>[
      CategoryChips(
        // A menu of one category has no chips: its lone chip only
        // repeated the title (issue #593). A scan read from several pages
        // has them too (issue #612): its sections are headed inside each
        // page's dishes, and a chip jumps to the first.
        categories: controller.categoryCount < 2
            ? const <String>[]
            : controller.visibleCategories,
        onSelected: (category) => unawaited(_scrollToCategory(category)),
        // Wrapped in the side pane, where a mouse cannot drag a
        // horizontal row to the chips past its edge (issue #225).
        wrap: twoPane,
      ),
      // One row of chips brings its own room under it (#934).
      if (twoPane) const SizedBox(height: 8),
    ];
    // Under a verdict filter, the drinks and extras of that verdict, which
    // the tile does not count (issue #585): listed apart, under a heading
    // that says so, so the tile's number is the cards above them.
    final uncounted = controller.uncountedRows;
    final dishes = <Widget>[
      if (rows.isEmpty && uncounted.isEmpty)
        _noVisibleRows(l10n, controller)
      else
        ..._dishRows(context, controller, localeTag, rows, paging: paging),
      if (uncounted.isNotEmpty)
        _uncountedSection(context, l10n, controller, localeTag, uncounted),
      if (analysed && controller.unclassifiedRows.isNotEmpty)
        _unclassifiedSection(context, l10n, controller, localeTag),
    ];
    // The dish list keeps [_scrollController] in either layout, so the
    // chip jump scrolls the dishes wherever the chips sit.
    final dishList = _refreshable(
      controller,
      ListView(
        controller: _scrollController,
        // Always scrollable, so a menu shorter than the screen can still
        // be pulled down to refresh (RefreshIndicator's own requirement).
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(20, _listTopPadding, 20, 24),
        children: twoPane
            ? [...notices, ...dishes]
            : [...top, ...notices, ...chips, ...dishes],
      ),
    );
    if (!twoPane) return dishList;
    // Each pane is one focus traversal group (issue #638): Tab walks the
    // whole side pane, then the dishes. In one group the reading order
    // sorted both panes' controls together by their height on screen, so
    // the ring jumped from the tiles to the first dish and back to Filters.
    // The side pane is the row's first child, so it comes first in either
    // direction.
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          width: _sidePaneWidth,
          child: FocusTraversalGroup(
            // Scrolls on its own when an open Filters row or a short
            // window makes the pane taller than the screen; not the
            // primary scroll view, which is the dish list's.
            child: ListView(
              primary: false,
              padding: const EdgeInsets.fromLTRB(20, _listTopPadding, 20, 24),
              children: [...top, ...chips],
            ),
          ),
        ),
        const VerticalDivider(width: 1),
        Expanded(child: FocusTraversalGroup(child: dishList)),
      ],
    );
  }

  /// The collapsible Filters row (issue #234) holding the search field
  /// and — once there is a verdict to explain — the legend. Collapsing it
  /// moves focus out of a field it hides, so the keyboard does not stay up
  /// for a field the user can no longer see.
  Widget _filtersRow(
    BuildContext context,
    AppLocalizations l10n,
    MenuController controller, {
    required bool analysed,
  }) {
    final activeCount = controller.query.trim().isEmpty ? 0 : 1;
    return MenuFiltersRow(
      expanded: _filtersExpanded,
      activeCount: activeCount,
      onToggle: () {
        if (_filtersExpanded) FocusScope.of(context).unfocus();
        setState(() => _filtersExpanded = !_filtersExpanded);
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // The text is the controller's (issue #286), so a field rebuilt
          // from scratch — scrolled out of the lazy list and back, or
          // moved between the one- and two-pane layouts — shows the query
          // that is still filtering.
          MenuSearchField(
            query: controller.query,
            onChanged: controller.setQuery,
          ),
          if (analysed) ...[
            const SizedBox(height: 4),
            _legend(context, l10n, controller.engine),
          ],
        ],
      ),
    );
  }

  /// Wraps [child] — the loaded-menu [ListView], empty or not — in a
  /// [RefreshIndicator] that pulls [MenuController.refresh] regardless of
  /// the active filter: the filter narrows [MenuController.visibleRows],
  /// never whether a refresh can be pulled (issue #49). Not offered on
  /// the failed-fetch or still-loading states in [_body], which have no
  /// scrollable list to pull down in the first place; the dedicated retry
  /// button there covers a hard failure instead.
  Widget _refreshable(MenuController controller, Widget child) {
    return RefreshIndicator(
      onRefresh: () {
        setState(() => _recheckToken++);
        return controller.refresh();
      },
      child: child,
    );
  }

  /// Why the menu has no verdicts under the person's preferences (D64),
  /// with the way on when there is one: asking again, or Settings.
  Widget? _factsFailureNotice(
    AppLocalizations l10n,
    MenuController controller,
  ) {
    final reason = controller.factsFailure;
    if (reason == null || controller.phase.isClassifying) return null;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: AppNotice.info(
        key: const ValueKey('menuFactsFailure'),
        message: menuFactsFailureMessage(
          l10n,
          reason,
          againOn: controller.newMenusAgainOn,
        ),
        actions: [
          if (reason == MenuFactsFailureReason.signInRequired)
            AppNoticeAction(
              label: l10n.accountSignInRow,
              onPressed: () => unawaited(_signInAndCheck(controller)),
            ),
          if (reason == MenuFactsFailureReason.tasteSpent ||
              reason == MenuFactsFailureReason.passSpent)
            AppNoticeAction(
              label: l10n.passCodeAction,
              onPressed: () => unawaited(_openPassAndCheck(controller)),
            ),
          if (reason == MenuFactsFailureReason.consentWithheld)
            AppNoticeAction(
              label: l10n.actionOpenSettings,
              onPressed: () => Navigator.pushNamed(context, '/settings'),
            ),
          if (reason.canRetry)
            AppNoticeAction(
              label: l10n.actionRetry,
              onPressed: () => _retry(controller.reanalyse),
            ),
        ],
      ),
    );
  }

  /// Signs the person in and asks for the menu again (architecture.md D105).
  /// Someone the app thinks is signed in was refused by the backend, so that
  /// session is dropped first.
  Future<void> _signInAndCheck(MenuController controller) async {
    final account = context.read<AccountController>();
    if (account.isSignedIn) await account.signOut();
    if (!mounted || !await requireAccount(context) || !mounted) return;
    _retry(controller.reanalyse);
  }

  /// Takes a code for a pass and asks for the menu again.
  Future<void> _openPassAndCheck(MenuController controller) async {
    if (!await requireAccount(context) || !mounted) return;
    if (!await showPassCodeSheet(context) || !mounted) return;
    _retry(controller.reanalyse);
  }

  /// The fixed safety wording (`docs/DIET_PROFILES.md` section 13) for the
  /// preferences the menu is judged by, or null when they need none: on the
  /// screen, on the waiter card and in the shared text alike.
  static String? _safetyText(
    AppLocalizations l10n,
    MenuController controller,
  ) => controller.judgedByPreferences
      ? dietSafetyText(l10n, controller.dietProfiles)
      : null;

  /// [_safetyText] over the verdicts, under a preference a person may take
  /// for a medical diet.
  Widget? _dietSafetyNotice(AppLocalizations l10n, MenuController controller) {
    if (controller.analysis is! MenuAnalysed) return null;
    final text = _safetyText(l10n, controller);
    if (text == null) return null;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: AppNotice.info(
        key: const ValueKey('menuDietSafety'),
        message: text,
      ),
    );
  }

  /// The card that names the menu's restaurant (issue #651): "Which
  /// restaurant is this?" with its action until a place is picked, then
  /// where the menu is, on the map or on this device, with "Change". Null
  /// when the step is not offered: no services, or a menu that cannot go
  /// on the map ([MenuController.canNamePlace]).
  Widget? _namePlaceCard(AppLocalizations l10n, MenuController controller) {
    final services = widget.namePlaceServices;
    if (services == null || !controller.canNamePlace) return null;
    final place = controller.place;
    final Widget card;
    if (place == null) {
      card = AppNotice.decision(
        key: const ValueKey('namePlaceCard'),
        icon: Icons.add_location_alt_outlined,
        title: l10n.namePlaceTitle,
        // No promise of the map to a menu it will not take (#785).
        message: controller.canSharePlace
            ? l10n.namePlaceCardBody
            : l10n.namePlaceCardBodyKept,
        primary: AppNoticeAction(
          label: l10n.namePlaceCardAction,
          onPressed: () => unawaited(_namePlace(controller, services)),
        ),
      );
    } else {
      final where = place.address == null
          ? place.name
          : '${place.name}, ${place.address}';
      card = AppNotice.info(
        key: const ValueKey('namePlaceCard'),
        icon: Icons.place_outlined,
        message: controller.placeShared
            ? l10n.namePlaceCardShared(where)
            : l10n.namePlaceCardKept(where),
        actions: [
          AppNoticeAction(
            label: l10n.namePlaceCardChange,
            onPressed: () => unawaited(_namePlace(controller, services)),
          ),
        ],
      );
    }
    return Padding(padding: const EdgeInsets.only(bottom: 12), child: card);
  }

  /// Opens the "Which restaurant is this?" step for the open menu (issue
  /// #651) and, once it closes with the menu named, says what came of it
  /// in a snack bar.
  Future<void> _namePlace(
    MenuController controller,
    NamePlaceServices services,
  ) async {
    final ref = controller.ref;
    if (ref == null) return;
    final messenger = ScaffoldMessenger.of(context);
    final l10n = AppLocalizations.of(context)!;
    final outcome = await showNamePlaceScreen(
      context,
      services: services,
      namer: controller.namePlace,
      source: ref.source,
      dishCount: controller.totalDishCount,
      canShare: controller.canSharePlace,
      initialPlace: controller.place,
      initialShared: controller.place == null || controller.placeShared,
    );
    final name = controller.place?.name;
    if (outcome == null || name == null || !mounted) return;
    final message = placeNamingMessage(outcome, name, l10n);
    if (message == null) return;
    messenger.showSnackBar(SnackBar(content: Text(message)));
  }

  /// Asks for a name and a city for a scanned menu and hands them to
  /// [MenuController.renameVisit] (issue #315); nothing happens when the
  /// dialog is cancelled.
  Future<void> _renameMenu(
    BuildContext context,
    MenuController controller,
  ) async {
    final result = await showRenameMenuDialog(
      context,
      initialName: controller.historyName,
      initialCity: controller.historyCity,
    );
    if (result == null) return;
    await controller.renameVisit(name: result.name, city: result.city);
  }

  /// The name the header, the app bar and the shared text give the menu,
  /// by the one rule the tab title and the Recent list use too
  /// ([openMenuName], issue #609): the menu's own, the hint the opener
  /// passed, the name the visit history remembers (issue #312); else a
  /// pasted or scanned menu's first dishes, a website's host, or the
  /// reference. Once open has run the controller holds the hint's name
  /// (#457), so a rename made here replaces it, clearing included.
  String _displayName(MenuController controller, AppLocalizations l10n) =>
      openMenuName(
        controller,
        widget.ref,
        l10n,
        hintName: widget.hint?.name,
        pagesHeld: _scannedPages != null,
      );

  /// What this menu's source is called ([menuSourceName]): a platform's
  /// brand, a website's host, or for a scanned or pasted menu the word for
  /// how it came in (issue #609).
  String _sourceName(AppLocalizations l10n, MenuController controller) =>
      menuSourceName(widget.ref, l10n, origin: _origin(controller));

  /// Whether this scanned or pasted menu was photographed or pasted
  /// ([openMenuOrigin], issue #609).
  ScanOrigin _origin(MenuController controller) =>
      openMenuOrigin(controller, widget.ref, pagesHeld: _scannedPages != null);

  /// The pages of this scan the server found too small to read well
  /// (issue #565), while its pages are still in memory; empty otherwise.
  List<int> get _tooSmallPages => widget.ref.source == MenuSource.scan
      ? widget.scannedPages?.tooSmallPages(widget.ref) ?? const <int>[]
      : const <int>[];

  /// The pages of this scan nothing was read from (issue #565), while its
  /// pages are still in memory; empty otherwise.
  List<int> get _unreadPages => widget.ref.source == MenuSource.scan
      ? widget.scannedPages?.unreadPages(widget.ref) ?? const <int>[]
      : const <int>[];

  /// The pages of this scan a dish may be missing from (D106), while its
  /// pages are still in memory; empty otherwise.
  List<int> get _doubtfulPages => widget.ref.source == MenuSource.scan
      ? widget.scannedPages?.doubtfulPages(widget.ref) ?? const <int>[]
      : const <int>[];

  /// [pages] as one localised list of numbers ("2, 3").
  static String _pageList(BuildContext context, List<int> pages) {
    final format = NumberFormat.decimalPattern(
      Localizations.localeOf(context).toLanguageTag(),
    );
    return pages.map(format.format).join(', ');
  }

  /// Back to the Scan tab to photograph the pages again (issue #565): pops
  /// to the Scan tab this menu was opened from, which still holds the
  /// pages, or, when the menu was opened from anywhere else, opens the
  /// Scan tab afresh ([_backToTab]).
  void _backToScan(BuildContext context) => _backToTab(context, '/scan');

  /// Back to Explore (issue #623), a page under the Map tab since the map
  /// took the first tab (issue #653): to the Explore page under this menu
  /// when there is one, else to the map with Explore opened over it.
  void _backToExplore(BuildContext context) {
    final navigator = Navigator.of(context);
    var found = false;
    navigator.popUntil((route) {
      found = found || route.settings.name == exploreRoutePath;
      return found || route.isFirst;
    });
    if (found) return;
    navigator
      ..pushNamedAndRemoveUntil<Object?>('/', (_) => false)
      ..pushNamed<Object?>(exploreRoutePath);
  }

  /// The pages this menu was read from, when it is a scan whose pages are
  /// still held in memory (issue #89); null for every other menu.
  ScannedMenu? get _scannedPages => widget.ref.source == MenuSource.scan
      ? widget.scannedPages?.get(widget.ref)
      : null;

  /// The venue name and keto score (issue #29's header row,
  /// `.design/Main.dc.html`).
  ///
  /// **`venueName` is null on every real fetch today** — no documented
  /// Wolt payload names the venue, so this is the normal case, not an
  /// edge case: the header falls back to [unnamedVenueName] — the
  /// pasted slug in words, or the reference (#695) — rather than a
  /// placeholder like "Restaurant", per `Menu.venueName`'s own doc
  /// comment. A pasted or
  /// scanned menu no one named is called by its first dishes (#609).
  Widget _header(
    BuildContext context,
    AppLocalizations l10n,
    MenuController controller,
  ) {
    final name = _displayName(controller, l10n);
    final theme = Theme.of(context);
    final ambient = Directionality.of(context);
    final titleRow = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          // The screen's title: the app bar carries none until it scrolls
          // under, so this is the heading a screen reader jumps to (#594).
          // A node of its own, so it reads the name alone, not the score
          // beside it (#619).
          child: Semantics(
            header: true,
            container: true,
            // A menu named by its Hebrew dishes reads right to left in the
            // English UI, its ellipsis at its end (#609), but keeps to the
            // UI's side of the row, as every other title does.
            //
            // Two lines at most (issue #625): a name made of a paste's
            // first dishes ran to four on a phone and pushed the tiles
            // down. A screen reader still hears the whole name: the cap
            // is on what is drawn.
            child: Text(
              name,
              key: menuHeaderTitleKey,
              maxLines: menuHeaderTitleMaxLines,
              overflow: TextOverflow.ellipsis,
              textDirection: contentDirection(name, ambient),
              textAlign: ambient == TextDirection.rtl
                  ? TextAlign.right
                  : TextAlign.left,
              style: AppTypography.displayStyle(
                size: 28,
                color: theme.colorScheme.onSurface,
              ),
            ),
          ),
        ),
        Semantics(
          container: true,
          child: controller.judgedByPreferences
              ? DietFitBadge(percent: controller.fitPercent)
              : KetoScoreBadge(score: controller.ketoScoreOutOfTen),
        ),
      ],
    );
    final pages = _scannedPages;
    if (pages == null && !controller.judgedByPreferences) return titleRow;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        titleRow,
        if (pages != null) _scannedSourceRow(context, l10n, pages),
        if (controller.judgedByPreferences) ...[
          const SizedBox(height: 8),
          DietChosenRow(
            profiles: controller.dietProfiles,
            onEdit: () =>
                Navigator.pushNamed(context, dietPreferencesRoutePath),
          ),
        ],
      ],
    );
  }

  /// How many diners shared what worked for them here (issue #656), under
  /// the restaurant's name; shown only when there is at least one.
  Widget _sharedDinersLine(
    BuildContext context,
    AppLocalizations l10n,
    int diners,
  ) {
    final theme = Theme.of(context);
    final color = theme.colorScheme.onSurfaceVariant;
    return Padding(
      key: const ValueKey('menuSharedDiners'),
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        children: [
          ExcludeSemantics(
            child: Icon(Icons.groups_outlined, size: 18, color: color),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              l10n.menuConfirmedDiners(diners),
              style: theme.textTheme.bodyMedium?.copyWith(color: color),
            ),
          ),
        ],
      ),
    );
  }

  /// "View pages" under a scanned menu's name (issue #89), so the
  /// transcription can be checked against the user's own pages (D33).
  ///
  /// It carries no source text of its own (issue #622): the source line
  /// below already says "Scanned menu" and when, and a second line saying
  /// the dishes were read from the pages said the same thing twice.
  Widget _scannedSourceRow(
    BuildContext context,
    AppLocalizations l10n,
    ScannedMenu pages,
  ) {
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: TextButton.icon(
        icon: const Icon(Icons.photo_library_outlined, size: 16),
        label: Text(l10n.scannedMenuViewPages),
        style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
        onPressed: () => unawaited(_openScannedPages(pages)),
      ),
    );
  }

  /// Opens [ScannedPagesSheet] over [pages] as a dismissible modal, at
  /// the 0-based [initialPage] when given (issue #296).
  Future<void> _openScannedPages(ScannedMenu pages, {int? initialPage}) {
    return showKetoClubSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (_) => ScannedPagesSheet(scan: pages, initialPage: initialPage),
    );
  }

  /// The persistent source line, e.g. "Wolt · 4 min ago"
  /// (`.design/Main.dc.html`), plus the refresh action (issue #47) and the
  /// "open on {platform}" action (issue #53) beside it. Null before any
  /// menu is loaded — [MenuController.fetchedAt] is null then, and there
  /// is nothing to date, refresh or link out to yet. Otherwise shows for
  /// every loaded menu, fresh or cached, from that same getter — see its
  /// own doc comment for why it, not [MenuController.cachedAt], is the
  /// right source.
  ///
  /// The refresh action calls [MenuController.refresh] directly: the same
  /// refetch-and-reuse [_refreshable]'s [RefreshIndicator] already pulls
  /// (issue #49), so a tap and a pull-down behave identically rather than
  /// this screen duplicating that logic. The age label re-derives from
  /// [MenuController.fetchedAt] on every rebuild this widget already
  /// listens for, so a successful refresh moves it forward with no extra
  /// wiring here. The "open on {platform}" action is built by
  /// [_openOnPlatformAction], its own small method, so the two actions
  /// merge onto this Row without either PR having to rewrite the other's
  /// body.
  Widget? _sourceLine(
    BuildContext context,
    AppLocalizations l10n,
    MenuController controller,
  ) {
    final fetchedAt = controller.fetchedAt;
    if (fetchedAt == null) return null;
    final age = _ageLabel(fetchedAt, DateTime.now(), l10n);
    // The venue's city, when the opener or the visit history knows it
    // (issue #312): "Wolt · Tel Aviv · 4 min ago". Never the title again
    // (issue #609): a website named by its host says "Restaurant website".
    final city = controller.isOpened
        ? controller.historyCity
        : widget.hint?.city;
    final label = menuSourceLabel(
      widget.ref,
      l10n,
      title: _displayName(controller, l10n),
      origin: _origin(controller),
      city: city,
    );
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        // Flexible, not capped: a website's source is its host (D19), which
        // can be far longer than a platform's brand, so the text takes
        // whatever width the row leaves beside the icons and wraps to a
        // second line before it ellipsises (issue #245).
        Flexible(
          child: Text(
            menuSourceLine(label, age, l10n),
            style: Theme.of(context).textTheme.bodySmall,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        // A pasted menu has no platform to ask again, so a refresh would
        // only re-serve the same cache entry; a map restaurant's scanned
        // menu is read again from the store (issue #736).
        if (_hasLiveCopy)
          IconButton(
            icon: const Icon(Icons.refresh, size: 16),
            tooltip: l10n.actionRefreshMenu,
            padding: EdgeInsets.zero,
            // Disabled while a load runs (issue #287): a second refresh
            // would start a second classification.
            onPressed: controller.isLoading
                ? null
                : () => _retry(controller.refresh),
          ),
        ?_openOnPlatformAction(l10n),
      ],
    );
  }

  /// Whether the menu has a copy somewhere other than this device to be
  /// read again from: a platform's, a website's, or for a scanned menu the
  /// map opened by its restaurant's place ([isPlaceRef]), the shared
  /// store's (issue #736). A pasted or scanned menu of the user's own has
  /// none.
  bool get _hasLiveCopy =>
      widget.ref.source != MenuSource.scan || isPlaceRef(widget.ref);

  /// The "open on {platform}" icon action beside the source line (issue
  /// #53): opens `VenueRefResolver.platformUrl` for `widget.ref` in an
  /// external app or browser through `widget.externalLinkOpener`, never
  /// inside Komeet itself.
  ///
  /// Returns null — rendering nothing — when `VenueRefResolver.platformUrl`
  /// has no URL form for this source yet (Tabit, Ontopo): a missing button
  /// is a better failure than a link that goes nowhere.
  ///
  /// A small private method of its own, per the issue's own scoping note,
  /// so the concurrent PRs also touching this header (refresh, search) do
  /// not have to merge around this one's body.
  Widget? _openOnPlatformAction(AppLocalizations l10n) {
    final url = VenueRefResolver.platformUrl(widget.ref);
    if (url == null) return null;
    final label = l10n.menuOpenOnPlatform(menuSourceName(widget.ref, l10n));
    return IconButton(
      icon: const Icon(Icons.open_in_new, size: 18),
      tooltip: label,
      padding: EdgeInsets.zero,
      onPressed: () => unawaited(widget.externalLinkOpener.open(url)),
    );
  }

  /// The empty state for [MenuController.visibleRows] (issue #63), with
  /// copy that names what emptied the list (issue #585): a typed search
  /// (`menuNoResults`), a verdict tile or a page chip
  /// (`menuNoResultsInGroup`), or an analysis that placed no dish at all,
  /// every one listed under "Not read" below (`menuNoResultsAllUnread`).
  /// A "Clear filter" action that resets `controller.filter` to
  /// [MenuFilter.all] is shown whenever a verdict tile is active.
  ///
  /// The search field already carries its own clear button
  /// (`MenuSearchField`, issue #51) for the case where a typed query is
  /// what narrowed the list to nothing, so this action does not also
  /// reset [MenuController.query] — the two clears stay independent, each
  /// next to the control it undoes.
  Widget _noVisibleRows(AppLocalizations l10n, MenuController controller) {
    final canClearFilter = controller.filter != MenuFilter.all;
    final message = controller.query.trim().isNotEmpty
        ? l10n.menuNoResults
        : canClearFilter || controller.pageFilter != null
        ? l10n.menuNoResultsInGroup
        : controller.unclassifiedRows.isNotEmpty
        ? l10n.menuNoResultsAllUnread
        : l10n.menuNoResultsInGroup;
    return Center(
      child: Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              message,
              key: const ValueKey('menuNoVisibleRows'),
              textAlign: TextAlign.center,
            ),
            if (canClearFilter) ...[
              const SizedBox(height: 12),
              OutlinedButton(
                onPressed: () =>
                    unawaited(controller.setFilter(MenuFilter.all)),
                child: Text(l10n.menuClearFilter),
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// A short label for `controller.filter`, matching
  /// `.design/Main.dc.html`'s `showing` map. An exhaustive switch with no
  /// `default`: adding a [MenuFilter] value without updating this
  /// function is a compile error (architecture.md §10).
  ///
  /// [shown] are the dish cards the list shows (issue #286), not the
  /// menu's dishes: a search that hides dishes lowers their number. Its
  /// "dishes" are the ones the tiles count, food (D21): drinks and extras
  /// are named apart, so "Showing 17 dishes, plus 6 drinks and extras"
  /// sits over tiles that add up to 17, not 23 (issue #605, QA F7).
  String _showingLabel(
    AppLocalizations l10n,
    MenuController controller, {
    required List<DishRow> shown,
  }) {
    final extras = shown
        .where((row) => !controller.countsTowardTiles(row.dish))
        .length;
    final dishes = shown.length - extras;
    final diet = controller.answeredFromFacts;
    return switch (controller.filter) {
      MenuFilter.greenOnly =>
        diet ? l10n.dietShowingSuitable : l10n.menuShowingGreen,
      MenuFilter.yellowOnly =>
        diet ? l10n.dietShowingWithChange : l10n.menuShowingYellow,
      MenuFilter.redOnly =>
        diet ? l10n.dietShowingNotSuitable : l10n.menuShowingRed,
      MenuFilter.greenAndYellow =>
        diet
            ? l10n.dietShowingSuitableOrChange
            : l10n.menuShowingGreenAndYellow,
      MenuFilter.all =>
        extras == 0
            ? l10n.menuShowingAll(dishes)
            : l10n.menuShowingAllAndExtras(dishes, extras),
    };
  }

  /// The verdict legend (issue #17): a toggle, and — once expanded — the
  /// three verdict definitions ([verdictDefinitionsFor]).
  ///
  /// [engine] is the engine of the shown analysis: a Keton result gets its own
  /// definitions (issue #528, [_legendBody]).
  Widget _legend(
    BuildContext context,
    AppLocalizations l10n,
    AnalysisEngine? engine,
  ) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        InkWell(
          onTap: () => setState(() => _legendExpanded = !_legendExpanded),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.info_outline,
                  size: 14,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    _legendExpanded ? l10n.legendHide : l10n.legendToggle,
                    style: theme.textTheme.labelMedium,
                  ),
                ),
              ],
            ),
          ),
        ),
        if (_legendExpanded) _legendBody(context, l10n, engine),
      ],
    );
  }

  /// The expanded legend body: one line per verdict, parsed from
  /// [verdictDefinitionsFor] — never re-typed — plus `l10n.legendNote`
  /// naming that source and `l10n.legendEngines` describing the rules.
  /// The green definition states the rules' fixed 6 g line
  /// ([defaultNetCarbLimitGrams]); the setting that once changed it was
  /// removed.
  /// Renders nothing if that constant is ever reshaped away from its
  /// documented one-line-per-verdict form, rather than guessing at a
  /// malformed split.
  ///
  /// A Keton result ([ModelEngine], issue #528) reads no gram limit and
  /// estimates no carbs, so its legend reads the three `legendKeton*`
  /// definitions instead, drops `legendNote`, and names the classifier
  /// from its stamp (`legendEngineModel`) in place of `legendEngines`.
  Widget _legendBody(
    BuildContext context,
    AppLocalizations l10n,
    AnalysisEngine? engine,
  ) {
    final labels = engine is FactsEngine
        ? [
            l10n.dietVerdictSuitable,
            l10n.dietVerdictWithChange,
            l10n.dietVerdictNotSuitable,
          ]
        : [l10n.verdictOrderAsIs, l10n.verdictModifiable, l10n.verdictNonKeto];
    final List<String> definitions;
    final List<String> engineNotes;
    if (engine case final ModelEngine keton) {
      definitions = [
        l10n.legendKetonOrderAsIs,
        l10n.legendKetonModifiable,
        l10n.legendKetonNonKeto,
      ];
      engineNotes = [l10n.legendEngineModel(keton.displayName)];
    } else if (engine is FactsEngine) {
      definitions = [
        l10n.dietLegendSuitable,
        l10n.dietLegendWithChange,
        l10n.dietLegendNotSuitable,
      ];
      engineNotes = [l10n.dietLegendNote];
    } else {
      final lines = verdictDefinitionsFor(defaultNetCarbLimitGrams).split('\n');
      if (lines.length != 3) return const SizedBox.shrink();
      definitions = [for (final line in lines) _definitionTextFrom(line)];
      engineNotes = [l10n.legendNote, l10n.legendEngines];
    }
    final bodyStyle = Theme.of(context).textTheme.bodySmall;
    return Padding(
      padding: const EdgeInsets.only(top: 2, bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var i = 0; i < labels.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: RichText(
                text: TextSpan(
                  style: bodyStyle,
                  children: [
                    TextSpan(
                      text: '${labels[i]}: ',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    TextSpan(text: definitions[i]),
                  ],
                ),
              ),
            ),
          for (final note in engineNotes) ...[
            Text(note, style: bodyStyle),
            const SizedBox(height: 6),
          ],
          Text(l10n.legendFoodOnly, style: bodyStyle),
        ],
      ),
    );
  }

  /// The line above the dishes while the server judges the ones past its
  /// limit (D38), and what it says once that is over (#578), or
  /// null when there is nothing to say.
  ///
  /// One quiet strip, no kitchen talk, while the job is followed. When the
  /// verdicts are in place, the same strip says so; when the job ends
  /// without them, it says those dishes keep the rules' verdicts. It keeps
  /// room for whichever text is the tallest, so the dishes under it never
  /// move when it changes.
  ///
  /// While the dishes past the limit are judged, it says how many food
  /// dishes are still being checked and so not in the tiles or the score
  /// yet (issue #605, [MenuController.stillCheckingCount]), so the totals
  /// do not look short.
  Widget? _improvementLine(
    AppLocalizations l10n,
    ScanImprovementWatcher? watcher,
    MenuController controller,
  ) {
    if (watcher == null) return null;
    // Those are the classifier's verdicts, and none of them is on screen
    // (D64, D82).
    if (controller.judgedByPreferences || controller.answeredFromFacts) {
      return null;
    }
    final checking = controller.stillCheckingCount;
    final waiting = checking > 0
        ? l10n.menuImprovingCount(checking)
        : l10n.menuImprovingLine;
    final done = l10n.menuImprovedNotice;
    final stopped = l10n.menuImproveStoppedNotice;
    final String status;
    final IconData? icon;
    if (watcher.improving) {
      (status, icon) = (waiting, null);
    } else if (watcher.improved) {
      (status, icon) = (done, Icons.check_circle_outline);
    } else if (watcher.stopped) {
      (status, icon) = (stopped, Icons.info_outline);
    } else {
      return null;
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: KetoLoaderStrip(
        status: status,
        talk: false,
        icon: icon,
        reserve: <String>[
          waiting,
          done,
          stopped,
          // The count goes when the verdicts arrive: room for it is kept
          // whatever it reads, so nothing under the line moves (#605).
          l10n.menuImprovingLine,
          l10n.menuImprovingCount(1),
          l10n.menuImprovingCount(controller.totalDishCount),
        ],
      ),
    );
  }

  /// Lines shown above the menu: a failed analysis
  /// ([analysisFailureMessage]), then — independently, since either can
  /// occur without the other — a stale-cache note (`AppLocalizations
  /// .cachedFrom` and, when set, [MenuController.staleReason]'s own
  /// [fetchFailureMessage]).
  ///
  /// Both can apply at once (a stale menu whose fresh analysis failed),
  /// so every applicable line is composed into one column rather than
  /// one hiding the other. Each line is an [AppNotice.info] (issue #260):
  /// they explain, they ask for nothing, so each is one muted line with
  /// an icon.
  /// Whether the "Showing the menu saved on …" line tells the user
  /// something about the copy fetched at [cachedAt] (issue #486): a fresh
  /// fetch failed ([MenuController.staleReason]), or the copy is at least
  /// [cachedNoticeMinAge] old. Never for a pasted or scanned menu, which
  /// has no live copy to be stale against ([_hasLiveCopy]), and never for
  /// one fetched minutes ago (the source line already says "2 minutes
  /// ago").
  bool _tellsCachedCopy(MenuController controller, DateTime cachedAt) {
    if (!controller.isFromCache || !_hasLiveCopy) return false;
    if (controller.staleReason != null) return true;
    return DateTime.now().difference(cachedAt) >= cachedNoticeMinAge;
  }

  List<Widget> _banners(
    BuildContext context,
    AppLocalizations l10n,
    MenuController controller,
  ) {
    final lines = <AppNotice>[];
    // That the second pass's verdicts are in place (D38) is
    // said where the line that waited for it was: _improvementLine (#578).
    final analysis = controller.analysis;
    if (analysis is MenuAnalysisFailed) {
      lines.add(
        AppNotice.info(
          message: analysisFailureMessage(
            analysis.reason,
            l10n,
            detail: analysis.detail,
          ),
        ),
      );
    }
    final cachedAt = controller.cachedAt;
    if (cachedAt != null && _tellsCachedCopy(controller, cachedAt)) {
      final localeTag = Localizations.localeOf(context).toLanguageTag();
      final formatted = DateFormat.yMMMd(localeTag)
          .add_Hm()
          .format(cachedAt.toLocal());
      lines.add(
        AppNotice.info(
          message: l10n.cachedFrom(formatted),
          icon: Icons.history,
        ),
      );
    }
    final staleReason = controller.staleReason;
    if (staleReason != null) {
      lines.add(
        AppNotice.info(
          message: fetchFailureMessage(
            staleReason,
            l10n,
            platform: _sourceName(l10n, controller),
          ),
          icon: Icons.sync_problem,
        ),
      );
    }
    // A scan whose dishes name their pages, opened after its photographs
    // left memory (a restart, or eviction): the page headers still number
    // the dishes, but nothing can show the pages themselves (issue #296).
    if (widget.ref.source == MenuSource.scan &&
        controller.attributedPages.isNotEmpty &&
        _scannedPages == null) {
      lines.add(
        AppNotice.info(
          message: l10n.scannedMenuPagesGone,
          icon: Icons.photo_library_outlined,
        ),
      );
    }
    // Pages the server found too small to read well (issue #565): their
    // dishes are listed, but some may be missing or misread, so the user
    // is asked to photograph them again, closer.
    final tooSmall = _tooSmallPages;
    if (tooSmall.isNotEmpty) {
      final pageCount = _scannedPages?.pages.length ?? 0;
      lines.add(
        AppNotice.info(
          key: const ValueKey<String>('scan-pages-too-small'),
          message: pageCount < 2
              ? l10n.scannedMenuPhotoTooSmall
              : l10n.scannedMenuPagesTooSmall(
                  tooSmall.length,
                  _pageList(context, tooSmall),
                ),
          icon: Icons.zoom_in,
          actions: <AppNoticeAction>[
            AppNoticeAction(
              label: l10n.scannedMenuRetakeAction,
              onPressed: () => _backToScan(context),
            ),
          ],
        ),
      );
    }
    // Pages nothing was read from (issue #565): the menu would otherwise
    // read as if it were the whole scan. Named, and offered for taking
    // again (issue #588), unless the notice above already offers it.
    final unread = _unreadPages;
    if (unread.isNotEmpty) {
      lines.add(
        AppNotice.info(
          key: const ValueKey<String>('scan-pages-unread'),
          message: l10n.scannedMenuPagesUnread(
            unread.length,
            _pageList(context, unread),
          ),
          icon: Icons.report_gmailerrorred_outlined,
          actions: <AppNoticeAction>[
            if (tooSmall.isEmpty)
              AppNoticeAction(
                label: l10n.scannedMenuRetakeAction,
                onPressed: () => _backToScan(context),
              ),
          ],
        ),
      );
    }
    // Pages that were read, but show a sign that a dish is missing (D106):
    // the menu would otherwise read as if it were whole.
    final doubtful = _doubtfulPages;
    if (doubtful.isNotEmpty) {
      final pageCount = _scannedPages?.pages.length ?? 0;
      lines.add(
        AppNotice.info(
          key: const ValueKey<String>('scan-pages-doubtful'),
          message: pageCount < 2
              ? l10n.scannedMenuPhotoDoubtful
              : l10n.scannedMenuPagesDoubtful(
                  doubtful.length,
                  _pageList(context, doubtful),
                ),
          icon: Icons.report_gmailerrorred_outlined,
          actions: <AppNoticeAction>[
            if (tooSmall.isEmpty && unread.isEmpty)
              AppNoticeAction(
                label: l10n.scannedMenuRetakeAction,
                onPressed: () => _backToScan(context),
              ),
          ],
        ),
      );
    }
    // A pasted, scanned or website menu stops at maxAnalysedDishes dishes
    // (issue #581): one that reached the cap may go on past them.
    final menu = controller.menu;
    if (menu != null && reachedDishCap(menu)) {
      lines.add(
        AppNotice.info(
          key: const ValueKey<String>('menu-dish-cap'),
          message: l10n.menuDishCapNotice(maxAnalysedDishes),
          icon: Icons.content_cut,
        ),
      );
    }
    if (lines.isEmpty) return const <Widget>[];
    return <Widget>[
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 6,
          children: lines,
        ),
      ),
    ];
  }

  /// How a scan read from several pages is laid out by page (issue
  /// #296), or null when the menu is not headed by page: a platform menu,
  /// a pasted one, a scan whose dishes name no page, and a one-page scan.
  ///
  /// The page count is the held scan's own; once its pages have left
  /// memory, it is the highest page a dish names.
  _Paging? _pagingFor(MenuController controller) {
    final attributed = controller.attributedPages;
    if (attributed.isEmpty) return null;
    final pages = _scannedPages;
    final pageCount = pages?.pages.length ?? attributed.last;
    if (pageCount < 2) return null;
    return _Paging(pageCount: pageCount, pages: pages);
  }

  /// One widget per row in [rows], with a keyed category header inserted
  /// before the first row of each category (issue #51) — the same
  /// [GlobalKey] [CategoryChips.onSelected] scrolls to through
  /// [_scrollToCategory].
  ///
  /// With [paging] (issue #296) a [ScannedPageHeader] heads each page's
  /// rows, the unknown-page header heading the rows no page was matched
  /// to; [rows] are already in page order, unknown last. A page the page
  /// filter emptied has no rows, so no header either. Inside a page the
  /// category headers follow as on any menu (issue #612), a section that
  /// runs on to the next page heading its rows there again.
  ///
  /// A dish still being checked (issue #578, D38,
  /// [MenuController.isStillChecking]) is drawn as not final yet.
  List<Widget> _dishRows(
    BuildContext context,
    MenuController controller,
    String localeTag,
    List<DishRow> rows, {
    _Paging? paging,
  }) {
    final widgets = <Widget>[];
    final perPage = <int?, int>{};
    if (paging != null) {
      for (final row in rows) {
        perPage.update(row.dish.page, (n) => n + 1, ifAbsent: () => 1);
      }
    }
    String? lastCategory;
    int? lastPage;
    var first = true;
    // A menu of one category (a paste with no headings) heads nothing: its
    // one heading only repeated the title above it (issue #593).
    final headed = controller.categoryCount > 1;
    // Nor do the dishes before a paste's or a scan's first heading: their
    // category's name is a placeholder that repeats the source label
    // (issue #622).
    final unheaded = controller.unheadedCategory;
    // How many headers of each name are already in the list (issue #286):
    // a menu can repeat a heading ("Mains" twice), so each header gets a
    // key of its own.
    final headers = <String, int>{};
    final keyed = <String, int>{};
    for (final row in rows) {
      if (paging != null) {
        final page = row.dish.page;
        if (first || page != lastPage) {
          lastPage = page;
          // A new page heads its first section again.
          lastCategory = null;
          widgets.add(_pageHeader(paging, page, perPage[page] ?? 0));
        }
      }
      if (headed && row.category != lastCategory) {
        lastCategory = row.category;
        if (row.category != unheaded) {
          final occurrence = headers.update(
            row.category,
            (n) => n + 1,
            ifAbsent: () => 0,
          );
          widgets.add(_categoryHeader(context, row.category, occurrence));
        }
      }
      first = false;
      widgets.add(_classifiedCard(controller, row, localeTag, keyed));
    }
    return widgets;
  }

  /// [row]'s [DishCard] in the list, keyed by [_dishRowKey] from [keyed]:
  /// the card of every dish the analysis placed, counted or not. A verdict
  /// still being checked (issue #578, D38,
  /// [MenuController.isStillChecking]) is marked provisional.
  Widget _classifiedCard(
    MenuController controller,
    DishRow row,
    String localeTag,
    Map<String, int> keyed,
  ) {
    return Padding(
      key: _dishRowKey(row, keyed),
      padding: const EdgeInsets.only(bottom: 12),
      child: DishCard(
        row: row,
        localeTag: localeTag,
        onShowScript: (shown) => unawaited(_openWaiterCard(shown)),
        note: controller.noteFor(row.dish.id),
        onEditNote: (edited) => unawaited(_openNoteEditor(edited)),
        // A pasted menu has no prices, and a website's are unverified
        // (D18, D19): neither shows one.
        showPrice:
            widget.ref.source != MenuSource.scan &&
            widget.ref.source != MenuSource.website,
        provisional: controller.isStillChecking(row.analysis),
        // What the person said about the dish, on the device (#655).
        worked: _memory?.outcomeFor(row)?.worked,
        isUsual: _memory?.isUsual(row) ?? false,
        onFeedback: _memory == null
            ? null
            : (marked) => unawaited(_openFeedback(controller, marked)),
        onReport: _onReportDish,
        reported: _reportedDishes.contains(row.dish.id),
        // What other diners shared about it (issue #656).
        confirmations: _confirmations?.dinersFor(row) ?? 0,
        diet: controller.dietReportFor(row.dish.id),
      ),
    );
  }

  /// The drinks and extras of the active verdict filter (issue #585,
  /// [MenuController.uncountedRows]): a heading saying the tile does not
  /// count them, then their cards. No category headers, so no category
  /// [GlobalKey] is used twice.
  Widget _uncountedSection(
    BuildContext context,
    AppLocalizations l10n,
    MenuController controller,
    String localeTag,
    List<DishRow> rows,
  ) {
    final keyed = <String, int>{};
    return Padding(
      key: const ValueKey('menuUncountedSection'),
      padding: const EdgeInsets.only(top: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              l10n.menuUncountedHeading,
              style: Theme.of(context).textTheme.titleSmall,
            ),
          ),
          for (final row in rows)
            _classifiedCard(controller, row, localeTag, keyed),
        ],
      ),
    );
  }

  /// The [ScannedPageHeader] over [page]'s [dishCount] visible dishes
  /// (issue #296), or over the dishes no page was matched to when [page]
  /// is null. While the scan's pages are held, it shows the page's
  /// thumbnail and opens the pages sheet at that page when tapped.
  Widget _pageHeader(_Paging paging, int? page, int dishCount) {
    final Widget header;
    if (page == null) {
      header = ScannedPageHeader.unknown(dishCount: dishCount);
    } else {
      final pages = paging.pages;
      final held = pages != null && page <= pages.pages.length;
      header = ScannedPageHeader(
        number: page,
        total: paging.pageCount,
        thumbnail: held ? pages.pages[page - 1] : null,
        dishCount: dishCount,
        onTap: held
            ? () => unawaited(_openScannedPages(pages, initialPage: page - 1))
            : null,
      );
    }
    return Padding(
      padding: const EdgeInsets.only(top: 4, bottom: 10),
      child: header,
    );
  }

  /// The keyed heading shown before a category's first visible row
  /// (issue #51). The [GlobalKey] comes from [_categoryKeyFor] rather than
  /// a fresh one, so it stays stable across rebuilds as the filter or the
  /// search narrows and widens what is visible — [_scrollToCategory] needs
  /// the same key to keep pointing at the same element.
  ///
  /// [occurrence] counts earlier headers of the same name (issue #286).
  /// A heading one level under the venue's name (issue #619), so a screen
  /// reader can jump from section to section.
  Widget _categoryHeader(
    BuildContext context,
    String category,
    int occurrence,
  ) {
    return Padding(
      padding: const EdgeInsets.only(top: 4, bottom: 8),
      child: KeyedSubtree(
        key: _categoryKeyFor(category, occurrence),
        child: Semantics(
          header: true,
          headingLevel: 3,
          container: true,
          child: SizedBox(
            width: double.infinity,
            child: Text(
              TextNormaliser.stripBidiControls(category),
              textDirection: contentDirection(
                category,
                Directionality.of(context),
              ),
              style: Theme.of(context).textTheme.titleSmall,
            ),
          ),
        ),
      ),
    );
  }

  /// The stable [GlobalKey] for [category]'s header, created once and
  /// reused from [_categoryKeys] on every later call (issue #51). Keyed
  /// by [occurrence] too, the [occurrence]th header of that name (0 for
  /// the first), so a repeated heading never puts one [GlobalKey] on two
  /// headers (issue #286); a chip jumps to the first.
  GlobalKey _categoryKeyFor(String category, [int occurrence = 0]) =>
      _categoryKeys.putIfAbsent((category, occurrence), GlobalKey.new);

  /// The key of [row]'s card in the list (issues #286, #490): its dish id,
  /// so a card's own state — an open waiter script, a photo already
  /// drawn — stays with its dish when a filter or a search moves it, and
  /// [seen] counts that id's earlier cards, so a dish listed twice keeps
  /// two keys.
  Key _dishRowKey(DishRow row, Map<String, int> seen) {
    final id = row.dish.id;
    final occurrence = seen.update(id, (n) => n + 1, ifAbsent: () => 0);
    return ValueKey<(String, int)>((id, occurrence));
  }

  /// Scrolls the loaded-menu list so [category]'s header is on screen
  /// (issue #51's chip jump).
  ///
  /// The list is an ordinary [ListView], which — like every [ListView] —
  /// builds only the rows near the viewport (CLAUDE.md's own trap): a
  /// header far below the fold may not exist in the element tree yet, so
  /// [Scrollable.ensureVisible] on its [GlobalKey] would have nothing to
  /// scroll to. [ScrollPosition.maxScrollExtent] is itself only an
  /// estimate until every row is built, so jumping to it once can still
  /// land short of a header many rows further down; jumping to the
  /// *current* estimate, waiting a frame, and reading the (now larger,
  /// since more rows just got built to satisfy that jump) estimate again
  /// converges on the true end after a few rounds — each jump forces the
  /// rows between the last one and this one to be built, in the order a
  /// [ListView]'s sliver always builds to satisfy a new offset. The loop
  /// stops once the estimate stops growing (every row is now built) or
  /// the header is found, whichever comes first; a header already built —
  /// on screen, or just off it — skips the loop and goes straight to
  /// [Scrollable.ensureVisible].
  Future<void> _scrollToCategory(String category) async {
    final key = _categoryKeyFor(category);
    if (_scrollController.hasClients) {
      var knownMaxExtent = -1.0;
      while (key.currentContext == null) {
        final maxExtent = _scrollController.position.maxScrollExtent;
        if (maxExtent <= knownMaxExtent) break;
        knownMaxExtent = maxExtent;
        _scrollController.jumpTo(maxExtent);
        await WidgetsBinding.instance.endOfFrame;
      }
    }
    final target = key.currentContext;
    if (target == null || !target.mounted) return;
    await Scrollable.ensureVisible(
      target,
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeInOut,
    );
  }

  /// The unclassified section: a neutral heading naming the count, an
  /// explanation, and every dish as a [DishCard] with the neutral "Not
  /// classified" badge (issue #244) — never dropped, regardless of
  /// [MenuFilter] (architecture.md §6.6, constraint 8). No "Try again":
  /// Keton and the rule engine answer the same dishes the same way, so
  /// analysing them again changed nothing the user could see (issue #587).
  Widget _unclassifiedSection(
    BuildContext context,
    AppLocalizations l10n,
    MenuController controller,
    String localeTag,
  ) {
    final rows = controller.unclassifiedRows;
    final keyed = <String, int>{};
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            l10n.unclassifiedTitle(rows.length),
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const SizedBox(height: 4),
          Text(l10n.unclassifiedExplain),
          const SizedBox(height: 8),
          for (final row in rows)
            Padding(
              key: _dishRowKey(row, keyed),
              padding: const EdgeInsets.only(bottom: 12),
              child: DishCard(
                row: row,
                localeTag: localeTag,
                onShowScript: (shown) => unawaited(_openWaiterCard(shown)),
                unclassified: true,
                // Only a dish the menu lists; a stray name has no category.
                onReport: row.category.isEmpty ? null : _onReportDish,
                reported: _reportedDishes.contains(row.dish.id),
                // The same price rule as the classified cards; a dish
                // the menu does not contain has no price to show.
                showPrice:
                    widget.ref.source != MenuSource.scan &&
                    widget.ref.source != MenuSource.website &&
                    row.category.isNotEmpty,
              ),
            ),
        ],
      ),
    );
  }

  /// Opens the full-screen [WaiterCardSheet] for [row] as a modal.
  Future<void> _openWaiterCard(DishRow row) {
    final controller = context.read<MenuController>();
    return showKetoClubSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (_) => WaiterCardSheet(
        row: row,
        screenBrightness: widget.screenBrightness,
        safetyText: _safetyText(AppLocalizations.of(context)!, controller),
      ),
    );
  }

  /// "Last time" under the header (issue #655, the RestaurantPage
  /// mockup): the person's usual order here, else the dish that last
  /// worked for them, with a way to show it as a waiter card. Null when
  /// nothing worked here yet.
  Widget? _lastTimeBox(BuildContext context, AppLocalizations l10n) {
    final memory = _memory;
    if (memory == null) return null;
    final usual = memory.usual;
    final worked = memory.lastWorked;
    final String dishName;
    final String category;
    final String? said;
    final Set<DietProfile>? writtenFor;
    final DateTime when;
    if (usual != null) {
      dishName = usual.dishName;
      category = usual.category;
      said = usual.waiterLine;
      writtenFor = usual.preferences;
      when = usual.savedAt;
    } else if (worked != null) {
      dishName = worked.name;
      category = worked.category;
      said = worked.waiterLine;
      writtenFor = worked.preferences;
      when = worked.markedAt;
    } else {
      return null;
    }
    final controller = context.watch<MenuController>();
    final (:safe, :line) = rememberedOrder(
      line: said,
      writtenFor: writtenFor,
      now: controller.dietProfiles,
      verdict: controller.verdictOf(category: category, name: dishName),
    );
    final theme = Theme.of(context);
    final tone = VerdictColors.of(context).green;
    final ambient = Directionality.of(context);
    final date = DateFormat.MMMd(
      Localizations.localeOf(context).toLanguageTag(),
    ).format(when.toLocal());
    final body = l10n.myPlacesLastTimeWorked(dishName);
    return DecoratedBox(
      key: const ValueKey<String>('myPlacesLastTime'),
      decoration: BoxDecoration(
        color: tone.tint,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(14, 12, 14, 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              l10n.myPlacesLastTimeHeading(date).toUpperCase(),
              style: theme.textTheme.labelSmall?.copyWith(
                color: tone.ink,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.7,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              body,
              style: theme.textTheme.bodyMedium?.copyWith(color: tone.ink),
            ),
            if (line != null) ...[
              const SizedBox(height: 4),
              Text(
                line,
                textDirection: contentDirection(line, ambient),
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: tone.ink,
                  fontStyle: FontStyle.italic,
                ),
              ),
            ],
            if (safe)
              TextButton(
                style: TextButton.styleFrom(
                  foregroundColor: tone.ink,
                  padding: EdgeInsets.zero,
                ),
                onPressed: () => unawaited(
                  _openRememberedCard(dishName: dishName, line: line),
                ),
                child: Text(
                  usual != null
                      ? l10n.myPlacesShowUsualCard
                      : l10n.myPlacesShowWorkedCard,
                ),
              )
            else
              Padding(
                padding: const EdgeInsets.only(top: 4, bottom: 8),
                child: Text(
                  l10n.myPlacesLastTimeOtherPreferences,
                  style: theme.textTheme.bodyMedium?.copyWith(color: tone.ink),
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// Opens the [WaiterCardSheet] for a remembered dish (issue #655): its
  /// name, and the line the person saved in place of the dish's script.
  Future<void> _openRememberedCard({
    required String dishName,
    required String? line,
  }) {
    final row = DishRow(
      dish: Dish(
        id: 'myPlaces',
        name: dishName,
        description: '',
        price: 0,
        options: const <DishOption>[],
      ),
      category: '',
    );
    return showKetoClubSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (_) => WaiterCardSheet(
        row: row,
        script: line,
        screenBrightness: widget.screenBrightness,
      ),
    );
  }

  /// Opens "How was the dish?" for [row] (issue #655): the answer, the
  /// line said to the waiter (the dish's own script to start from), a
  /// note and the usual-order switch, kept on the device through the
  /// [PlaceMemoryController].
  Future<void> _openFeedback(MenuController controller, DishRow row) async {
    final memory = _memory;
    if (memory == null) return;
    final earlier = memory.outcomeFor(row);
    // A line written under other preferences is not offered as if it were
    // written for today's.
    final earlierLine = rememberedOrder(
      line: earlier?.waiterLine,
      writtenFor: earlier?.preferences,
      now: controller.dietProfiles,
      verdict: row.analysis,
    ).line;
    // Shared as a count only for a menu on the map, with a backend (#656).
    final confirmations = _confirmations;
    final canShare = confirmations != null && confirmations.canConfirm;
    // The share switch starts where the person last left it (D54).
    final initialShare = !canShare || await confirmations.shareByDefault();
    if (!mounted) return;
    await showKetoClubSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (_) => DishFeedbackSheet(
        dishName: row.dish.name,
        initialWorked: earlier?.worked,
        initialWaiterLine: earlierLine ?? row.analysis?.modification,
        initialNote: earlier?.note,
        initialUsual: memory.isUsual(row),
        onSave: (feedback) {
          unawaited(
            memory.saveFeedback(
              row,
              feedback,
              preferences: controller.dietProfiles,
              name: _realName(controller),
              city: controller.historyCity ?? widget.hint?.city,
            ),
          );
        },
        onClear: earlier == null
            ? null
            : () => unawaited(memory.clearFeedback(row)),
        onShare: canShare
            ? () => unawaited(_shareDish(confirmations, row))
            : null,
        initialShare: initialShare,
        onShareChoice: canShare
            ? (share) => unawaited(confirmations.rememberShare(share))
            : null,
      ),
    );
  }

  /// Shares that [row]'s dish worked (issue #656) and says what came of
  /// it: counted, already counted, or why it was not shared.
  Future<void> _shareDish(
    DishConfirmationController confirmations,
    DishRow row,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    final l10n = AppLocalizations.of(context)!;
    final result = await confirmations.confirm(row);
    if (!mounted) return;
    messenger.showSnackBar(
      SnackBar(content: Text(dishConfirmResultCopy(l10n, result))),
    );
  }

  /// Opens [NoteEditorSheet] for [row]'s dish as a modal, saving or
  /// clearing the note through this screen's [MenuController] (issue
  /// #52). Reads the controller once, before the sheet opens, rather than
  /// inside the builder: a bottom sheet's `builder` is not itself
  /// rebuilt by `context.watch` the way this screen's own `build` is, so
  /// the callbacks below close over the controller instance directly.
  Future<void> _openNoteEditor(DishRow row) {
    final controller = context.read<MenuController>();
    return showKetoClubSheet<void>(
      context: context,
      builder: (_) => NoteEditorSheet(
        dishName: row.dish.name,
        initialNote: controller.noteFor(row.dish.id),
        onSave: (note) => unawaited(controller.setNote(row.dish.id, note)),
        onClear: () => unawaited(controller.clearNote(row.dish.id)),
      ),
    );
  }
}

/// How a scan read from several pages is laid out by page on the menu
/// screen (issue #296).
final class _Paging {
  const new({required this.pageCount, required this.pages});

  /// How many pages the scan has: the held scan's own count, or the
  /// highest page a dish names once the pages have left memory.
  final int pageCount;

  /// The scan's pages, or null once they have left memory.
  final ScannedMenu? pages;
}
