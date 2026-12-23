// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/widgets/route_title.dart';

/// The navigation shell around the four tab-root routes: Map, Scan,
/// Saved and Settings (architecture.md §6.6; issues #11, #653). The Map
/// tab took the first place from Explore (issue #653); Explore is a page
/// under it now (`/explore`).
///
/// Below [railBreakpoint] logical pixels of width it is a bottom
/// [NavigationBar]; at [railBreakpoint] and wider — Material 3's medium
/// breakpoint — a [NavigationRail] on the leading edge (the right one in
/// Hebrew) takes its place, so four icons are not spread across a desktop
/// monitor and the wide layout is anchored to one side (issue #223). Both
/// are built from the same `_tabs` and call the same `_selectTab`, so a tab
/// behaves identically whichever surface shows it. Each screen already
/// constrains its own body (`ContentWidth`), so beside a rail that content
/// centres in the width the rail leaves.
///
/// Purely presentational: it takes an already-built [child] screen and a
/// `const` [currentIndex] the route builder supplies, and holds no state and
/// reaches no service of its own — `app.dart`'s `generateRoute` is the only
/// place that decides which index a route gets.
///
/// A tab tap replaces the whole stack with the new tab root (`_selectTab`),
/// so the stack never grows — even when the shell was reached as a pushed
/// route, such as the menu screen's Settings action, which must not leave
/// the menu beneath the next tab (audit G8) — and the web URL tracks the
/// active tab; "active tab reflects the route" then needs no route
/// observer, since the index is simply passed in by whichever route built
/// this shell.
///
/// Back from a tab other than the Map — the browser's Back button, Android's
/// system back — returns to the Map rather than leaving the app (issue
/// #262). A `Navigator` without a `Router` tells Flutter web to keep a
/// single browser-history entry, so the browser's Back is simply a pop of
/// this navigator; a lone tab root has nothing beneath it to pop to, so
/// the shell catches that pop (`_backToMap`) and switches to the Map
/// instead. Back from the Map still leaves the app. A shell pushed over
/// another route (Settings over a menu) pops normally, back to that route.
///
/// This is deliberately not an `IndexedStack`: the other routes in
/// `generateRoute` build a fresh controller on purpose (so two visits to a
/// screen start clean), and an `IndexedStack` would have to own `/settings`
/// as one of its children, breaking the direct deep link `test/app_test.dart`
/// asserts. The Map and Explore keep their state across a tab switch
/// anyway, because its `VenueSearchController` lives as long as the app
/// rather than the route (issue #233) — see `generateRoute`'s doc comment in
/// `app.dart`.
class AppShell extends StatelessWidget {
  /// Creates the shell around [child], with tab [currentIndex] highlighted.
  const new({
    required this.currentIndex,
    required this.child,
    this.pageTitle,
    super.key,
  });

  /// The Map tab's index — `/`, wrapping `MapScreen` (issue #653).
  static const int mapIndex = 0;

  /// The Scan tab's index — `/scan`, wrapping `ScanScreen`.
  static const int scanIndex = 1;

  /// The Saved tab's index — `/saved`, wrapping `SavedScreen`.
  static const int savedIndex = 2;

  /// The Settings tab's index — `/settings`, wrapping `SettingsScreen`.
  static const int settingsIndex = 3;

  /// The narrowest window width, in logical pixels, that shows a
  /// [NavigationRail] instead of the bottom [NavigationBar]: Material 3's
  /// medium breakpoint (issue #223).
  static const double railBreakpoint = 840;

  /// The route pushed for each tab index, in the same order as the
  /// destinations `_tabs` lists. Mirrors the route path constants in
  /// `app.dart` (`scanRoutePath`, `savedRoutePath`, `settingsRoutePath`);
  /// this widget cannot import `app.dart` to reuse them directly —
  /// `widgets/` sits below `app.dart` in the layer order (architecture.md
  /// §5) — so the four literals are the one place this shell must be kept
  /// in step with them.
  static const List<String> _routes = <String>[
    '/',
    '/scan',
    '/saved',
    '/settings',
  ];

  /// Which of the four tabs is active.
  ///
  /// One of [mapIndex], [scanIndex], [savedIndex] or [settingsIndex].
  final int currentIndex;

  /// The tab-root screen this shell wraps.
  final Widget child;

  /// The browser-tab title's page name, when it should not be the active
  /// tab's label (Explore and the drinks guide, under the Map; issues #226,
  /// #257).
  final String? pageTitle;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return RouteTitle(
      page: pageTitle ?? _tabs(l10n)[currentIndex].label,
      child: _backToMap(context, _scaffold(context, l10n)),
    );
  }

  /// The four destinations, in [_routes]' order: icon, selected icon and
  /// label. The one list every navigation surface builds from, so a
  /// `NavigationRail` on wide screens (issue #223) cannot drift from the
  /// bottom bar.
  static List<({IconData icon, IconData selectedIcon, String label})> _tabs(
    AppLocalizations l10n,
  ) => [
    (
      icon: Icons.map_outlined,
      selectedIcon: Icons.map,
      label: l10n.mapNavLabel,
    ),
    (
      icon: Icons.document_scanner_outlined,
      selectedIcon: Icons.document_scanner,
      label: l10n.navScan,
    ),
    (icon: Icons.history, selectedIcon: Icons.history, label: l10n.navSaved),
    (icon: Icons.tune, selectedIcon: Icons.tune, label: l10n.navSettings),
  ];

  /// Switches to tab [index]: the one tap handler every navigation surface
  /// calls (issue #223 reuses it for the rail).
  ///
  /// Removes every route, not just this one, and pushes the tab root, so
  /// the new tab replaces the current one. When this shell is the only
  /// route — every tab-to-tab switch — that is exactly a
  /// `pushReplacementNamed`. When the shell was pushed over other routes —
  /// Settings from a menu or from the Scan tab, the drinks guide from a
  /// menu, a deep link Flutter web stacks over `/` — replacing only the top
  /// would leave the menu and everything under it beneath the new tab, and
  /// each such round trip grew the stack by a whole menu screen (audit G8).
  /// Clearing them all handles every such source in this one place, while
  /// the source itself can still push Settings over the menu so that Back
  /// from Settings returns to it.
  void _selectTab(BuildContext context, int index) {
    // A page that names itself (the drinks guide) is a tab's second level:
    // its own tab goes back to the tab's root (issue #288).
    if (index == currentIndex && pageTitle == null) return;
    Navigator.of(context).pushNamedAndRemoveUntil(_routes[index], (_) => false);
  }

  /// Wraps [scaffold] so that Back from a lone tab root other than the Map
  /// switches to the Map instead of leaving the app (issue #262; see the
  /// class doc). The Map itself, and any shell with a route beneath it to
  /// pop back to, pop as usual — which also keeps the iOS back-swipe working
  /// for Settings pushed over a menu.
  Widget _backToMap(BuildContext context, Widget scaffold) {
    if (currentIndex == mapIndex) return scaffold;
    return PopScope<Object?>(
      canPop: ModalRoute.canPopOf(context) ?? true,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _selectTab(context, mapIndex);
      },
      child: scaffold,
    );
  }

  /// The shell's scaffold: a [NavigationRail] beside [child] when the
  /// shell is at least [railBreakpoint] wide, a bottom [NavigationBar]
  /// under it otherwise.
  ///
  /// Both layouts build the same tree around [child] — a [Scaffold] whose
  /// body is a [Row] ending in [child]'s keyed [Expanded] — and differ
  /// only in the rail before it and the bar below (issue #287). A
  /// different tree on each side of [railBreakpoint] would rebuild
  /// [child] from scratch whenever the window crossed it (an iPad
  /// rotating, a browser resized), and with it the route's own
  /// controller: the Scan tab's photographed pages and pasted text, a
  /// half-typed key in Settings.
  ///
  /// The rail and the page are each a traversal group of their own, the
  /// rail ordered first (issue #594): reading order alone interleaved the
  /// rail's destinations with the page's controls row by row, so Tab
  /// jumped between the window's edge and the content.
  Widget _scaffold(BuildContext context, AppLocalizations l10n) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= railBreakpoint;
        return Scaffold(
          body: FocusTraversalGroup(
            policy: OrderedTraversalPolicy(),
            child: Row(
              children: [
                if (wide)
                  FocusTraversalOrder(
                    order: const NumericFocusOrder(0),
                    child: FocusTraversalGroup(child: _rail(context, l10n)),
                  ),
                // One traversal group for the page, so Tab walks the whole
                // page before it reaches the bar (issue #699): ordered with
                // the bar, a card below the fold sorted after it and Tab
                // went card, bar, card through a list.
                Expanded(
                  key: _bodyKey,
                  child: FocusTraversalOrder(
                    order: const NumericFocusOrder(1),
                    child: FocusTraversalGroup(child: child),
                  ),
                ),
              ],
            ),
          ),
          bottomNavigationBar: wide ? null : _bar(context, l10n),
        );
      },
    );
  }

  /// Keys [child]'s slot in [_scaffold]'s [Row], so it keeps its element,
  /// and so its state, whether or not the rail is inserted before it.
  static const Key _bodyKey = ValueKey<String>('appShellBody');

  /// The bottom bar shown below [railBreakpoint].
  ///
  /// Its destinations carry no tooltip (issue #594): every label is always
  /// shown under its icon, and on a touch screen the tooltip a tap raised
  /// lingered over the page after the tab had switched.
  Widget _bar(BuildContext context, AppLocalizations l10n) {
    return NavigationBar(
      selectedIndex: currentIndex,
      onDestinationSelected: (index) => _selectTab(context, index),
      destinations: [
        for (final tab in _tabs(l10n))
          NavigationDestination(
            icon: Icon(tab.icon),
            selectedIcon: Icon(tab.selectedIcon),
            label: tab.label,
            tooltip: '',
          ),
      ],
    );
  }

  /// The leading-edge rail shown at [railBreakpoint] and wider: compact
  /// (`extended: false`) with every label shown, coloured by the theme's
  /// `navigationRailTheme` to match the bar.
  Widget _rail(BuildContext context, AppLocalizations l10n) {
    return NavigationRail(
      selectedIndex: currentIndex,
      onDestinationSelected: (index) => _selectTab(context, index),
      labelType: NavigationRailLabelType.all,
      destinations: [
        for (final tab in _tabs(l10n))
          NavigationRailDestination(
            icon: Icon(tab.icon),
            selectedIcon: Icon(tab.selectedIcon),
            label: Text(tab.label),
          ),
      ],
    );
  }
}
