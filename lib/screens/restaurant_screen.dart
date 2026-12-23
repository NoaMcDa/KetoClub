import 'dart:async';

// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/models/restaurant.dart';
import 'package:ketoclub/models/suggestion.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/services/community/report_client.dart';
import 'package:ketoclub/services/community/suggestion_client.dart';
import 'package:ketoclub/services/restaurant/restaurant_map_service.dart';
import 'package:ketoclub/state/restaurant_page_controller.dart';
import 'package:ketoclub/theme/app_typography.dart';
import 'package:ketoclub/widgets/app_notice.dart';
import 'package:ketoclub/widgets/content_width.dart';
import 'package:ketoclub/widgets/diet_preferences_scope.dart';
import 'package:ketoclub/widgets/keto_loader.dart';
import 'package:ketoclub/widgets/map_pin.dart';
import 'package:ketoclub/widgets/report_sheet.dart';
import 'package:ketoclub/widgets/restaurant_card.dart';
import 'package:ketoclub/widgets/restaurant_suggestions_section.dart';
import 'package:ketoclub/widgets/route_title.dart';
import 'package:ketoclub/widgets/sign_in_sheet.dart';
import 'package:ketoclub/widgets/suggest_sheet.dart';
import 'package:provider/provider.dart';

/// The restaurant page's "Report this restaurant" action (issue #660).
const Key restaurantReportKey = ValueKey<String>('restaurant-report');

/// The restaurant page's "Suggest a change" action (issue #662).
const Key restaurantSuggestKey = ValueKey<String>('restaurant-suggest');

/// A restaurant's page (the read-only part of issue #661,
/// `RestaurantPage.dc.html`): its name, place and source, its keto score
/// from the menu, the food-only counts, and "Open the full menu".
///
/// Read from Komeet's backend (its one-restaurant read);
/// [hint], the restaurant as the map showed it, fills the header while
/// that read is on its way. The tips, diners' rating, likes and
/// confirmed dishes of the mockup are not here: they need a community
/// backend that does not exist yet.
///
/// Once the restaurant is read, a build with a backend offers "Report this
/// restaurant" through [reportClient] (issue #660): the report joins the
/// owner's review queue and the restaurant stays on the map until the owner
/// decides. With [suggestionClient] it also shows what approved suggestions
/// say about it, and offers "Suggest a change" (issue #662): a better
/// waiter line, an out-of-date menu, or a wrong name or place, sent only
/// once someone is signed in.
class RestaurantScreen extends StatefulWidget {
  /// Creates the page of the restaurant [ref] names.
  const new({
    required this.ref,
    this.hint,
    this.reportClient = const NoReportClient(),
    this.suggestionClient = const NoSuggestionClient(),
    super.key,
  });

  /// The restaurant.
  final VenueRef ref;

  /// The restaurant as its opener showed it, or null on a deep link.
  final Restaurant? hint;

  /// Sends a report of the restaurant; [NoReportClient] hides the action.
  final ReportClient reportClient;

  /// Reads and sends suggestions; [NoSuggestionClient] hides both.
  final SuggestionClient suggestionClient;

  @override
  State<RestaurantScreen> createState() => _RestaurantScreenState();
}

class _RestaurantScreenState extends State<RestaurantScreen> {
  bool _opening = false;

  /// Whether no other route covers the page.
  bool _onTop = true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final onTop = ModalRoute.isCurrentOf(context) ?? true;
    // Back from the menu, which may have just been judged (issue #779).
    if (onTop && !_onTop) {
      unawaited(context.read<RestaurantPageController>().refreshJudgedHere());
    }
    _onTop = onTop;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        unawaited(context.read<RestaurantPageController>().load(widget.ref));
      }
    });
  }

  Future<void> _openMenu(
    RestaurantPageController controller,
    Restaurant restaurant,
  ) async {
    if (_opening) return;
    setState(() => _opening = true);
    try {
      await openRestaurantMenu(
        context,
        restaurant,
        controller.prepareMenu,
        onRetry: () {
          if (mounted) unawaited(_openMenu(controller, restaurant));
        },
      );
    } finally {
      if (mounted) setState(() => _opening = false);
    }
  }

  Future<void> _report(VenueRef ref) async {
    final l10n = AppLocalizations.of(context)!;
    final messenger = ScaffoldMessenger.of(context);
    final sent = await showReportSheet(
      context,
      send: (reason) => widget.reportClient.reportRestaurant(ref, reason),
    );
    if (sent) {
      messenger.showSnackBar(SnackBar(content: Text(l10n.reportSent)));
    }
  }

  Future<void> _suggest(RestaurantDetail detail) async {
    final l10n = AppLocalizations.of(context)!;
    final messenger = ScaffoldMessenger.of(context);
    if (!await requireAccount(context) || !mounted) return;
    final restaurant = detail.restaurant;
    final sent = await showSuggestSheet(
      context,
      kinds: const <SuggestionKind>[
        SuggestionKind.waiterLine,
        SuggestionKind.outdatedMenu,
        SuggestionKind.placeCorrection,
      ],
      subject: SuggestionSubject(
        name: restaurant.name,
        address: restaurant.address,
        city: restaurant.city,
        menu: detail.menu,
      ),
      send: (kind, content) => widget.suggestionClient.submit(
        kind: kind,
        content: content,
        // The ref the backend read, as for a report.
        restaurant: restaurant.ref,
      ),
    );
    if (sent) {
      messenger.showSnackBar(SnackBar(content: Text(l10n.suggestSent)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final controller = context.watch<RestaurantPageController>();
    final detail = controller.detail;
    final read = detail?.restaurant ?? widget.hint;
    final restaurant = read == null ? null : controller.scored(read);
    final failure = controller.failure;
    final preferences = watchDietPreferences(context);
    final fit = preferences == null
        ? null
        : (controller.judgedHere ?? restaurant?.fit)?.countsFor(preferences);
    final dishCount = detail?.restaurant.dishCount;
    final lastSeenAt = detail?.restaurant.lastSeenAt;
    final page = Scaffold(
      // The name is the page's own heading, right below, and the tab's
      // title (issue #801).
      appBar: AppBar(title: Text(l10n.mapRestaurantTitle)),
      body: ContentWidth(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          children: [
            if (restaurant != null) ...[
              Semantics(
                header: true,
                child: Text(
                  restaurantName(restaurant, l10n),
                  style: AppTypography.displayStyle(
                    size: 32,
                    color: theme.colorScheme.onSurface,
                  ),
                ),
              ),
              const SizedBox(height: 4),
              Text(
                restaurantDetailsLine(restaurant, l10n),
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  if (preferences == null)
                    RestaurantScoreBox(score: restaurant.score, large: true)
                  else
                    RestaurantFitBox(percent: fit?.percent, large: true),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(switch (preferences) {
                      null when restaurant.score == null =>
                        l10n.mapRestaurantNoAnalysis,
                      null => l10n.mapRestaurantScoreCaption,
                      _ when fit == null => l10n.mapFitUnknownBody,
                      _ => l10n.mapFitCaption,
                    }, style: theme.textTheme.bodyMedium),
                  ),
                ],
              ),
              if (preferences == null
                  ? restaurant.counts != null
                  : fit != null) ...[
                const SizedBox(height: 20),
                Semantics(
                  header: true,
                  child: Text(
                    l10n.mapRestaurantCountsHeading.toUpperCase(),
                    style: theme.textTheme.labelSmall?.copyWith(
                      fontSize: 12,
                      letterSpacing: 0.6,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                if (preferences == null)
                  RestaurantCountTiles(counts: restaurant.counts)
                else
                  RestaurantFitDetails(fit: fit, preferences: preferences),
              ],
            ],
            if (controller.isLoading) ...[
              const SizedBox(height: 16),
              KetoLoaderStrip(status: l10n.mapRestaurantLoading, talk: false),
            ],
            if (failure != null) ...[
              const SizedBox(height: 16),
              AppNotice.info(
                icon: Icons.cloud_off_outlined,
                message: restaurantReadFailureCopy(failure, l10n),
                actions: [
                  // One that has left the map does not come back by asking
                  // again: a shared link to it needs a way on.
                  if (failure == RestaurantMapFailureReason.notFound)
                    AppNoticeAction(
                      label: l10n.notFoundAction,
                      onPressed: () =>
                          Navigator.of(context)
                              .pushNamedAndRemoveUntil('/', (_) => false),
                    )
                  else
                    AppNoticeAction(
                      label: l10n.actionRetry,
                      onPressed: controller.retry,
                    ),
                ],
              ),
            ],
            if (detail != null) ...[
              const SizedBox(height: 24),
              FilledButton(
                onPressed: _opening || detail.menu == null
                    ? null
                    : () => _openMenu(controller, detail.restaurant),
                child: Text(
                  // The one-restaurant read always says both; a map tile's
                  // pin (D48) says neither, and is never a detail.
                  dishCount == null
                      ? l10n.mapOpenMenu
                      : l10n.mapRestaurantOpenFullMenu(dishCount),
                ),
              ),
              if (lastSeenAt != null) ...[
                const SizedBox(height: 12),
                Text(
                  l10n.mapRestaurantUpdated(
                    DateFormat.yMMMd(l10n.localeName)
                        .format(lastSeenAt.toLocal()),
                  ),
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
              if (widget.suggestionClient.isConfigured) ...[
                RestaurantSuggestionsSection(
                  restaurant: detail.restaurant.ref,
                  client: widget.suggestionClient,
                  reportClient: widget.reportClient,
                ),
                const SizedBox(height: 8),
                Center(
                  child: TextButton.icon(
                    key: restaurantSuggestKey,
                    onPressed: () => _suggest(detail),
                    icon: const Icon(Icons.edit_note),
                    label: Text(l10n.suggestChangeAction),
                  ),
                ),
              ],
              if (widget.reportClient.isConfigured) ...[
                const SizedBox(height: 8),
                Center(
                  child: TextButton.icon(
                    key: restaurantReportKey,
                    // The ref the backend read, which names the source the
                    // restaurant is stored under (a place's menus may be
                    // filed under either the scan or the website source).
                    onPressed: () => _report(detail.restaurant.ref),
                    icon: const Icon(Icons.flag_outlined),
                    label: Text(l10n.reportRestaurantAction),
                  ),
                ),
              ],
            ],
          ],
        ),
      ),
    );
    return RouteTitle(
      page: restaurant == null
          ? l10n.mapRestaurantTitle
          : restaurantName(restaurant, l10n),
      child: page,
    );
  }
}
