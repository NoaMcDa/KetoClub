import 'dart:math' as math;

// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/models/map_tile.dart';
import 'package:ketoclub/widgets/control_semantics.dart';
import 'package:ketoclub/widgets/focus_ring.dart';

/// The side of the smallest count bubble, in logical pixels: a pin's.
const double mapClusterMinSize = 44;

/// The side of the largest count bubble, in logical pixels.
const double mapClusterMaxSize = 72;

/// The side of the bubble for [count] restaurants: [mapClusterMinSize]
/// for one, growing with the count's logarithm to [mapClusterMaxSize] at
/// a thousand and more, so a dense cell stands out without covering its
/// neighbours.
double mapClusterSize(int count) {
  final grown = math.log(math.max(count, 1)) / math.ln10 / 3;
  return mapClusterMinSize +
      (mapClusterMaxSize - mapClusterMinSize) * grown.clamp(0.0, 1.0);
}

/// The number a bubble prints: the count, or "999+" past it.
String mapClusterLabel(int count) => count > 999 ? '999+' : '$count';

/// A count bubble on the zoomed-out map (architecture.md D48): how many
/// restaurants one ~5 km cell holds, drawn at their middle. Tapping it
/// zooms the map in there, where the pins show.
///
/// Its label says the count and what a tap does ("14 restaurants here.
/// Zoom in to see them."); the number on the bubble is the only thing
/// that tells one from another, never its colour.
class MapClusterBubble extends StatelessWidget {
  /// Creates the bubble of [cluster]; [onTap] zooms in on it.
  const new({required this.cluster, required this.onTap, super.key});

  /// The cell's count and middle.
  final MapCluster cluster;

  /// Zooms the map in on the cell.
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final size = mapClusterSize(cluster.count);
    return Center(
      child: ControlSemantics(
        label: l10n.mapClusterSemantic(cluster.count),
        onTap: onTap,
        child: FocusRing(
          borderRadius: BorderRadius.circular(size),
          child: Material(
            type: MaterialType.circle,
            color: scheme.primary,
            elevation: 2,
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
                  border: Border.all(color: scheme.surface, width: 3),
                ),
                child: Text(
                  mapClusterLabel(cluster.count),
                  textDirection: TextDirection.ltr,
                  // A bubble is a fixed circle, as a pin is.
                  textScaler: TextScaler.noScaling,
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: scheme.onPrimary,
                    fontWeight: FontWeight.w700,
                    fontSize: 15,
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
