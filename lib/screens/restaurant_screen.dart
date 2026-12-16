import 'dart:async';

// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/models/restaurant.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/state/restaurant_page_controller.dart';
import 'package:ketoclub/theme/app_typography.dart';
import 'package:ketoclub/widgets/app_notice.dart';
import 'package:ketoclub/widgets/content_width.dart';
import 'package:ketoclub/widgets/keto_loader.dart';
import 'package:ketoclub/widgets/map_pin.dart';
import 'package:ketoclub/widgets/restaurant_card.dart';
import 'package:provider/provider.dart';

/// A restaurant's page (the read-only part of issue #661,
/// `RestaurantPage.dc.html`): its name, place and source, its keto score
/// from the menu, the food-only counts, and "Open the full menu".
///
/// Read from KetoClub's backend (its one-restaurant read);
/// [hint], the restaurant as the map showed it, fills the header while
/// that read is on its way. The tips, diners' rating, likes and
/// confirmed dishes of the mockup are not here: they need a community
/// backend that does not exist yet.
class RestaurantScreen extends StatefulWidget {
  /// Creates the page of the restaurant [ref] names.
  const new({required this.ref, this.hint, super.key});

  /// The restaurant.
  final VenueRef ref;

  /// The restaurant as its opener showed it, or null on a deep link.
  final Restaurant? hint;

  @override
  State<RestaurantScreen> createState() => _RestaurantScreenState();
}

class _RestaurantScreenState extends State<RestaurantScreen> {
  bool _opening = false;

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
      await openRestaurantMenu(context, restaurant, controller.prepareMenu);
    } finally {
      if (mounted) setState(() => _opening = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final controller = context.watch<RestaurantPageController>();
    final detail = controller.detail;
    final restaurant = detail?.restaurant ?? widget.hint;
    final failure = controller.failure;
    final dishCount = detail?.restaurant.dishCount;
    final lastSeenAt = detail?.restaurant.lastSeenAt;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          restaurant == null
              ? l10n.mapRestaurantTitle
              : restaurantName(restaurant, l10n),
        ),
      ),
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
                  RestaurantScoreBox(score: restaurant.score, large: true),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      restaurant.score == null
                          ? l10n.mapRestaurantNoAnalysis
                          : l10n.mapRestaurantScoreCaption,
                      style: theme.textTheme.bodyMedium,
                    ),
                  ),
                ],
              ),
              if (restaurant.counts != null) ...[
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
                RestaurantCountTiles(counts: restaurant.counts),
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
                message: restaurantMapFailureCopy(failure, l10n),
                actions: [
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
            ],
          ],
        ),
      ),
    );
  }
}
