import 'dart:async';

// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/models/contact_message.dart';
import 'package:ketoclub/state/contact_controller.dart';
import 'package:ketoclub/widgets/app_notice.dart';
import 'package:ketoclub/widgets/contact_failure_copy.dart';
import 'package:ketoclub/widgets/content_width.dart';
import 'package:ketoclub/widgets/legal_links.dart';
import 'package:provider/provider.dart';

/// The choice of [kind] on [ContactScreen].
Key contactKindKey(ContactKind kind) => Key('contactKind-${kind.name}');

/// The message field on [ContactScreen].
const Key contactMessageKey = Key('contactMessage');

/// The reply address field on [ContactScreen].
const Key contactReplyKey = Key('contactReply');

/// The send button on [ContactScreen].
const Key contactSendKey = Key('contactSend');

/// The contact form (architecture.md D102): a privacy request, a request to
/// correct or remove a restaurant, or anything else. It needs no account and
/// does not go through Komeet's server.
///
/// It says what is kept, above the button. What was typed stays on the page
/// until the message has arrived, and a failure says so.
class ContactScreen extends StatefulWidget {
  /// The form, over the [ContactController] above it.
  const new({super.key});

  @override
  State<ContactScreen> createState() => _ContactScreenState();
}

class _ContactScreenState extends State<ContactScreen> {
  final TextEditingController _message = TextEditingController();
  final TextEditingController _reply = TextEditingController();
  ContactKind _kind = ContactKind.privacy;

  @override
  void dispose() {
    _message.dispose();
    _reply.dispose();
    super.dispose();
  }

  void _send() => unawaited(
    context.read<ContactController>().send(
      kind: _kind,
      text: _message.text,
      replyTo: _reply.text,
      language: Localizations.localeOf(context).languageCode == 'he'
          ? 'he'
          : 'en',
    ),
  );

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final controller = context.watch<ContactController>();
    return Scaffold(
      appBar: ContentAppBar(appBar: AppBar(title: Text(l10n.contactTitle))),
      body: ContentWidth(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (!controller.isConfigured)
                AppNotice.info(message: l10n.contactUnavailable)
              else if (controller.isSent)
                Semantics(
                  liveRegion: true,
                  child: AppNotice.info(
                    icon: Icons.check_circle_outline,
                    message: _reply.text.trim().isEmpty
                        ? l10n.contactSentNoReply
                        : l10n.contactSent,
                  ),
                )
              else
                ..._form(l10n, controller),
              const SizedBox(height: 24),
              const LegalLinks(except: contactRoutePath),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _form(AppLocalizations l10n, ContactController controller) {
    final theme = Theme.of(context).textTheme;
    final sending = controller.isSending;
    final error = switch ((controller.problem, controller.failure)) {
      (final problem?, _) => contactProblemCopy(l10n, problem),
      (_, final failure?) => contactFailureCopy(l10n, failure),
      _ => null,
    };
    return [
      Text(l10n.contactIntro, style: theme.bodyMedium),
      const SizedBox(height: 16),
      Semantics(
        header: true,
        child: Text(l10n.contactKindHeading, style: theme.titleMedium),
      ),
      RadioGroup<ContactKind>(
        groupValue: _kind,
        onChanged: (kind) {
          if (sending || kind == null) return;
          setState(() => _kind = kind);
        },
        child: Column(
          children: [
            for (final kind in ContactKind.values)
              RadioListTile<ContactKind>(
                key: contactKindKey(kind),
                value: kind,
                contentPadding: EdgeInsets.zero,
                title: Text(contactKindLabel(l10n, kind)),
              ),
          ],
        ),
      ),
      const SizedBox(height: 8),
      TextField(
        key: contactMessageKey,
        controller: _message,
        enabled: !sending,
        minLines: 4,
        maxLines: 10,
        maxLength: contactMessageMaxLength,
        decoration: InputDecoration(
          labelText: l10n.contactMessageLabel,
          alignLabelWithHint: true,
          helperText: contactKindHint(l10n, _kind),
          helperMaxLines: 6,
        ),
      ),
      const SizedBox(height: 12),
      TextField(
        key: contactReplyKey,
        controller: _reply,
        enabled: !sending,
        maxLength: contactReplyMaxLength,
        keyboardType: TextInputType.emailAddress,
        autofillHints: const [AutofillHints.email],
        autocorrect: false,
        // An address reads left to right in either language.
        textDirection: TextDirection.ltr,
        decoration: InputDecoration(
          labelText: l10n.contactReplyLabel,
          helperText: l10n.contactReplyHint,
          helperMaxLines: 4,
          // The limit is there for the rules; nobody counts an address.
          counterText: '',
        ),
      ),
      const SizedBox(height: 16),
      Text(l10n.contactKept, style: theme.bodySmall),
      if (error != null) ...[
        const SizedBox(height: 12),
        Semantics(
          liveRegion: true,
          child: AppNotice.info(icon: Icons.error_outline, message: error),
        ),
      ],
      const SizedBox(height: 16),
      FilledButton(
        key: contactSendKey,
        onPressed: sending ? null : _send,
        child: Text(sending ? l10n.contactSending : l10n.contactSend),
      ),
    ];
  }
}
