import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show SystemNavigator;
import 'package:flutter/widgets.dart';
import 'package:flutter_web_plugins/url_strategy.dart' show urlStrategy;

/// What Komeet keeps in one entry of the browser's history (issue #644,
/// architecture.md D67): the addresses of the pages open when the entry was
/// written, bottom first, and the entry's place in the order they were
/// written.
///
/// Addresses only, which the address bar shows as well: never a route's
/// arguments, a menu, a dish or a position.
@immutable
final class BrowserHistoryEntry {
  /// Creates entry number [index], of [pages].
  const new({required this.index, required this.pages});

  static const String _indexKey = 'index';
  static const String _pagesKey = 'pages';

  /// Reads an entry back from the browser's [state], or null when the state
  /// is not one this app wrote (an address edited by hand, another page's
  /// entry). Never throws.
  static BrowserHistoryEntry? tryParse(Object? state) {
    if (state is! Map) return null;
    final index = state[_indexKey];
    final pages = state[_pagesKey];
    if (index is! num || !index.isFinite || pages is! List) return null;
    final names = pages.whereType<String>().toList();
    if (names.isEmpty || names.length != pages.length) return null;
    return BrowserHistoryEntry(index: index.toInt(), pages: names);
  }

  /// The entry's place among the entries this app wrote, from 0.
  final int index;

  /// The addresses of the pages open, bottom first; never empty.
  final List<String> pages;

  /// The entry as the browser keeps it.
  Map<String, Object> toState() => <String, Object>{
    _indexKey: index,
    _pagesKey: pages,
  };
}

/// The parts of the browser's own history that `SystemNavigator` does not
/// reach. A phone has none: there is no state and [go] does nothing.
class BrowserSession {
  /// Creates the session over the app's URL strategy.
  const new();

  /// The state this app gave the entry the browser is on, or null. Read
  /// once, when the app starts: it is what tells a reload, or a return to
  /// the app from another site, from a first visit.
  Object? get state {
    final state = urlStrategy?.getState();
    // Flutter's web engine wraps the app's state in its own.
    return state is Map ? state['state'] : null;
  }

  /// Moves [delta] entries through the history: back when negative.
  void go(int delta) => unawaited(urlStrategy?.go(delta));
}

/// The app's [Navigator], with a browser-history entry for every page
/// visited, so Forward works after Back (issue #644, architecture.md D67).
///
/// A `Navigator` built by `MaterialApp` tells Flutter web to keep a single
/// entry for the whole app, which it rewrites on every route change: Back
/// becomes a pop, and there is never an entry to go Forward to. This widget
/// builds the same navigator without that, and keeps the history itself.
///
/// * **The app moves**: once the frame is drawn, the pages now open are
///   written as a new entry. A sheet, a dialog or a page with no address
///   has no entry.
/// * **The browser moves**: the engine hands back the entry the browser
///   went to, and the navigator is brought to its pages: popped to them
///   when they are underneath, else rebuilt from their addresses. The
///   arguments a page was opened with are remembered here, in memory only.
/// * **Back with a sheet, a dialog or a page with no address on top** closes
///   that, and returns the browser to the entry it came from.
///
/// A first visit writes the map twice under the page it opens on, so Back
/// from a link lands on the map (issues #262, #595), and Back on the map
/// has an entry to arrive at that this app sees: with a sheet open the
/// sheet closes, and with none the browser is sent on, out of the app.
///
/// The system Back of a phone (`popRoute`) is `Navigator.maybePop`, exactly
/// as `MaterialApp` has it.
class BrowserHistoryNavigator extends StatefulWidget {
  /// Creates the navigator over the app's route builders.
  const new({
    required this.onGenerateRoute,
    required this.onGenerateInitialRoutes,
    required this.onUnknownRoute,
    this.navigatorKey,
    this.session = const BrowserSession(),
    super.key,
  });

  /// Builds the route for a name, or null when it names none.
  final RouteFactory onGenerateRoute;

  /// Builds the routes the app starts on for its initial address.
  final List<Route<dynamic>> Function(String initialRoute)
  onGenerateInitialRoutes;

  /// Builds the route for a name [onGenerateRoute] does not know.
  final RouteFactory onUnknownRoute;

  /// The navigator's key, or null for one of its own.
  final GlobalKey<NavigatorState>? navigatorKey;

  /// The browser's history; a test passes a stand-in.
  final BrowserSession session;

  @override
  State<BrowserHistoryNavigator> createState() =>
      _BrowserHistoryNavigatorState();
}

class _BrowserHistoryNavigatorState extends State<BrowserHistoryNavigator>
    with WidgetsBindingObserver {
  final GlobalKey<NavigatorState> _ownKey = GlobalKey<NavigatorState>();
  late final _OpenRoutes _open = _OpenRoutes(_scheduleWrite);

  /// The address the app was started at.
  final String _initialRoute =
      WidgetsBinding.instance.platformDispatcher.defaultRouteName;

  /// The entry the browser is on; null until the first is written.
  BrowserHistoryEntry? _current;

  /// Whether the next write corrects the entry the browser is on rather
  /// than adding one.
  bool _replace = false;

  /// Whether the browser is on its way back to [_current], after a Back
  /// that closed a sheet.
  bool _returning = false;

  bool _writeScheduled = false;

  GlobalKey<NavigatorState> get _key => widget.navigatorKey ?? _ownKey;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  // --- The app moved ---

  /// Writes after the frame, so a pop and a push made together are one step.
  void _scheduleWrite() {
    if (_writeScheduled) return;
    _writeScheduled = true;
    WidgetsBinding.instance
      ..addPostFrameCallback((_) {
        _writeScheduled = false;
        if (mounted) _write();
      })
      ..ensureVisualUpdate();
  }

  void _write() {
    final pages = _open.pageNames;
    if (pages.isEmpty || _returning) return;
    final current = _current;
    if (current == null) {
      _writeFirst(pages);
    } else if (_replace) {
      _send(
        BrowserHistoryEntry(index: current.index, pages: pages),
        replace: true,
      );
    } else if (!listEquals(pages, current.pages)) {
      _send(
        BrowserHistoryEntry(index: current.index + 1, pages: pages),
        replace: false,
      );
    }
    _replace = false;
  }

  void _writeFirst(List<String> pages) {
    final reopened = BrowserHistoryEntry.tryParse(widget.session.state);
    if (reopened != null) {
      // A reload, or a return from another site: the entries around this
      // one are still the browser's.
      _send(
        BrowserHistoryEntry(index: reopened.index, pages: pages),
        replace: true,
      );
      return;
    }
    const home = <String>[Navigator.defaultRouteName];
    _send(const BrowserHistoryEntry(index: 0, pages: home), replace: true);
    _send(const BrowserHistoryEntry(index: 1, pages: home), replace: false);
    if (!listEquals(pages, home)) {
      _send(BrowserHistoryEntry(index: 2, pages: pages), replace: false);
    }
  }

  void _send(BrowserHistoryEntry entry, {required bool replace}) {
    _current = entry;
    final name = entry.pages.last;
    unawaited(SystemNavigator.selectMultiEntryHistory());
    unawaited(
      SystemNavigator.routeInformationUpdated(
        uri: Uri.tryParse(name) ?? Uri(path: name),
        state: entry.toState(),
        replace: replace,
      ),
    );
  }

  // --- The browser, or a phone's Back, moved ---

  @override
  Future<bool> didPopRoute() async =>
      await _key.currentState?.maybePop() ?? false;

  @override
  Future<bool> didPushRouteInformation(RouteInformation information) async {
    final navigator = _key.currentState;
    if (navigator == null) return false;
    final entry = BrowserHistoryEntry.tryParse(information.state);
    if (entry == null) {
      _openAddress(navigator, information.uri);
    } else {
      _goTo(navigator, entry);
    }
    return true;
  }

  /// Opens an address this app did not write: one edited by hand, or a link
  /// a phone opened the running app with.
  void _openAddress(NavigatorState navigator, Uri uri) {
    final path = uri.path.isEmpty ? Navigator.defaultRouteName : uri.path;
    final name = uri.hasQuery ? '$path?${uri.query}' : path;
    final current = _current;
    // The browser has made an entry for it already, after the current one.
    if (current != null) {
      _current = BrowserHistoryEntry(
        index: current.index + 1,
        pages: current.pages,
      );
    }
    _replace = true;
    _returning = false;
    if (name != _open.pageNames.lastOrNull) {
      navigator.pushNamed<Object?>(name);
    }
    _scheduleWrite();
  }

  void _goTo(NavigatorState navigator, BrowserHistoryEntry entry) {
    final steps = entry.index - (_current?.index ?? entry.index);
    if (steps == 0) {
      // Back where a Back that closed a sheet set out from; what the app
      // did meanwhile is written now.
      _returning = false;
      _scheduleWrite();
      return;
    }
    if (steps < 0 && _open.hasUnnamedOnTop) {
      _returning = true;
      navigator.maybePop();
      widget.session.go(-steps);
      return;
    }
    _returning = false;
    final alreadyShown =
        !_open.hasUnnamedOnTop && listEquals(entry.pages, _open.pageNames);
    _current = entry;
    if (alreadyShown) {
      // The map's second entry: nothing here to see, so go on the way the
      // person was going.
      widget.session.go(steps.sign);
      return;
    }
    _show(navigator, entry.pages);
    // A page may stand at another address than the one it was asked for.
    _replace = !listEquals(entry.pages, _open.pageNames);
    _scheduleWrite();
  }

  /// Brings [navigator] to [wanted], keeping every page they share.
  void _show(NavigatorState navigator, List<String> wanted) {
    final routes = _open.pages;
    final names = _open.pageNames;
    final most = math.min(names.length, wanted.length);
    var kept = 0;
    while (kept < most && names[kept] == wanted[kept]) {
      kept++;
    }
    final last = kept == 0 ? null : routes[kept - 1];
    if (kept == wanted.length) {
      navigator.popUntil((route) => identical(route, last));
      return;
    }
    navigator.pushNamedAndRemoveUntil<Object?>(
      wanted[kept],
      (route) => identical(route, last),
      arguments: _open.argumentsOf(wanted[kept]),
    );
    for (final name in wanted.skip(kept + 1)) {
      navigator.pushNamed<Object?>(name, arguments: _open.argumentsOf(name));
    }
  }

  @override
  Widget build(BuildContext context) => FocusScope(
    debugLabel: 'Navigator Scope',
    autofocus: true,
    // As `WidgetsApp` builds its own, but for the reports to the engine,
    // which would put the browser back on a single entry.
    child: Navigator(
      key: _key,
      clipBehavior: Clip.none,
      initialRoute: _initialRoute,
      onGenerateRoute: widget.onGenerateRoute,
      onGenerateInitialRoutes: (_, initialRoute) =>
          widget.onGenerateInitialRoutes(initialRoute),
      onUnknownRoute: widget.onUnknownRoute,
      observers: <NavigatorObserver>[_open],
      routeTraversalEdgeBehavior: kIsWeb
          ? TraversalEdgeBehavior.leaveFlutterView
          : TraversalEdgeBehavior.parentScope,
    ),
  );
}

/// The navigator's open routes, bottom first. A route being popped is out
/// from the moment it is popped.
class _OpenRoutes extends NavigatorObserver {
  new(this._onChanged);

  final VoidCallback _onChanged;
  final List<Route<dynamic>> _routes = <Route<dynamic>>[];

  /// What each address was last opened with, so a page the browser comes
  /// Forward to still knows its name and where it was opened from. Kept in
  /// memory, never in the browser.
  final Map<String, Object> _arguments = <String, Object>{};

  static bool _isNamedPage(Route<dynamic> route) =>
      route is PageRoute && route.settings.name != null;

  /// The open pages that have an address.
  List<Route<dynamic>> get pages => _routes.where(_isNamedPage).toList();

  /// The addresses of [pages].
  List<String> get pageNames => <String>[
    for (final route in pages) ?route.settings.name,
  ];

  /// Whether a sheet, a dialog or a page with no address covers the last
  /// of [pages].
  bool get hasUnnamedOnTop => _routes.isNotEmpty && !_isNamedPage(_routes.last);

  /// The arguments [name] was last opened with, or null.
  Object? argumentsOf(String name) => _arguments[name];

  void _remember(Route<dynamic> route) {
    final RouteSettings(:name, :arguments) = route.settings;
    if (name != null && arguments != null) _arguments[name] = arguments;
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _remember(route);
    _routes.add(route);
    _onChanged();
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    if (newRoute == null) return;
    _remember(newRoute);
    final at = _routes.indexWhere((route) => identical(route, oldRoute));
    if (at == -1) {
      _routes.add(newRoute);
    } else {
      _routes[at] = newRoute;
    }
    _onChanged();
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _remove(route);

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _remove(route);

  void _remove(Route<dynamic> route) {
    _routes.removeWhere((open) => identical(open, route));
    _onChanged();
  }
}
