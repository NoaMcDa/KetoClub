import 'dart:math' as math;

// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/models/map_tile.dart';
import 'package:ketoclub/models/restaurant.dart';
import 'package:ketoclub/utils/map_cells.dart';
import 'package:ketoclub/utils/map_clusters.dart';
import 'package:ketoclub/utils/map_filters.dart';
import 'package:ketoclub/utils/map_tiles.dart';
import 'package:ketoclub/widgets/map_cluster_bubble.dart';
import 'package:ketoclub/widgets/map_pin.dart';
import 'package:latlong2/latlong.dart';

/// The map itself (issue #653): background tiles from [tiles], one
/// [MapPin] per restaurant, or a [MapClusterBubble] per cluster when
/// zoomed out (D48), joined where two would overlap (issue #784), a dot at
/// the chosen [point], and the tile provider's credit, always shown.
/// Tapping a bubble zooms in on it.
///
/// The one file that touches `flutter_map` (the architecture test pins
/// it), so the map package can change behind this widget alone.
///
/// Reports the area it shows and its zoom through [onAreaChanged]
/// whenever the camera moves, and moves to [viewpoint] each time
/// [moveGeneration] goes up. With no [tiles] (a test) it draws the pins on
/// the plain surface and sends nothing.
class RestaurantMapView extends StatefulWidget {
  /// Creates the map.
  const new({
    required this.restaurants,
    required this.selected,
    required this.tiles,
    required this.point,
    required this.moveGeneration,
    required this.onAreaChanged,
    required this.onPinTap,
    required this.onMapTap,
    required this.initialCentre,
    required this.initialZoom,
    required this.placeZoom,
    this.clusters = const <MapCluster>[],
    this.viewpoint,
    super.key,
  });

  /// The count bubbles to draw, or none (D48).
  final List<MapCluster> clusters;

  /// The restaurants to pin.
  final List<Restaurant> restaurants;

  /// The restaurant whose pin is selected, or null.
  final Restaurant? selected;

  /// Where the background tiles come from, or null for none.
  final MapTileSource? tiles;

  /// The chosen point, drawn as a dot, or null.
  final MapPoint? point;

  /// Where the map opens and where it moves each time [moveGeneration]
  /// goes up; null for [initialCentre] at [initialZoom].
  final MapViewpoint? viewpoint;

  /// Goes up each time the map should move to [viewpoint].
  final int moveGeneration;

  /// Called with the area shown, and the zoom, after each camera change.
  final void Function(MapArea area, double zoom) onAreaChanged;

  /// Called when a pin is tapped.
  final ValueChanged<Restaurant> onPinTap;

  /// Called when the map itself, not a pin, is tapped.
  final VoidCallback onMapTap;

  /// Where the map opens with no [viewpoint].
  final MapPoint initialCentre;

  /// The zoom the map opens at with no [viewpoint].
  final double initialZoom;

  /// The zoom of a neighbourhood: at least the zoom a tapped bubble moves
  /// to.
  final double placeZoom;

  @override
  State<RestaurantMapView> createState() => _RestaurantMapViewState();
}

class _RestaurantMapViewState extends State<RestaurantMapView> {
  final MapController _map = MapController();
  bool _ready = false;

  @override
  void didUpdateWidget(RestaurantMapView oldWidget) {
    super.didUpdateWidget(oldWidget);
    final viewpoint = widget.viewpoint;
    if (_ready &&
        viewpoint != null &&
        widget.moveGeneration != oldWidget.moveGeneration) {
      _map.move(_latLng(viewpoint.centre), viewpoint.zoom);
    }
  }

  @override
  void dispose() {
    _map.dispose();
    super.dispose();
  }

  static LatLng _latLng(MapPoint point) =>
      LatLng(point.latitude, point.longitude);

  void _report(MapCamera camera) {
    final bounds = camera.visibleBounds;
    widget.onAreaChanged(
      MapArea(
        west: bounds.west,
        south: bounds.south,
        east: bounds.east,
        north: bounds.north,
      ),
      camera.zoom,
    );
  }

  /// Zooms in on [bubble]: two steps, and at least to the place zoom,
  /// where its cell's pins show. A bubble of several cells (issue #784)
  /// opens to all of them instead, which takes it apart.
  void _zoomInOn(MergedCluster bubble) {
    if (!_ready) return;
    final camera = _map.camera;
    final middle = LatLng(bubble.cluster.latitude, bubble.cluster.longitude);
    if (bubble.members.length == 1) {
      _map.move(middle, math.max(camera.zoom + 2, widget.placeZoom));
      return;
    }
    final fitted = CameraFit.coordinates(
      coordinates: [
        for (final member in bubble.members)
          LatLng(member.latitude, member.longitude),
      ],
      padding: const EdgeInsets.all(mapClusterMaxSize),
      maxZoom: widget.placeZoom,
    ).fit(camera);
    _map.move(fitted.center, math.max(fitted.zoom, camera.zoom + 1));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final point = widget.point;
    final tiles = widget.tiles;
    final selected = widget.selected;
    // The selected pin is drawn last, over its neighbours.
    final ordered = <Restaurant>[
      for (final restaurant in widget.restaurants)
        if (restaurant.ref != selected?.ref) restaurant,
      ?selected,
    ];
    return ColoredBox(
      color: theme.colorScheme.surfaceContainerHighest,
      child: Stack(
        children: [
          // A map is laid out left to right in every language: east is
          // always on the right.
          Directionality(
            textDirection: TextDirection.ltr,
            // The map takes the keyboard focus itself, so the arrow keys
            // move it. With no name of its own that stop read as its first
            // pin, which then seemed focused twice (issue #703).
            // The region role keeps it a map with no pin in view too: a
            // browser calls anything with a tap and no children a button.
            child: Semantics(
              role: SemanticsRole.region,
              label: AppLocalizations.of(context)!.mapNavLabel,
              child: FlutterMap(
                mapController: _map,
                options: MapOptions(
                  initialCenter: _latLng(
                    widget.viewpoint?.centre ?? widget.initialCentre,
                  ),
                  initialZoom: widget.viewpoint?.zoom ?? widget.initialZoom,
                  minZoom: 3,
                  maxZoom: 18,
                  interactionOptions: const InteractionOptions(
                    flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
                  ),
                  onMapReady: () {
                    _ready = true;
                    _report(_map.camera);
                  },
                  onPositionChanged: (camera, _) => _report(camera),
                  onTap: (_, _) => widget.onMapTap(),
                ),
                children: [
                  if (tiles != null)
                    TileLayer(
                      // A new provider (D63) is a new layer: no tile of the
                      // old one is kept or mixed in.
                      key: ValueKey<String>(tiles.urlTemplate),
                      urlTemplate: tiles.urlTemplate,
                      userAgentPackageName: tiles.userAgentPackageName,
                    ),
                  if (point != null)
                    MarkerLayer(
                      markers: [
                        Marker(
                          point: _latLng(point),
                          width: 20,
                          height: 20,
                          child: ExcludeSemantics(
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: theme.colorScheme.primary,
                                border: Border.all(
                                  color: theme.colorScheme.surface,
                                  width: 3,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  if (widget.clusters.isNotEmpty)
                    _ClusterLayer(
                      clusters: widget.clusters,
                      textDirection: Directionality.of(context),
                      onTap: _zoomInOn,
                    ),
                  MarkerLayer(
                    markers: [
                      for (final restaurant in ordered)
                        Marker(
                          key: ValueKey<String>(
                            'mapPin:${restaurant.ref.cacheKey}',
                          ),
                          point: LatLng(
                            restaurant.latitude,
                            restaurant.longitude,
                          ),
                          width: mapPinSelectedSize,
                          height: mapPinSelectedSize,
                          child: Directionality(
                            textDirection: Directionality.of(context),
                            child: MapPin(
                              restaurant: restaurant,
                              selected: restaurant.ref == selected?.ref,
                              onTap: () => widget.onPinTap(restaurant),
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          if (tiles != null)
            PositionedDirectional(
              end: 0,
              bottom: 0,
              child: _Attribution(text: tiles.attribution),
            ),
        ],
      ),
    );
  }
}

/// The count bubbles, joined where they would cover each other at the zoom
/// shown (issue #784), so every number can be read.
class _ClusterLayer extends StatefulWidget {
  const new({
    required this.clusters,
    required this.textDirection,
    required this.onTap,
  });

  final List<MapCluster> clusters;

  /// The app's direction: the map around it is always left to right.
  final TextDirection textDirection;

  final ValueChanged<MergedCluster> onTap;

  @override
  State<_ClusterLayer> createState() => _ClusterLayerState();
}

class _ClusterLayerState extends State<_ClusterLayer> {
  List<MergedCluster> _bubbles = const <MergedCluster>[];
  List<MapCluster>? _joined;
  double? _joinedAt;

  /// The bubbles at [zoom], joined again only when it changed by a step or
  /// the clusters did: a drag moves the map many times a second. The step
  /// is rounded down, where bubbles are closer, so none ever covers
  /// another in between.
  List<MergedCluster> _at(double zoom) {
    final step = (zoom * 4).floorToDouble() / 4;
    if (!identical(_joined, widget.clusters) || _joinedAt != step) {
      _joined = widget.clusters;
      _joinedAt = step;
      _bubbles = mergeOverlapping(
        widget.clusters,
        zoom: step,
        sizeOf: mapClusterSize,
      );
    }
    return _bubbles;
  }

  @override
  Widget build(BuildContext context) => MarkerLayer(
    markers: [
      for (final bubble in _at(MapCamera.of(context).zoom))
        Marker(
          key: ValueKey<String>('mapCluster:${bubble.cluster.cell}'),
          point: LatLng(bubble.cluster.latitude, bubble.cluster.longitude),
          width: mapClusterMaxSize,
          height: mapClusterMaxSize,
          child: Directionality(
            textDirection: widget.textDirection,
            child: MapClusterBubble(
              cluster: bubble.cluster,
              onTap: () => widget.onTap(bubble),
            ),
          ),
        ),
    ],
  );
}

/// The tile provider's credit, small, on the map's bottom corner.
class _Attribution extends StatelessWidget {
  const new({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: theme.colorScheme.surface.withValues(alpha: 0.85),
        borderRadius: const BorderRadiusDirectional.only(
          topStart: Radius.circular(6),
        ).resolve(Directionality.of(context)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        child: Text(
          text,
          // The credit is in Latin letters: right to left, its leading ©
          // moved to the end.
          textDirection: TextDirection.ltr,
          style: theme.textTheme.labelSmall?.copyWith(
            color: theme.colorScheme.onSurface,
          ),
        ),
      ),
    );
  }
}
