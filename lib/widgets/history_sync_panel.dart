import 'dart:async';

// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/state/account_controller.dart';
import 'package:ketoclub/state/history_sync_controller.dart';
import 'package:ketoclub/theme/verdict_colors.dart';
import 'package:ketoclub/utils/premium_gates.dart';
import 'package:ketoclub/widgets/account_failure_copy.dart';
import 'package:ketoclub/widgets/app_sheet.dart';
import 'package:ketoclub/widgets/premium_gate.dart';
import 'package:provider/provider.dart';

/// The "Sync between my devices" switch.
const Key historySyncSwitchKey = ValueKey<String>('history-sync-switch');

/// The dialog's "Turn off", which keeps the account's copy.
const Key historySyncOffKey = ValueKey<String>('history-sync-off');

/// The dialog's button that deletes the account's copy.
const Key historySyncDeleteKey = ValueKey<String>('history-sync-delete');

/// The row that deletes the account's copy while the sync is off here.
const Key historySyncDeleteRowKey = ValueKey<String>('history-sync-delete-row');

/// What the person chose in a dialog of [HistorySyncPanel].
enum _Choice { turnOff, deleteCopy }

/// The history sync in Settings' Account group (architecture.md D104, issue
/// #658): a switch that says what is sent before it is turned on, how the
/// last sync went, and a way to delete the account's copy.
///
/// Shown to a signed-in person only. Signed out, a device with the sync on
/// says that it waits. Nothing at all in a build that does not offer it,
/// which has no [HistorySyncController] above.
class HistorySyncPanel extends StatefulWidget {
  /// The panel, over the [HistorySyncController] and [AccountController]
  /// above it.
  const new({super.key});

  @override
  State<HistorySyncPanel> createState() => _HistorySyncPanelState();
}

class _HistorySyncPanelState extends State<HistorySyncPanel> {
  bool _copyDeleted = false;

  Future<void> _turnOn(HistorySyncController sync) async {
    setState(() => _copyDeleted = false);
    final allowed = await passPremiumGate(
      context,
      PremiumFeature.syncedHistory,
      locks: PremiumGates.locksSync,
    );
    if (allowed) await sync.turnOn();
  }

  Future<void> _askTurnOff(HistorySyncController sync) async {
    final l10n = AppLocalizations.of(context)!;
    final choice = await _ask(
      title: l10n.historySyncOffTitle,
      body: l10n.historySyncOffBody,
      offersTurnOff: true,
      delete: l10n.historySyncOffDeleteAction,
    );
    await _act(sync, choice);
  }

  Future<void> _askDelete(HistorySyncController sync) async {
    final l10n = AppLocalizations.of(context)!;
    final choice = await _ask(
      title: l10n.historySyncDeleteCopyTitle,
      body: l10n.historySyncDeleteCopyBody,
      offersTurnOff: false,
      delete: l10n.accountDeleteConfirmAction,
    );
    await _act(sync, choice);
  }

  Future<void> _act(HistorySyncController sync, _Choice? choice) async {
    if (choice == null || !mounted) return;
    final deletes = choice == _Choice.deleteCopy;
    final failure = await sync.turnOff(deleteCopy: deletes);
    if (mounted) setState(() => _copyDeleted = deletes && failure == null);
  }

  Future<_Choice?> _ask({
    required String title,
    required String body,
    required bool offersTurnOff,
    required String delete,
  }) => showDialog<_Choice>(
    context: context,
    traversalEdgeBehavior: kModalTraversalEdgeBehavior,
    builder: (dialogContext) {
      final l10n = AppLocalizations.of(dialogContext)!;
      final colors = Theme.of(dialogContext).colorScheme;
      return AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(l10n.actionCancel),
          ),
          if (offersTurnOff)
            TextButton(
              key: historySyncOffKey,
              onPressed: () => Navigator.pop(dialogContext, _Choice.turnOff),
              child: Text(l10n.historySyncOffAction),
            ),
          // Destructive: the error colour, never the primary green.
          FilledButton(
            key: historySyncDeleteKey,
            style: FilledButton.styleFrom(
              backgroundColor: colors.error,
              foregroundColor: colors.onError,
            ),
            onPressed: () => Navigator.pop(dialogContext, _Choice.deleteCopy),
            child: Text(delete),
          ),
        ],
      );
    },
  );

  @override
  Widget build(BuildContext context) {
    final sync = context.watch<HistorySyncController?>();
    if (sync == null) return const SizedBox.shrink();
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    if (!context.watch<AccountController>().isSignedIn) {
      return sync.isOn
          ? _line(Text(l10n.historySyncPaused))
          : const SizedBox.shrink();
    }
    final failure = sync.failure;
    final red = VerdictColors.of(context).red.ink;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Divider(height: 1),
        SwitchListTile(
          key: historySyncSwitchKey,
          title: Text(l10n.historySyncTitle),
          subtitle: Text(l10n.historySyncWhat),
          value: sync.isOn,
          onChanged: sync.isBusy
              ? null
              : (on) => unawaited(on ? _turnOn(sync) : _askTurnOff(sync)),
        ),
        Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(16, 0, 16, 8),
          child: Text(
            l10n.historySyncMedical,
            style: theme.textTheme.bodySmall,
          ),
        ),
        if (sync.isBusy)
          _line(Text(l10n.historySyncWorking))
        else if (failure != null)
          _line(
            Text(
              accountFailureCopy(l10n, failure),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.error,
              ),
            ),
          )
        else if (_copyDeleted)
          _line(Text(l10n.historySyncCopyDeleted))
        else if (sync.isUpToDate)
          _line(Text(l10n.historySyncDone)),
        if (!sync.isOn)
          ListTile(
            key: historySyncDeleteRowKey,
            title: Text(
              l10n.historySyncDeleteCopy,
              style: TextStyle(color: red),
            ),
            enabled: !sync.isBusy,
            onTap: () => unawaited(_askDelete(sync)),
          ),
      ],
    );
  }

  static Widget _line(Widget child) => Padding(
    padding: const EdgeInsetsDirectional.fromSTEB(16, 0, 16, 8),
    child: Semantics(liveRegion: true, child: child),
  );
}
