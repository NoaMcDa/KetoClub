// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/models/place.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/services/storage/settings_store.dart';
import 'package:ketoclub/state/my_places_controller.dart';
import 'package:ketoclub/state/saved_controller.dart';
import 'package:ketoclub/theme/verdict_colors.dart';
import 'package:ketoclub/utils/remembered_line.dart';
import 'package:ketoclub/widgets/content_direction.dart';
import 'package:ketoclub/widgets/control_semantics.dart';
import 'package:ketoclub/widgets/diet_preferences_scope.dart';
import 'package:ketoclub/widgets/keto_score_badge.dart';
import 'package:ketoclub/widgets/menu_name_copy.dart';
import 'package:provider/provider.dart';

/// Opens the menu [ref], named [name] in [city] when they are known.
typedef OpenPlace = void Function(VenueRef ref, String? name, String? city);

/// The views of the My places tab (issue #655), in the order of its chips.
enum MyPlacesView {
  /// The restaurants the person liked, and the dishes that did not work.
  liked,

  /// The dishes that worked.
  dishes,

  /// The menus opened on this device: the Recent list, unchanged.
  recent,
}

/// The view the My places tab opens on (issue #655): the liked places
/// when there are any, else the dishes that worked, else the liked view
/// when only a dish that did not work is kept, else Recent, so a person
/// who keeps nothing yet sees the list they always saw.
MyPlacesView defaultMyPlacesView(MyPlacesController places) {
  if (places.liked.isNotEmpty) return MyPlacesView.liked;
  if (places.worked.isNotEmpty) return MyPlacesView.dishes;
  if (places.didNotWork.isNotEmpty) return MyPlacesView.liked;
  return MyPlacesView.recent;
}

/// The row of chips that picks a [MyPlacesView]: Liked, Dishes that
/// worked, Recent. Scrolls sideways when it does not fit.
class MyPlacesChips extends StatelessWidget {
  /// Creates the chip row with [selected] on.
  const new({required this.selected, required this.onSelected, super.key});

  /// The view shown.
  final MyPlacesView selected;

  /// Called with the view a chip stands for when it is tapped.
  final ValueChanged<MyPlacesView> onSelected;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    Widget chip(MyPlacesView view, String label) => ControlSemantics(
      selected: selected == view,
      label: label,
      onTap: () => onSelected(view),
      child: ChoiceChip(
        key: ValueKey<MyPlacesView>(view),
        label: Text(label),
        selected: selected == view,
        showCheckmark: false,
        onSelected: (_) => onSelected(view),
      ),
    );
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          chip(MyPlacesView.liked, l10n.myPlacesChipLiked),
          const SizedBox(width: 8),
          chip(MyPlacesView.dishes, l10n.myPlacesChipDishes),
          const SizedBox(width: 8),
          chip(MyPlacesView.recent, l10n.myPlacesChipRecent),
        ],
      ),
    );
  }
}

/// The small uppercase heading over a group of rows, as the mockup draws
/// "LIKED, 4 PLACES".
class _SectionHeading extends StatelessWidget {
  const new(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 18, bottom: 10),
      child: Semantics(
        header: true,
        child: Text(
          text.toUpperCase(),
          style: theme.textTheme.labelSmall?.copyWith(
            fontWeight: FontWeight.w800,
            letterSpacing: 0.9,
          ),
        ),
      ),
    );
  }
}

/// A line of text that is empty-state copy for a view with nothing in it.
class _EmptyNote extends StatelessWidget {
  const new(this.text);

  final String text;

  @override
  Widget build(BuildContext context) =>
      Text(text, style: Theme.of(context).textTheme.bodyMedium);
}

/// The Liked view (issue #655, the `MyPlaces` mockup): the liked
/// restaurants, most recently liked first, each with its score, city,
/// visits and the usual order or the dish that last worked there; then
/// the dishes that did not work.
class MyPlacesLikedList extends StatelessWidget {
  /// Creates the Liked view over [places].
  const new({required this.places, required this.onOpen, super.key});

  /// The tab's lists.
  final MyPlacesController places;

  /// Opens a liked restaurant's menu.
  final OpenPlace onOpen;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final liked = places.liked;
    final didNotWork = places.didNotWork;
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
      children: [
        _SectionHeading(l10n.myPlacesLikedHeading(liked.length)),
        if (liked.isEmpty) _EmptyNote(l10n.myPlacesLikedEmpty),
        for (final place in liked) ...[
          _LikedPlaceCard(place: place, onOpen: onOpen),
          const SizedBox(height: 10),
        ],
        if (didNotWork.isNotEmpty) ...[
          _SectionHeading(l10n.myPlacesDidNotWorkHeading),
          for (final dish in didNotWork) ...[
            _DishCard(dish: dish, onOpen: onOpen),
            const SizedBox(height: 8),
          ],
        ],
      ],
    );
  }
}

/// The "Dishes that worked" view (issue #655): every dish the person
/// marked as having worked, most recent first, with the restaurant and
/// what they said to the waiter.
class MyPlacesDishesList extends StatelessWidget {
  /// Creates the dishes view over [places].
  const new({required this.places, required this.onOpen, super.key});

  /// The tab's lists.
  final MyPlacesController places;

  /// Opens a dish's restaurant's menu.
  final OpenPlace onOpen;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final worked = places.worked;
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
      children: [
        _SectionHeading(l10n.myPlacesWorkedHeading(worked.length)),
        if (worked.isEmpty) _EmptyNote(l10n.myPlacesDishesEmpty),
        for (final dish in worked) ...[
          _DishCard(dish: dish, onOpen: onOpen),
          const SizedBox(height: 8),
        ],
      ],
    );
  }
}

/// The name a remembered place is shown under ([menuName]): its own,
/// else its address or platform reference, as the Recent list names it;
/// a restaurant the map opened by its place, "Unnamed restaurant" as its
/// pin is (issue #722). A pasted or scanned menu with no name goes by its
/// first dishes, or by what it is, while the Recent list still has it as
/// [recent].
String _placeTitle(
  VenueRef ref,
  String? name,
  AppLocalizations l10n, {
  RecentEntry? recent,
}) {
  final unnamed = name == null || name.trim().isEmpty;
  if (unnamed && ref.source == MenuSource.scan && !isPlaceRef(ref)) {
    return recent == null
        ? l10n.myPlacesUnknownPlace
        : menuName(
            ref,
            l10n,
            name: recent.venueName,
            firstDishNames: recent.firstDishNames,
            dishCount: recent.dishCount,
            origin: recent.scanOrigin,
          );
  }
  return menuName(ref, l10n, name: name);
}

/// The Recent list's row for the menu [ref], or null when it has none.
RecentEntry? _watchRecent(BuildContext context, VenueRef ref) =>
    context.select<SavedController, RecentEntry?>(
      (saved) => saved.entries.where((entry) => entry.ref == ref).firstOrNull,
    );

/// A card that opens a menu when tapped, announced as one button.
class _TappableCard extends StatelessWidget {
  const new({required this.label, required this.onTap, required this.child});

  final String label;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return ControlSemantics(
      container: true,
      label: label,
      onTap: onTap,
      child: Card(
        margin: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(padding: const EdgeInsets.all(14), child: child),
        ),
      ),
    );
  }
}

/// One liked restaurant: its score, name, city and visits, and its usual
/// order or the dish that last worked there, by name, with what was said to
/// the waiter or a word that the preferences were others then (#934).
class _LikedPlaceCard extends StatelessWidget {
  const new({required this.place, required this.onOpen});

  final LikedPlace place;
  final OpenPlace onOpen;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final ambient = Directionality.of(context);
    final green = VerdictColors.of(context).green;
    final recent = _watchRecent(context, place.ref);
    final title = _placeTitle(place.ref, place.name, l10n, recent: recent);
    final usual = place.memory.usual;
    final worked = place.memory.lastWorked;
    final chosen = watchDietPreferences(context);
    final order = usual != null
        ? (name: usual.dishName, line: usual.waiterLine, of: usual.preferences)
        : worked != null
        ? (name: worked.name, line: worked.waiterLine, of: worked.preferences)
        : null;
    final highlight = order == null
        ? null
        : usual != null
        ? l10n.myPlacesUsualLine(isolateContent(order.name, ambient))
        : l10n.myPlacesWorkedLine(isolateContent(order.name, ambient));
    // The menu is not read here, so a line written under other preferences
    // has no verdict to replace it: the card says so instead (#934).
    final remembered = order == null
        ? null
        : rememberedOrder(
            line: order.line,
            writtenFor: order.of,
            now: chosen ?? AppSettings.defaultDietProfiles,
            verdict: null,
          );
    final line = remembered?.line;
    final otherPreferences = remembered != null && !remembered.safe
        ? l10n.myPlacesLastTimeOtherPreferences
        : null;
    final details = <String>[
      ?place.city,
      if (place.visits case final visits?) l10n.myPlacesVisits(visits),
    ].join(' · ');
    // Keto's score, as the Recent list shows it for the same menu (D82), and
    // the visit's for one it does not list. No number under any other
    // preferences (D64).
    final score = chosen != null
        ? null
        : recent == null
        ? place.score
        : recent.score;
    final label = [
      title,
      if (details.isNotEmpty) details,
      ?highlight,
      ?line,
      ?otherPreferences,
    ];
    return _TappableCard(
      label: label.join('. '),
      onTap: () => onOpen(place.ref, place.name, place.city),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: double.infinity,
                  child: Text(
                    title,
                    textDirection: contentDirection(title, ambient),
                    textAlign: TextAlign.start,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                if (details.isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Text(details, style: theme.textTheme.bodySmall),
                ],
                if (highlight != null) ...[
                  const SizedBox(height: 3),
                  Text(
                    highlight,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: green.ink,
                    ),
                  ),
                ],
                if (line != null) ...[
                  const SizedBox(height: 3),
                  SizedBox(
                    width: double.infinity,
                    child: Text(
                      line,
                      textDirection: contentDirection(line, ambient),
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: green.ink,
                        fontStyle: FontStyle.italic,
                      ),
                    ),
                  ),
                ],
                if (otherPreferences != null) ...[
                  const SizedBox(height: 3),
                  Text(otherPreferences, style: theme.textTheme.bodySmall),
                ],
              ],
            ),
          ),
          if (score != null) ...[
            const SizedBox(width: 10),
            KetoScoreBadge(score: score, inline: true),
          ],
        ],
      ),
    );
  }
}

/// One remembered dish: its name, its restaurant, and what the person
/// said to the waiter or noted for themselves.
class _DishCard extends StatelessWidget {
  const new({required this.dish, required this.onOpen});

  final RememberedDish dish;
  final OpenPlace onOpen;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final ambient = Directionality.of(context);
    final memory = dish.dish;
    final place = _placeTitle(
      dish.place,
      dish.placeName,
      l10n,
      recent: _watchRecent(context, dish.place),
    );
    final line = memory.waiterLine;
    final note = memory.note;
    final said = line == null ? null : l10n.myPlacesSaidToWaiter(line);
    final noted = note == null ? null : l10n.myPlacesNoteLine(note);
    return _TappableCard(
      label: [memory.name, place, ?said, ?noted].join('. '),
      onTap: () => onOpen(dish.place, dish.placeName, null),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  memory.name,
                  textDirection: contentDirection(memory.name, ambient),
                  textAlign: TextAlign.start,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Flexible(
                child: Text(
                  place,
                  textAlign: TextAlign.end,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall,
                ),
              ),
            ],
          ),
          if (said != null) ...[
            const SizedBox(height: 6),
            Text(said, style: theme.textTheme.bodyMedium),
          ],
          if (noted != null) ...[
            const SizedBox(height: 4),
            Text(noted, style: theme.textTheme.bodySmall),
          ],
        ],
      ),
    );
  }
}
