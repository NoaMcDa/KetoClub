// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/services/premium/entitlement.dart';
import 'package:ketoclub/state/premium_controller.dart';
import 'package:ketoclub/theme/app_theme.dart';
import 'package:ketoclub/utils/map_filters.dart';
import 'package:ketoclub/utils/premium_gates.dart';
import 'package:ketoclub/widgets/map_filters_sheet.dart';
import 'package:ketoclub/widgets/premium_gate.dart';
import 'package:provider/provider.dart';

import '../fakes/fake_entitlement.dart';

final AppLocalizations _en = lookupAppLocalizations(const Locale('en'));

/// The stand-in paywall's buttons: buy Premium, or leave without it.
const String _buy = 'stand-in: buy';
const String _leave = 'stand-in: leave';

/// One pumped test app: the fake store, its controller (null for an app
/// with none) and every paywall opened, by the feature it was opened for.
final class _Harness {
  new(this.entitlement, {bool provide = true})
    : controller = provide ? PremiumController(entitlement) : null;

  final FakeEntitlement entitlement;
  final PremiumController? controller;
  final List<Object?> paywalls = <Object?>[];
}

/// Pumps [home] in an app whose `/premium` route is a stand-in paywall:
/// "buy" turns Premium on in the store and closes it, "leave" closes it.
Future<_Harness> _pump(
  WidgetTester tester,
  Widget home, {
  FakeEntitlement? entitlement,
  bool provide = true,
}) async {
  tester.view.physicalSize = const Size(420, 1200);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final harness = _Harness(entitlement ?? FakeEntitlement(), provide: provide);
  final controller = harness.controller;
  if (controller != null) addTearDown(controller.dispose);
  final app = MaterialApp(
    theme: AppTheme.light(),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    locale: const Locale('en'),
    home: home,
    onGenerateRoute: (settings) {
      if (settings.name != premiumRoutePath) return null;
      harness.paywalls.add(settings.arguments);
      return MaterialPageRoute<void>(
        settings: settings,
        builder: (context) => Scaffold(
          body: Column(
            children: [
              TextButton(
                onPressed: () {
                  harness.entitlement.isPremium = true;
                  Navigator.of(context).pop();
                },
                child: const Text(_buy),
              ),
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text(_leave),
              ),
            ],
          ),
        ),
      );
    },
  );
  await tester.pumpWidget(
    controller == null
        ? app
        : ChangeNotifierProvider<PremiumController>.value(
            value: controller,
            child: app,
          ),
  );
  return harness;
}

/// A page with one button that runs the gate for [feature] with [locks]
/// and records each answer.
Widget _gatePage(
  List<bool> answers, {
  PremiumFeature feature = PremiumFeature.offlineUse,
  bool Function(PremiumAccess access)? locks,
}) => Builder(
  builder: (context) => Scaffold(
    body: TextButton(
      onPressed: () async {
        answers.add(
          await passPremiumGate(
            context,
            feature,
            locks: locks ?? (access) => access.limited,
          ),
        );
      },
      child: const Text('act'),
    ),
  ),
);

/// A page with one button opening the map's filter sheet, recording what
/// it was closed with.
Widget _sheetPage(List<MapFilters?> closed) => Builder(
  builder: (context) => Scaffold(
    body: TextButton(
      onPressed: () async {
        closed.add(
          await showMapFiltersSheet(
            context,
            initial: MapFilters.none,
            countFor: (_) => 3,
            distanceAvailable: false,
            onEditPreferences: () {},
          ),
        );
      },
      child: const Text('filters'),
    ),
  ),
);

/// The order-as-is switch's value on the open sheet.
bool _orderAsIs(WidgetTester tester) =>
    tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value;

void main() {
  group('passPremiumGate (issue #664)', () {
    testWidgets('with no controller, goes ahead with no paywall', (
      tester,
    ) async {
      // Arrange
      final answers = <bool>[];
      final harness = await _pump(tester, _gatePage(answers), provide: false);

      // Act
      await tester.tap(find.text('act'));
      await tester.pumpAndSettle();

      // Assert
      expect(answers, <bool>[true]);
      expect(harness.paywalls, isEmpty);
    });

    testWidgets('in a build that sells nothing, goes ahead and never asks '
        'the store', (tester) async {
      // Arrange
      final answers = <bool>[];
      final harness = await _pump(
        tester,
        _gatePage(answers),
        entitlement: FakeEntitlement(sellsPremium: false),
      );

      // Act
      await tester.tap(find.text('act'));
      await tester.pumpAndSettle();

      // Assert
      expect(answers, <bool>[true]);
      expect(harness.paywalls, isEmpty);
      expect(harness.entitlement.refreshCallCount, 0);
    });

    testWidgets('goes ahead when its gate does not lock', (tester) async {
      // Arrange
      final answers = <bool>[];
      final harness = await _pump(
        tester,
        _gatePage(answers, locks: (_) => false),
      );

      // Act
      await tester.tap(find.text('act'));
      await tester.pumpAndSettle();

      // Assert
      expect(answers, <bool>[true]);
      expect(harness.paywalls, isEmpty);
    });

    testWidgets('goes ahead with no paywall when the store says Premium is '
        'already on', (tester) async {
      // Arrange: the store holds a subscription the app has not read yet.
      final answers = <bool>[];
      final entitlement = FakeEntitlement()
        ..refreshResult = const PremiumActive();
      final harness = await _pump(
        tester,
        _gatePage(answers),
        entitlement: entitlement,
      );

      // Act
      await tester.tap(find.text('act'));
      await tester.pumpAndSettle();

      // Assert
      expect(answers, <bool>[true]);
      expect(harness.paywalls, isEmpty);
      expect(entitlement.refreshCallCount, 1);
    });

    testWidgets('locked, opens the paywall for its feature; leaving it '
        'answers false', (tester) async {
      // Arrange
      final answers = <bool>[];
      final harness = await _pump(
        tester,
        _gatePage(answers, feature: PremiumFeature.syncedHistory),
      );

      // Act
      await tester.tap(find.text('act'));
      await tester.pumpAndSettle();

      // Assert: the paywall, opened for sync, after one store read.
      expect(harness.paywalls, <Object?>[PremiumFeature.syncedHistory]);
      expect(harness.entitlement.refreshCallCount, 1);

      // Act
      await tester.tap(find.text(_leave));
      await tester.pumpAndSettle();

      // Assert
      expect(answers, <bool>[false]);
    });

    testWidgets('locked, answers true once Premium is bought on the paywall', (
      tester,
    ) async {
      // Arrange
      final answers = <bool>[];
      await _pump(tester, _gatePage(answers));

      // Act
      await tester.tap(find.text('act'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(_buy));
      await tester.pumpAndSettle();

      // Assert
      expect(answers, <bool>[true]);
    });
  });

  group('premiumLocks', () {
    testWidgets('locks only with a controller that sells, by the gate', (
      tester,
    ) async {
      // Arrange
      late BuildContext context;
      final probe = Builder(
        builder: (c) {
          context = c;
          return const SizedBox();
        },
      );
      await _pump(tester, probe);

      // Assert
      expect(premiumLocks(context, (access) => access.limited), isTrue);
      expect(premiumLocks(context, (_) => false), isFalse);

      // Arrange: no controller at all.
      await _pump(tester, probe, provide: false);

      // Assert
      expect(premiumLocks(context, (_) => true), isFalse);
    });
  });

  group('PremiumMark', () {
    testWidgets('is read aloud as its one word', (tester) async {
      // Arrange
      final semantics = tester.ensureSemantics();
      await _pump(tester, const Scaffold(body: PremiumMark('Premium')));

      // Assert
      expect(find.bySemanticsLabel('Premium'), findsOneWidget);
      expect(find.byIcon(Icons.lock_outline), findsOneWidget);
      semantics.dispose();
    });
  });

  group('The map filter sheet behind Premium (issue #664)', () {
    testWidgets('marks the advanced filters "Premium" on the free plan', (
      tester,
    ) async {
      // Arrange
      await _pump(tester, _sheetPage(<MapFilters?>[]));

      // Act
      await tester.tap(find.text('filters'));
      await tester.pumpAndSettle();

      // Assert: one mark each for "Show only" and "Added from".
      expect(find.byType(PremiumMark), findsNWidgets(premiumMapFilters.length));
    });

    testWidgets('marks nothing in a build that sells nothing', (tester) async {
      // Arrange
      await _pump(
        tester,
        _sheetPage(<MapFilters?>[]),
        entitlement: FakeEntitlement(sellsPremium: false),
      );

      // Act
      await tester.tap(find.text('filters'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(_en.mapFiltersOrderAsIs));
      await tester.pumpAndSettle();

      // Assert: the switch turned on at once, as before Premium.
      expect(find.byType(PremiumMark), findsNothing);
      expect(_orderAsIs(tester), isTrue);
    });

    testWidgets('an advanced filter opens the paywall, and stays off when '
        'the person leaves it', (tester) async {
      // Arrange
      final closed = <MapFilters?>[];
      final harness = await _pump(tester, _sheetPage(closed));
      await tester.tap(find.text('filters'));
      await tester.pumpAndSettle();

      // Act
      await tester.tap(find.text(_en.mapFiltersOrderAsIs));
      await tester.pumpAndSettle();

      // Assert
      expect(harness.paywalls, <Object?>[PremiumFeature.advancedFilters]);

      // Act
      await tester.tap(find.text(_leave));
      await tester.pumpAndSettle();

      // Assert: back on the sheet, the filter still off.
      expect(_orderAsIs(tester), isFalse);
    });

    testWidgets('an advanced filter turns on once Premium is bought, and '
        'the marks go', (tester) async {
      // Arrange
      final closed = <MapFilters?>[];
      await _pump(tester, _sheetPage(closed));
      await tester.tap(find.text('filters'));
      await tester.pumpAndSettle();

      // Act
      await tester.tap(find.text(_en.mapSourceWebsite));
      await tester.pumpAndSettle();
      await tester.tap(find.text(_buy));
      await tester.pumpAndSettle();

      // Assert: back on the sheet, unlocked.
      expect(find.byType(PremiumMark), findsNothing);

      // Act
      await tester.tap(find.text(_en.mapFiltersApply(3)));
      await tester.pumpAndSettle();

      // Assert
      expect(closed.single?.source, isNotNull);
    });

    testWidgets('a free filter never opens the paywall', (tester) async {
      // Arrange
      final closed = <MapFilters?>[];
      final harness = await _pump(tester, _sheetPage(closed));
      await tester.tap(find.text('filters'));
      await tester.pumpAndSettle();

      // Act
      await tester.tap(find.bySemanticsLabel(_en.mapFiltersScoreSemantic(7)));
      await tester.pumpAndSettle();
      await tester.tap(find.text(_en.mapFiltersApply(3)));
      await tester.pumpAndSettle();

      // Assert
      expect(harness.paywalls, isEmpty);
      expect(closed.single?.minScore, 7);
    });
  });
}
