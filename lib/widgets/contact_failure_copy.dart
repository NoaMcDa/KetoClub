import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/models/contact_message.dart';
import 'package:ketoclub/services/contact/contact_client.dart';
import 'package:ketoclub/state/contact_controller.dart';

/// What the contact form calls [kind] (architecture.md D102).
String contactKindLabel(AppLocalizations l10n, ContactKind kind) =>
    switch (kind) {
      ContactKind.privacy => l10n.contactKindPrivacy,
      ContactKind.restaurant => l10n.contactKindRestaurant,
      ContactKind.other => l10n.contactKindOther,
    };

/// What to write in a message about [kind], so that one message is enough.
String contactKindHint(AppLocalizations l10n, ContactKind kind) =>
    switch (kind) {
      ContactKind.privacy => l10n.contactHintPrivacy,
      ContactKind.restaurant => l10n.contactHintRestaurant,
      ContactKind.other => l10n.contactHintOther,
    };

/// Why a message was not sent, and what can be done.
String contactFailureCopy(AppLocalizations l10n, ContactFailureReason reason) =>
    switch (reason) {
      ContactFailureReason.notConfigured => l10n.contactUnavailable,
      ContactFailureReason.unreachable => l10n.contactFailureUnreachable,
      ContactFailureReason.timeout => l10n.contactFailureTimeout,
      ContactFailureReason.full => l10n.contactFailureFull,
      ContactFailureReason.refused => l10n.contactFailureRefused,
      ContactFailureReason.badResponse => l10n.contactFailureBadResponse,
    };

/// What must be put right in the form before it can be sent.
String contactProblemCopy(AppLocalizations l10n, ContactProblem problem) =>
    switch (problem) {
      ContactProblem.empty => l10n.contactProblemEmpty,
      ContactProblem.tooLong => l10n.contactProblemTooLong(
        contactMessageMaxLength,
      ),
      ContactProblem.badReplyAddress => l10n.contactProblemReply,
    };
