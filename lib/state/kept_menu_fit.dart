import 'package:ketoclub/models/diet_profile.dart';
import 'package:ketoclub/models/menu_fit.dart';
import 'package:ketoclub/models/place.dart';
import 'package:ketoclub/models/restaurant.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/services/facts/menu_facts_service.dart';
import 'package:ketoclub/services/menu/menu_repository.dart';
import 'package:ketoclub/utils/diet_menu.dart';
import 'package:ketoclub/utils/keto_score.dart';

/// How the dishes of the menu [ref] suit each preference, as this device
/// judged them itself (D64, issue #779): the menu it keeps in [repository]
/// and the facts it keeps in [facts]. Null when either is missing.
///
/// Reads the device alone and sends nothing. The menu of a restaurant on
/// the map is stored by its place under one of two sources, and a pin may
/// name the other one (`BackendRestaurantMapService.read`), so both are
/// looked under. Never throws.
Future<MenuFit?> keptMenuFit(
  MenuRepository repository,
  MenuFactsService facts,
  VenueRef ref,
) async {
  final menu =
      (await repository.cached(ref) ??
              (isPlaceRef(ref)
                  ? await repository.cached(_underOtherSource(ref))
                  : null))
          ?.menu;
  if (menu == null) return null;
  // Without consent only what the device already keeps is answered.
  final result = await facts.factsOf(menu, consentGiven: false);
  return result is MenuFactsRead ? menuFitOf(menu, result.facts) : null;
}

/// [restaurant] with its keto score and counts from the facts of its
/// dishes (D82): this device's [own] tally, else the server's. One with no
/// tally keeps the score the server's classifier gave it, if any.
Restaurant withKetoFromFacts(Restaurant restaurant, MenuFit? own) {
  final counts = (own ?? restaurant.fit)?.countsFor(const <DietProfile>{
    DietProfile.keto,
  });
  final score = counts == null ? null : ketoScoreOf(counts);
  if (counts == null || score == null) return restaurant;
  return restaurant.withScore(
    score,
    RestaurantCounts(
      green: counts.suitable,
      yellow: counts.withChange,
      hiddenCarbYellow: 0,
      red: counts.notSuitable,
    ),
  );
}

/// [ref], a menu keyed by its place, under the other source the store
/// keeps.
VenueRef _underOtherSource(VenueRef ref) => VenueRef(
  source: ref.source == MenuSource.scan ? MenuSource.website : MenuSource.scan,
  platformId: ref.platformId,
);
