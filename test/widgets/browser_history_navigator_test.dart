import 'dart:async';

// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/widgets/browser_history_navigator.dart';

/// A browser tab's history: what Flutter's web engine writes to it, and
/// what its Back and Forward buttons send back.
///
/// The app's entries stand after one of another site, [elsewhere]; a move
/// onto that one leaves the app and is only recorded.
final class _FakeBrowser extends BrowserSession {
  new(this._tester, {this.startState}) {
    _tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.navigation,
      _onCall,
    );
    addTearDown(
      () => _tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.navigation,
        null,
      ),
    );
  }

  static const String elsewhere = 'another site';

  final WidgetTester _tester;

  /// The state of the entry the app was started on, as after a reload.
  final Object? startState;

  final List<({String url, Object? state})> entries = [
    (url: elsewhere, state: null),
    (url: 'as typed', state: null),
  ];
  int at = 1;
  final List<String> methods = <String>[];

  String get url => entries[at].url;

  @override
  Object? get state => startState;

  Future<Object?> _onCall(MethodCall call) async {
    methods.add(call.method);
    if (call.method != 'routeInformationUpdated') return null;
    final arguments = call.arguments as Map<Object?, Object?>;
    final entry = (url: arguments['uri']! as String, state: arguments['state']);
    if (arguments['replace']! as bool) {
      entries[at] = entry;
    } else {
      entries
        ..removeRange(at + 1, entries.length)
        ..add(entry);
      at++;
    }
    return null;
  }

  @override
  void go(int delta) {
    final to = at + delta;
    if (to < 0 || to >= entries.length) return;
    at = to;
    if (url == elsewhere) return;
    // The browser says so later, as a popstate event does.
    scheduleMicrotask(() => _arrive(entries[at]));
  }

  void _arrive(({String url, Object? state}) entry) {
    unawaited(
      _tester.binding.defaultBinaryMessenger.handlePlatformMessage(
        SystemChannels.navigation.name,
        const JSONMethodCodec().encodeMethodCall(
          MethodCall('pushRouteInformation', <String, Object?>{
            'location': entry.url,
            'state': entry.state,
          }),
        ),
        (_) {},
      ),
    );
  }

  /// Presses Back, or Forward when [delta] is 1.
  Future<void> press(int delta) async {
    go(delta);
    await _tester.pumpAndSettle();
  }

  Future<void> back() => press(-1);
  Future<void> forward() => press(1);

  /// The address bar edited by hand, or an entry this app did not write.
  Future<void> type(String url) async {
    entries
      ..removeRange(at + 1, entries.length)
      ..add((url: url, state: null));
    at++;
    _arrive(entries[at]);
    await _tester.pumpAndSettle();
  }
}

/// A page showing its own name and arguments; `/none...` names no page and
/// `/old` stands at `/new`.
Route<void>? _route(RouteSettings settings) {
  final name = settings.name ?? '/';
  if (name.startsWith('/none')) return null;
  return MaterialPageRoute<void>(
    settings: name == '/old'
        ? RouteSettings(name: '/new', arguments: settings.arguments)
        : settings,
    builder: (_) =>
        Scaffold(body: Text('page $name ${settings.arguments ?? 'bare'}')),
  );
}

Route<void> _unknown(RouteSettings settings) => MaterialPageRoute<void>(
  settings: settings,
  builder: (_) => Scaffold(body: Text('unknown ${settings.name}')),
);

/// Starts an app at [address] in a [_FakeBrowser] tab.
Future<({_FakeBrowser browser, NavigatorState navigator})> _start(
  WidgetTester tester, {
  String address = '/',
  Object? startState,
  bool homeUnderneath = true,
}) async {
  tester.binding.platformDispatcher.defaultRouteNameTestValue = address;
  addTearDown(tester.binding.platformDispatcher.clearDefaultRouteNameTestValue);
  final browser = _FakeBrowser(tester, startState: startState);
  final key = GlobalKey<NavigatorState>();
  await tester.pumpWidget(
    MaterialApp(
      builder: (_, _) => BrowserHistoryNavigator(
        navigatorKey: key,
        session: browser,
        onGenerateRoute: _route,
        onUnknownRoute: _unknown,
        onGenerateInitialRoutes: (initial) => <Route<dynamic>>[
          if (initial != '/' && homeUnderneath)
            _route(const RouteSettings(name: '/'))!,
          _route(RouteSettings(name: initial))!,
        ],
      ),
    ),
  );
  await tester.pumpAndSettle();
  return (browser: browser, navigator: key.currentState!);
}

Finder _page(String name, [String arguments = 'bare']) =>
    find.text('page $name $arguments');

Future<void> _openDialog(WidgetTester tester, NavigatorState navigator) async {
  unawaited(
    showDialog<void>(
      context: navigator.context,
      useRootNavigator: false,
      builder: (_) => const AlertDialog(content: Text('a dialog')),
    ),
  );
  await tester.pumpAndSettle();
  expect(find.text('a dialog'), findsOneWidget);
}

void main() {
  group('BrowserHistoryEntry', () {
    test('is read back as it was written', () {
      // Arrange
      const entry = BrowserHistoryEntry(index: 3, pages: ['/', '/explore']);

      // Act
      final read = BrowserHistoryEntry.tryParse(entry.toState())!;

      // Assert
      expect(read.index, 3);
      expect(read.pages, ['/', '/explore']);
    });

    test('is null for any state the app did not write', () {
      // Arrange
      const states = <Object?>[
        null,
        'text',
        <String, Object?>{},
        {'flutter': true},
        {'index': 1},
        {'index': 1, 'pages': '/'},
        {'index': 1, 'pages': <String>[]},
        {
          'index': 1,
          'pages': ['/', 2],
        },
        {
          'index': 'one',
          'pages': ['/'],
        },
        {
          'index': double.nan,
          'pages': ['/'],
        },
      ];

      for (final state in states) {
        // Act / Assert
        expect(BrowserHistoryEntry.tryParse(state), isNull, reason: '$state');
      }
    });
  });

  group('BrowserSession', () {
    test('has no state and goes nowhere outside a browser', () {
      // Arrange
      const session = BrowserSession();

      // Act / Assert
      expect(session.state, isNull);
      expect(() => session.go(-1), returnsNormally);
    });
  });

  group('BrowserHistoryNavigator (issue #644)', () {
    testWidgets('Back and Forward walk the pages visited, both ways, twice', (
      tester,
    ) async {
      // Arrange
      final (:browser, :navigator) = await _start(tester);
      navigator.pushNamed('/explore');
      await tester.pumpAndSettle();
      navigator.pushNamedAndRemoveUntil('/settings', (_) => false);
      await tester.pumpAndSettle();
      expect(browser.url, '/settings');

      for (var round = 0; round < 2; round++) {
        // Act / Assert
        await browser.back();
        expect(_page('/explore'), findsOneWidget);
        expect(navigator.canPop(), isTrue);
        await browser.back();
        expect(_page('/'), findsOneWidget);
        expect(navigator.canPop(), isFalse);
        await browser.forward();
        expect(_page('/explore'), findsOneWidget);
        expect(navigator.canPop(), isTrue);
        await browser.forward();
        expect(_page('/settings'), findsOneWidget);
        expect(navigator.canPop(), isFalse);
      }
      expect(browser.url, '/settings');
      expect(browser.methods, isNot(contains('selectSingleEntryHistory')));
    });

    testWidgets('a page come Forward to has the arguments it was opened '
        'with, and the browser was never given them', (tester) async {
      // Arrange
      final (:browser, :navigator) = await _start(tester);
      navigator.pushNamed('/venue/a', arguments: 'secret');
      await tester.pumpAndSettle();

      // Act
      await browser.back();
      await browser.forward();

      // Assert
      expect(_page('/venue/a', 'secret'), findsOneWidget);
      expect(browser.entries.last.state, <String, Object?>{
        'index': 2,
        'pages': ['/', '/venue/a'],
      });
      expect(browser.entries.toString(), isNot(contains('secret')));
    });

    testWidgets('a jump over several entries opens every page of the one '
        'it lands on', (tester) async {
      // Arrange
      final (:browser, :navigator) = await _start(tester);
      for (final name in ['/a', '/b', '/c']) {
        navigator.pushNamed(name);
        await tester.pumpAndSettle();
      }

      // Act / Assert
      await browser.press(-3);
      expect(_page('/'), findsOneWidget);
      await browser.press(3);
      expect(_page('/c'), findsOneWidget);
      navigator.pop();
      await tester.pumpAndSettle();
      expect(_page('/b'), findsOneWidget);
    });

    testWidgets("the app's own way back is a step of its own", (tester) async {
      // Arrange
      final (:browser, :navigator) = await _start(tester);
      navigator.pushNamed('/a');
      await tester.pumpAndSettle();

      // Act
      navigator.pop();
      await tester.pumpAndSettle();
      expect(browser.url, '/');
      await browser.back();

      // Assert
      expect(_page('/a'), findsOneWidget);
    });

    testWidgets('a pop and a push made together are one entry, and a '
        'replacement is one too', (tester) async {
      // Arrange
      final (:browser, :navigator) = await _start(tester);
      navigator.pushNamed('/a');
      await tester.pumpAndSettle();
      final before = browser.entries.length;

      // Act
      navigator
        ..pop()
        ..pushNamed('/b');
      await tester.pumpAndSettle();
      navigator.pushReplacementNamed('/c');
      await tester.pumpAndSettle();

      // Assert
      expect(browser.entries.length, before + 2);
      expect(browser.url, '/c');
      await browser.back();
      expect(_page('/b'), findsOneWidget);
      await browser.back();
      expect(_page('/a'), findsOneWidget);
    });

    testWidgets('Back with a dialog open closes it, stays on the page and '
        'keeps Forward', (tester) async {
      // Arrange: the map again, with Settings to go Forward to.
      final (:browser, :navigator) = await _start(tester);
      navigator.pushNamed('/settings');
      await tester.pumpAndSettle();
      await browser.back();
      await _openDialog(tester, navigator);
      final at = browser.at;

      // Act
      await browser.back();

      // Assert
      expect(find.text('a dialog'), findsNothing);
      expect(_page('/'), findsOneWidget);
      expect(browser.at, at);
      await browser.forward();
      expect(_page('/settings'), findsOneWidget);
    });

    testWidgets('Back with two dialogs open closes one at a time', (
      tester,
    ) async {
      // Arrange
      final (:browser, :navigator) = await _start(tester, address: '/a');
      navigator.push(
        MaterialPageRoute<void>(builder: (_) => const Text('no address')),
      );
      await _openDialog(tester, navigator);

      // Act / Assert
      await browser.back();
      expect(find.text('a dialog'), findsNothing);
      expect(find.text('no address'), findsOneWidget);
      await browser.back();
      expect(find.text('no address'), findsNothing);
      expect(_page('/a'), findsOneWidget);
      expect(browser.url, '/a');
      await browser.back();
      expect(_page('/'), findsOneWidget);
    });

    testWidgets('Forward with a dialog open closes it and goes on', (
      tester,
    ) async {
      // Arrange
      final (:browser, :navigator) = await _start(tester);
      navigator.pushNamed('/a');
      await tester.pumpAndSettle();
      await browser.back();
      await _openDialog(tester, navigator);

      // Act
      await browser.forward();

      // Assert
      expect(find.text('a dialog'), findsNothing);
      expect(_page('/a'), findsOneWidget);
    });

    testWidgets('Back on the map leaves the app', (tester) async {
      // Arrange
      final (:browser, navigator: _) = await _start(tester);

      // Act
      await browser.back();

      // Assert
      expect(browser.url, _FakeBrowser.elsewhere);
    });

    testWidgets('Back from a link lands on the map, then leaves the app', (
      tester,
    ) async {
      for (final homeUnderneath in [true, false]) {
        // Arrange
        final (:browser, navigator: _) = await _start(
          tester,
          address: '/scan',
          homeUnderneath: homeUnderneath,
        );
        expect(_page('/scan'), findsOneWidget);
        expect(browser.url, '/scan');

        // Act / Assert
        await browser.back();
        expect(_page('/'), findsOneWidget);
        await browser.back();
        expect(browser.url, _FakeBrowser.elsewhere);
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('a reload writes over the entry it is on and adds none', (
      tester,
    ) async {
      // Arrange / Act
      final (:browser, navigator: _) = await _start(
        tester,
        address: '/c',
        startState: const <String, Object>{
          'index': 4,
          'pages': ['/', '/b', '/c'],
        },
      );

      // Assert
      expect(browser.entries, hasLength(2));
      expect(browser.entries.last.state, <String, Object?>{
        'index': 4,
        'pages': ['/', '/c'],
      });
    });

    testWidgets('an address edited by hand opens over the page, once, and '
        'Back returns', (tester) async {
      // Arrange
      final (:browser, :navigator) = await _start(tester, address: '/a');

      // Act
      await browser.type('/b?x=1#there');

      // Assert
      expect(_page('/b?x=1'), findsOneWidget);
      expect(browser.url, '/b?x=1');
      await browser.back();
      expect(_page('/a'), findsOneWidget);

      // Act: a fragment of the page itself.
      await browser.type('/a#there');
      navigator.pop();
      await tester.pumpAndSettle();

      // Assert: the page was not opened over itself.
      expect(_page('/'), findsOneWidget);
    });

    testWidgets('a page that stands at another address is written at its '
        'own, and one that is none says so', (tester) async {
      // Arrange
      final (:browser, navigator: _) = await _start(tester);

      // Act / Assert
      await browser.type('/old');
      expect(browser.url, '/new');
      await browser.type('/none');
      expect(find.text('unknown /none'), findsOneWidget);
      await browser.back();
      expect(_page('/old'), findsOneWidget);
      await browser.forward();
      expect(find.text('unknown /none'), findsOneWidget);
    });

    testWidgets("a phone's Back pops, and leaves with nothing to pop", (
      tester,
    ) async {
      // Arrange
      final (browser: _, :navigator) = await _start(tester);
      navigator.pushNamed('/a');
      await tester.pumpAndSettle();

      // Act / Assert
      expect(await tester.binding.handlePopRoute(), isTrue);
      await tester.pumpAndSettle();
      expect(_page('/'), findsOneWidget);
      expect(await tester.binding.handlePopRoute(), isFalse);
    });
  });
}
