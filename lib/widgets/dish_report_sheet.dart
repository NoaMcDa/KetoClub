// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/models/analysis.dart';
import 'package:ketoclub/models/dish_report.dart';
import 'package:ketoclub/services/community/report_client.dart';
import 'package:ketoclub/widgets/app_notice.dart';
import 'package:ketoclub/widgets/app_sheet.dart';
import 'package:ketoclub/widgets/content_direction.dart';
import 'package:ketoclub/widgets/dish_report_copy.dart';
import 'package:ketoclub/widgets/moderation_copy.dart';

/// The dish report sheet's Send button.
const Key dishReportSendKey = ValueKey<String>('dish-report-send');

/// Sends the chosen reason, and what the dish holds when it does not suit.
typedef SendDishReport = Future<ReportResult> Function(
  DishReportReason reason,
  Set<DishContent> contains,
);

/// Opens [DishReportSheet] for [row]; true when the report was received.
Future<bool> showDishReportSheet(
  BuildContext context, {
  required DishRow row,
  required SendDishReport send,
}) async {
  final sent = await showKetoClubSheet<bool>(
    context: context,
    showDragHandle: true,
    builder: (_) => DishReportSheet(row: row, send: send),
  );
  return sent ?? false;
}

/// "What is wrong here?" (issue #543, architecture.md D103): what a diner
/// says about a dish that was marked wrong. Choices only, with no text of
/// their own, so that a report holds nothing personal. Closes itself with
/// true once the report is received; a failure stays on the sheet.
class DishReportSheet extends StatefulWidget {
  /// The sheet for [row], sending through [send].
  const new({required this.row, required this.send, super.key});

  /// The dish, as the menu shows it.
  final DishRow row;

  /// Sends the report: one request.
  final SendDishReport send;

  @override
  State<DishReportSheet> createState() => _DishReportSheetState();
}

class _DishReportSheetState extends State<DishReportSheet> {
  DishReportReason? _reason;
  final Set<DishContent> _contains = <DishContent>{};
  bool _sending = false;
  ReportFailureReason? _failure;

  Future<void> _send() async {
    final reason = _reason;
    if (reason == null || _sending) return;
    setState(() {
      _sending = true;
      _failure = null;
    });
    final result = await widget.send(reason, <DishContent>{
      if (reason == DishReportReason.unsuitable) ..._contains,
    });
    if (!mounted) return;
    switch (result) {
      case ReportSent():
        Navigator.of(context).pop(true);
      case ReportFailed(reason: final failure):
        setState(() {
          _sending = false;
          _failure = failure;
        });
    }
  }

  void _toggle(DishContent content) {
    if (_sending) return;
    setState(() {
      if (!_contains.remove(content)) _contains.add(content);
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final failure = _failure;
    final verdict = widget.row.analysis?.verdict;
    final name = widget.row.dish.name;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsetsDirectional.fromSTEB(20, 0, 20, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Semantics(
              header: true,
              child: Text(
                l10n.dishReportTitle,
                style: theme.textTheme.titleLarge,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              name,
              textDirection: contentDirection(name, Directionality.of(context)),
              textAlign: TextAlign.start,
              style: theme.textTheme.titleSmall,
            ),
            Text(
              l10n.dishReportShown(dishShownLabel(l10n, verdict)),
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 8),
            RadioGroup<DishReportReason>(
              groupValue: _reason,
              onChanged: (value) {
                if (_sending) return;
                setState(() => _reason = value);
              },
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final reason in dishReportReasonsFor(verdict)) ...[
                    RadioListTile<DishReportReason>(
                      key: ValueKey<String>('dish-report-${reason.name}'),
                      value: reason,
                      contentPadding: EdgeInsets.zero,
                      title: Text(dishReportReasonLabel(l10n, reason)),
                    ),
                    if (reason == DishReportReason.unsuitable &&
                        _reason == reason)
                      _ContentChoice(chosen: _contains, onToggle: _toggle),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 8),
            Text(l10n.dishReportPrivacy, style: theme.textTheme.bodySmall),
            if (failure != null) ...[
              const SizedBox(height: 8),
              AppNotice.info(
                icon: Icons.error_outline,
                message: reportFailureCopy(l10n, failure),
              ),
            ],
            const SizedBox(height: 16),
            FilledButton(
              key: dishReportSendKey,
              onPressed: _reason == null || _sending ? null : _send,
              child: Text(l10n.reportSend),
            ),
          ],
        ),
      ),
    );
  }
}

/// "What is in it?": what an unsuitable dish holds, any number, or none.
class _ContentChoice extends StatelessWidget {
  const new({required this.chosen, required this.onToggle});

  final Set<DishContent> chosen;
  final ValueChanged<DishContent> onToggle;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Padding(
      padding: const EdgeInsetsDirectional.only(start: 16, bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            l10n.dishReportContains,
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final content in DishContent.values)
                FilterChip(
                  key: ValueKey<String>('dish-content-${content.name}'),
                  label: Text(dishContentLabel(l10n, content)),
                  selected: chosen.contains(content),
                  onSelected: (_) => onToggle(content),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
