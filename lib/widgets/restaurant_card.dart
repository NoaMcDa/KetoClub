// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/models/restaurant.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/services/restaurant/restaurant_map_service.dart';
import 'package:ketoclub/state/restaurant_map_controller.dart';
import 'package:ketoclub/theme/app_typography.dart';
import 'package:ketoclub/theme/verdict_colors.dart';
import 'package:ketoclub/utils/geo.dart';
import 'package:ketoclub/utils/map_filters.dart';
import 'package:ketoclub/utils/venue_route.dart';
import 'package:ketoclub/widgets/map_pin.dart';

/// Where a restaurant's menu came from, in words (issue #654).
String restaurantSourceName(MenuSource source, AppLocalizations l10n) =>
    switch (source) {
      MenuSource.website => l10n.mapSourceWebsite,
      // The store keeps scans, pastes and website menus only (D39); any
      // other source would be read as typed in.
      MenuSource.scan ||
      MenuSource.wolt ||
      MenuSource.tenbis ||
      MenuSource.tabit ||
      MenuSource.ontopo => l10n.mapSourceScan,
    };

/// The line under a restaurant's name: its city or address, how far it is,
/// and where its menu came from, joined by middle dots.
String restaurantDetailsLine(
  Restaurant restaurant,
  AppLocalizations l10n, {
  double? distanceKm,
}) {
  final place = restaurant.address ?? restaurant.city;
  String? distance;
  if (distanceKm != null) {
    final label = formatDistance(distanceKm, locale: l10n.localeName);
    distance = switch (label.unit) {
      DistanceUnit.metres => l10n.venueCardDistanceMetres(label.value),
      DistanceUnit.kilometres => l10n.venueCardDistanceKm(label.value),
    };
  }
  return [
    ?place,
    ?distance,
    restaurantSourceName(restaurant.ref.source, l10n),
  ].join(' · ');
}

/// A restaurant from the map as a card (issue #653): its name, the details
/// line, its keto score boxed in its band's colour, the three food-only
/// verdict counts, and the actions that open its menu and its page.
///
/// The selected pin's card over the map, with [onClose]; and each row of
/// the List view, without it. Nothing in it is written by diners: the
/// rating, the confirmations and the like of the mockup wait for a
/// community backend.
class RestaurantCard extends StatelessWidget {
  /// Creates the card of [restaurant].
  const new({
    required this.restaurant,
    required this.onOpenMenu,
    required this.onOpenPage,
    this.distanceKm,
    this.onClose,
    this.opening = false,
    super.key,
  });

  /// The restaurant shown.
  final Restaurant restaurant;

  /// How far it is from the chosen point, or null.
  final double? distanceKm;

  /// Opens its menu.
  final VoidCallback onOpenMenu;

  /// Opens its page.
  final VoidCallback onOpenPage;

  /// Closes the card, or null for a card that does not close (a list row).
  final VoidCallback? onClose;

  /// Whether its menu is being made ready, which disables the button.
  final bool opening;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final close = onClose;
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Semantics(
                        header: true,
                        child: Text(
                          restaurantName(restaurant, l10n),
                          style: AppTypography.displayStyle(
                            size: 24,
                            color: theme.colorScheme.onSurface,
                          ),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        restaurantDetailsLine(
                          restaurant,
                          l10n,
                          distanceKm: distanceKm,
                        ),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                RestaurantScoreBox(score: restaurant.score),
                if (close != null)
                  IconButton(
                    tooltip: l10n.mapCloseCard,
                    onPressed: close,
                    icon: const Icon(Icons.close),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            RestaurantCountTiles(counts: restaurant.counts),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: FilledButton(
                    onPressed: opening ? null : onOpenMenu,
                    child: Text(l10n.mapOpenMenu),
                  ),
                ),
                const SizedBox(width: 8),
                OutlinedButton(
                  onPressed: onOpenPage,
                  child: Text(l10n.mapAboutPlace),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// A restaurant's keto score in a box of its band's colour, over a small
/// "KETO SCORE" label; a quiet "no score yet" box without one. The number
/// is always printed, so the band is never told by colour alone.
class RestaurantScoreBox extends StatelessWidget {
  /// Creates the box for [score], out of 10, or null for none.
  const new({required this.score, this.large = false, super.key});

  /// The score, or null.
  final double? score;

  /// Whether to draw it at the restaurant page's size.
  final bool large;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final value = score;
    final colours = pinColours(ScoreBand.of(value), context);
    final shown = value?.toStringAsFixed(1);
    return Semantics(
      label: shown == null
          ? l10n.mapNoScore
          : l10n.menuKetoScoreSemanticLabel(shown),
      excludeSemantics: true,
      child: Container(
        constraints: BoxConstraints(minWidth: large ? 96 : 64),
        padding: EdgeInsets.symmetric(
          horizontal: large ? 16 : 10,
          vertical: large ? 12 : 8,
        ),
        decoration: BoxDecoration(
          color: colours.fill,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              shown ?? '–',
              textDirection: TextDirection.ltr,
              style: theme.textTheme.headlineSmall?.copyWith(
                color: colours.ink,
                fontWeight: FontWeight.w700,
                fontSize: large ? 30 : 24,
              ),
            ),
            Text(
              shown == null
                  ? l10n.mapNoScore
                  : l10n.menuKetoScoreLabel.toUpperCase(),
              textAlign: TextAlign.center,
              style: theme.textTheme.labelSmall?.copyWith(
                color: colours.ink,
                fontSize: 10,
                letterSpacing: 0.5,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The three food-only verdict counts as tinted tiles (issue #653): to
/// order as-is, with changes, and to skip. Read only: the menu screen's
/// own tiles are its filter. Nothing when [counts] is null.
class RestaurantCountTiles extends StatelessWidget {
  /// Creates the tiles for [counts].
  const new({required this.counts, super.key});

  /// The counts, or null for none.
  final RestaurantCounts? counts;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final verdicts = VerdictColors.of(context);
    final value = counts;
    if (value == null) return const SizedBox.shrink();
    return Row(
      children: [
        Expanded(
          child: _CountTile(
            count: value.green,
            label: l10n.verdictOrderAsIs,
            tone: verdicts.green,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _CountTile(
            count: value.yellow,
            label: l10n.verdictModifiable,
            tone: verdicts.amber,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _CountTile(
            count: value.red,
            label: l10n.verdictNonKeto,
            tone: verdicts.red,
          ),
        ),
      ],
    );
  }
}

class _CountTile extends StatelessWidget {
  const new({required this.count, required this.label, required this.tone});

  final int count;
  final String label;
  final VerdictTone tone;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      label: '$label: $count',
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: tone.tint,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '$count',
              style: theme.textTheme.titleLarge?.copyWith(
                color: tone.ink,
                fontWeight: FontWeight.w700,
              ),
            ),
            Text(
              label,
              style: theme.textTheme.labelMedium?.copyWith(
                color: tone.ink,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// What the map says when its restaurants, or one of them, could not be
/// read: one sentence per reason, no two alike (architecture.md §10).
String restaurantMapFailureCopy(
  RestaurantMapFailureReason reason,
  AppLocalizations l10n,
) => switch (reason) {
  RestaurantMapFailureReason.notConfigured => l10n.mapFailureNotConfigured,
  RestaurantMapFailureReason.timeout => l10n.mapFailureTimeout,
  RestaurantMapFailureReason.backendUnreachable => l10n.mapFailureUnreachable,
  RestaurantMapFailureReason.rateLimited => l10n.mapFailureRateLimited,
  RestaurantMapFailureReason.notFound => l10n.mapFailureNotFound,
  RestaurantMapFailureReason.badResponse => l10n.mapFailureBadResponse,
};

/// Opens [restaurant]'s menu once [prepare] has put it in the device's
/// cache: the menu route, named by the restaurant's name and city; or a
/// snack bar saying why it could not be opened.
Future<void> openRestaurantMenu(
  BuildContext context,
  Restaurant restaurant,
  Future<MenuPreparation> Function() prepare,
) async {
  final l10n = AppLocalizations.of(context)!;
  final messenger = ScaffoldMessenger.maybeOf(context);
  final navigator = Navigator.of(context);
  final result = await prepare();
  switch (result) {
    case MenuReady():
      await navigator.pushNamed<Object?>(
        venueRoutePath(restaurant.ref),
        arguments: VenueOpenHint(name: restaurant.name, city: restaurant.city),
      );
    case MenuUnavailable(:final reason):
      messenger?.showSnackBar(
        SnackBar(
          content: Text(
            l10n.mapOpenMenuFailed(restaurantMapFailureCopy(reason, l10n)),
          ),
        ),
      );
  }
}
