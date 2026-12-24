import 'dart:async';

// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/models/moderation.dart';
import 'package:ketoclub/models/suggestion.dart';
import 'package:ketoclub/services/community/moderation_client.dart';
import 'package:ketoclub/state/moderation_controller.dart';
import 'package:ketoclub/widgets/app_notice.dart';
import 'package:ketoclub/widgets/content_width.dart';
import 'package:ketoclub/widgets/moderation_copy.dart';
import 'package:provider/provider.dart';

/// The route path of the owner's review queue (issue #660). Reached by
/// its address alone, or by a long press on Settings → About's version:
/// nothing in the app points at it.
const String moderationRoutePath = '/admin';

/// The operator token field.
const Key moderationTokenKey = ValueKey<String>('moderation-token');

/// The "Open the queue" button.
const Key moderationUnlockKey = ValueKey<String>('moderation-unlock');

/// The part of the queue's page that makes codes for passes.
const Key moderationPassCodesKey = ValueKey<String>('moderation-pass-codes');

/// The confirmation dialog's button.
const Key moderationConfirmKey = ValueKey<String>('moderation-confirm');

/// The owner's review queue (issue #660): what waits, the longest waiting
/// first, with its due time (the owner's 48 hours) and the actions that
/// decide it, and the log of every decision.
///
/// Shows nothing but the token form until the backend accepts a token:
/// the token is checked by the server, never by the app, and held in the
/// [ModerationController]'s memory alone.
class ModerationScreen extends StatefulWidget {
  /// The screen, over the [ModerationController] above it.
  const new({super.key});

  @override
  State<ModerationScreen> createState() => _ModerationScreenState();
}

class _ModerationScreenState extends State<ModerationScreen> {
  final TextEditingController _token = TextEditingController();
  bool _showLog = false;

  @override
  void dispose() {
    _token.dispose();
    super.dispose();
  }

  Future<void> _unlock(ModerationController controller) async {
    final token = _token.text;
    // The field never keeps the token once it is handed over.
    _token.clear();
    await controller.unlock(token);
  }

  void _toggleLog(ModerationController controller) {
    setState(() => _showLog = !_showLog);
    if (_showLog && controller.log == null) unawaited(controller.loadLog());
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final controller = context.watch<ModerationController>();
    final locked = controller.phase == ModerationPhase.locked;
    return Scaffold(
      appBar: ContentAppBar(
        appBar: AppBar(
          title: Text(l10n.moderationTitle),
          actions: locked
              ? null
              : [
                  IconButton(
                    tooltip: _showLog
                        ? l10n.moderationShowQueue
                        : l10n.moderationShowLog,
                    icon: Icon(_showLog ? Icons.inbox_outlined : Icons.history),
                    onPressed: () => _toggleLog(controller),
                  ),
                  IconButton(
                    tooltip: l10n.moderationRefresh,
                    icon: const Icon(Icons.refresh),
                    onPressed: () => unawaited(
                      _showLog ? controller.loadLog() : controller.refresh(),
                    ),
                  ),
                  IconButton(
                    tooltip: l10n.moderationLock,
                    icon: const Icon(Icons.lock_outline),
                    onPressed: () {
                      setState(() => _showLog = false);
                      controller.lock();
                    },
                  ),
                ],
        ),
      ),
      body: ContentWidth(
        child: locked
            ? _TokenForm(
                controller: _token,
                failure: controller.failure,
                onUnlock: () => _unlock(controller),
              )
            : _showLog
            ? _LogView(controller: controller)
            : _QueueView(controller: controller),
      ),
    );
  }
}

class _TokenForm extends StatelessWidget {
  const new({
    required this.controller,
    required this.failure,
    required this.onUnlock,
  });

  final TextEditingController controller;

  /// Why the last token was refused, or null.
  final ModerationFailureReason? failure;
  final VoidCallback onUnlock;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final reason = failure;
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
      children: [
        Text(l10n.moderationIntro),
        const SizedBox(height: 16),
        TextField(
          key: moderationTokenKey,
          controller: controller,
          obscureText: true,
          autocorrect: false,
          enableSuggestions: false,
          enableIMEPersonalizedLearning: false,
          decoration: InputDecoration(labelText: l10n.moderationTokenLabel),
          onSubmitted: (_) => onUnlock(),
        ),
        if (reason != null) ...[
          const SizedBox(height: 12),
          AppNotice.info(
            icon: Icons.error_outline,
            message: moderationFailureCopy(l10n, reason),
          ),
        ],
        const SizedBox(height: 16),
        FilledButton(
          key: moderationUnlockKey,
          onPressed: onUnlock,
          child: Text(l10n.moderationUnlock),
        ),
      ],
    );
  }
}

class _QueueView extends StatelessWidget {
  const new({required this.controller});

  final ModerationController controller;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final queue = controller.queue;
    final failure = controller.failure;
    final actionFailure = controller.actionFailure;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
      children: [
        if (queue != null)
          Wrap(
            spacing: 16,
            runSpacing: 4,
            children: [
              Text(l10n.moderationWaiting(queue.items.length)),
              Text(
                l10n.moderationOverdueCount(queue.overdueCount),
                style: queue.overdueCount > 0
                    ? TextStyle(color: theme.colorScheme.error)
                    : null,
              ),
              Text(l10n.moderationReviewWithin(queue.reviewHours)),
            ],
          ),
        if (controller.phase == ModerationPhase.loading) ...[
          const SizedBox(height: 16),
          const Center(child: CircularProgressIndicator()),
        ],
        if (failure != null && controller.phase == ModerationPhase.failed) ...[
          const SizedBox(height: 16),
          AppNotice.info(
            icon: Icons.cloud_off_outlined,
            message: moderationFailureCopy(l10n, failure),
            actions: [
              AppNoticeAction(
                label: l10n.actionRetry,
                onPressed: () => unawaited(controller.refresh()),
              ),
            ],
          ),
        ],
        if (actionFailure != null) ...[
          const SizedBox(height: 16),
          AppNotice.info(
            icon: Icons.error_outline,
            message: moderationFailureCopy(l10n, actionFailure),
          ),
        ],
        if (queue != null && queue.items.isEmpty) ...[
          const SizedBox(height: 24),
          Text(l10n.moderationEmpty, textAlign: TextAlign.center),
        ],
        if (queue != null)
          for (final item in queue.items)
            _QueueCard(
              key: ValueKey<String>('moderation-item-${item.id}'),
              item: item,
              busy: controller.isBusy(item.id),
              onReview: (action, note) =>
                  controller.review(item, action, note: note),
              onTrust: (trusted) =>
                  controller.setAuthorTrust(item, trusted: trusted),
            ),
        if (queue != null && queue.more) ...[
          const SizedBox(height: 12),
          Text(l10n.moderationMore, textAlign: TextAlign.center),
        ],
        if (queue != null) ...[
          _TrustedSection(controller: controller),
          _PassCodeSection(controller: controller),
        ],
      ],
    );
  }
}

class _QueueCard extends StatelessWidget {
  const new({
    required this.item,
    required this.busy,
    required this.onReview,
    required this.onTrust,
    super.key,
  });

  final ModerationItem item;
  final bool busy;
  final Future<bool> Function(ReviewAction action, String? note) onReview;

  /// Marks (true) or un-marks (false) the sender's account trusted (D62).
  final Future<bool> Function(bool trusted) onTrust;

  Future<void> _decide(BuildContext context, ReviewAction action) async {
    final l10n = AppLocalizations.of(context)!;
    final messenger = ScaffoldMessenger.of(context);
    final note = await showDialog<String>(
      context: context,
      builder: (_) => _ConfirmDialog(
        title: _label(l10n, action),
        // Keeping a flagged one changes nothing on the map (D63).
        warning: action != ReviewAction.approve || item.flagged
            ? null
            : item.isDishReport
            ? l10n.moderationUpholdNote
            : item.isRestaurantReport
            ? l10n.moderationTakeDownWarning
            : item.kind == SuggestionKind.placeCorrection.name
            ? l10n.moderationCorrectionWarning
            : item.kind == SuggestionKind.newRestaurant.name
            ? l10n.moderationNewRestaurantWarning
            : null,
      ),
    );
    if (note == null) return;
    final done = await onReview(action, note);
    if (done) {
      messenger.showSnackBar(SnackBar(content: Text(l10n.moderationDone)));
    }
  }

  String _label(AppLocalizations l10n, ReviewAction action) => switch (action) {
    ReviewAction.approve when item.isRestaurantReport =>
      l10n.moderationActionTakeDown,
    ReviewAction.approve when item.isDishReport => l10n.moderationActionUphold,
    ReviewAction.reject when item.isRestaurantReport || item.isDishReport =>
      l10n.moderationActionDismiss,
    ReviewAction.approve when item.flagged => l10n.moderationActionKeep,
    ReviewAction.approve => l10n.moderationActionApprove,
    ReviewAction.reject => l10n.moderationActionReject,
    ReviewAction.remove => l10n.moderationActionRemove,
    ReviewAction.edit => l10n.moderationActionEdit,
  };

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final when = DateFormat.yMMMd(l10n.localeName).add_Hm();
    final restaurant = item.restaurant;
    final name = item.text('name') ?? item.text('venue_name');
    final dishCount = item.content['dish_count'];
    final place = [
      item.text('address'),
      item.text('city'),
    ].whereType<String>().join(', ');
    final text = item.text('text');
    final dish = item.text('dish_name');
    final note = item.text('note');
    final link = item.text('link');
    String counted(
      Map<String, int> counts,
      String Function(AppLocalizations l10n, String wire) label,
    ) => counts.entries
        .map((entry) => '${label(l10n, entry.key)} (${entry.value})')
        .join(' · ');
    final reasons = counted(item.reportReasons, reportReasonWireLabel);
    final description = item.isDishReport ? item.text('description') : null;
    final shown = counted(item.counts('shown'), dishShownWireLabel);
    final contains = counted(item.counts('contains'), dishContentWireLabel);
    final author = item.author;
    return Card(
      margin: const EdgeInsets.only(top: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    moderationKindLabel(l10n, item.kind),
                    style: theme.textTheme.labelLarge,
                  ),
                ),
                if (item.overdue)
                  Text(
                    l10n.moderationOverdue,
                    style: theme.textTheme.labelLarge?.copyWith(
                      color: theme.colorScheme.error,
                    ),
                  ),
              ],
            ),
            if (name != null) ...[
              const SizedBox(height: 4),
              Text(name, style: theme.textTheme.titleMedium),
            ],
            if (place.isNotEmpty) Text(place),
            if (dishCount is int) Text(l10n.moderationDishCount(dishCount)),
            if (dish != null) ...[
              const SizedBox(height: 4),
              Text(
                l10n.moderationForDish(dish),
                style: theme.textTheme.titleSmall,
              ),
            ],
            if (description != null) Text(description),
            if (text != null) ...[
              const SizedBox(height: 4),
              Text(text, style: theme.textTheme.bodyLarge),
            ],
            if (note != null) ...[
              const SizedBox(height: 4),
              Text(note, style: theme.textTheme.bodyMedium),
            ],
            if (link != null) SelectableText(link),
            if (restaurant != null)
              SelectableText(
                restaurant.cacheKey,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            if (item.reports > 0) ...[
              const SizedBox(height: 8),
              Text(l10n.moderationReports(item.reports)),
              if (reasons.isNotEmpty) Text(reasons),
              if (shown.isNotEmpty) Text(l10n.moderationDishShown(shown)),
              if (contains.isNotEmpty)
                Text(l10n.moderationDishContains(contains)),
            ],
            if (item.flagged)
              Text(
                l10n.moderationStillShown,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.error,
                ),
              ),
            const SizedBox(height: 8),
            Text(
              author != null
                  ? l10n.moderationAuthor(author)
                  : item.fromAccount
                  ? l10n.moderationAuthorAnonymous
                  : l10n.moderationNoAccount,
              style: theme.textTheme.bodySmall,
            ),
            if (item.authorTrusted)
              Text(
                l10n.moderationTrusted,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.primary,
                ),
              ),
            Text(
              l10n.moderationWaitingSince(when.format(item.queuedAt.toLocal())),
              style: theme.textTheme.bodySmall,
            ),
            Text(
              l10n.moderationDue(when.format(item.dueAt.toLocal())),
              style: theme.textTheme.bodySmall?.copyWith(
                color: item.overdue ? theme.colorScheme.error : null,
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton(
                  key: ValueKey<String>('moderation-approve-${item.id}'),
                  onPressed: busy
                      ? null
                      : () => _decide(context, ReviewAction.approve),
                  child: Text(_label(l10n, ReviewAction.approve)),
                ),
                OutlinedButton(
                  key: ValueKey<String>('moderation-reject-${item.id}'),
                  onPressed: busy
                      ? null
                      : () => _decide(context, ReviewAction.reject),
                  child: Text(_label(l10n, ReviewAction.reject)),
                ),
                if (!item.isRestaurantReport && !item.isDishReport)
                  TextButton(
                    key: ValueKey<String>('moderation-remove-${item.id}'),
                    onPressed: busy
                        ? null
                        : () => _decide(context, ReviewAction.remove),
                    child: Text(_label(l10n, ReviewAction.remove)),
                  ),
                // D62: the owner marks a contributor trusted by hand.
                if (item.fromAccount)
                  TextButton(
                    key: ValueKey<String>('moderation-trust-${item.id}'),
                    onPressed: busy
                        ? null
                        : () => unawaited(onTrust(!item.authorTrusted)),
                    child: Text(
                      item.authorTrusted
                          ? l10n.moderationUntrust
                          : l10n.moderationTrust,
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// The accounts the owner marked trusted (D62), read when opened, each
/// with a way to stop trusting it.
class _TrustedSection extends StatelessWidget {
  const new({required this.controller});

  final ModerationController controller;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final trusted = controller.trusted;
    final failure = controller.trustFailure;
    return ExpansionTile(
      key: const ValueKey<String>('moderation-trusted'),
      tilePadding: EdgeInsets.zero,
      title: Text(l10n.moderationTrustedTitle),
      subtitle: Text(l10n.moderationTrustedIntro),
      onExpansionChanged: (open) {
        if (open) unawaited(controller.loadTrusted());
      },
      children: [
        if (failure != null)
          AppNotice.info(
            icon: Icons.error_outline,
            message: moderationFailureCopy(l10n, failure),
          ),
        if (trusted != null && trusted.isEmpty)
          Text(l10n.moderationTrustedEmpty),
        if (trusted != null)
          for (final account in trusted)
            ListTile(
              key: ValueKey<String>('moderation-trusted-${account.handle}'),
              contentPadding: EdgeInsets.zero,
              title: Text(account.nickname ?? l10n.moderationTrustedAnonymous),
              trailing: TextButton(
                onPressed: () => unawaited(controller.untrust(account)),
                child: Text(l10n.moderationUntrust),
              ),
            ),
      ],
    );
  }
}

/// Asks to confirm an action, with an optional note for the log; pops the
/// note ('' for none), or null when cancelled.
/// Makes the code the owner sends to a person who paid (D105).
class _PassCodeSection extends StatelessWidget {
  const new({required this.controller});

  final ModerationController controller;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final code = controller.passCode;
    final failure = controller.passCodeFailure;
    final making = controller.isMakingPassCode;
    return ExpansionTile(
      key: moderationPassCodesKey,
      title: Text(l10n.moderationPassTitle),
      subtitle: Text(l10n.moderationPassIntro),
      childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      expandedCrossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final (kind, label) in [
              (PassKind.days30, l10n.moderationPassDays30),
              (PassKind.year, l10n.moderationPassYear),
            ])
              OutlinedButton(
                onPressed: making
                    ? null
                    : () => unawaited(controller.makePassCode(kind)),
                child: Text(label),
              ),
          ],
        ),
        if (code != null) ...[
          const SizedBox(height: 12),
          Semantics(
            liveRegion: true,
            child: SelectableText(
              code,
              textDirection: TextDirection.ltr,
              style: theme.textTheme.titleLarge,
            ),
          ),
          Text(l10n.moderationPassOnce, style: theme.textTheme.bodySmall),
        ],
        if (failure != null) ...[
          const SizedBox(height: 12),
          AppNotice.info(
            icon: Icons.error_outline,
            message: moderationFailureCopy(l10n, failure),
          ),
        ],
      ],
    );
  }
}

class _ConfirmDialog extends StatefulWidget {
  const new({required this.title, this.warning});

  final String title;
  final String? warning;

  @override
  State<_ConfirmDialog> createState() => _ConfirmDialogState();
}

class _ConfirmDialogState extends State<_ConfirmDialog> {
  final TextEditingController _note = TextEditingController();

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final warning = widget.warning;
    return AlertDialog(
      title: Text(widget.title),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (warning != null) ...[Text(warning), const SizedBox(height: 12)],
          TextField(
            controller: _note,
            maxLength: 300,
            decoration: InputDecoration(labelText: l10n.moderationNoteLabel),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.actionCancel),
        ),
        FilledButton(
          key: moderationConfirmKey,
          onPressed: () => Navigator.of(context).pop(_note.text),
          child: Text(l10n.moderationConfirm),
        ),
      ],
    );
  }
}

class _LogView extends StatelessWidget {
  const new({required this.controller});

  final ModerationController controller;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final log = controller.log;
    final failure = controller.logFailure;
    final when = DateFormat.yMMMd(l10n.localeName).add_Hm();
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
      children: [
        if (failure != null)
          AppNotice.info(
            icon: Icons.cloud_off_outlined,
            message: l10n.moderationLogFailed(
              moderationFailureCopy(l10n, failure),
            ),
          )
        else if (log == null)
          const Center(child: CircularProgressIndicator())
        else if (log.isEmpty)
          Text(l10n.moderationLogEmpty, textAlign: TextAlign.center)
        else
          for (final entry in log)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(
                '${entry.action} · ${moderationKindLabel(l10n, entry.kind)}',
              ),
              subtitle: Text(
                [
                  when.format(entry.at.toLocal()),
                  '${entry.fromStatus ?? '-'} → ${entry.toStatus}',
                  ?entry.note,
                  if (entry.changed.isNotEmpty) entry.changed.join(', '),
                ].join('\n'),
                style: theme.textTheme.bodySmall,
              ),
            ),
      ],
    );
  }
}
