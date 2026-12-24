import 'dart:async';

// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/models/place.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/services/place/place_search_service.dart';
import 'package:ketoclub/state/name_place_controller.dart';
import 'package:ketoclub/theme/app_theme.dart';
import 'package:ketoclub/theme/app_typography.dart';
import 'package:ketoclub/theme/verdict_colors.dart';
import 'package:ketoclub/widgets/app_notice.dart';
import 'package:ketoclub/widgets/content_direction.dart';
import 'package:ketoclub/widgets/content_width.dart';
import 'package:ketoclub/widgets/failure_copy.dart';
import 'package:ketoclub/widgets/location_picker_sheet.dart'
    show streetSearchMinLength;

/// Opens the "Which restaurant is this?" step (issue #651) over the
/// current route and completes with what naming the menu came to, or
/// null when the user went back without naming it.
///
/// [namer] names the open menu (`MenuController.namePlace`); [services]
/// search and check; [source] is the menu's; [dishCount] is said in the
/// introduction; [canShare] says whether the menu can go on the map at
/// all; [initialPlace] and [initialShared] are the place it already has.
Future<PlaceNamingOutcome?> showNamePlaceScreen(
  BuildContext context, {
  required NamePlaceServices services,
  required PlaceNamer namer,
  required MenuSource source,
  required int dishCount,
  required bool canShare,
  RestaurantPlace? initialPlace,
  bool initialShared = true,
}) => Navigator.of(context).push<PlaceNamingOutcome>(
  MaterialPageRoute<PlaceNamingOutcome>(
    builder: (context) => NamePlaceScreen(
      services: services,
      namer: namer,
      source: source,
      dishCount: dishCount,
      canShare: canShare,
      initialPlace: initialPlace,
      initialShared: initialShared,
    ),
  ),
);

/// The "Which restaurant is this?" step after a menu is scanned, pasted or
/// read from a website (issue #651; `.design/AddPlace.dc.html`).
///
/// A name field whose search runs only on an explicit action (the
/// keyboard's search key, or the "Search places" row; D28), the places
/// that match, "It is not in the list. Add the place by hand" (a name and
/// a street a street search finds), a note when the picked place already
/// has a menu on the map, the "Share this menu with everyone" tick, and
/// "Put it on the map". It closes with the [PlaceNamingOutcome] once the
/// menu is named; a failed share stays on the step with its reason, so it
/// can be sent again.
class NamePlaceScreen extends StatefulWidget {
  /// Creates the step; see [showNamePlaceScreen] for the arguments.
  const new({
    required this.services,
    required this.namer,
    required this.source,
    required this.dishCount,
    required this.canShare,
    this.initialPlace,
    this.initialShared = true,
    super.key,
  });

  /// What the step searches and checks with.
  final NamePlaceServices services;

  /// Names the open menu.
  final PlaceNamer namer;

  /// Where the menu came from.
  final MenuSource source;

  /// How many dishes the menu has, said in the introduction.
  final int dishCount;

  /// Whether the menu can go on the map at all.
  final bool canShare;

  /// The place the menu already has, shown picked.
  final RestaurantPlace? initialPlace;

  /// Whether the menu was shared at [initialPlace].
  final bool initialShared;

  @override
  State<NamePlaceScreen> createState() => _NamePlaceScreenState();
}

class _NamePlaceScreenState extends State<NamePlaceScreen> {
  late final NamePlaceController _controller;
  late final TextEditingController _name;
  late final TextEditingController _handName;
  final TextEditingController _street = TextEditingController();

  @override
  void initState() {
    super.initState();
    final initial = widget.initialPlace;
    _controller = NamePlaceController(
      services: widget.services,
      source: widget.source,
      namer: widget.namer,
      canShare: widget.canShare,
      initialPlace: initial,
      initialShared: widget.initialShared,
    )..addListener(_changed);
    _name = TextEditingController(text: initial?.name ?? '');
    _handName = TextEditingController();
    _name.addListener(_changed);
    _street.addListener(_changed);
  }

  @override
  void dispose() {
    _controller
      ..removeListener(_changed)
      ..dispose();
    _name.dispose();
    _handName.dispose();
    _street.dispose();
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  String get _language => Localizations.localeOf(context).languageCode;

  /// Runs the restaurant search for what is typed: the explicit action.
  void _search() {
    if (placeSearchQuery(_name.text) == null) return;
    FocusScope.of(context).unfocus();
    unawaited(_controller.searchRestaurants(_name.text, language: _language));
  }

  /// Runs the street search for a place added by hand.
  void _searchStreets() {
    if (_street.text.trim().length < streetSearchMinLength) return;
    FocusScope.of(context).unfocus();
    unawaited(_controller.searchStreets(_street.text, language: _language));
  }

  void _startByHand() {
    if (_handName.text.trim().isEmpty) {
      _handName.text = _name.text.trim();
    }
    _controller
      ..setHandName(_handName.text)
      ..startByHand(name: _handName.text);
  }

  Future<void> _submit() async {
    final navigator = Navigator.of(context);
    final outcome = await _controller.submit();
    if (!mounted || outcome == null || outcome is PlaceShareFailed) return;
    navigator.pop<PlaceNamingOutcome>(outcome);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final controller = _controller;
    final byHand = controller.mode == NamePlaceMode.byHand;
    return Scaffold(
      appBar: AppBar(),
      body: SafeArea(
        top: false,
        child: ContentWidth(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
            children: [
              Semantics(
                header: true,
                child: Text(
                  l10n.namePlaceTitle,
                  style: AppTypography.displayStyle(
                    size: 30,
                    color: theme.colorScheme.onSurface,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                widget.canShare
                    ? l10n.namePlaceIntro(widget.dishCount)
                    : l10n.namePlaceIntroKept(widget.dishCount),
                style: theme.textTheme.bodyMedium,
              ),
              const SizedBox(height: 16),
              if (byHand)
                ..._byHandSection(context, l10n)
              else
                ..._searchSection(context, l10n),
              ..._existingNote(context, l10n),
              ..._shareSection(context, l10n),
            ],
          ),
        ),
      ),
    );
  }

  /// The name field, its search action, and what the search found.
  List<Widget> _searchSection(BuildContext context, AppLocalizations l10n) {
    final theme = Theme.of(context);
    final controller = _controller;
    final typed = _name.text.trim();
    final canSearch = placeSearchQuery(_name.text) != null;
    final searchedThis =
        controller.searchedQuery == typed &&
        controller.searchStatus != NamePlaceSearchStatus.idle;
    return [
      TextField(
        key: const ValueKey('namePlaceName'),
        controller: _name,
        textInputAction: TextInputAction.search,
        textCapitalization: TextCapitalization.words,
        onSubmitted: (_) => _search(),
        decoration: InputDecoration(
          prefixIcon: const Icon(Icons.search),
          labelText: l10n.namePlaceNameLabel,
        ),
      ),
      if (canSearch && !searchedThis)
        ListTile(
          key: const ValueKey('namePlaceSearch'),
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.travel_explore),
          title: Text(l10n.namePlaceSearchAction(typed)),
          subtitle: Text(l10n.namePlaceSearchCaption),
          onTap: _search,
        ),
      ..._results(context, l10n),
      if (controller.canAddByHand)
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton(
            key: const ValueKey('namePlaceAddByHand'),
            onPressed: _startByHand,
            child: Text(l10n.namePlaceAddByHand),
          ),
        ),
      if (controller.searchStatus == NamePlaceSearchStatus.done &&
          controller.results.isNotEmpty)
        Text(l10n.namePlaceAttribution, style: theme.textTheme.bodySmall),
    ];
  }

  /// The restaurant search's progress, failure, empty answer or places.
  List<Widget> _results(BuildContext context, AppLocalizations l10n) {
    final theme = Theme.of(context);
    final controller = _controller;
    switch (controller.searchStatus) {
      case NamePlaceSearchStatus.idle:
        final selected = controller.selected;
        if (selected == null) return const <Widget>[];
        // The place the menu already has, before any new search.
        return [
          const SizedBox(height: 16),
          _PlaceTile(
            key: ValueKey('namePlaceResult-${selected.id}'),
            title: selected.name,
            subtitle: selected.address,
            selected: true,
            onTap: () {},
          ),
        ];
      case NamePlaceSearchStatus.searching:
        return [_progress(l10n.namePlaceSearching)];
      case NamePlaceSearchStatus.failed:
        final reason = controller.searchFailure;
        return [
          const SizedBox(height: 12),
          AppNotice.info(
            icon: Icons.error_outline,
            message: reason == null
                ? ''
                : restaurantSearchFailureMessage(reason, l10n),
            actions: [
              AppNoticeAction(label: l10n.actionRetry, onPressed: _search),
            ],
          ),
        ];
      case NamePlaceSearchStatus.done:
        if (controller.results.isEmpty) {
          return [
            const SizedBox(height: 12),
            Text(
              l10n.namePlaceNoMatch(controller.searchedQuery ?? ''),
              style: theme.textTheme.bodyMedium,
            ),
          ];
        }
        return [
          const SizedBox(height: 20),
          Semantics(
            header: true,
            child: Text(
              l10n.namePlaceResultsHeading.toUpperCase(),
              style: theme.textTheme.labelSmall,
            ),
          ),
          const SizedBox(height: 10),
          for (final place in controller.results) ...[
            _PlaceTile(
              key: ValueKey('namePlaceResult-${place.id}'),
              title: place.name,
              subtitle: place.address,
              selected: controller.selected == place,
              onTap: () => controller.select(place),
            ),
            const SizedBox(height: 8),
          ],
          // The search often answers with a similar name in another city.
          Text(l10n.namePlaceNotListedTip, style: theme.textTheme.bodySmall),
        ];
    }
  }

  /// A place added by hand: its name, a street search and its streets.
  List<Widget> _byHandSection(BuildContext context, AppLocalizations l10n) {
    final theme = Theme.of(context);
    final controller = _controller;
    final typed = _street.text.trim();
    final searchedThis =
        controller.searchedStreetQuery == typed &&
        controller.streetStatus != NamePlaceSearchStatus.idle;
    return [
      Semantics(
        header: true,
        child: Text(
          l10n.namePlaceByHandHeading,
          style: theme.textTheme.titleMedium,
        ),
      ),
      const SizedBox(height: 12),
      TextField(
        key: const ValueKey('namePlaceHandName'),
        controller: _handName,
        textInputAction: TextInputAction.next,
        textCapitalization: TextCapitalization.words,
        onChanged: controller.setHandName,
        decoration: InputDecoration(labelText: l10n.namePlaceNameLabel),
      ),
      const SizedBox(height: 12),
      TextField(
        key: const ValueKey('namePlaceStreet'),
        controller: _street,
        textInputAction: TextInputAction.search,
        onSubmitted: (_) => _searchStreets(),
        decoration: InputDecoration(
          prefixIcon: const Icon(Icons.signpost_outlined),
          labelText: l10n.namePlaceByHandStreetLabel,
        ),
      ),
      if (typed.length >= streetSearchMinLength && !searchedThis)
        ListTile(
          key: const ValueKey('namePlaceStreetSearch'),
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.travel_explore),
          title: Text(l10n.locationPickerStreetSearch(typed)),
          subtitle: Text(
            widget.services.streetSearchThroughBackend
                ? l10n.locationPickerStreetCaptionBackend
                : l10n.locationPickerStreetCaptionDirect,
          ),
          onTap: _searchStreets,
        ),
      ..._streetResults(context, l10n),
      Align(
        alignment: AlignmentDirectional.centerStart,
        child: TextButton(
          key: const ValueKey('namePlaceBackToList'),
          onPressed: controller.backToSearch,
          child: Text(l10n.namePlaceBackToList),
        ),
      ),
    ];
  }

  /// The street search's progress, failure, empty answer or streets.
  List<Widget> _streetResults(BuildContext context, AppLocalizations l10n) {
    final theme = Theme.of(context);
    final controller = _controller;
    switch (controller.streetStatus) {
      case NamePlaceSearchStatus.idle:
        return const <Widget>[];
      case NamePlaceSearchStatus.searching:
        return [_progress(l10n.locationPickerStreetSearching)];
      case NamePlaceSearchStatus.failed:
        final reason = controller.streetFailure;
        return [
          const SizedBox(height: 12),
          AppNotice.info(
            icon: Icons.error_outline,
            message: reason == null
                ? ''
                : placeSearchFailureMessage(reason, l10n),
            actions: [
              AppNoticeAction(
                label: l10n.actionRetry,
                onPressed: _searchStreets,
              ),
            ],
          ),
        ];
      case NamePlaceSearchStatus.done:
        if (controller.streets.isEmpty) {
          return [
            const SizedBox(height: 12),
            Text(
              l10n.locationPickerStreetNoMatch(
                controller.searchedStreetQuery ?? '',
              ),
              style: theme.textTheme.bodyMedium,
            ),
          ];
        }
        return [
          const SizedBox(height: 16),
          Semantics(
            header: true,
            child: Text(
              l10n.locationPickerStreetsHeading.toUpperCase(),
              style: theme.textTheme.labelSmall,
            ),
          ),
          const SizedBox(height: 10),
          for (final (index, street) in controller.streets.indexed) ...[
            _PlaceTile(
              key: ValueKey('namePlaceStreet-$index'),
              title: street.label,
              selected: controller.selectedStreet == street,
              onTap: () => controller.selectStreet(street),
            ),
            const SizedBox(height: 8),
          ],
        ];
    }
  }

  /// A line saying the picked place is being checked against the map, or
  /// already has a menu there; nothing otherwise.
  List<Widget> _existingNote(BuildContext context, AppLocalizations l10n) {
    final theme = Theme.of(context);
    final controller = _controller;
    switch (controller.existing) {
      case ExistingMenuStatus.unknown:
      case ExistingMenuStatus.notOnMap:
        return const <Widget>[];
      case ExistingMenuStatus.checking:
        return [
          const SizedBox(height: 8),
          Text(l10n.namePlaceCheckingMap, style: theme.textTheme.bodySmall),
        ];
      case ExistingMenuStatus.onMap:
        final since = controller.existingSince ?? DateTime.now();
        final localeTag = Localizations.localeOf(context).toLanguageTag();
        final date = DateFormat.yMMMM(localeTag).format(since.toLocal());
        return [
          const SizedBox(height: 10),
          Container(
            key: const ValueKey('namePlaceOnMapNote'),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: NeutralSurfaces.of(context).surface2,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Text(
              l10n.namePlaceOnMapNote(date),
              style: theme.textTheme.bodyMedium,
            ),
          ),
        ];
    }
  }

  /// What the step still needs before its button does anything (#793), or
  /// null when it is ready: a typed name or street is not a picked one.
  String? _missing(AppLocalizations l10n) {
    if (_controller.chosen != null) return null;
    if (_controller.mode == NamePlaceMode.search) {
      return l10n.namePlaceMissingPlace;
    }
    return _controller.handName.trim().isEmpty
        ? l10n.namePlaceMissingName
        : l10n.namePlaceMissingStreet;
  }

  /// The share tick, a failed share's reason, what is still missing, and
  /// the button.
  List<Widget> _shareSection(BuildContext context, AppLocalizations l10n) {
    final controller = _controller;
    final failure = controller.shareFailure;
    final missing = _missing(l10n);
    return [
      const SizedBox(height: 16),
      CheckboxListTile(
        key: const ValueKey('namePlaceShare'),
        value: controller.share,
        onChanged: controller.canShare
            ? (value) => controller.setShare(share: value ?? false)
            : null,
        controlAffinity: ListTileControlAffinity.leading,
        contentPadding: EdgeInsets.zero,
        title: Text(l10n.namePlaceShareLabel),
      ),
      if (!controller.canShare)
        AppNotice.info(message: l10n.namePlaceShareUnavailable),
      if (failure != null) ...[
        const SizedBox(height: 8),
        AppNotice.warning(message: placeShareFailureMessage(failure, l10n)),
      ],
      const SizedBox(height: 18),
      if (missing != null) ...[
        Text(
          missing,
          key: const ValueKey('namePlaceMissing'),
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const SizedBox(height: 8),
      ],
      FilledButton(
        key: const ValueKey('namePlaceSubmit'),
        onPressed: controller.canSubmit ? () => unawaited(_submit()) : null,
        child: controller.isSubmitting
            ? const SizedBox.square(
                dimension: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : Text(
                controller.share
                    ? l10n.namePlaceSubmitShare
                    : l10n.namePlaceSubmitKeep,
              ),
      ),
    ];
  }

  /// A small progress line saying [status].
  Widget _progress(String status) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 16),
    child: Row(
      children: [
        const SizedBox.square(
          dimension: 20,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
        const SizedBox(width: 16),
        Expanded(child: Text(status)),
      ],
    ),
  );
}

/// One place to pick, as the mockup draws it: the name over its address
/// in a rounded card, tinted green with a tick once picked.
class _PlaceTile extends StatelessWidget {
  const new({
    required this.title,
    required this.selected,
    required this.onTap,
    this.subtitle,
    super.key,
  });

  final String title;
  final String? subtitle;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final green = VerdictColors.of(context).green;
    final ambient = Directionality.of(context);
    final subtitle = this.subtitle;
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(14),
      side: selected
          ? BorderSide(color: green.rail, width: 1.5)
          : BorderSide(color: NeutralSurfaces.of(context).line2),
    );
    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        color: selected ? green.tint : theme.colorScheme.surface,
        shape: shape,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          customBorder: shape,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 64),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          title,
                          textDirection: contentDirection(title, ambient),
                          style: theme.textTheme.titleSmall?.copyWith(
                            color: selected ? green.ink : null,
                          ),
                        ),
                        if (subtitle != null) ...[
                          const SizedBox(height: 2),
                          Text(
                            subtitle,
                            textDirection: contentDirection(subtitle, ambient),
                            style: theme.textTheme.bodySmall,
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (selected) ...[
                    const SizedBox(width: 12),
                    Icon(Icons.check, color: green.ink),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
