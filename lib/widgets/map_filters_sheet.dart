import 'dart:async';

// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/models/diet_profile.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/state/premium_controller.dart';
import 'package:ketoclub/theme/verdict_colors.dart';
import 'package:ketoclub/utils/map_filters.dart';
import 'package:ketoclub/utils/premium_gates.dart';
import 'package:ketoclub/widgets/app_sheet.dart';
import 'package:ketoclub/widgets/diet_menu_widgets.dart';
import 'package:ketoclub/widgets/diet_preferences_scope.dart';
import 'package:ketoclub/widgets/focus_ring.dart';
import 'package:ketoclub/widgets/premium_gate.dart';
import 'package:ketoclub/widgets/restaurant_card.dart';
import 'package:ketoclub/widgets/word_wrap_label.dart';
import 'package:provider/provider.dart';

/// Counts the restaurants a set of filters would show, for the sheet's
/// apply button; null when that is not known (issue #783).
typedef MapFilterCount = int? Function(MapFilters filters);

/// Opens the map's filter sheet (issue #654) on [initial] and completes
/// with the filters to apply, or null when it was dismissed.
///
/// [countFor] counts what each choice would show, so the apply button's
/// number is right before anything is applied; while it answers null the
/// button claims no number. [distanceAvailable] is
/// whether a point is chosen to measure from; without one the distance
/// choice is disabled and says why.
Future<MapFilters?> showMapFiltersSheet(
  BuildContext context, {
  required MapFilters initial,
  required MapFilterCount countFor,
  required bool distanceAvailable,
  required VoidCallback onEditPreferences,
}) => showKetoClubSheet<MapFilters>(
  context: context,
  builder: (context) => MapFiltersSheet(
    initial: initial,
    countFor: countFor,
    distanceAvailable: distanceAvailable,
    onEditPreferences: onEditPreferences,
  ),
);

/// The map's filter sheet (issue #654, `MapFilters.dc.html`): a lowest
/// keto score, a distance, "has dishes to order as-is", and where the
/// menu came from; Reset and "Show N restaurants".
///
/// Under preferences other than keto alone (D64, `MapFilters` in the
/// approved mockups) it opens on them: "Matches my preferences", and the
/// lowest share of dishes that fit in place of the keto score and of
/// "order as-is", which say nothing about them.
///
/// Four filters are not built yet (issue #654). "Open now" and the kind of
/// restaurant have no data: the map's restaurants carry no opening hours
/// or kind. "Confirmed by diners" and "places I liked" could be built: the
/// counts (D54) and My places (D45) exist, but no pin carries them.
class MapFiltersSheet extends StatefulWidget {
  /// Creates the sheet.
  const new({
    required this.initial,
    required this.countFor,
    required this.distanceAvailable,
    required this.onEditPreferences,
    super.key,
  });

  /// The filters on when the sheet opened.
  final MapFilters initial;

  /// Counts what a set of filters would show.
  final MapFilterCount countFor;

  /// Whether the distance choice can be used.
  final bool distanceAvailable;

  /// Opens the preferences, over the sheet.
  final VoidCallback onEditPreferences;

  @override
  State<MapFiltersSheet> createState() => _MapFiltersSheetState();
}

class _MapFiltersSheetState extends State<MapFiltersSheet> {
  late MapFilters _draft = widget.initial;

  /// Moves the draft to [filters], through Premium's gate when the change
  /// takes up a filter Premium adds (issue #664, `premiumMapFilters`): the
  /// paywall opens, and the change is made only once Premium is active. A
  /// build that sells no Premium never gates, so the sheet is as it was.
  Future<void> _set(MapFilters filters) async {
    final from = _draft;
    bool locks(PremiumAccess access) =>
        PremiumGates.locksMapFilters(access, from: from, to: filters);
    if (premiumLocks(context, locks)) {
      final allowed = await passPremiumGate(
        context,
        PremiumFeature.advancedFilters,
        locks: locks,
      );
      if (!allowed || !mounted) return;
    }
    setState(() => _draft = filters);
  }

  /// A section heading, marked "Premium" when the free plan locks [kind].
  Widget _heading(String text, MapFilterKind kind, AppLocalizations l10n) {
    final access = context.watch<PremiumController?>()?.access;
    final locked =
        access != null && access.limited && PremiumGates.isPremiumFilter(kind);
    return _Heading(text, mark: locked ? l10n.premiumMark : null);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final preferences = watchDietPreferences(context);
    final count = widget.countFor(_draft);
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Expanded(
                  child: Semantics(
                    header: true,
                    child: Text(
                      l10n.mapFiltersTitle,
                      style: theme.textTheme.headlineSmall,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: Text(l10n.mapFiltersClose),
                ),
              ],
            ),
            if (preferences != null) ...[
              const SizedBox(height: 12),
              _PreferencesCard(
                preferences: preferences,
                on: _draft.fitsMeOnly,
                onChanged: (value) =>
                    unawaited(_set(_draft.copyWith(fitsMeOnly: value))),
                onEdit: widget.onEditPreferences,
              ),
              _heading(l10n.mapFiltersFitHeading, MapFilterKind.minFit, l10n),
              _Segments<int?>(
                selected: _draft.minFit,
                options: [
                  (value: null, label: l10n.mapFiltersAny, semantic: null),
                  for (final floor in mapFitFloors)
                    (
                      value: floor,
                      label: l10n.mapFiltersFitAtLeast(floor),
                      semantic: l10n.mapFiltersFitSemantic(floor),
                    ),
                ],
                onChanged: (value) => unawaited(
                  _set(
                    value == null
                        ? _draft.withoutMinFit()
                        : _draft.copyWith(minFit: value),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  l10n.mapFiltersFitCaption,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ] else ...[
              _heading(
                l10n.mapFiltersScoreHeading,
                MapFilterKind.minScore,
                l10n,
              ),
              _Segments<int?>(
                selected: _draft.minScore,
                options: [
                  (value: null, label: l10n.mapFiltersAny, semantic: null),
                  for (final floor in mapScoreFloors)
                    (
                      value: floor,
                      label: l10n.mapFiltersScoreAtLeast(floor),
                      semantic: l10n.mapFiltersScoreSemantic(floor),
                    ),
                ],
                onChanged: (value) => unawaited(
                  _set(
                    value == null
                        ? _draft.withoutMinScore()
                        : _draft.copyWith(minScore: value),
                  ),
                ),
              ),
            ],
            _heading(
              l10n.mapFiltersDistanceHeading,
              MapFilterKind.radius,
              l10n,
            ),
            _Segments<int?>(
              selected: widget.distanceAvailable ? _draft.radiusKm : null,
              options: [
                (value: null, label: l10n.mapFiltersAny, semantic: null),
                for (final km in mapRadiiKm)
                  (
                    value: km,
                    label: l10n.mapFiltersDistanceKm(km),
                    semantic: null,
                  ),
              ],
              onChanged: widget.distanceAvailable
                  ? (value) => unawaited(
                      _set(
                        value == null
                            ? _draft.withoutRadius()
                            : _draft.copyWith(radiusKm: value),
                      ),
                    )
                  : null,
            ),
            if (!widget.distanceAvailable)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  l10n.mapFiltersDistanceNeedsPlace,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            if (preferences == null) ...[
              _heading(
                l10n.mapFiltersShowOnlyHeading,
                MapFilterKind.orderAsIs,
                l10n,
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(l10n.mapFiltersOrderAsIs),
                subtitle: Text(l10n.mapFiltersOrderAsIsCaption),
                value: _draft.orderAsIsOnly,
                onChanged: (value) =>
                    unawaited(_set(_draft.copyWith(orderAsIsOnly: value))),
              ),
            ],
            _heading(l10n.mapFiltersSourceHeading, MapFilterKind.source, l10n),
            _Segments<MenuSource?>(
              selected: _draft.source,
              options: [
                (value: null, label: l10n.mapFiltersSourceAny, semantic: null),
                for (final source in mapSources)
                  (
                    value: source,
                    label: restaurantSourceName(source, l10n),
                    semantic: null,
                  ),
              ],
              onChanged: (value) => unawaited(
                _set(
                  value == null
                      ? _draft.withoutSource()
                      : _draft.copyWith(source: value),
                ),
              ),
            ),
            const SizedBox(height: 20),
            Row(
              children: [
                OutlinedButton(
                  onPressed: () => unawaited(_set(MapFilters.none)),
                  child: Text(l10n.mapFiltersReset),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton(
                    onPressed: () => Navigator.of(context).pop(_draft),
                    child: Text(
                      count == null
                          ? l10n.mapFiltersApplyUncounted
                          : l10n.mapFiltersApply(count),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// The chosen preferences on the filter sheet (D64): the switch that keeps
/// only places with dishes that suit them, their names, and Edit.
class _PreferencesCard extends StatelessWidget {
  const new({
    required this.preferences,
    required this.on,
    required this.onChanged,
    required this.onEdit,
  });

  final Set<DietProfile> preferences;
  final bool on;
  final ValueChanged<bool> onChanged;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Material(
      color: VerdictColors.of(context).green.tint,
      borderRadius: BorderRadius.circular(14),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 6, 14, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(l10n.mapFiltersMatchTitle),
              subtitle: Text(l10n.mapFiltersMatchCaption),
              value: on,
              onChanged: onChanged,
            ),
            DietChosenRow(profiles: preferences, onEdit: onEdit),
          ],
        ),
      ),
    );
  }
}

/// A section heading: small, letter-spaced and muted, as Settings draws
/// its own; with [mark], a "Premium" lock after it (issue #664).
class _Heading extends StatelessWidget {
  const new(this.text, {this.mark});

  final String text;

  /// The localized word "Premium", when the free plan locks this section.
  final String? mark;

  @override
  Widget build(BuildContext context) {
    final label = mark;
    final heading = Semantics(
      header: true,
      child: Text(
        text.toUpperCase(),
        style: Theme.of(context).textTheme.labelSmall
            ?.copyWith(fontSize: 12, letterSpacing: 0.6),
      ),
    );
    return Padding(
      padding: const EdgeInsetsDirectional.only(top: 18, bottom: 8, start: 2),
      child: label == null
          ? heading
          : Row(
              children: [
                Flexible(child: heading),
                const SizedBox(width: 8),
                PremiumMark(label),
              ],
            ),
    );
  }
}

/// One option of a [_Segments] row: its value, its label and, when the
/// label alone says too little aloud ("7+"), what a screen reader says.
typedef _Option<T> = ({T value, String label, String? semantic});

/// A full-width segmented choice; a null [onChanged] disables it.
class _Segments<T> extends StatelessWidget {
  const new({
    required this.selected,
    required this.options,
    required this.onChanged,
  });

  final T selected;
  final List<_Option<T>> options;
  final ValueChanged<T>? onChanged;

  @override
  Widget build(BuildContext context) {
    final change = onChanged;
    return SizedBox(
      width: double.infinity,
      child: SegmentedButton<T>(
        showSelectedIcon: false,
        style: SegmentedButton.styleFrom(
          // As the Settings screen's segments: room for two lines (#794).
          visualDensity: VisualDensity.standard,
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
          textStyle: Theme.of(context).textTheme.labelLarge?.copyWith(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            height: 1.2,
          ),
        ),
        segments: [
          for (final option in options)
            ButtonSegment<T>(
              value: option.value,
              label: Semantics(
                label: option.semantic,
                excludeSemantics: option.semantic != null,
                child: FocusedSegmentLabel(
                  child: WordWrapLabel(
                    option.label,
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
            ),
        ],
        selected: <T>{selected},
        onSelectionChanged: change == null
            ? null
            : (selection) => change(selection.first),
      ),
    );
  }
}
