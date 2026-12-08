// Flow test (FLOW_TEST_CONVENTIONS.md, architecture.md §18.4; issue #529):
// a phone built with a KetoClub backend opens a Wolt menu it read itself
// and the server classified with Keton, the trained dish classifier
// (D39). Keton gives no net-carb estimate, so no dish shows a carb chip
// and the waiter card has no "safe to order" line; a yellow dish's kitchen
// question arrives as a hidden-carb entry and is shown with its script on
// the waiter card.
//
// Everything from the HTTP client up is real and wired through `di.dart`'s
// own selectors by `wireBackendBuild`; only the network is scripted, by
// `FlowBackendNetwork`, which stamps Keton's engine on its analysis.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/l10n/generated/app_localizations_en.dart';
import 'package:ketoclub/models/analysis.dart';
import 'package:ketoclub/models/menu.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/screens/waiter_card_sheet.dart';
import 'package:ketoclub/services/location/location_service.dart';
import 'package:ketoclub/services/storage/settings_store.dart';
import 'package:ketoclub/state/locale_controller.dart';
import 'package:ketoclub/utils/constants.dart';
import 'package:ketoclub/widgets/dish_card.dart';
import 'package:ketoclub/widgets/net_carbs_chip.dart';
import 'package:ketoclub/widgets/status_badge.dart';
import 'package:ketoclub/widgets/venue_card.dart';
import 'package:provider/provider.dart';

import 'flow_support.dart';

/// The English strings this test reads expected copy from, computed the
/// same way the app itself does.
final AppLocalizations _en = AppLocalizationsEn();

/// The one venue the backend's nearby search finds.
const Venue _venue = Venue(
  ref: VenueRef(source: MenuSource.wolt, platformId: 'keton-grill'),
  name: 'Keton Grill',
  city: 'Tel Aviv',
);

/// A burger in a bun: Keton places it yellow, with a script and a kitchen
/// question about the patty.
const Dish _burger = Dish(
  id: 'item-burger',
  name: 'Beef Burger',
  // Hebrew, so the menu is in a language an engine answers (D40).
  description: 'בלחמניית בריוש, עם חסה ועגבנייה',
  price: 72,
  options: <DishOption>[],
);

/// A plain fillet: Keton places it green.
const Dish _salmon = Dish(
  id: 'item-salmon',
  name: 'Grilled Salmon',
  description: 'ברוטב חמאת לימון',
  price: 89,
  options: <DishOption>[],
);

/// The burger's waiter script, in the menu's language, as the server
/// writes it from Keton's approved lines.
final String _script = ketonWaiterLinesEn['in_bread']!;

/// The burger's kitchen question, as a hidden-carb entry.
final HiddenCarb _question = HiddenCarb(
  source: ketonHiddenCarbSourcesEn['check_binder']!,
  certainty: HiddenCarbCertainty.suspected,
  waiterQuestion: ketonHiddenCarbQuestionsEn['check_binder']!,
);

/// The venue's menu, fetched at the flow clock's time so the cache counts
/// it fresh.
final Menu _menu = Menu(
  venueRef: _venue.ref,
  currency: 'ILS',
  fetchedAt: FlowFakeClock().now(),
  categories: const <MenuCategory>[
    MenuCategory(id: 'c1', name: 'Mains', dishes: <Dish>[_burger, _salmon]),
  ],
);

/// Keton's verdicts: no estimate on either dish.
List<AnalysedDish> _ketonDishes() => <AnalysedDish>[
  AnalysedDish(
    dishId: _burger.id,
    name: _burger.name,
    verdict: DishVerdict.modifiable,
    why: ketonWhyEn['Y2']!,
    modification: _script,
    hiddenCarbs: <HiddenCarb>[_question],
    ruleCode: 'Y2',
  ),
  AnalysedDish(
    dishId: _salmon.id,
    name: _salmon.name,
    verdict: DishVerdict.orderAsIs,
    why: ketonWhyEn['G1']!,
    ruleCode: 'G1',
  ),
];

/// The card for [_venue].
Finder get _card => find.widgetWithText(VenueCard, _venue.name);

/// The venue of the reason case (issue #548), apart from [_venue] so no
/// cache entry carries over between the two cases.
const Venue _pastaVenue = Venue(
  ref: VenueRef(source: MenuSource.wolt, platformId: 'keton-pasta'),
  name: 'Keton Pasta',
  city: 'Tel Aviv',
);

/// A pasta dish: Keton places it red, and the server names its word.
const Dish _penne = Dish(
  id: 'item-penne',
  name: 'Penne Arrabbiata',
  // Hebrew, so the menu is in a language an engine answers (D40).
  description: 'פנה ברוטב עגבניות חריף',
  price: 58,
  options: <DishOption>[],
);

/// The red dish's reason, as the server writes it: the draft sentence for
/// `carb_body` naming the word it found in the dish.
final String _penneReason = ketonNamedWhyEn['carb_body']!.replaceAll(
  '{words}',
  'penne',
);

/// [_pastaVenue]'s menu: the red pasta and the green salmon.
final Menu _pastaMenu = Menu(
  venueRef: _pastaVenue.ref,
  currency: 'ILS',
  fetchedAt: FlowFakeClock().now(),
  categories: const <MenuCategory>[
    MenuCategory(id: 'c1', name: 'Mains', dishes: <Dish>[_penne, _salmon]),
  ],
);

/// Keton's verdicts for [_pastaMenu].
List<AnalysedDish> _pastaDishes() => <AnalysedDish>[
  AnalysedDish(
    dishId: _penne.id,
    name: _penne.name,
    verdict: DishVerdict.nonKeto,
    why: _penneReason,
    ruleCode: 'R1',
  ),
  AnalysedDish(
    dishId: _salmon.id,
    name: _salmon.name,
    verdict: DishVerdict.orderAsIs,
    why: ketonWhyEn['G1']!,
    ruleCode: 'G1',
  ),
];

/// The venue of the interface-language case (issue #601), apart from the
/// others so no cache entry carries over.
const Venue _steakVenue = Venue(
  ref: VenueRef(source: MenuSource.wolt, platformId: 'keton-steak'),
  name: 'Keton Steakhouse',
  city: 'Tel Aviv',
);

/// A Hebrew steak served with a carb side: Keton places it yellow.
const Dish _steak = Dish(
  id: 'item-steak',
  name: 'סטייק אנטריקוט',
  description: 'מוגש עם פירה',
  price: 98,
  options: <DishOption>[],
);

/// The steak's reason in each interface language, as the server writes
/// it: the `fixed_carb_side` sentence naming the menu's own word.
final Map<String, String> _steakReasons = reasonsByLanguage(
  en: ketonNamedWhyEn['fixed_carb_side']!.replaceAll('{words}', 'פירה'),
  he: ketonNamedWhyHe['fixed_carb_side']!.replaceAll('{words}', 'פירה'),
);

/// [_steakVenue]'s menu.
final Menu _steakMenu = Menu(
  venueRef: _steakVenue.ref,
  currency: 'ILS',
  fetchedAt: FlowFakeClock().now(),
  categories: const <MenuCategory>[
    MenuCategory(id: 'c1', name: 'עיקריות', dishes: <Dish>[_steak]),
  ],
);

/// Keton's verdict for the steak: its `why` and script in the menu's
/// language (Hebrew), its reason in both.
List<AnalysedDish> _steakDishes() => <AnalysedDish>[
  AnalysedDish(
    dishId: _steak.id,
    name: _steak.name,
    verdict: DishVerdict.modifiable,
    why: _steakReasons['he']!,
    whyByLanguage: _steakReasons,
    modification: ketonWaiterLinesHe['fixed_carb_side'],
    ruleCode: 'Y1',
  ),
];

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  group('Keton waiter card flow (issue #529)', () {
    testWidgets(
      'a menu the backend classified with Keton shows no net-carb chip, and '
      "a yellow dish's waiter card shows its script and kitchen question "
      'with no after line',
      (tester) async {
        // Setup: a phone build with a backend, located, disclosure seen.
        // The device reads the menu from Wolt and the backend classifies
        // it with Keton (D39).
        final network = FlowBackendNetwork(
          menu: _menu,
          venues: const <Venue>[_venue],
          analysedDishes: _ketonDishes(),
        );
        final fakes = FakeAppDependencies();
        await fakes.settingsStore.write(
          const AppSettings(disclosureSeen: true),
        );
        fakes.locationService.result = const LocationFound(
          latitude: 32.0809,
          longitude: 34.7806,
          accuracyMetres: 20,
        );
        wireBackendBuild(fakes, network.client);
        await pumpApp(tester, fakes);

        // Act: locate, then open the card.
        await tapAndSettle(tester, find.byTooltip(_en.discoveryUseLocation));
        await tester.ensureVisible(_card);
        await tester.pumpAndSettle();
        await tapAndSettle(tester, _card);

        // Assert: the backend was asked only to classify the menu.
        expect(network.pathsTo(flowBackendHost), <String>['/v1/classify']);
        expect(network.strayHosts, isEmpty);

        // Assert: both dishes are placed, and none shows a carb estimate.
        // The yellow card's reason line (#548) can push the second card
        // below the fold, where a finder skips it unless told not to.
        expect(find.text(_burger.name), findsOneWidget);
        expect(find.text(_salmon.name, skipOffstage: false), findsOneWidget);
        expect(find.byType(StatusBadge, skipOffstage: false), findsNWidgets(2));
        expect(find.byType(NetCarbsChip, skipOffstage: false), findsNothing);

        // Act: expand the yellow dish, then open its waiter card.
        await tapAndSettle(tester, find.text(_en.dishCardAskWaiter));
        expect(find.text(_question.waiterQuestion), findsOneWidget);
        await tester.ensureVisible(find.text(_en.dishCardFullScreen));
        await tester.pumpAndSettle();
        await tapAndSettle(tester, find.text(_en.dishCardFullScreen));

        // Assert: the card holds the script and the kitchen question, and
        // no "safe to order" line, since Keton gave no estimate.
        final sheet = find.byType(WaiterCardSheet);
        expect(sheet, findsOneWidget);
        expect(_script, isNotEmpty);
        expect(
          find.descendant(of: sheet, matching: find.text(_script)),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: sheet,
            matching: find.text(_question.waiterQuestion),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: sheet,
            matching: find.text(_en.hiddenCarbsSectionLabel),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(of: sheet, matching: find.byIcon(Icons.check_circle)),
          findsNothing,
        );
        expect(
          find.descendant(
            of: sheet,
            matching: find.textContaining('net carbs'),
          ),
          findsNothing,
        );

        // Act: close the card, leaving the app on the menu.
        await tapAndSettle(tester, find.text(_en.waiterCardDone));

        // Assert
        expect(find.byType(WaiterCardSheet), findsNothing);
        expect(find.text(_burger.name), findsOneWidget);
      },
    );
  });

  group('Keton reason line (issue #548)', () {
    testWidgets(
      'a red dish Keton classified shows the reason naming its word, and '
      'the green dish shows none',
      (tester) async {
        // Setup: the same phone build, with a menu of a red pasta whose
        // reason names "penne" and a green salmon.
        final network = FlowBackendNetwork(
          menu: _pastaMenu,
          venues: const <Venue>[_pastaVenue],
          analysedDishes: _pastaDishes(),
        );
        final fakes = FakeAppDependencies();
        await fakes.settingsStore.write(
          const AppSettings(disclosureSeen: true),
        );
        fakes.locationService.result = const LocationFound(
          latitude: 32.0809,
          longitude: 34.7806,
          accuracyMetres: 20,
        );
        wireBackendBuild(fakes, network.client);
        await pumpApp(tester, fakes);

        // Act: locate, then open the venue.
        final card = find.widgetWithText(VenueCard, _pastaVenue.name);
        await tapAndSettle(tester, find.byTooltip(_en.discoveryUseLocation));
        await tester.ensureVisible(card);
        await tester.pumpAndSettle();
        await tapAndSettle(tester, card);

        // Assert: the red card carries its reason, and only it does; the
        // green card (built, perhaps below the fold) carries none.
        expect(_penneReason, 'Based on penne');
        expect(find.text(_penne.name), findsOneWidget);
        expect(find.text(_penneReason), findsOneWidget);
        expect(find.text(_salmon.name, skipOffstage: false), findsOneWidget);
        expect(find.text(ketonWhyEn['G1']!, skipOffstage: false), findsNothing);
        expect(
          find.byKey(const ValueKey('dishCardReason'), skipOffstage: false),
          findsOneWidget,
        );
      },
    );
  });

  group("Keton reason line in the app's language (issue #601)", () {
    testWidgets(
      'a Hebrew menu read in the English app shows its reason in English, '
      'and in Hebrew once the app is, with no new analysis; the waiter '
      'line stays Hebrew',
      (tester) async {
        // Setup: the same phone build, the app in English, with a Hebrew
        // menu whose one dish Keton places yellow.
        final network = FlowBackendNetwork(
          menu: _steakMenu,
          venues: const <Venue>[_steakVenue],
          analysedDishes: _steakDishes(),
        );
        final fakes = FakeAppDependencies();
        await fakes.settingsStore.write(
          const AppSettings(disclosureSeen: true, languageTag: 'en'),
        );
        fakes.locationService.result = const LocationFound(
          latitude: 32.0809,
          longitude: 34.7806,
          accuracyMetres: 20,
        );
        wireBackendBuild(fakes, network.client);
        await pumpApp(tester, fakes);

        // Act: locate, then open the venue.
        final card = find.widgetWithText(VenueCard, _steakVenue.name);
        await tapAndSettle(tester, find.byTooltip(_en.discoveryUseLocation));
        await tester.ensureVisible(card);
        await tester.pumpAndSettle();
        await tapAndSettle(tester, card);

        // Assert: the reason is in English, the app's language.
        final reason = find.byKey(const ValueKey('dishCardReason'));
        expect(_steakReasons['en'], 'Comes with פירה');
        expect(find.text(_steakReasons['en']!), findsOneWidget);
        expect(find.text(_steakReasons['he']!), findsNothing);
        expect(tester.widget<Text>(reason).textDirection, TextDirection.ltr);

        // Act: the waiter line, opened from the card, is the menu's.
        await tapAndSettle(tester, find.text(_en.dishCardAskWaiter));

        // Assert
        expect(
          find.descendant(
            of: find.byType(DishCard),
            matching: find.text(ketonWaiterLinesHe['fixed_carb_side']!),
          ),
          findsOneWidget,
        );

        // Act: the app switches to Hebrew while the menu is open, as
        // Settings does once it has saved the choice.
        Provider.of<LocaleController>(
          tester.element(find.byType(DishCard)),
          listen: false,
        ).applyTag('he');
        await tester.pumpAndSettle();

        // Assert: the reason follows, the waiter line does not change,
        // and the server was asked once, before the switch.
        expect(find.text(_steakReasons['he']!), findsOneWidget);
        expect(find.text(_steakReasons['en']!), findsNothing);
        expect(tester.widget<Text>(reason).textDirection, TextDirection.rtl);
        expect(
          find.text(ketonWaiterLinesHe['fixed_carb_side']!),
          findsOneWidget,
        );
        expect(network.pathsTo(flowBackendHost), <String>['/v1/classify']);
        expect(network.strayHosts, isEmpty);
      },
    );
  });
}
