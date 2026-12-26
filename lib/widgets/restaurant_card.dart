// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/models/diet_profile.dart';
import 'package:ketoclub/models/menu_fit.dart';
import 'package:ketoclub/models/restaurant.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/services/restaurant/restaurant_map_service.dart';
import 'package:ketoclub/state/restaurant_map_controller.dart';
import 'package:ketoclub/theme/app_typography.dart';
import 'package:ketoclub/theme/verdict_colors.dart';
import 'package:ketoclub/utils/geo.dart';
import 'package:ketoclub/utils/map_filters.dart';
import 'package:ketoclub/utils/venue_route.dart';
import 'package:ketoclub/widgets/diet_preferences_scope.dart';
import 'package:ketoclub/widgets/diet_profile_copy.dart';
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
  return [
    ?place,
    if (distanceKm != null) restaurantDistanceLabel(distanceKm, l10n),
    restaurantSourceName(restaurant.ref.source, l10n),
  ].join(' · ');
}

/// [km] as a restaurant's row says it: "350 m", or "1.2 km".
String restaurantDistanceLabel(double km, AppLocalizations l10n) {
  final label = formatDistance(km, locale: l10n.localeName);
  return switch (label.unit) {
    DistanceUnit.metres => l10n.venueCardDistanceMetres(label.value),
    DistanceUnit.kilometres => l10n.venueCardDistanceKm(label.value),
  };
}

/// A restaurant from the map as a card (issue #653): its name, the details
/// line, its keto score boxed in its band's colour, the three food-only
/// verdict counts, and the actions that open its menu and its page.
///
/// Under preferences other than keto alone (D64) the box and the counts say
/// how many of its dishes suit them, and which they are.
///
/// The selected pin's card over the map, with [onClose]; and each row of
/// the List view, without it. In large text or on a very narrow screen the
/// name and each button take a line of their own, and a card taller than
/// its place scrolls under its close button (issue #933).
///
/// Nothing in it is written by diners: the rating, the confirmations and
/// the like of the mockup wait for a community backend.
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
    final preferences = watchDietPreferences(context);
    final fit = preferences == null
        ? null
        : restaurant.fit?.countsFor(preferences);
    final heading = Column(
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
          restaurantDetailsLine(restaurant, l10n, distanceKm: distanceKm),
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        if (fit != null) ...[
          const SizedBox(height: 4),
          Text(
            l10n.mapFitCounts(fit.suitable, fit.withChange),
            style: theme.textTheme.bodySmall?.copyWith(
              color: VerdictColors.of(context).green.ink,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ],
    );
    final score = preferences == null
        ? RestaurantScoreBox(score: restaurant.score)
        : RestaurantFitBox(percent: fit?.percent);
    final closeButton = close == null
        ? null
        : IconButton(
            tooltip: l10n.mapCloseCard,
            onPressed: close,
            icon: const Icon(Icons.close),
          );
    final counts = preferences == null
        ? RestaurantCountTiles(counts: restaurant.counts)
        : RestaurantFitDetails(fit: fit, preferences: preferences);
    final openMenu = FilledButton(
      onPressed: opening ? null : onOpenMenu,
      child: Text(l10n.mapOpenMenu),
    );
    final aboutPlace = OutlinedButton(
      onPressed: onOpenPage,
      child: Text(l10n.mapAboutPlace),
    );
    return Card(
      margin: EdgeInsets.zero,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final narrow = _widthInText(context, constraints) < _rowsMinWidth;
          // The score and the close button; with the name between them when
          // there is room for it.
          final top = Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (narrow)
                Expanded(
                  child: Align(
                    alignment: AlignmentDirectional.topStart,
                    child: score,
                  ),
                )
              else ...[
                Expanded(child: heading),
                const SizedBox(width: 12),
                score,
              ],
              ?closeButton,
            ],
          );
          final rest = <Widget>[
            if (narrow) ...[heading, const SizedBox(height: 12)],
            counts,
            const SizedBox(height: 12),
            if (narrow) ...[
              openMenu,
              const SizedBox(height: 8),
              aboutPlace,
            ] else
              Row(
                children: [
                  Expanded(child: openMenu),
                  const SizedBox(width: 8),
                  aboutPlace,
                ],
              ),
          ];
          // In large text the card may be taller than its place, so the
          // close button stays put above what scrolls.
          final pinned =
              narrow &&
              constraints.hasBoundedHeight &&
              constraints.maxHeight >= _pinnedMinHeight;
          if (pinned) {
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
                  child: top,
                ),
                Flexible(
                  child: SingleChildScrollView(
                    primary: false,
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: rest,
                    ),
                  ),
                ),
              ],
            );
          }
          final whole = Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                top,
                SizedBox(height: narrow ? 8 : 12),
                ...rest,
              ],
            ),
          );
          return constraints.hasBoundedHeight
              ? SingleChildScrollView(primary: false, child: whole)
              : whole;
        },
      ),
    );
  }

  /// The width, at normal text size, under which the name and the buttons
  /// take a line each (issue #933).
  static const double _rowsMinWidth = 330;

  /// The height under which even the score and the close button scroll.
  static const double _pinnedMinHeight = 200;
}

/// The width [constraints] leave, measured in the reader's text size: twice
/// the text on one screen has as little room as half the screen.
double _widthInText(BuildContext context, BoxConstraints constraints) =>
    constraints.maxWidth * 14 / MediaQuery.textScalerOf(context).scale(14);

/// The share of a restaurant's dishes that suit the chosen preferences
/// (D64), in a box of its band's colour over "FIT YOU"; a quiet box saying
/// it was not checked without one.
class RestaurantFitBox extends StatelessWidget {
  /// Creates the box for [percent], or null for none.
  const new({required this.percent, this.large = false, super.key});

  /// The share, or null.
  final int? percent;

  /// Whether to draw it at the restaurant page's size.
  final bool large;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final value = percent;
    return _NumberBox(
      number: value == null ? null : l10n.dietFitPercent(value),
      label: value == null ? l10n.mapFitUnknown : l10n.dietFitLabel,
      semanticLabel: value == null
          ? l10n.mapFitUnknownBody
          : l10n.dietFitSemanticLabel(value),
      band: ScoreBand.ofFit(value),
      large: large,
    );
  }
}

/// How many of a restaurant's dishes suit the chosen preferences, need a
/// change, and do not suit (D64), over the preferences they were counted
/// for; or, with no counts, that the menu was not checked for them.
class RestaurantFitDetails extends StatelessWidget {
  /// Creates the details of [fit], counted for [preferences].
  const new({required this.fit, required this.preferences, super.key});

  /// The counts, or null for none.
  final FitCounts? fit;

  /// The chosen preferences.
  final Set<DietProfile> preferences;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final verdicts = VerdictColors.of(context);
    final names = preferences
        .map((profile) => dietProfileName(l10n, profile))
        .join(' + ');
    final counts = fit;
    if (counts == null) {
      return Text(l10n.mapFitUnknownBody, style: theme.textTheme.bodyMedium);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _CountTiles([
          (counts.suitable, l10n.dietVerdictSuitable, verdicts.green),
          (counts.withChange, l10n.dietVerdictWithChange, verdicts.amber),
          (counts.notSuitable, l10n.dietVerdictNotSuitable, verdicts.red),
        ]),
        const SizedBox(height: 10),
        Text(l10n.mapFitCountedFor(names), style: theme.textTheme.bodySmall),
      ],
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
    final shown = score?.toStringAsFixed(1);
    return _NumberBox(
      number: shown,
      label: shown == null ? l10n.mapNoScore : l10n.menuKetoScoreLabel,
      semanticLabel: shown == null
          ? l10n.mapNoScore
          : l10n.menuKetoScoreSemanticLabel(shown),
      band: ScoreBand.of(score),
      large: large,
    );
  }
}

/// A restaurant's one number in a box of its [band]'s colour, over a small
/// [label]; a dash with no number.
class _NumberBox extends StatelessWidget {
  const new({
    required this.number,
    required this.label,
    required this.semanticLabel,
    required this.band,
    required this.large,
  });

  final String? number;
  final String label;
  final String semanticLabel;
  final ScoreBand band;
  final bool large;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colours = pinColours(band, context);
    final shown = number;
    return Semantics(
      label: semanticLabel,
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
              shown == null ? label : label.toUpperCase(),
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
    return _CountTiles([
      (value.green, l10n.verdictOrderAsIs, verdicts.green),
      (value.yellow, l10n.verdictModifiable, verdicts.amber),
      (value.red, l10n.verdictNonKeto, verdicts.red),
    ]);
  }
}

/// Tinted tiles side by side, each a count over its label; or one under
/// another, each on one line, where the labels would not fit (issue #933).
class _CountTiles extends StatelessWidget {
  const new(this.tiles);

  final List<(int, String, VerdictTone)> tiles;

  /// The width, at normal text size, under which the tiles are stacked.
  static const double _rowMinWidth = 250;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      if (_widthInText(context, constraints) < _rowMinWidth) {
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (index, (count, label, tone)) in tiles.indexed) ...[
              if (index > 0) const SizedBox(height: 8),
              _CountTile(count: count, label: label, tone: tone, flat: true),
            ],
          ],
        );
      }
      return IntrinsicHeight(
        child: Row(
          // One height, also when one label takes two lines.
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (index, (count, label, tone)) in tiles.indexed) ...[
              if (index > 0) const SizedBox(width: 8),
              Expanded(
                child: _CountTile(count: count, label: label, tone: tone),
              ),
            ],
          ],
        ),
      );
    },
  );
}

class _CountTile extends StatelessWidget {
  const new({
    required this.count,
    required this.label,
    required this.tone,
    this.flat = false,
  });

  final int count;
  final String label;
  final VerdictTone tone;

  /// Whether the count stands beside the label, not over it.
  final bool flat;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final number = Text(
      '$count',
      style: theme.textTheme.titleLarge?.copyWith(
        color: tone.ink,
        fontWeight: FontWeight.w700,
      ),
    );
    final words = Text(
      label,
      style: theme.textTheme.labelMedium?.copyWith(
        color: tone.ink,
        fontWeight: FontWeight.w600,
      ),
    );
    return Semantics(
      label: '$label: $count',
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: tone.tint,
          borderRadius: BorderRadius.circular(10),
        ),
        child: flat
            ? Row(
                children: [
                  number,
                  const SizedBox(width: 8),
                  Expanded(child: words),
                ],
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [number, words],
              ),
      ),
    );
  }
}

/// What the map says when its restaurants could not be read: one sentence
/// per reason, no two alike (architecture.md §10). For one restaurant, see
/// [restaurantReadFailureCopy].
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

/// Why one restaurant, or its menu, could not be read: one sentence per
/// reason, no two alike, that says nothing about the map, whose other
/// restaurants may be right there (issue #788).
String restaurantReadFailureCopy(
  RestaurantMapFailureReason reason,
  AppLocalizations l10n,
) => switch (reason) {
  RestaurantMapFailureReason.notConfigured => l10n.mapFailureNotConfigured,
  RestaurantMapFailureReason.timeout => l10n.mapReadFailureTimeout,
  RestaurantMapFailureReason.backendUnreachable =>
    l10n.mapReadFailureUnreachable,
  RestaurantMapFailureReason.rateLimited => l10n.mapReadFailureRateLimited,
  RestaurantMapFailureReason.notFound => l10n.mapFailureNotFound,
  RestaurantMapFailureReason.badResponse => l10n.mapFailureBadResponse,
};

/// Whether asking again could end differently.
bool _canRetry(RestaurantMapFailureReason reason) => switch (reason) {
  RestaurantMapFailureReason.timeout ||
  RestaurantMapFailureReason.backendUnreachable ||
  RestaurantMapFailureReason.rateLimited ||
  RestaurantMapFailureReason.badResponse => true,
  RestaurantMapFailureReason.notConfigured ||
  RestaurantMapFailureReason.notFound => false,
};

/// Opens [restaurant]'s menu once [prepare] has put it in the device's
/// cache: the menu route, named by the restaurant's name and city; or a
/// snack bar saying why it could not be opened, with a Retry that runs
/// [onRetry] when asking again could help.
Future<void> openRestaurantMenu(
  BuildContext context,
  Restaurant restaurant,
  Future<MenuPreparation> Function() prepare, {
  required VoidCallback onRetry,
}) async {
  final l10n = AppLocalizations.of(context)!;
  final messenger = ScaffoldMessenger.maybeOf(context);
  final navigator = Navigator.of(context);
  final result = await prepare();
  switch (result) {
    case MenuReady():
      await navigator.pushNamed<Object?>(
        venueRoutePath(restaurant.ref),
        arguments: VenueOpenHint(
          name: restaurant.name,
          city: restaurant.city,
          opener: VenueOpener.map,
        ),
      );
    case MenuUnavailable(:final reason):
      messenger?.showSnackBar(
        SnackBar(
          content: Text(
            l10n.mapOpenMenuFailed(restaurantReadFailureCopy(reason, l10n)),
          ),
          // Long enough to read and reach; one with an action would
          // otherwise stay for good in this SDK.
          duration: const Duration(seconds: 8),
          persist: false,
          action: _canRetry(reason)
              ? SnackBarAction(label: l10n.actionRetry, onPressed: onRetry)
              : null,
        ),
      );
  }
}
