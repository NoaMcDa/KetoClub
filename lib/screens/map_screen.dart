import 'dart:async';

// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/models/restaurant.dart';
import 'package:ketoclub/models/suggestion.dart';
import 'package:ketoclub/screens/diet_preferences_screen.dart';
import 'package:ketoclub/services/community/suggestion_client.dart';
import 'package:ketoclub/services/location/location_service.dart';
import 'package:ketoclub/services/place/place_search_service.dart';
import 'package:ketoclub/state/map_tile_source_controller.dart';
import 'package:ketoclub/state/restaurant_map_controller.dart';
import 'package:ketoclub/utils/diet_menu.dart';
import 'package:ketoclub/utils/map_tiles.dart';
import 'package:ketoclub/utils/restaurant_route.dart';
import 'package:ketoclub/utils/venue_route.dart';
import 'package:ketoclub/widgets/app_notice.dart';
import 'package:ketoclub/widgets/keto_loader.dart';
import 'package:ketoclub/widgets/location_picker_sheet.dart';
import 'package:ketoclub/widgets/map_filters_sheet.dart';
import 'package:ketoclub/widgets/map_search_results.dart';
import 'package:ketoclub/widgets/restaurant_card.dart';
import 'package:ketoclub/widgets/restaurant_map_view.dart';
import 'package:ketoclub/widgets/sign_in_sheet.dart';
import 'package:ketoclub/widgets/suggest_sheet.dart';
import 'package:provider/provider.dart';

/// The width from which the List sits beside the map instead of taking
/// its place (issue #653's desktop layout).
const double mapSidePanelBreakpoint = 1080;

/// The width of the List beside the map on a wide window.
const double mapSidePanelWidth = 400;

/// The List's "Suggest a restaurant" action (issue #662).
const Key mapSuggestRestaurantKey = ValueKey<String>('map-suggest-restaurant');

/// The app's main page (issue #653): the restaurant map, its search and
/// filters (#654), the selected restaurant's card, and the same
/// restaurants as a list.
///
/// Reads the app-lifetime [RestaurantMapController] provided above the
/// navigator, so a tab switch keeps the area, the filters, the search and
/// Map or List. Explore, a route of its own at [exploreRoutePath], is
/// linked from the List view and the empty states as "More ways to open a
/// menu": a restaurant's website, or the Scan tab. It lists no Wolt or
/// 10bis venues on any device since D61.
///
/// With no Komeet backend there are no stored restaurants: the map
/// shows no pins and a card saying how restaurants get there, with a way
/// to the Scan tab, rather than an error.
class MapScreen extends StatefulWidget {
  /// Creates the map page; [tiles] is the background's source, or null
  /// for none (a test).
  const new({
    required this.tiles,
    this.placeSearchService,
    this.streetSearchThroughBackend = false,
    this.suggestionClient = const NoSuggestionClient(),
    super.key,
  });

  /// Where the map's tiles come from, or null for none.
  final MapTileSource? tiles;

  /// The location picker's street search, or null for cities only.
  final PlaceSearchService? placeSearchService;

  /// Whether the street search asks Komeet's server first.
  final bool streetSearchThroughBackend;

  /// Sends "Suggest a restaurant" from the list (issue #662);
  /// [NoSuggestionClient] hides it.
  final SuggestionClient suggestionClient;

  @override
  State<MapScreen> createState() => _MapScreenState();
}

class _MapScreenState extends State<MapScreen> {
  late final TextEditingController _search;
  bool _opening = false;

  /// Whether no other route covers the map.
  bool _onTop = true;

  @override
  void initState() {
    super.initState();
    final controller = context.read<RestaurantMapController>();
    _search = TextEditingController(text: controller.query);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(controller.load());
      // The controller outlives a tab switch, during which a menu may have
      // been opened and judged (issue #779).
      unawaited(controller.refreshJudgedHere());
      // Where the tiles come from now (D63): asked once, as the map is
      // first drawn.
      final tiles = context.read<MapTileSourceController?>();
      if (tiles != null) unawaited(tiles.load());
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final onTop = ModalRoute.isCurrentOf(context) ?? true;
    // Back from a menu or a restaurant's page: what was judged there shows
    // on the pins at once (issue #779).
    if (onTop && !_onTop) {
      unawaited(context.read<RestaurantMapController>().refreshJudgedHere());
    }
    _onTop = onTop;
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  String get _language => Localizations.localeOf(context).languageCode;

  Future<void> _openFilters(RestaurantMapController controller) async {
    final chosen = await showMapFiltersSheet(
      context,
      initial: controller.filters,
      countFor: controller.countUnder,
      distanceAvailable: controller.point != null,
      onEditPreferences: () =>
          Navigator.pushNamed(context, dietPreferencesRoutePath),
    );
    // The preferences may have been changed from the sheet, which leaves a
    // filter about the ones before.
    if (chosen != null) {
      controller.setFilters(chosen.suitedTo(controller.preferences));
    }
  }

  Future<void> _chooseLocation(RestaurantMapController controller) async {
    final search = widget.placeSearchService;
    final pick = await showLocationPickerSheet(
      context,
      selected: controller.chosenPlace,
      searchStreets: search == null
          ? null
          : (query) => search.search(query, language: _language),
      streetSearchThroughBackend: widget.streetSearchThroughBackend,
    );
    if (!mounted || pick == null) return;
    switch (pick) {
      case LocationPickDevice():
        await _locate(controller);
      case LocationPickPlace(:final place):
        await controller.choosePlace(place);
      case LocationPickStreet(:final street):
        await controller.chooseStreet(street);
    }
  }

  Future<void> _locate(RestaurantMapController controller) async {
    final l10n = AppLocalizations.of(context)!;
    final messenger = ScaffoldMessenger.maybeOf(context);
    final result = await controller.locate();
    final message = switch (result) {
      LocationFound() => null,
      LocationDenied() => l10n.mapLocationDenied,
      LocationUnavailable() => l10n.mapLocationUnavailable,
    };
    if (message != null) {
      messenger?.showSnackBar(SnackBar(content: Text(message)));
    }
  }

  Future<void> _openMenu(
    RestaurantMapController controller,
    Restaurant restaurant,
  ) async {
    if (_opening) return;
    setState(() => _opening = true);
    try {
      await openRestaurantMenu(
        context,
        restaurant,
        () => controller.prepareMenu(restaurant),
        onRetry: () {
          if (mounted) unawaited(_openMenu(controller, restaurant));
        },
      );
    } finally {
      if (mounted) setState(() => _opening = false);
    }
  }

  /// Goes to a restaurant the whole-map search found (D101): the field is
  /// empty again and loses the keyboard, so the card is in view.
  void _goToFound(RestaurantMapController controller, Restaurant restaurant) {
    _search.clear();
    FocusManager.instance.primaryFocus?.unfocus();
    controller.showFound(restaurant);
  }

  void _openPage(Restaurant restaurant) {
    Navigator.pushNamed<Object?>(
      context,
      restaurantRoutePath(restaurant.ref),
      arguments: restaurant,
    );
  }

  void _openScan() {
    Navigator.of(context)
        .pushNamedAndRemoveUntil<Object?>('/scan', (_) => false);
  }

  void _openExplore() {
    Navigator.pushNamed<Object?>(context, exploreRoutePath);
  }

  /// "Suggest a restaurant" (issue #662): signed in first, then the sheet.
  Future<void> _suggestRestaurant() async {
    final l10n = AppLocalizations.of(context)!;
    final messenger = ScaffoldMessenger.of(context);
    if (!await requireAccount(context) || !mounted) return;
    final sent = await showSuggestSheet(
      context,
      kinds: const <SuggestionKind>[SuggestionKind.newRestaurant],
      send: (kind, content) =>
          widget.suggestionClient.submit(kind: kind, content: content),
    );
    if (sent) {
      messenger.showSnackBar(SnackBar(content: Text(l10n.suggestSent)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<RestaurantMapController>();
    final l10n = AppLocalizations.of(context)!;
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final wide = constraints.maxWidth >= mapSidePanelBreakpoint;
            final map = _mapLayer(controller, l10n, wide: wide);
            if (!wide) {
              return controller.view == MapView.list
                  ? _listLayer(controller, l10n, showToggle: true)
                  : map;
            }
            // The list and the map are each a traversal group of their own,
            // the list first (issue #703): reading order alone took Tab from
            // a card to whichever pin or map button stood beside it.
            return FocusTraversalGroup(
              policy: OrderedTraversalPolicy(),
              child: Row(
                children: [
                  SizedBox(
                    width: mapSidePanelWidth,
                    child: FocusTraversalOrder(
                      order: const NumericFocusOrder(0),
                      child: FocusTraversalGroup(
                        child: _listLayer(controller, l10n, showToggle: false),
                      ),
                    ),
                  ),
                  const VerticalDivider(width: 1),
                  Expanded(
                    child: FocusTraversalOrder(
                      order: const NumericFocusOrder(1),
                      child: FocusTraversalGroup(child: map),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  /// The map with its search, chips, notices, buttons and card on top.
  Widget _mapLayer(
    RestaurantMapController controller,
    AppLocalizations l10n, {
    required bool wide,
  }) {
    final selected = controller.selected;
    final notice = _notice(controller, l10n, inList: false);
    // The backend's tile source once it has answered (D63), else the
    // build's own.
    final tiles =
        context.watch<MapTileSourceController?>()?.source ?? widget.tiles;
    return Stack(
      children: [
        Positioned.fill(
          child: RestaurantMapView(
            restaurants: controller.visible,
            clusters: controller.clusters,
            selected: selected,
            tiles: tiles,
            point: controller.point,
            viewpoint: controller.viewpoint,
            moveGeneration: controller.moveGeneration,
            initialCentre: controller.usesTiles
                ? mapTilesDefaultCentre
                : mapDefaultCentre,
            initialZoom: controller.usesTiles
                ? mapTilesDefaultZoom
                : mapDefaultZoom,
            placeZoom: mapPlaceZoom,
            onAreaChanged: (area, zoom) => controller.setArea(area, zoom: zoom),
            onPinTap: controller.select,
            onMapTap: () => controller.select(null),
          ),
        ),
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (!wide) ...[
                  _searchField(controller, l10n),
                  MapSearchResults(
                    controller: controller,
                    onChosen: (found) => _goToFound(controller, found),
                    maxHeight: _resultsHeight(context),
                  ),
                  const SizedBox(height: 8),
                ],
                _chipRow(controller, l10n),
                if (needsDishFacts(controller.preferences) &&
                    !controller.showsClusters &&
                    controller.visible.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  const _PinsNote(),
                ],
                if (controller.phase == MapPhase.loading)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Card(
                      margin: EdgeInsets.zero,
                      child: Padding(
                        padding: const EdgeInsets.all(8),
                        child: KetoLoaderStrip(
                          status: l10n.mapLoading,
                          talk: false,
                        ),
                      ),
                    ),
                  ),
                // Beside the List (wide), the notice is the List's.
                if (notice != null && !wide)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 560),
                        child: _onMap(notice),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        PositionedDirectional(
          start: 12,
          end: 12,
          // Above the tiles' attribution, which must stay readable.
          bottom: tiles == null ? 12 : 30,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  if (!wide)
                    FilledButton.tonalIcon(
                      onPressed: () => controller.setView(MapView.list),
                      icon: const Icon(Icons.list),
                      label: Text(l10n.mapShowList),
                    ),
                  const Spacer(),
                  IconButton.filledTonal(
                    tooltip: l10n.mapCentreOnMe,
                    onPressed: controller.isLocating
                        ? null
                        : () => _locate(controller),
                    icon: const Icon(Icons.my_location),
                  ),
                ],
              ),
              if (selected != null) ...[
                const SizedBox(height: 8),
                Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 560),
                    child: RestaurantCard(
                      key: ValueKey<String>('mapCard:${selected.ref.cacheKey}'),
                      restaurant: selected,
                      distanceKm: controller.distanceKmTo(selected),
                      opening: _opening,
                      onOpenMenu: () => _openMenu(controller, selected),
                      onOpenPage: () => _openPage(selected),
                      onClose: () => controller.select(null),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  /// The same restaurants as a list, with the search and chips over it.
  Widget _listLayer(
    RestaurantMapController controller,
    AppLocalizations l10n, {
    required bool showToggle,
  }) {
    final visible = controller.visible;
    final notice = _notice(controller, l10n, inList: true);
    return CustomScrollView(
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
          sliver: SliverList.list(
            children: [
              _searchField(controller, l10n),
              MapSearchResults(
                controller: controller,
                onChosen: (found) => _goToFound(controller, found),
              ),
              const SizedBox(height: 8),
              if (showToggle) ...[
                _chipRow(controller, l10n),
                const SizedBox(height: 8),
              ],
              if (showToggle)
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: FilledButton.tonalIcon(
                    onPressed: () => controller.setView(MapView.map),
                    icon: const Icon(Icons.map_outlined),
                    label: Text(l10n.mapShowMap),
                  ),
                ),
              // A server that was asleep takes seconds to answer, and an
              // empty List looked like no restaurants. Beside the map
              // (wide), the map says it.
              if (showToggle &&
                  visible.isEmpty &&
                  controller.phase == MapPhase.loading) ...[
                const SizedBox(height: 8),
                KetoLoaderStrip(status: l10n.mapLoading, talk: false),
              ],
              if (notice != null) ...[const SizedBox(height: 8), notice],
              Wrap(
                spacing: 8,
                children: [
                  TextButton.icon(
                    onPressed: _openExplore,
                    icon: const Icon(Icons.travel_explore),
                    label: Text(l10n.mapExploreLink),
                  ),
                  if (widget.suggestionClient.isConfigured)
                    TextButton.icon(
                      key: mapSuggestRestaurantKey,
                      onPressed: _suggestRestaurant,
                      icon: const Icon(Icons.add_location_alt_outlined),
                      label: Text(l10n.suggestRestaurantAction),
                    ),
                ],
              ),
            ],
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 24),
          sliver: SliverList.separated(
            itemCount: visible.length,
            separatorBuilder: (_, _) => const SizedBox(height: 10),
            itemBuilder: (context, index) {
              final restaurant = visible[index];
              return RestaurantCard(
                key: ValueKey<String>('mapRow:${restaurant.ref.cacheKey}'),
                restaurant: restaurant,
                distanceKm: controller.distanceKmTo(restaurant),
                opening: _opening,
                onOpenMenu: () => _openMenu(controller, restaurant),
                onOpenPage: () => _openPage(restaurant),
              );
            },
          ),
        ),
      ],
    );
  }

  /// How tall the search's results may be over the map: under half of what
  /// the keyboard leaves of the screen.
  static double _resultsHeight(BuildContext context) {
    final media = MediaQuery.of(context);
    final left = media.size.height - media.viewInsets.bottom;
    return (left * 0.45).clamp(120, 420);
  }

  Widget _searchField(
    RestaurantMapController controller,
    AppLocalizations l10n,
  ) {
    return Material(
      elevation: 2,
      borderRadius: BorderRadius.circular(28),
      color: Theme.of(context).colorScheme.surface,
      child: TextField(
        controller: _search,
        onChanged: controller.setQuery,
        onSubmitted: (_) => unawaited(controller.searchNow()),
        textInputAction: TextInputAction.search,
        decoration: InputDecoration(
          hintText: l10n.mapSearchHint,
          prefixIcon: const Icon(Icons.search),
          suffixIcon: controller.query.isEmpty
              ? null
              : IconButton(
                  tooltip: l10n.mapSearchClear,
                  icon: const Icon(Icons.close),
                  onPressed: () {
                    _search.clear();
                    controller.setQuery('');
                  },
                ),
          // The theme's fill is square without a border, and covered the
          // rounded surface this field sits on.
          filled: false,
          border: InputBorder.none,
          enabledBorder: InputBorder.none,
          focusedBorder: InputBorder.none,
          contentPadding: const EdgeInsets.symmetric(vertical: 14),
        ),
      ),
    );
  }

  /// Filters, the active filters as removable chips, and the chosen place.
  Widget _chipRow(RestaurantMapController controller, AppLocalizations l10n) {
    final filters = controller.filters;
    final active = filters.activeCount;
    final score = filters.minScore;
    final radius = filters.radiusKm;
    final source = filters.source;
    final minFit = filters.minFit;
    final place = controller.chosenPlace;
    final street = controller.chosenStreet;
    final placeLabel = place != null
        ? l10n.mapAround(place.nameFor(_language))
        : street != null
        ? l10n.mapAround(street.label)
        : controller.isDevicePosition
        ? l10n.discoveryAroundYou
        : l10n.discoveryChooseLocation;
    final chips = <Widget>[
      ActionChip(
        avatar: const Icon(Icons.tune, size: 18),
        label: Text(
          active == 0
              ? l10n.mapFiltersButton
              : l10n.mapFiltersButtonCount(active),
        ),
        onPressed: () => _openFilters(controller),
      ),
      if (needsDishFacts(controller.preferences))
        FilterChip(
          label: Text(l10n.mapFitsMe),
          selected: filters.fitsMeOnly,
          showCheckmark: false,
          onSelected: (on) =>
              controller.setFilters(filters.copyWith(fitsMeOnly: on)),
        ),
      ActionChip(
        avatar: const Icon(Icons.place_outlined, size: 18),
        label: Text(placeLabel),
        onPressed: () => _chooseLocation(controller),
      ),
      if (score != null)
        _FilterChip(
          label: l10n.mapChipScore(score),
          onRemove: () => controller.setFilters(filters.withoutMinScore()),
        ),
      if (minFit != null)
        _FilterChip(
          label: l10n.mapChipFit(minFit),
          onRemove: () => controller.setFilters(filters.withoutMinFit()),
        ),
      if (filters.orderAsIsOnly)
        _FilterChip(
          label: l10n.mapFiltersOrderAsIs,
          onRemove: () =>
              controller.setFilters(filters.copyWith(orderAsIsOnly: false)),
        ),
      if (radius != null && controller.point != null)
        _FilterChip(
          label: l10n.discoveryChipWithinKm(radius),
          onRemove: () => controller.setFilters(filters.withoutRadius()),
        ),
      if (source != null)
        _FilterChip(
          label: restaurantSourceName(source, l10n),
          onRemove: () => controller.setFilters(filters.withoutSource()),
        ),
    ];
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (final chip in chips)
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 8),
              child: chip,
            ),
        ],
      ),
    );
  }

  /// [notice] over the map: a card of its own already, or on one, since
  /// bare text cannot be read over the streets.
  Widget _onMap(AppNotice notice) => notice.kind == AppNoticeKind.decision
      ? notice
      : Card(
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
            child: notice,
          ),
        );

  /// The one notice the area calls for, or null: no store, a failure, an
  /// empty area, places hidden because nobody checked them (issue #780),
  /// nothing matching, or too many to show. While the map
  /// shows count bubbles (D48), the List ([inList]) says to zoom in, and
  /// offers to (issue #782). So does the map once a filter is set, since
  /// filters work on pins only, and once a name is typed that is not
  /// searched on the whole map (D101). While one is, the panel under the
  /// field says what was found, and an empty area is not worth a notice.
  AppNotice? _notice(
    RestaurantMapController controller,
    AppLocalizations l10n, {
    required bool inList,
  }) {
    if (!controller.isConfigured) {
      return AppNotice.decision(
        icon: Icons.map_outlined,
        title: l10n.mapNoBackendTitle,
        message: l10n.mapNoBackendBody,
        primary: AppNoticeAction(
          label: l10n.mapScanAction,
          onPressed: _openScan,
        ),
        secondary: AppNoticeAction(
          label: l10n.mapExploreLink,
          onPressed: _openExplore,
        ),
      );
    }
    final failure = controller.failure;
    if (controller.phase == MapPhase.failed && failure != null) {
      return AppNotice.info(
        icon: Icons.cloud_off_outlined,
        message: controller.showsSaved
            ? '${restaurantMapFailureCopy(failure, l10n)} '
                  '${l10n.mapMayBeOutdated}'
            : restaurantMapFailureCopy(failure, l10n),
        actions: [
          AppNoticeAction(label: l10n.actionRetry, onPressed: controller.retry),
        ],
      );
    }
    if (controller.phase != MapPhase.ready) return null;
    final searched = controller.nameSearchPhase != MapNameSearchPhase.idle;
    if (controller.showsClusters) {
      final goTo = AppNoticeAction(
        label: l10n.mapClustersGo,
        onPressed: controller.showRestaurants,
      );
      // Too wide a view counts only the cells near its middle: an empty
      // count there says nothing about the rest.
      if (controller.truncated) {
        return AppNotice.info(
          icon: Icons.zoom_in,
          message: l10n.mapClustersTruncated,
          actions: [if (controller.clusters.isNotEmpty) goTo],
        );
      }
      if (controller.clusters.isNotEmpty) {
        // On the map a filter changes no bubble, nor does a name that only
        // filters the area, so it would seem to do nothing: the same notice
        // says why.
        final searching =
            controller.query.trim().isNotEmpty && !controller.searchesWholeMap;
        if (!inList && !searching && controller.filters.isEmpty) return null;
        return AppNotice.info(
          icon: Icons.zoom_in,
          message: l10n.mapClustersZoomIn(controller.clusterTotal),
          actions: [goTo],
        );
      }
    }
    if (searched && controller.filters.isEmpty && controller.visible.isEmpty) {
      return null;
    }
    if (controller.restaurants.isEmpty) {
      return AppNotice.info(
        icon: Icons.restaurant_outlined,
        message: l10n.mapEmptyArea,
        actions: [
          AppNoticeAction(label: l10n.mapScanAction, onPressed: _openScan),
        ],
      );
    }
    final unchecked = controller.uncheckedUnder(controller.filters);
    if (unchecked > 0) {
      final checked = controller.restaurants.length > unchecked;
      return AppNotice.info(
        icon: Icons.help_outline,
        message: checked && controller.visible.isEmpty
            ? l10n.mapNoMatchesUnchecked(unchecked)
            : l10n.mapUncheckedHidden(unchecked),
        actions: [
          AppNoticeAction(
            label: l10n.mapUncheckedShow,
            onPressed: () => controller.setFilters(
              controller.filters.copyWith(showUnchecked: true),
            ),
          ),
        ],
      );
    }
    if (controller.visible.isEmpty) {
      return AppNotice.info(
        icon: Icons.filter_alt_off_outlined,
        message: l10n.mapNoMatches,
        actions: [
          if (!controller.filters.isEmpty)
            AppNoticeAction(
              label: l10n.mapResetFilters,
              onPressed: controller.resetFilters,
            ),
        ],
      );
    }
    if (controller.truncated) {
      return AppNotice.info(
        icon: Icons.zoom_in,
        message: l10n.mapTruncated(controller.restaurants.length),
      );
    }
    return null;
  }
}

/// What the pins' numbers are, under the chosen preferences (D64).
class _PinsNote extends StatelessWidget {
  const new();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: Material(
        color: theme.colorScheme.surface,
        shape: StadiumBorder(
          side: BorderSide(color: theme.colorScheme.outlineVariant),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
          child: Text(
            AppLocalizations.of(context)!.mapFitPinsNote,
            style: theme.textTheme.labelMedium?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ),
    );
  }
}

/// An active filter over the map, removed with its cross.
class _FilterChip extends StatelessWidget {
  const new({required this.label, required this.onRemove});

  final String label;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return InputChip(
      label: Text(label),
      selected: true,
      showCheckmark: false,
      onDeleted: onRemove,
      deleteButtonTooltipMessage: l10n.mapChipRemove(label),
    );
  }
}
