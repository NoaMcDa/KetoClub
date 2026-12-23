import 'dart:async';

// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/models/account.dart';
import 'package:ketoclub/models/menu.dart';
import 'package:ketoclub/models/moderation.dart';
import 'package:ketoclub/models/restaurant.dart';
import 'package:ketoclub/models/suggestion.dart';
import 'package:ketoclub/screens/restaurant_screen.dart';
import 'package:ketoclub/services/community/report_client.dart';
import 'package:ketoclub/services/community/suggestion_client.dart';
import 'package:ketoclub/services/restaurant/restaurant_map_service.dart';
import 'package:ketoclub/state/account_controller.dart';
import 'package:ketoclub/state/restaurant_page_controller.dart';
import 'package:ketoclub/theme/app_theme.dart';
import 'package:ketoclub/utils/venue_route.dart';
import 'package:ketoclub/widgets/report_sheet.dart';
import 'package:ketoclub/widgets/restaurant_card.dart';
import 'package:ketoclub/widgets/restaurant_suggestions_section.dart';
import 'package:ketoclub/widgets/route_title.dart';
import 'package:ketoclub/widgets/sign_in_sheet.dart';
import 'package:ketoclub/widgets/suggest_sheet.dart';
import 'package:provider/provider.dart';

import '../fakes/fake_account_client.dart';
import '../fakes/fake_account_hint_store.dart';
import '../fakes/fake_auth_service.dart';
import '../fakes/fake_menu_repository.dart';
import '../fakes/fake_report_client.dart';
import '../fakes/fake_restaurant_map_service.dart';
import '../fakes/fake_suggestion_client.dart';

final AppLocalizations _en = lookupAppLocalizations(const Locale('en'));
final AppLocalizations _he = lookupAppLocalizations(const Locale('he'));

final Restaurant _grill = sampleRestaurant(
  'grill',
  name: 'Example grill',
  score: 8.6,
  green: 9,
  yellow: 14,
  red: 21,
  dishCount: 50,
);

RestaurantDetail _detail({bool withMenu = true}) => RestaurantDetail(
  restaurant: _grill,
  menu: withMenu
      ? Menu(
          venueRef: _grill.ref,
          currency: 'ILS',
          fetchedAt: DateTime.utc(2026, 12),
          categories: const <MenuCategory>[],
        )
      : null,
  analysis: null,
);

/// Records what the navigator pushed and took away.
final class _RouteLog extends NavigatorObserver {
  /// The pushed routes' names, in order.
  final List<String?> pushed = <String?>[];

  /// How many routes were removed from under a push.
  int removed = 0;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      pushed.add(route.settings.name);

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      removed++;
}

/// Pumps a [RestaurantScreen] for [_grill] over [service], recording
/// every pushed route into [pushed].
Future<FakeMenuRepository> _pump(
  WidgetTester tester,
  FakeRestaurantMapService service, {
  List<String>? pushed,
  Restaurant? hint,
  Locale locale = const Locale('en'),
  ReportClient reportClient = const NoReportClient(),
  SuggestionClient suggestionClient = const NoSuggestionClient(),
  AccountController? account,
  NavigatorObserver? observer,
}) async {
  tester.view.physicalSize = const Size(420, 1200);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final repository = FakeMenuRepository();
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<RestaurantPageController>(
          create: (_) => RestaurantPageController(service, repository),
        ),
        ChangeNotifierProvider<AccountController>.value(
          value: account ?? _account(),
        ),
      ],
      child: MaterialApp(
        theme: AppTheme.light(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: locale,
        navigatorObservers: [?observer],
        home: RestaurantScreen(
          ref: _grill.ref,
          hint: hint,
          reportClient: reportClient,
          suggestionClient: suggestionClient,
        ),
        onGenerateRoute: (settings) {
          pushed?.add(settings.name ?? '');
          return MaterialPageRoute<void>(
            settings: settings,
            builder: (_) => const Scaffold(),
          );
        },
      ),
    ),
  );
  await tester.pump();
  await tester.pump();
  return repository;
}

/// An account controller over fakes, with nobody signed in.
AccountController _account([FakeAuthService? auth]) => AccountController(
  auth: auth ?? FakeAuthService(),
  client: FakeAccountClient(),
  hints: FakeAccountHintStore(),
);

void main() {
  group('Suggest a change (issue #662)', () {
    testWidgets('is not offered by a build with no backend', (tester) async {
      final service = FakeRestaurantMapService();
      service.details[_grill.ref] = _detail();

      await _pump(tester, service);

      expect(find.byKey(restaurantSuggestKey), findsNothing);
      expect(find.byType(RestaurantSuggestionsSection), findsNothing);
    });

    testWidgets('asks someone to sign in first, and sends nothing when '
        'they do not', (tester) async {
      final service = FakeRestaurantMapService();
      service.details[_grill.ref] = _detail();
      final suggestions = FakeSuggestionClient();
      await _pump(tester, service, suggestionClient: suggestions);

      await tester.tap(find.byKey(restaurantSuggestKey));
      await tester.pumpAndSettle();

      expect(find.byType(SignInSheet), findsOneWidget);
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();
      expect(find.byType(SuggestSheet), findsNothing);
      expect(suggestions.sent, isEmpty);
    });

    testWidgets('signed in, sends the suggestion about the restaurant the '
        'backend read, then thanks', (tester) async {
      final service = FakeRestaurantMapService();
      service.details[_grill.ref] = _detail();
      final suggestions = FakeSuggestionClient();
      final account = _account();
      await account.signIn(SignInProvider.google);
      await _pump(
        tester,
        service,
        suggestionClient: suggestions,
        account: account,
      );

      await tester.tap(find.byKey(restaurantSuggestKey));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(suggestKindKey(SuggestionKind.outdatedMenu)));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(suggestSendKey));
      await tester.pumpAndSettle();

      final sent = suggestions.sent.single;
      expect(sent.kind, SuggestionKind.outdatedMenu);
      expect(sent.restaurant, _grill.ref);
      expect(find.text(_en.suggestSent), findsOneWidget);
    });

    testWidgets('shows approved waiter lines with their authors, and the '
        'out-of-date notice', (tester) async {
      final service = FakeRestaurantMapService();
      service.details[_grill.ref] = _detail();
      final reports = FakeReportClient();
      final suggestions = FakeSuggestionClient()
        ..shown = RestaurantSuggestions(
          waiterLines: const <SuggestedWaiterLine>[
            SuggestedWaiterLine(
              id: 'c1',
              dishId: 'd1',
              dishName: 'Entrecote',
              text: 'Salad instead of fries',
              author: 'Noa',
            ),
            SuggestedWaiterLine(
              id: 'c2',
              dishId: 'd2',
              dishName: 'Burger',
              text: 'No bun, lettuce wrap',
            ),
          ],
          outdatedSince: DateTime.utc(2026, 12, 10),
        );
      await _pump(
        tester,
        service,
        suggestionClient: suggestions,
        reportClient: reports,
      );
      await tester.pump();

      expect(suggestions.reads, <Object>[_grill.ref]);
      expect(find.text('Salad instead of fries'), findsOneWidget);
      expect(
        find.text(_en.suggestedLineBy('Entrecote', 'Noa')),
        findsOneWidget,
      );
      expect(find.text(_en.suggestedLineAnonymous('Burger')), findsOneWidget);
      expect(find.text(_en.suggestedOutdated('Dec 10, 2026')), findsOneWidget);

      await tester.ensureVisible(find.byKey(suggestedLineReportKey('c2')));
      await tester.tap(find.byKey(suggestedLineReportKey('c2')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(_en.reportReasonOffensive));
      await tester.pump();
      await tester.tap(find.byKey(reportSendKey));
      await tester.pumpAndSettle();

      expect(reports.contributionReports.single, (
        'c2',
        ReportReason.offensive,
      ));
    });
  });

  group('Report this restaurant (issue #660)', () {
    testWidgets('is not offered by a build with no backend', (tester) async {
      final service = FakeRestaurantMapService();
      service.details[_grill.ref] = _detail();

      await _pump(tester, service);

      expect(find.byKey(restaurantReportKey), findsNothing);
    });

    testWidgets('is not offered before the restaurant is read', (tester) async {
      await _pump(
        tester,
        FakeRestaurantMapService(),
        hint: _grill,
        reportClient: FakeReportClient(),
      );

      expect(find.byKey(restaurantReportKey), findsNothing);
    });

    testWidgets('sends the restaurant and reason, then thanks', (tester) async {
      final service = FakeRestaurantMapService();
      service.details[_grill.ref] = _detail();
      final reports = FakeReportClient();
      await _pump(tester, service, reportClient: reports);

      await tester.tap(find.byKey(restaurantReportKey));
      await tester.pumpAndSettle();
      await tester.tap(find.text(_en.reportReasonIncorrect));
      await tester.pump();
      await tester.tap(find.byKey(reportSendKey));
      await tester.pumpAndSettle();

      expect(reports.restaurantReports.single, (
        _grill.ref,
        ReportReason.incorrect,
      ));
      expect(find.text(_en.reportSent), findsOneWidget);
    });
  });

  group('RestaurantScreen (issue #661)', () {
    testWidgets('shows the name, score, counts and the full-menu button', (
      tester,
    ) async {
      // Arrange
      final service = FakeRestaurantMapService();
      service.details[_grill.ref] = _detail();

      // Act
      await _pump(tester, service);

      // Assert
      expect(find.text('Example grill'), findsWidgets);
      expect(find.text('8.6'), findsOneWidget);
      expect(find.byType(RestaurantCountTiles), findsOneWidget);
      expect(find.text('9'), findsOneWidget);
      expect(find.text('14'), findsOneWidget);
      expect(find.text('21'), findsOneWidget);
      expect(find.text(_en.mapRestaurantOpenFullMenu(50)), findsOneWidget);
      expect(find.textContaining('Dec'), findsOneWidget);
    });

    testWidgets('Open the full menu keeps the stored menu and opens it', (
      tester,
    ) async {
      // Arrange
      final service = FakeRestaurantMapService();
      service.details[_grill.ref] = _detail();
      final pushed = <String>[];
      final repository = await _pump(tester, service, pushed: pushed);

      // Act
      await tester.tap(find.text(_en.mapRestaurantOpenFullMenu(50)));
      await tester.pumpAndSettle();

      // Assert
      expect(pushed, [venueRoutePath(_grill.ref)]);
      expect(await repository.cached(_grill.ref), isNotNull);
    });

    testWidgets('a detail with no dish count or time says neither (D48)', (
      tester,
    ) async {
      // Arrange: a map tile's pin carries neither.
      final service = FakeRestaurantMapService();
      service.details[_grill.ref] = RestaurantDetail(
        restaurant: Restaurant(
          ref: _grill.ref,
          name: 'Example grill',
          latitude: 32.08,
          longitude: 34.78,
          score: 8.6,
          pinGreenCount: 9,
        ),
        menu: _detail().menu,
        analysis: null,
      );

      // Act
      await _pump(tester, service);

      // Assert
      expect(find.text(_en.mapOpenMenu), findsOneWidget);
      expect(find.textContaining('Dec'), findsNothing);
    });

    testWidgets('a stored menu that does not read cannot be opened', (
      tester,
    ) async {
      // Arrange
      final service = FakeRestaurantMapService();
      service.details[_grill.ref] = _detail(withMenu: false);

      // Act
      await _pump(tester, service);

      // Assert
      final button = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, _en.mapRestaurantOpenFullMenu(50)),
      );
      expect(button.onPressed, isNull);
    });

    testWidgets('shows the map card while it loads, then the page', (
      tester,
    ) async {
      // Arrange
      final gate = Completer<void>();
      final service = FakeRestaurantMapService()..gate = gate.future;
      service.details[_grill.ref] = _detail();

      // Act
      await _pump(tester, service, hint: _grill);

      // Assert: the name the map knew, and the loader.
      expect(find.text('Example grill'), findsWidgets);
      expect(find.text(_en.mapRestaurantLoading), findsOneWidget);

      // Act
      gate.complete();
      await tester.pump();
      await tester.pump();

      // Assert
      expect(find.text(_en.mapRestaurantLoading), findsNothing);
      expect(find.text(_en.mapRestaurantOpenFullMenu(50)), findsOneWidget);
    });

    testWidgets('a restaurant no longer stored says so, and leads to the '
        'map', (tester) async {
      // Arrange
      final routes = _RouteLog();
      await _pump(tester, FakeRestaurantMapService(), observer: routes);
      routes.pushed.clear();

      // Assert: asking again cannot bring it back.
      expect(find.text(_en.mapFailureNotFound), findsOneWidget);
      expect(find.text(_en.mapRestaurantTitle), findsOneWidget);
      expect(find.text(_en.actionRetry), findsNothing);

      // Act
      await tester.tap(find.text(_en.notFoundAction));
      await tester.pumpAndSettle();

      // Assert
      expect(routes.pushed, ['/']);
      expect(routes.removed, 1);
    });

    testWidgets('a read that failed is asked again by Retry', (tester) async {
      // Arrange
      final service = FakeRestaurantMapService()
        ..readFailure = const RestaurantMapFailed(
          RestaurantMapFailureReason.backendUnreachable,
        );
      await _pump(tester, service);

      // Act
      service.details[_grill.ref] = _detail();
      await tester.tap(find.text(_en.actionRetry));
      await tester.pump();
      await tester.pump();

      // Assert
      expect(find.text(_en.mapReadFailureUnreachable), findsNothing);
      expect(service.reads, hasLength(2));
    });

    testWidgets('names the tab after the restaurant, and says the name once '
        '(issue #801)', (tester) async {
      // Arrange
      final titles = <String>[];
      final messenger = tester.binding.defaultBinaryMessenger
        ..setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'SystemChrome.setApplicationSwitcherDescription') {
            final args = call.arguments as Map<Object?, Object?>;
            titles.add(args['label']! as String);
          }
          return null;
        });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      final gate = Completer<void>();
      final service = FakeRestaurantMapService()..gate = gate.future;
      service.details[_grill.ref] = _detail();

      // Act: a deep link, which knows no name until the read answers.
      await _pump(tester, service);

      // Assert
      expect(titles.last, documentTitle(_en.mapRestaurantTitle));

      // Act
      gate.complete();
      await tester.pump();
      await tester.pump();

      // Assert
      expect(titles.last, documentTitle('Example grill'));
      expect(find.text('Example grill'), findsOneWidget);
      expect(find.text(_en.mapRestaurantTitle), findsOneWidget);
    });

    testWidgets('a server out of reach is said without a word on the map '
        '(issue #788)', (tester) async {
      // Arrange
      final service = FakeRestaurantMapService()
        ..readFailure = const RestaurantMapFailed(
          RestaurantMapFailureReason.backendUnreachable,
        );

      // Act
      await _pump(tester, service);

      // Assert
      expect(find.text(_en.mapReadFailureUnreachable), findsOneWidget);
      expect(find.text(_en.mapFailureUnreachable), findsNothing);
      expect(find.text(_en.actionRetry), findsOneWidget);
    });

    testWidgets('a place with no score says it has no verdicts yet', (
      tester,
    ) async {
      // Arrange
      final bare = sampleRestaurant('grill', score: null);
      final service = FakeRestaurantMapService();
      service.details[bare.ref] = RestaurantDetail(
        restaurant: bare,
        menu: null,
        analysis: null,
      );

      // Act
      await _pump(tester, service);

      // Assert
      expect(find.text(_en.mapRestaurantNoAnalysis), findsOneWidget);
      expect(find.byType(RestaurantCountTiles), findsNothing);
    });

    testWidgets('reads right to left in Hebrew', (tester) async {
      // Arrange
      final service = FakeRestaurantMapService();
      service.details[_grill.ref] = _detail();

      // Act
      await _pump(tester, service, locale: const Locale('he'));

      // Assert
      expect(find.text(_he.mapRestaurantOpenFullMenu(50)), findsOneWidget);
      expect(
        Directionality.of(tester.element(find.byType(RestaurantCountTiles))),
        TextDirection.rtl,
      );
      expect(tester.takeException(), isNull);
    });
  });

  group('restaurantMapFailureCopy', () {
    for (final l10n in <AppLocalizations>[_en, _he]) {
      test('gives every reason its own words in ${l10n.localeName}', () {
        // Act
        final copies = {
          for (final reason in RestaurantMapFailureReason.values)
            restaurantMapFailureCopy(reason, l10n),
        };

        // Assert
        expect(copies, hasLength(RestaurantMapFailureReason.values.length));
      });

      test('gives every reason for one restaurant its own words in '
          '${l10n.localeName}', () {
        // Act
        final copies = {
          for (final reason in RestaurantMapFailureReason.values)
            restaurantReadFailureCopy(reason, l10n),
        };

        // Assert
        expect(copies, hasLength(RestaurantMapFailureReason.values.length));
      });
    }
  });
}
