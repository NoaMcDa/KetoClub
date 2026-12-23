// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/models/restaurant.dart';
import 'package:ketoclub/theme/verdict_colors.dart';
import 'package:ketoclub/utils/map_filters.dart';
import 'package:ketoclub/widgets/control_semantics.dart';
import 'package:ketoclub/widgets/diet_preferences_scope.dart';
import 'package:ketoclub/widgets/focus_ring.dart';

/// The side of a pin, in logical pixels.
const double mapPinSize = 44;

/// The side of the selected pin, whose ring makes it larger.
const double mapPinSelectedSize = 54;

/// The name a restaurant is shown by: its own, or "Unnamed restaurant".
String restaurantName(Restaurant restaurant, AppLocalizations l10n) =>
    restaurant.name ?? l10n.mapUnnamedRestaurant;

/// The fill and text colours of a pin in [band] (issue #653): the verdict
/// palette's saturated colours with their own foregrounds, and the theme's
/// raised surface for a restaurant with no score.
({Color fill, Color ink}) pinColours(ScoreBand band, BuildContext context) {
  final verdicts = VerdictColors.of(context);
  final scheme = Theme.of(context).colorScheme;
  return switch (band) {
    ScoreBand.high => (fill: verdicts.green.rail, ink: verdicts.green.on),
    ScoreBand.middle => (fill: verdicts.amber.rail, ink: verdicts.amber.on),
    ScoreBand.low => (fill: verdicts.red.rail, ink: verdicts.red.on),
    ScoreBand.none => (
      fill: scheme.surfaceContainerHighest,
      ink: scheme.onSurface,
    ),
  };
}

/// One restaurant's pin on the map (issue #653): a round badge showing its
/// keto score to one decimal, filled by the score's band, or a dash with
/// no score. The band is never told by colour alone: the number is on the
/// pin and in its label.
///
/// Under preferences other than keto alone (D64) the number is the share of
/// its dishes that suit them, and a dash when they were not judged: never
/// the keto score.
///
/// The selected pin is larger and ringed in the theme's ink.
class MapPin extends StatelessWidget {
  /// Creates the pin of [restaurant]; [onTap] selects it.
  const new({
    required this.restaurant,
    required this.selected,
    required this.onTap,
    super.key,
  });

  /// The restaurant the pin stands for.
  final Restaurant restaurant;

  /// Whether this is the selected pin.
  final bool selected;

  /// Selects the pin.
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final name = restaurantName(restaurant, l10n);
    final preferences = watchDietPreferences(context);
    final String? shown;
    final String label;
    final ScoreBand band;
    if (preferences != null) {
      final percent = restaurant.fit?.countsFor(preferences).percent;
      band = ScoreBand.ofFit(percent);
      shown = percent == null ? null : l10n.dietFitPercent(percent);
      label = percent == null
          ? l10n.mapPinNoFitSemantic(name)
          : l10n.mapPinFitSemantic(name, percent);
    } else {
      final score = restaurant.score;
      band = ScoreBand.of(score);
      shown = score?.toStringAsFixed(1);
      label = shown == null
          ? l10n.mapPinNoScoreSemantic(name)
          : l10n.mapPinSemantic(name, shown);
    }
    final colours = pinColours(band, context);
    final size = selected ? mapPinSelectedSize : mapPinSize;
    return Center(
      child: ControlSemantics(
        label: label,
        hint: selected ? l10n.mapPinSelectedHint : null,
        selected: selected,
        onTap: onTap,
        child: FocusRing(
          borderRadius: BorderRadius.circular(size),
          child: Material(
            type: MaterialType.circle,
            color: colours.fill,
            elevation: selected ? 6 : 2,
            shadowColor: theme.shadowColor,
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: onTap,
              child: Container(
                width: size,
                height: size,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: selected
                        ? theme.colorScheme.onSurface
                        : theme.colorScheme.surface,
                    width: selected ? 3 : 2,
                  ),
                ),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    shown ?? '–',
                    textDirection: TextDirection.ltr,
                    // A pin is a fixed circle: its number does not grow
                    // with the text scale, which the card and the list
                    // repeat at full size.
                    textScaler: TextScaler.noScaling,
                    style: theme.textTheme.labelLarge?.copyWith(
                      color: colours.ink,
                      fontWeight: FontWeight.w700,
                      fontSize: selected ? 16 : 14,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
