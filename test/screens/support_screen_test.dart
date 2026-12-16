import 'dart:async';

// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/l10n/generated/app_localizations_en.dart';
import 'package:ketoclub/l10n/generated/app_localizations_he.dart';
import 'package:ketoclub/screens/support_screen.dart';
import 'package:ketoclub/services/support/tip_store.dart';
import 'package:ketoclub/state/support_controller.dart';
import 'package:ketoclub/widgets/app_notice.dart';
import 'package:provider/provider.dart';

import '../fakes/fake_external_link_opener.dart';
import '../fakes/fake_support_offer_store.dart';
import '../fakes/fake_tip_store.dart';

final AppLocalizations _en = AppLocalizationsEn();
final AppLocalizations _he = AppLocalizationsHe();

final Uri _page = Uri.parse('https://buymeacoffee.com/example');

/// Pumps the Support page over [channel] in [locale] and settles.
Future<void> _pump(
  WidgetTester tester,
  TipChannel channel, {
  FakeExternalLinkOpener? opener,
  FakeSupportOfferStore? offers,
  Locale locale = const Locale('en'),
}) async {
  await tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: locale,
      home: ChangeNotifierProvider<SupportController>(
        create: (_) => SupportController(
          TipJar(channel: channel, offers: offers ?? FakeSupportOfferStore()),
          opener ?? FakeExternalLinkOpener(),
        ),
        child: const SupportScreen(),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

/// [result] as a test name reads it.
String _describe(TipResult result) =>
    result is TipFailed ? '$result' : '${result.runtimeType}';

void main() {
  group('SupportScreen (issue #676)', () {
    testWidgets('shows the story placeholder and the three tips at store '
        'prices', (tester) async {
      // Arrange
      final store = FakeTipStore();

      // Act
      await _pump(tester, StoreTipChannel(store));

      // Assert
      expect(find.text(_en.supportTitle), findsOneWidget);
      expect(find.text(_en.supportStory), findsOneWidget);
      expect(_en.supportStory, startsWith('['));
      expect(find.text(_en.supportUnlocksNothing), findsOneWidget);
      expect(store.loadCallCount, 1);
      for (final price in ['₪5.90', '₪10.90', '₪20.90']) {
        expect(find.text(price), findsOneWidget);
      }
      for (final size in TipSize.values) {
        expect(find.byKey(supportTipKey(size)), findsOneWidget);
      }
    });

    testWidgets('shows the owner amounts while the store gives no price', (
      tester,
    ) async {
      // Arrange
      final store = FakeTipStore()..catalogue = TipCatalogue.unavailable;

      // Act
      await _pump(tester, StoreTipChannel(store));

      // Assert
      for (final price in ['₪5', '₪10', '₪20']) {
        expect(find.text(price), findsOneWidget);
      }
    });

    testWidgets('a tip that goes through shows thanks in place of the tips', (
      tester,
    ) async {
      // Arrange
      final offers = FakeSupportOfferStore();
      await _pump(tester, StoreTipChannel(FakeTipStore()), offers: offers);

      // Act
      await tester.tap(find.byKey(supportTipKey(TipSize.small)));
      await tester.pumpAndSettle();

      // Assert
      expect(find.byKey(supportThanksKey), findsOneWidget);
      expect(find.text(_en.supportThanksTitle), findsOneWidget);
      expect(find.byKey(supportTipKey(TipSize.small)), findsNothing);
      expect(offers.made, isTrue);
    });

    testWidgets('while a tip is bought, every tip button waits', (
      tester,
    ) async {
      // Arrange
      final store = FakeTipStore();
      final hold = store.hold = Completer<TipResult>();
      await _pump(tester, StoreTipChannel(store));

      // Act
      await tester.tap(find.byKey(supportTipKey(TipSize.medium)));
      await tester.pump();

      // Assert
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      for (final size in TipSize.values) {
        final button = tester.widget<FilledButton>(
          find.byKey(supportTipKey(size)),
        );
        expect(button.onPressed, isNull, reason: '$size');
      }
      expect(find.bySemanticsLabel(_en.supportTipBusy), findsOneWidget);

      hold.complete(const TipCancelled());
      await tester.pumpAndSettle();
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.byType(AppNotice), findsNothing);
    });

    final outcomes = <TipResult, String>{
      const TipPending(): _en.supportPending,
      const TipUnavailable(): _en.supportUnavailable,
      const TipFailed(TipFailureReason.productMissing):
          _en.supportFailedProductMissing,
      const TipFailed(TipFailureReason.notStarted): _en.supportFailedNotStarted,
      const TipFailed(TipFailureReason.storeError): _en.supportFailedStoreError,
    };
    for (final MapEntry(key: result, value: copy) in outcomes.entries) {
      testWidgets(
        'says what ${_describe(result)} came to, and keeps the tips',
        (tester) async {
          // Arrange
          final store = FakeTipStore()..result = result;
          await _pump(tester, StoreTipChannel(store));

          // Act
          await tester.tap(find.byKey(supportTipKey(TipSize.large)));
          await tester.pumpAndSettle();

          // Assert
          expect(find.text(copy), findsOneWidget);
          expect(find.byKey(supportThanksKey), findsNothing);
          expect(find.byKey(supportTipKey(TipSize.large)), findsOneWidget);
        },
      );
    }

    testWidgets('each tip button is read as its name and price', (
      tester,
    ) async {
      // Arrange
      final semantics = tester.ensureSemantics();

      // Act
      await _pump(tester, StoreTipChannel(FakeTipStore()));

      // Assert
      expect(
        find.bySemanticsLabel(
          _en.supportTipLabel(_en.supportTipSmall, '₪5.90'),
        ),
        findsOneWidget,
      );
      expect(
        find.bySemanticsLabel(
          _en.supportTipLabel(_en.supportTipLarge, '₪20.90'),
        ),
        findsOneWidget,
      );
      semantics.dispose();
    });

    testWidgets('the web build offers one button to the owner page', (
      tester,
    ) async {
      // Arrange
      final opener = FakeExternalLinkOpener();
      final offers = FakeSupportOfferStore();
      await _pump(
        tester,
        TipPageChannel(_page),
        opener: opener,
        offers: offers,
      );

      // Act
      await tester.tap(find.byKey(supportWebButtonKey));
      await tester.pumpAndSettle();

      // Assert
      expect(find.byKey(supportTipKey(TipSize.small)), findsNothing);
      expect(find.text(_en.supportWebHint), findsOneWidget);
      expect(opener.openCalls, [_page]);
      expect(offers.made, isTrue);
      expect(find.text(_en.settingsAboutLinkFailed), findsNothing);
    });

    testWidgets('says so when the owner page cannot be opened', (tester) async {
      // Arrange
      final opener = FakeExternalLinkOpener()..answer = false;
      await _pump(tester, TipPageChannel(_page), opener: opener);

      // Act
      await tester.tap(find.byKey(supportWebButtonKey));
      await tester.pumpAndSettle();

      // Assert
      expect(find.text(_en.settingsAboutLinkFailed), findsOneWidget);
    });

    testWidgets('in Hebrew the page reads right to left, in Hebrew', (
      tester,
    ) async {
      // Arrange
      final store = FakeTipStore()..catalogue = TipCatalogue.unavailable;

      // Act
      await _pump(tester, StoreTipChannel(store), locale: const Locale('he'));

      // Assert
      expect(find.text(_he.supportTitle), findsOneWidget);
      expect(find.text(_he.supportStory), findsOneWidget);
      expect(find.text(_he.supportTipSmall), findsOneWidget);
      final story = find.text(_he.supportStory);
      expect(Directionality.of(tester.element(story)), TextDirection.rtl);
      // The first tip sits at the right, where a Hebrew row begins.
      final small = tester.getCenter(find.byKey(supportTipKey(TipSize.small)));
      final large = tester.getCenter(find.byKey(supportTipKey(TipSize.large)));
      expect(small.dx, greaterThan(large.dx));
      expect(tester.takeException(), isNull);
    });

    testWidgets('fits a phone at the largest text size without overflow', (
      tester,
    ) async {
      // Arrange
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

      // Act
      await _pump(
        tester,
        StoreTipChannel(FakeTipStore()),
        locale: const Locale('he'),
      );

      // Assert
      expect(tester.takeException(), isNull);
    });
  });

  group('tipFailureCopy', () {
    test('no two reasons share copy, in either language', () {
      for (final l10n in [_en, _he]) {
        final copies = {
          for (final reason in TipFailureReason.values)
            tipFailureCopy(reason, l10n),
        };
        expect(copies, hasLength(TipFailureReason.values.length));
        expect(copies, isNot(contains(l10n.supportUnavailable)));
        expect(copies, isNot(contains(l10n.supportPending)));
      }
    });

    test('every tip size has its own name', () {
      for (final l10n in [_en, _he]) {
        final names = {
          for (final size in TipSize.values) tipSizeName(size, l10n),
        };
        expect(names, hasLength(TipSize.values.length));
      }
    });
  });
}
