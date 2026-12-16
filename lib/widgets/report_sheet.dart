// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/models/moderation.dart';
import 'package:ketoclub/services/community/report_client.dart';
import 'package:ketoclub/widgets/app_notice.dart';
import 'package:ketoclub/widgets/app_sheet.dart';
import 'package:ketoclub/widgets/moderation_copy.dart';

/// The report sheet's Send button.
const Key reportSendKey = ValueKey<String>('report-send');

/// Opens [ReportSheet], which sends its report through [send]; true when
/// the report was received.
///
/// A diner needs no account to report (issue #660): the backend limits
/// reports per install and keeps nothing about who sent one.
Future<bool> showReportSheet(
  BuildContext context, {
  required Future<ReportResult> Function(ReportReason reason) send,
}) async {
  final sent = await showKetoClubSheet<bool>(
    context: context,
    showDragHandle: true,
    builder: (_) => ReportSheet(send: send),
  );
  return sent ?? false;
}

/// Asks what is wrong (one [ReportReason]), sends the report once, and
/// says how it went (issue #660). Closes itself with true once the report
/// is received; a failure stays on the sheet, with its own words.
class ReportSheet extends StatefulWidget {
  /// The sheet sending through [send].
  const new({required this.send, super.key});

  /// Sends the report for the chosen reason: one request.
  final Future<ReportResult> Function(ReportReason reason) send;

  @override
  State<ReportSheet> createState() => _ReportSheetState();
}

class _ReportSheetState extends State<ReportSheet> {
  ReportReason? _reason;
  bool _sending = false;
  ReportFailureReason? _failure;

  Future<void> _send() async {
    final reason = _reason;
    if (reason == null || _sending) return;
    setState(() {
      _sending = true;
      _failure = null;
    });
    final result = await widget.send(reason);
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

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final failure = _failure;
    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          20,
          0,
          20,
          20 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Semantics(
              header: true,
              child: Text(
                l10n.reportSheetTitle,
                style: theme.textTheme.titleLarge,
              ),
            ),
            const SizedBox(height: 8),
            Text(l10n.reportSheetIntro, style: theme.textTheme.bodyMedium),
            const SizedBox(height: 8),
            RadioGroup<ReportReason>(
              groupValue: _reason,
              onChanged: (value) {
                if (_sending) return;
                setState(() => _reason = value);
              },
              child: Column(
                children: [
                  for (final reason in ReportReason.values)
                    RadioListTile<ReportReason>(
                      key: ValueKey<String>('report-reason-${reason.name}'),
                      value: reason,
                      contentPadding: EdgeInsets.zero,
                      title: Text(reportReasonLabel(l10n, reason)),
                    ),
                ],
              ),
            ),
            if (failure != null) ...[
              const SizedBox(height: 8),
              AppNotice.info(
                icon: Icons.error_outline,
                message: reportFailureCopy(l10n, failure),
              ),
            ],
            const SizedBox(height: 16),
            FilledButton(
              key: reportSendKey,
              onPressed: _reason == null || _sending ? null : _send,
              child: Text(l10n.reportSend),
            ),
          ],
        ),
      ),
    );
  }
}
