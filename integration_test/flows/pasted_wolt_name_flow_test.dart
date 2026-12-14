// Flow test (FLOW_TEST_CONVENTIONS.md; issue #695): a Wolt menu opened
// from a pasted link has no name — the assortment payload carries none and
// a link carries no venue card's hint — so it reads as its slug in words,
// in the menu header and in Explore's Continue row, never as the raw slug.

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/l10n/generated/app_localizations_en.dart';
import 'package:ketoclub/models/analysis.dart';
import 'package:ketoclub/models/failures.dart';
import 'package:ketoclub/models/menu.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/services/menu/platform_menu_adapter.dart';
import 'package:ketoclub/widgets/content_direction.dart';

import 'flow_support.dart';

/// The Wolt venue page the user pastes.
const String _woltUrl =
    'https://wolt.com/en/isr/herzliya/restaurant/bon-bon-hertzliya';

/// The [VenueRef] [_woltUrl] resolves to.
const VenueRef _ref = VenueRef(
  source: MenuSource.wolt,
  platformId: 'bon-bon-hertzliya',
);

/// What the venue reads as with no name known.
const String _name = 'Bon Bon Hertzliya';

/// The English strings this test reads expected copy from.
final AppLocalizations _en = AppLocalizationsEn();

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  group('Pasted Wolt link name flow (#695)', () {
    testWidgets(
      'the menu and the Continue row name the venue by its slug in words',
      (tester) async {
        // Setup: the menu names no venue, as no Wolt payload does.
        const dish = Dish(
          id: 'steak',
          name: 'Herb Butter Steak',
          description: '',
          price: 42,
          options: <DishOption>[],
        );
        final fakes = FakeAppDependencies();
        fakes.repository.stub(
          _ref,
          MenuFetched(
            menu: Menu(
              venueRef: _ref,
              currency: 'ILS',
              fetchedAt: DateTime.utc(2026),
              categories: const [
                MenuCategory(id: 'c1', name: 'Mains', dishes: [dish]),
              ],
            ),
          ),
        );
        fakes.classifier.respondWith(
          MenuAnalysed(
            dishes: const [
              AnalysedDish(
                dishId: 'steak',
                name: 'Herb Butter Steak',
                verdict: DishVerdict.orderAsIs,
                why: 'Protein and butter, no starch.',
              ),
            ],
            unclassified: const <String>[],
            engine: const RulesEngine(
              reason: MenuAnalysisFailureReason.notConfigured,
            ),
            analysedAt: DateTime.utc(2026),
          ),
        );
        await pumpAppOnExplore(tester, fakes);

        // Act: paste the link and open it.
        await enterText(tester, _woltUrl);
        await tapAndSettle(tester, find.byTooltip(_en.venueSearchOpenLink));

        // Assert: the header names the venue in words.
        expect(find.text(_name), findsOneWidget);
        expect(find.text(_ref.platformId), findsNothing);

        // Act: back, and open Explore afresh from the map so its
        // "Continue with…" row is read again.
        await tester.pageBack();
        await tester.pumpAndSettle();
        await tapAndSettle(tester, navDestination(_en.navSettings));
        await backToExplore(tester);

        // Assert: the Continue row reads the same name.
        expect(
          find.text(
            _en.venueSearchContinueWith(
              isolateContent(_name, TextDirection.ltr),
            ),
          ),
          findsOneWidget,
        );
        expect(
          find.text(
            _en.venueSearchContinueWith(
              isolateContent(_ref.platformId, TextDirection.ltr),
            ),
          ),
          findsNothing,
        );
      },
    );
  });
}
