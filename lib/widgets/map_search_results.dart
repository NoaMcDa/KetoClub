// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/models/restaurant.dart';
import 'package:ketoclub/state/restaurant_map_controller.dart';
import 'package:ketoclub/utils/known_places.dart';
import 'package:ketoclub/widgets/restaurant_card.dart';

/// The key of the panel under the map's search field (D101), present only
/// while there is something in it.
const Key mapSearchResultsKey = ValueKey<String>('map-search-results');

/// What the search of the whole map found for the name typed (D101), under
/// the search field: the restaurants the map does not show where it is
/// now, one row each. While it searches, when nothing has that name and
/// when it could not search, one sentence says so.
///
/// Draws nothing when there is no such search, or when everything found is
/// in view already. A screen reader hears the sentence and the number of
/// rows as they change. Each row is a button: Tab reaches it from the
/// field.
class MapSearchResults extends StatelessWidget {
  /// Creates the panel over [controller]; [onChosen] gets the restaurant
  /// of a tapped row.
  const new({
    required this.controller,
    required this.onChosen,
    this.maxHeight,
    super.key,
  });

  /// The map's state, which holds the search.
  final RestaurantMapController controller;

  /// Called with the restaurant to go to.
  final ValueChanged<Restaurant> onChosen;

  /// The height past which the panel scrolls: over the map. Null for none,
  /// where the page around it scrolls.
  final double? maxHeight;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final elsewhere = controller.elsewhere;
    final reason = controller.nameSearchFailure;
    final why = reason == null ? null : restaurantReadFailureCopy(reason, l10n);
    final failed = controller.nameSearchPhase == MapNameSearchPhase.failed;
    final sentence = elsewhere.isNotEmpty
        ? l10n.mapSearchElsewhere(elsewhere.length)
        : switch (controller.nameSearchPhase) {
            MapNameSearchPhase.idle => null,
            MapNameSearchPhase.searching => l10n.mapSearchSearching,
            MapNameSearchPhase.failed => l10n.mapSearchFailed(why ?? ''),
            MapNameSearchPhase.found =>
              controller.visible.isEmpty ? l10n.mapSearchNone : null,
          };
    if (sentence == null) return const SizedBox.shrink();
    final notes = <String>[
      if (elsewhere.isNotEmpty && controller.moreElsewhere) l10n.mapSearchMore,
      if (elsewhere.isNotEmpty && controller.nameSearchIsSaved)
        [?why, l10n.mapMayBeOutdated].join(' '),
    ];
    final column = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Semantics(
            liveRegion: true,
            header: elsewhere.isNotEmpty,
            child: Text(sentence, style: theme.textTheme.labelLarge),
          ),
        ),
        if (failed)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: Padding(
              padding: const EdgeInsetsDirectional.only(start: 8, bottom: 4),
              child: TextButton(
                onPressed: controller.searchNow,
                child: Text(l10n.actionRetry),
              ),
            ),
          ),
        for (final restaurant in elsewhere)
          _Row(
            restaurant: restaurant,
            distanceKm: controller.distanceKmTo(restaurant),
            onTap: () => onChosen(restaurant),
          ),
        for (final note in notes)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
            child: Text(
              note,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
      ],
    );
    final height = maxHeight;
    return Padding(
      key: mapSearchResultsKey,
      padding: const EdgeInsets.only(top: 8),
      child: Card(
        margin: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        child: height == null
            ? column
            : ConstrainedBox(
                constraints: BoxConstraints(maxHeight: height),
                child: SingleChildScrollView(child: column),
              ),
      ),
    );
  }
}

/// One restaurant found: its name, and where it is, since two may share a
/// name and a pin holds no address.
class _Row extends StatelessWidget {
  const new({
    required this.restaurant,
    required this.distanceKm,
    required this.onTap,
  });

  final Restaurant restaurant;
  final double? distanceKm;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final near = nearestKnownPlace(restaurant.latitude, restaurant.longitude);
    final km = distanceKm;
    final where = <String>[
      if (near != null) l10n.mapSearchNear(near.nameFor(l10n.localeName)),
      if (km != null) restaurantDistanceLabel(km, l10n),
    ].join(' · ');
    return ListTile(
      key: ValueKey<String>('mapFound:${restaurant.ref.cacheKey}'),
      leading: const Icon(Icons.place_outlined),
      title: Text(restaurant.name ?? l10n.mapUnnamedRestaurant),
      subtitle: where.isEmpty ? null : Text(where),
      onTap: onTap,
    );
  }
}
