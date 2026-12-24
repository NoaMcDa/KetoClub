import 'dart:async';

// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/models/place.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/state/history_sync_controller.dart';
import 'package:ketoclub/state/my_places_controller.dart';
import 'package:ketoclub/state/saved_controller.dart';
import 'package:ketoclub/theme/verdict_colors.dart';
import 'package:ketoclub/utils/constants.dart';
import 'package:ketoclub/utils/premium_gates.dart';
import 'package:ketoclub/utils/venue_route.dart';
import 'package:ketoclub/widgets/content_direction.dart';
import 'package:ketoclub/widgets/content_width.dart';
import 'package:ketoclub/widgets/control_semantics.dart';
import 'package:ketoclub/widgets/diet_menu_widgets.dart';
import 'package:ketoclub/widgets/diet_preferences_scope.dart';
import 'package:ketoclub/widgets/engine_chip.dart';
import 'package:ketoclub/widgets/keto_score_badge.dart';
import 'package:ketoclub/widgets/menu_name_copy.dart';
import 'package:ketoclub/widgets/my_places_lists.dart';
import 'package:ketoclub/widgets/premium_gate.dart';
import 'package:ketoclub/widgets/rename_menu_dialog.dart';
import 'package:ketoclub/widgets/skeletons.dart';
import 'package:provider/provider.dart';

/// The title a Recent row shows, by the one rule every screen names a menu
/// by ([menuName], issue #609): the venue name its visit recorded, else its
/// cached menu's own; else a pasted or scanned menu's first dishes (issue
/// #591), a website's host, or the reference.
String _entryTitle(RecentEntry entry, AppLocalizations l10n) => menuName(
  entry.ref,
  l10n,
  name: entry.venueName,
  firstDishNames: entry.firstDishNames,
  dishCount: entry.dishCount,
  origin: entry.scanOrigin,
);

/// Where a Recent row's menu came from (issues #313, #609): its source,
/// with the venue's city beside it when the visit recorded one, and never
/// the row's [title] again; null when that leaves nothing to say.
String? _sourceLabel(RecentEntry entry, String title, AppLocalizations l10n) =>
    menuSourceLabel(
      entry.ref,
      l10n,
      title: title,
      origin: entry.scanOrigin,
      city: entry.city,
    );

/// Whether a Recent row's menu can be opened, and for how long it opens
/// from this device (issue #313): kept, the cache countdown, expired, not
/// on this device (opens online), or — for a scan, which no platform can
/// serve again — gone. Null when there is nothing true to say: a map
/// restaurant's menu ([isPlaceRef]) is dated from the day it was stored on
/// Komeet's server, so one opened a moment ago would read as expired,
/// and as it still would once refreshed (issue #786).
String? _availabilityLabel(
  RecentEntry entry,
  DateTime now,
  AppLocalizations l10n,
) {
  final cached = entry.cached;
  if (cached == null) {
    return entry.isGone ? l10n.savedScanGone : l10n.savedNotOnDevice;
  }
  if (isPlaceRef(entry.ref)) return cached.pinned ? l10n.savedKept : null;
  // A scan or paste has no platform to ask again, so the cache never
  // expires it and there is no countdown to show (#288); the row says why
  // (issue #591).
  if (entry.ref.source == MenuSource.scan) return l10n.savedScanKept;
  if (cached.pinned) return l10n.savedKept;
  return cacheExpiryLabel(cached.fetchedAt, now, l10n);
}

/// The bucketed "time ago" phrase for [then] relative to [now] — this
/// file's own copy of `menu_screen.dart`'s `_ageLabel`, kept local so each
/// screen file stays self-contained (architecture.md §18.2).
String _ageLabel(DateTime then, DateTime now, AppLocalizations l10n) {
  final elapsed = now.difference(then);
  if (elapsed.inMinutes < 1) return l10n.ageJustNow;
  if (elapsed.inHours < 1) return l10n.ageMinutes(elapsed.inMinutes);
  if (elapsed.inDays < 1) return l10n.ageHours(elapsed.inHours);
  return l10n.ageDays(elapsed.inDays);
}

/// How long a cached menu has left, phrased like [_ageLabel] but looking
/// forward: the time from [now] to `fetchedAt + ttl`, rounded up to the
/// next minute and bucketed into minutes, hours and days. A menu already
/// past its window reads [AppLocalizations.savedExpired] — it is still
/// listed, and opening it refreshes it.
///
/// [ttl] defaults to [menuCacheTtl], the window `CachedMenuRepository`
/// serves a cached menu for.
String cacheExpiryLabel(
  DateTime fetchedAt,
  DateTime now,
  AppLocalizations l10n, {
  Duration ttl = menuCacheTtl,
}) {
  final remaining = fetchedAt.add(ttl).difference(now);
  if (remaining <= Duration.zero) return l10n.savedExpired;
  final minutes = (remaining.inMicroseconds / Duration.microsecondsPerMinute)
      .ceil();
  final rounded = Duration(minutes: minutes);
  if (rounded.inHours < 1) return l10n.savedExpiresMinutes(rounded.inMinutes);
  if (rounded.inDays < 1) return l10n.savedExpiresHours(rounded.inHours);
  return l10n.savedExpiresDays(rounded.inDays);
}

/// The Recent tab (architecture.md §6.6; issues #48, #313): every menu
/// opened on this device, most recently opened first, with swipe or a
/// trailing action to remove one.
///
/// The list is the visit history (`VisitHistoryStore`, issue #307), not
/// the cache: a menu stays listed, with the score and counts it last had,
/// after its cached copy has expired or gone. Each row joins the cache to
/// say how fresh it is — kept, a countdown, expired, or not on this device
/// — and a cached menu opens offline exactly as it did online, the
/// repository behind [SavedController] serving cache first.
///
/// Reads its [SavedController] from `provider` and loads it once, after
/// the first frame, the same way `MenuScreen` and `SettingsScreen` defer
/// their own loads: a `StatefulWidget` with an `initState` that posts a
/// callback, so building this screen never itself starts I/O.
class SavedScreen extends StatefulWidget {
  /// Creates the Saved tab, the same on a phone and in a browser (issue
  /// #733).
  const new({super.key});

  @override
  State<SavedScreen> createState() => _SavedScreenState();
}

class _SavedScreenState extends State<SavedScreen> {
  Timer? _tick;

  /// This screen's own messenger (issue #640): the "Removed … Undo" bar
  /// belongs to the Recent list, so it is shown here and goes when the tab
  /// is left. Shown by the app's messenger it stayed up over the next tab,
  /// where its Undo had nothing left to act on.
  final GlobalKey<ScaffoldMessengerState> _messengerKey =
      GlobalKey<ScaffoldMessengerState>();

  /// The view the person chose on the My places chips (issue #655); null
  /// until they choose, when [defaultMyPlacesView] picks it.
  MyPlacesView? _view;

  /// Lets go of the removal whose Undo is on offer, if any: called when
  /// its bar closes, and when this screen goes with the bar still up,
  /// which closes the bar without a word (issue #640).
  VoidCallback? _forgetOffered;

  @override
  void dispose() {
    _tick?.cancel();
    _forgetOffered?.call();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    // The expiry and "opened ... ago" labels are bucketed to the minute and
    // read the clock only when built, so rebuild once a minute (issue #288).
    _tick = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted) setState(() {});
    });
    // Deferred to after the first frame, so building this screen never
    // itself starts the load — a widget's build method must stay free of
    // side effects. See the class doc for why this must be a
    // StatefulWidget rather than provider's create.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(context.read<SavedController>().load());
      unawaited(context.read<MyPlacesController?>()?.load());
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final controller = context.watch<SavedController>();
    final places = context.watch<MyPlacesController?>();
    final recent = controller.isLoading
        ? _loadingList(l10n)
        : controller.entries.isEmpty
        ? _emptyState(context, l10n)
        : _list(context, l10n, controller);

    return ScaffoldMessenger(
      key: _messengerKey,
      child: Scaffold(
        appBar: ContentAppBar(appBar: AppBar(title: Text(l10n.myPlacesTitle))),
        body: ContentWidth(
          // Without My places (a test's own provider set) the tab is the
          // Recent list alone, as before issue #655.
          child: places == null
              ? recent
              : _myPlaces(context, l10n, places, recent),
        ),
      ),
    );
  }

  /// My places (issue #655, the `MyPlaces` mockup): a line saying what it
  /// keeps and where, the Liked / Dishes that worked / Recent chips, and
  /// the chosen view. Recent is [recent], the list this tab always showed.
  Widget _myPlaces(
    BuildContext context,
    AppLocalizations l10n,
    MyPlacesController places,
    Widget recent,
  ) {
    if (!places.loaded) return _loadingList(l10n);
    final view = _view ?? defaultMyPlacesView(places);
    final saved = context.read<SavedController>();
    void open(VenueRef ref, String? name, String? city) => unawaited(
      Navigator.pushNamed<Object?>(
        context,
        venueRoutePath(ref),
        arguments: VenueOpenHint(name: name, city: city),
      ).then((_) {
        // A like or a dish may have changed while the menu was open.
        if (!mounted) return;
        unawaited(places.load(showLoading: false));
        unawaited(saved.load(showLoading: false));
      }),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                (context.watch<HistorySyncController?>()?.isOn ?? false)
                    ? l10n.myPlacesIntroSynced
                    : l10n.myPlacesIntro,
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 12),
              MyPlacesChips(
                selected: view,
                onSelected: (chosen) => setState(() => _view = chosen),
              ),
            ],
          ),
        ),
        Expanded(
          child: switch (view) {
            MyPlacesView.liked => MyPlacesLikedList(
              places: places,
              onOpen: open,
            ),
            MyPlacesView.dishes => MyPlacesDishesList(
              places: places,
              onOpen: open,
            ),
            MyPlacesView.recent => recent,
          },
        ),
      ],
    );
  }

  /// Three [SavedEntrySkeleton]s in place of a spinner while
  /// [SavedController.load] is in flight (issue #63), wrapped in one live
  /// [Semantics] label — the skeletons themselves exclude their own
  /// semantics, so a screen reader hears [l10n]'s `savedLoading` copy
  /// once, not three times.
  Widget _loadingList(AppLocalizations l10n) {
    return Semantics(
      liveRegion: true,
      label: l10n.savedLoading,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
        children: const [
          SavedEntrySkeleton(),
          SizedBox(height: 8),
          SavedEntrySkeleton(),
          SizedBox(height: 8),
          SavedEntrySkeleton(),
        ],
      ),
    );
  }

  /// Shown when nothing is listed yet — before the first menu has ever
  /// been opened, or once every entry has been removed. The same icon and
  /// layout issue #11's original placeholder used; only the body copy
  /// changed, since this screen is no longer "coming in a later update".
  ///
  /// The same words and the same two actions on a phone and in a browser
  /// (issue #733; since D61 a phone opens menus as a browser does), naming
  /// no platform:
  ///
  /// - "Find a restaurant on the map", filled: the map is where restaurants
  ///   are found on every device.
  /// - "Paste or scan a menu", outlined: the Scan tab, for a menu the map
  ///   does not have.
  ///
  /// Each switches tab the way `AppShell`'s own destination tap does — a
  /// [Navigator.pushReplacementNamed] to the tab's route, `/` or `/scan`,
  /// so the tab stack never grows and the navigation bar picks up the new
  /// tab on the very next frame (issue #63).
  Widget _emptyState(BuildContext context, AppLocalizations l10n) {
    void switchTo(String route) =>
        Navigator.of(context).pushReplacementNamed(route);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.history, size: 48),
            const SizedBox(height: 16),
            Text(l10n.savedPlaceholderBody, textAlign: TextAlign.center),
            const SizedBox(height: 16),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton(
                  onPressed: () => switchTo('/'),
                  child: Text(l10n.savedEmptyFindOnMap),
                ),
                OutlinedButton(
                  onPressed: () => switchTo('/scan'),
                  child: Text(l10n.actionOpenScan),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// The Recent list, `controller.entries` already most recently opened
  /// first.
  Widget _list(
    BuildContext context,
    AppLocalizations l10n,
    SavedController controller,
  ) {
    final entries = controller.entries;
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
      itemCount: entries.length,
      separatorBuilder: (_, _) => const SizedBox(height: 8),
      itemBuilder: (context, index) {
        final entry = entries[index];
        return _SavedEntryTile(
          entry: entry,
          // A scan whose copy has gone cannot open: no platform can serve
          // it again (issue #313).
          onTap: entry.isGone
              ? null
              : () => unawaited(
                  Navigator.pushNamed<Object?>(
                    context,
                    venueRoutePath(entry.ref),
                    // Issue #169: pass the venue's name (and, since #313,
                    // its city) through the route in a VenueOpenHint (issue
                    // #307), so the menu header shows the venue's real name
                    // rather than the raw slug — cached or not
                    // (`_generateRoute` in app.dart reads it). Null-safe: an
                    // entry with no name falls back to the slug, unchanged.
                    arguments: VenueOpenHint(
                      name: entry.venueName,
                      city: entry.city,
                    ),
                  ).then((_) {
                    // The menu opened over this list may have been refreshed
                    // or re-analysed: re-read the scores and expiries (#288).
                    if (mounted) unawaited(controller.load(showLoading: false));
                  }),
                ),
          onRemove: () => _removeWithUndo(context, controller, entry),
          // Only a scanned menu is the user's to name (issue #315).
          onRename: entry.ref.source == MenuSource.scan
              ? () => unawaited(_rename(context, controller, entry))
              : null,
          onTogglePin: () => unawaited(_togglePin(context, controller, entry)),
        );
      },
    );
  }

  /// Keeps [entry]'s menu past the cache window, or stops keeping it.
  ///
  /// Keeping a menu to open offline is Premium's offline use (issue #664,
  /// D53): in a build that sells Premium, starting to keep one opens the
  /// paywall first for a person without it, and nothing is kept unless
  /// Premium is active when it closes. Letting a kept menu go is never
  /// gated, and a build that sells nothing keeps exactly as before.
  Future<void> _togglePin(
    BuildContext context,
    SavedController controller,
    RecentEntry entry,
  ) async {
    final kept = entry.isPinned;
    bool locks(PremiumAccess access) =>
        PremiumGates.locksKeepingMenu(access, kept: kept);
    if (premiumLocks(context, locks)) {
      final allowed = await passPremiumGate(
        context,
        PremiumFeature.offlineUse,
        locks: locks,
      );
      if (!allowed) return;
    }
    await controller.setPinned(entry.ref, pinned: !kept);
  }

  /// Asks for a new name and city for the scanned menu [entry] and hands
  /// them to [SavedController.rename] (issue #315); nothing happens when
  /// the dialog is cancelled.
  Future<void> _rename(
    BuildContext context,
    SavedController controller,
    RecentEntry entry,
  ) async {
    final result = await showRenameMenuDialog(
      context,
      initialName: entry.venueName,
      initialCity: entry.city,
    );
    if (result == null) return;
    await controller.rename(entry.ref, name: result.name, city: result.city);
  }

  /// Removes [entry] through [SavedController.remove], which deletes it
  /// from the history and the cache at once (issue #640), and offers an
  /// undo `SnackBar`. Undone within the `SnackBar`'s lifetime,
  /// [SavedController.restore] writes it back as it was; once the
  /// `SnackBar` closes, [SavedController.forget] lets go of the copy kept
  /// for that undo.
  ///
  /// The bar replaces one still showing for an earlier removal, so the
  /// latest removal's Undo is offered at once instead of waiting its turn
  /// behind it. And it is shown by this screen's own messenger
  /// ([_messengerKey]), so it leaves with the Recent tab.
  void _removeWithUndo(
    BuildContext context,
    SavedController controller,
    RecentEntry entry,
  ) {
    final removal = controller.remove(entry.ref);
    if (removal == null) return;
    final messenger = _messengerKey.currentState;
    if (messenger == null) {
      controller.forget(removal);
      return;
    }
    final l10n = AppLocalizations.of(context)!;
    final title = _entryTitle(removal.entry, l10n);

    messenger.removeCurrentSnackBar();
    _forgetOffered = () => controller.forget(removal);
    unawaited(
      messenger
          .showSnackBar(
            SnackBar(
              content: Text(l10n.savedRemovedMessage(title)),
              // A SnackBar with an action persists by default in this SDK,
              // which would leave the undo on offer forever.
              persist: false,
              action: SnackBarAction(
                label: l10n.savedUndo,
                onPressed: () => unawaited(controller.restore(removal)),
              ),
            ),
          )
          .closed
          .then((_) => controller.forget(removal)),
    );
  }
}

/// One row in the Recent list (issue #313): venue name with its keto
/// score inline; platform, city and when it was last opened; whether and
/// for how long it opens from this device; dish count, the green and
/// yellow counts of its analysis, and an [EngineChip] when
/// the cached menu was analysed; and a way to remove it by swipe or by
/// [onRemove]'s trailing button.
///
/// The numbers come from the cached menu when there is one, else from the
/// snapshot the visit took. The pin shows only while a cached copy exists
/// to keep. A scan whose copy has gone ([RecentEntry.isGone]) is listed
/// disabled — [onTap] is null — but can still be removed.
///
/// No photo: the cache holds no venue image (a `Menu` carries none, only
/// dishes do), so there is nothing honest to show in its place (#252).
class _SavedEntryTile extends StatelessWidget {
  const new({
    required this.entry,
    required this.onTap,
    required this.onRemove,
    required this.onRename,
    required this.onTogglePin,
  });

  /// The opened menu this row summarises.
  final RecentEntry entry;

  /// Called when the row itself is tapped, to open [entry]'s menu; null
  /// when it cannot open, which disables the row.
  final VoidCallback? onTap;

  /// Called on a swipe-to-dismiss or a tap on the trailing remove button.
  final VoidCallback onRemove;

  /// Called by the row's Rename button (issue #641), a
  /// long-press on the row, or the screen reader's "Rename" action, to
  /// name [entry]'s scanned menu (issue #315); null for a menu a platform
  /// names, which has none of them.
  final VoidCallback? onRename;

  /// Called on a tap on the pin toggle, to keep [entry] past its expiry
  /// or stop keeping it.
  final VoidCallback onTogglePin;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final now = DateTime.now();
    final title = _entryTitle(entry, l10n);
    final opened = now.difference(entry.visit.lastOpenedAt).inMinutes < 1
        ? l10n.savedOpenedJustNow
        : l10n.savedOpenedAgo(_ageLabel(entry.visit.lastOpenedAt, now, l10n));
    final availability = _availabilityLabel(entry, now, l10n);
    // Under preferences other than keto alone (D64) the row shows how the
    // menu suits them, or that this device cannot say: never keto numbers.
    final byPreferences = watchDietPreferences(context) != null;
    final fit = byPreferences ? entry.fit : null;
    final score = byPreferences ? null : entry.score;
    final dishCount = entry.dishCount;
    final foodCount = entry.foodCount;
    final green = entry.greenCount;
    final yellow = entry.yellowCount;
    final red = entry.redCount;
    final engine = byPreferences ? null : entry.engine;
    final openCount = entry.visit.openCount;
    final verdicts = VerdictColors.of(context);
    // The menu's three tiles, by the same names (issue #591): the row
    // showed only two, worded so "0 dishes as-is" read like a total.
    final counts = <Widget>[
      if (dishCount != null) Text(_dishCountLabel(l10n, dishCount, foodCount)),
      // An English menu has no verdicts for now (D40): the row says why
      // it shows no score or counts (issue #610).
      if (entry.inUnservedLanguage)
        _NoVerdictsNote(text: l10n.savedEntryNoVerdictsEnglish)
      else if (byPreferences && fit == null)
        _NoVerdictsNote(text: l10n.savedNotCheckedForYou),
      if (fit != null) ...[
        _VerdictCount(
          label: l10n.dietVerdictSuitable,
          count: fit.suitable,
          tone: verdicts.green,
        ),
        _VerdictCount(
          label: l10n.dietVerdictWithChange,
          count: fit.withChange,
          tone: verdicts.amber,
        ),
        _VerdictCount(
          label: l10n.dietVerdictNotSuitable,
          count: fit.notSuitable,
          tone: verdicts.red,
        ),
      ],
      if (score != null && green != null)
        _VerdictCount(
          label: l10n.tileGreenLabel,
          count: green,
          tone: verdicts.green,
        ),
      if (score != null && yellow != null)
        _VerdictCount(
          label: l10n.tileYellowLabel,
          count: yellow,
          tone: verdicts.amber,
        ),
      if (score != null && red != null)
        _VerdictCount(label: l10n.tileRedLabel, count: red, tone: verdicts.red),
      if (engine != null) EngineChip(engine: engine),
    ];
    final pinnable = entry.isCached && entry.ref.source != MenuSource.scan;

    return Dismissible(
      key: ValueKey(entry.ref.cacheKey),
      direction: DismissDirection.endToStart,
      onDismissed: (_) => onRemove(),
      background: DecoratedBox(
        decoration: BoxDecoration(
          color: theme.colorScheme.errorContainer,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Align(
            alignment: AlignmentDirectional.centerEnd,
            child: Icon(
              Icons.delete_outline,
              color: theme.colorScheme.onErrorContainer,
            ),
          ),
        ),
      ),
      child: _renamable(
        l10n,
        title,
        Card(
          margin: EdgeInsets.zero,
          // The tile's hover and focus highlight follows the card's rounded
          // corners instead of a square past them (issue #641).
          clipBehavior: Clip.antiAlias,
          child: _RowFocusTint(
            builder: (focusNode, focusColor) => ListTile(
              focusNode: focusNode,
              focusColor: focusColor,
              enabled: onTap != null,
              onTap: onTap,
              title: _title(context, title, switch ((score, fit?.percent)) {
                (final score?, _) => KetoScoreBadge(score: score, inline: true),
                (_, final percent?) => DietFitInline(percent: percent),
                _ => null,
              }),
              subtitle: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SizedBox(height: 4),
                  Text(
                    menuSourceLine(
                      _sourceLabel(entry, title, l10n),
                      opened,
                      l10n,
                    ),
                  ),
                  const SizedBox(height: 2),
                  // The pin sits beside the line it changes, with a word, not
                  // only an icon (issue #591).
                  Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 4,
                    children: [
                      if (availability != null)
                        Text(availability, style: theme.textTheme.bodySmall),
                      if (pinnable) _keepButton(l10n, title),
                      // Only a scan is renamed, and a scan has no Keep
                      // button: the one slot holds either (issue #641).
                      if (onRename case final rename?)
                        _renameButton(l10n, title, rename),
                    ],
                  ),
                  if (openCount > 1) ...[
                    const SizedBox(height: 2),
                    Text(
                      l10n.savedOpenCount(openCount),
                      style: theme.textTheme.bodySmall,
                    ),
                  ],
                  if (counts.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 8,
                      runSpacing: 4,
                      children: counts,
                    ),
                  ],
                ],
              ),
              // One node that also takes the focus with the button (R5
              // T9, as #642 did elsewhere): a screen reader stays on the
              // row no longer while Enter would remove it.
              trailing: ControlSemantics(
                label: l10n.savedRemoveSemanticLabel(title),
                onTap: onRemove,
                child: IconButton(
                  // The one destructive look, shared with Settings' "Clear"
                  // (#254); the Keep button stays neutral.
                  icon: Icon(Icons.delete_outline, color: verdicts.red.ink),
                  tooltip: l10n.savedRemove,
                  onPressed: onRemove,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// The row's name, with its number, [badge], at the end of the row when
  /// there is one.
  ///
  /// [title] reads in the direction of its own words (issue #591) and
  /// starts on that direction's side (issue #628): a menu named by its
  /// Hebrew dishes begins at the right of an English row, so its ellipsis
  /// is the name's tail, not a mark at the row's start. It holds to two
  /// lines with an ellipsis, as the menu header does (issue #641).
  ///
  /// The score keeps one place whatever the name's direction (issue
  /// #641): at the end of the row in the interface's direction, the right
  /// of an English row and the left of a Hebrew one. It no longer follows
  /// the name, which put it first, or at the far edge, when the name read
  /// the other way. With or without a score the name spans what is left
  /// of the row, so every row places it by the one rule (#610: an English
  /// menu's row has no score).
  ///
  /// On a phone (a title narrower than [_scoreBesideNameWidth]) the score
  /// goes under the name instead, at the start of the row in the
  /// interface's direction, so the name keeps the whole line (R5 T14): the
  /// badge beside it left the name less than half of it. A web address
  /// breaks only after a dot, never inside a word.
  Widget _title(BuildContext context, String title, Widget? badge) {
    final direction = contentDirection(title, Directionality.of(context));
    final shown = _breakableAddress(title);
    final name = Text(
      shown,
      // A screen reader reads the address without the break marks.
      semanticsLabel: shown == title ? null : title,
      textDirection: direction,
      textAlign: TextAlign.start,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
    );
    if (badge == null) return SizedBox(width: double.infinity, child: name);
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < _scoreBesideNameWidth) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(width: double.infinity, child: name),
              const SizedBox(height: 4),
              badge,
            ],
          );
        }
        return Row(
          children: [
            Expanded(child: name),
            const SizedBox(width: 10),
            badge,
          ],
        );
      },
    );
  }

  /// The narrowest title line that holds the score beside the name (R5
  /// T14); a phone's is narrower, about 190 to 260 logical pixels.
  static const double _scoreBesideNameWidth = 340;

  /// [title] with a zero-width space after each dot when it is one word
  /// with a dot in it, a web address, so a line breaks between its parts
  /// rather than inside one (R5 T14); any other title unchanged.
  static String _breakableAddress(String title) =>
      _addressPattern.hasMatch(title)
      ? title.replaceAll('.', '.\u200B')
      : title;

  /// One word with a dot inside it, as a web address is.
  static final RegExp _addressPattern = RegExp(r'^\S+\.\S+$');

  /// The labelled Keep toggle (issue #591): "Keep" or "Stop keeping" in
  /// words beside the pin, which alone was an unlabelled icon. One button
  /// to a screen reader, named for [title] and marked toggled (#285).
  Widget _keepButton(AppLocalizations l10n, String title) => ControlSemantics(
    label: entry.isPinned
        ? l10n.savedUnkeepSemanticLabel(title)
        : l10n.savedKeepSemanticLabel(title),
    toggled: entry.isPinned,
    // The button's own tap is excluded with its children, so the node
    // carries it (issue #285), and its focus too (R5 T9).
    onTap: onTogglePin,
    child: TextButton.icon(
      onPressed: onTogglePin,
      style: TextButton.styleFrom(
        visualDensity: VisualDensity.compact,
        padding: const EdgeInsets.symmetric(horizontal: 8),
      ),
      icon: Icon(
        entry.isPinned ? Icons.push_pin : Icons.push_pin_outlined,
        size: 18,
      ),
      label: Text(entry.isPinned ? l10n.savedUnkeep : l10n.savedKeep),
    ),
  );

  /// The visible, labelled Rename action (issue #641), on the line that
  /// says how the menu is kept, as Keep is: a mouse and the keyboard reach
  /// it, where the long-press and the screen-reader action of [_renamable]
  /// were the only ways in and neither shows. One button to a screen
  /// reader, named for [title].
  Widget _renameButton(
    AppLocalizations l10n,
    String title,
    VoidCallback rename,
  ) => ControlSemantics(
    label: l10n.savedRenameSemanticLabel(title),
    onTap: rename,
    child: TextButton.icon(
      onPressed: rename,
      style: TextButton.styleFrom(
        visualDensity: VisualDensity.compact,
        padding: const EdgeInsets.symmetric(horizontal: 8),
      ),
      icon: const Icon(Icons.edit_outlined, size: 18),
      label: Text(l10n.savedRename),
    ),
  );

  /// [card] with the rename gestures when [onRename] is set (issue #315):
  /// a long-press, and a screen-reader action labelled for [title], beside
  /// the visible [_renameButton] (issue #641). A [GestureDetector] rather
  /// than the tile's own `onLongPress`, which a disabled tile (a gone scan)
  /// ignores.
  Widget _renamable(AppLocalizations l10n, String title, Widget card) {
    final rename = onRename;
    if (rename == null) return card;
    return Semantics(
      customSemanticsActions: <CustomSemanticsAction, VoidCallback>{
        CustomSemanticsAction(label: l10n.savedRenameSemanticLabel(title)):
            rename,
      },
      child: GestureDetector(onLongPress: rename, child: card),
    );
  }
}

/// A Recent row's dish count in the words of the menu's "Showing" line
/// (issue #641): the food dishes the counts beside it cover ([foodCount],
/// D21), and the drinks and extras apart, so "41 dishes, plus 2 drinks and
/// extras" where the row said "43 dishes" over counts adding up to 41.
/// [dishCount] alone when the food count is not known (the menu is no
/// longer cached, and the visit recorded only the listed count).
String _dishCountLabel(AppLocalizations l10n, int dishCount, int? foodCount) {
  if (foodCount == null) return l10n.savedEntryDishCount(dishCount);
  final extras = dishCount - foodCount;
  return extras > 0
      ? l10n.savedEntryDishCountAndExtras(foodCount, extras)
      : l10n.savedEntryDishCount(foodCount);
}

/// Gives a Recent row's tile its focus tint only while the row itself has
/// the focus (R5 T9): a tile's ink lights up for focus anywhere inside it,
/// so with the ring on Rename, Keep or Remove the whole card was tinted
/// too, and two things looked focused.
class _RowFocusTint extends StatefulWidget {
  const new({required this.builder});

  /// Builds the tile with [FocusNode] as its focus node and the focus
  /// colour to use: null (the theme's) or transparent.
  final Widget Function(FocusNode focusNode, Color? focusColor) builder;

  @override
  State<_RowFocusTint> createState() => _RowFocusTintState();
}

class _RowFocusTintState extends State<_RowFocusTint> {
  final FocusNode _node = FocusNode(debugLabel: 'Recent row');

  bool _ownFocus = false;

  @override
  void initState() {
    super.initState();
    _node.addListener(_changed);
  }

  void _changed() {
    if (_node.hasPrimaryFocus != _ownFocus) {
      setState(() => _ownFocus = _node.hasPrimaryFocus);
    }
  }

  @override
  void dispose() {
    _node
      ..removeListener(_changed)
      ..dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(
    _node,
    // No tint: any colour with nothing of it showing.
    _ownFocus
        ? null
        : Theme.of(context).colorScheme.primary.withValues(alpha: 0),
  );
}

/// Why a Recent row shows no verdicts (issue #610): an info mark, then
/// [text], beside the dish count.
class _NoVerdictsNote extends StatelessWidget {
  const new({required this.text});

  /// The reason, e.g. "No verdicts: English menu".
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          Icons.info_outline,
          size: 14,
          color: theme.colorScheme.onSurfaceVariant,
        ),
        const SizedBox(width: 4),
        Flexible(child: Text(text)),
      ],
    );
  }
}

/// One of a Recent row's three verdict counts (issue #591): a dot in the
/// verdict's colour, then "{label}: {count}" under the menu tiles' own
/// names, so it needs no plural and reads the same in both languages.
class _VerdictCount extends StatelessWidget {
  const new({required this.label, required this.count, required this.tone});

  /// The verdict's name, as its tile on the menu screen shows it.
  final String label;

  /// How many dishes have this verdict.
  final int count;

  /// The verdict's colours; the dot is its ink.
  final VerdictTone tone;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        ExcludeSemantics(
          child: DecoratedBox(
            decoration: BoxDecoration(color: tone.ink, shape: BoxShape.circle),
            child: const SizedBox.square(dimension: 8),
          ),
        ),
        const SizedBox(width: 4),
        // Wraps rather than overflowing a narrow phone's row.
        Flexible(child: Text(l10n.tileSemanticLabel(label, count))),
      ],
    );
  }
}
