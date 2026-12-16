import 'dart:async';

// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/models/suggestion.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/services/community/report_client.dart';
import 'package:ketoclub/services/community/suggestion_client.dart';
import 'package:ketoclub/widgets/app_notice.dart';
import 'package:ketoclub/widgets/report_sheet.dart';

/// The key of the report action under the approved waiter line [id].
Key suggestedLineReportKey(String id) =>
    ValueKey<String>('suggested-line-report-$id');

/// What approved suggestions show about one restaurant (issue #662): the
/// diners' waiter lines, each with its dish and author and a way to
/// report it, and a notice when diners said the menu is out of date
/// since it was last uploaded.
///
/// Reads once, through [client], when it is first built; shows nothing
/// while reading, when there is nothing, and when the read fails: the rest
/// of the page does not depend on it.
class RestaurantSuggestionsSection extends StatefulWidget {
  /// The section for [restaurant].
  const new({
    required this.restaurant,
    required this.client,
    this.reportClient = const NoReportClient(),
    super.key,
  });

  /// The restaurant, as the backend stores it.
  final VenueRef restaurant;

  /// Reads what is shown.
  final SuggestionClient client;

  /// Reports a line; [NoReportClient] hides the action.
  final ReportClient reportClient;

  @override
  State<RestaurantSuggestionsSection> createState() =>
      _RestaurantSuggestionsSectionState();
}

class _RestaurantSuggestionsSectionState
    extends State<RestaurantSuggestionsSection> {
  RestaurantSuggestions _shown = RestaurantSuggestions.none;

  @override
  void initState() {
    super.initState();
    unawaited(_read());
  }

  Future<void> _read() async {
    final result = await widget.client.shownFor(widget.restaurant);
    if (!mounted) return;
    if (result case SuggestionDone(:final value)) {
      setState(() => _shown = value);
    }
  }

  Future<void> _report(SuggestedWaiterLine line) async {
    final l10n = AppLocalizations.of(context)!;
    final messenger = ScaffoldMessenger.of(context);
    final sent = await showReportSheet(
      context,
      send: (reason) => widget.reportClient.reportContribution(line.id, reason),
    );
    if (sent) {
      messenger.showSnackBar(SnackBar(content: Text(l10n.reportSent)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final shown = _shown;
    if (shown.isEmpty) return const SizedBox.shrink();
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final since = shown.outdatedSince;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (since != null) ...[
          const SizedBox(height: 16),
          AppNotice.info(
            icon: Icons.update,
            message: l10n.suggestedOutdated(
              DateFormat.yMMMd(l10n.localeName).format(since.toLocal()),
            ),
          ),
        ],
        if (shown.waiterLines.isNotEmpty) ...[
          const SizedBox(height: 20),
          Semantics(
            header: true,
            child: Text(
              l10n.suggestedLinesHeading.toUpperCase(),
              style: theme.textTheme.labelSmall?.copyWith(
                fontSize: 12,
                letterSpacing: 0.6,
              ),
            ),
          ),
          const SizedBox(height: 8),
          for (final line in shown.waiterLines)
            Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(16, 12, 8, 4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(line.text, style: theme.textTheme.bodyLarge),
                    const SizedBox(height: 4),
                    Text(
                      line.author == null
                          ? l10n.suggestedLineAnonymous(line.dishName)
                          : l10n.suggestedLineBy(line.dishName, line.author!),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    if (widget.reportClient.isConfigured)
                      Align(
                        alignment: AlignmentDirectional.centerEnd,
                        child: TextButton.icon(
                          key: suggestedLineReportKey(line.id),
                          onPressed: () => _report(line),
                          icon: const Icon(Icons.flag_outlined, size: 18),
                          label: Text(l10n.reportLineAction),
                        ),
                      ),
                  ],
                ),
              ),
            ),
        ],
      ],
    );
  }
}
