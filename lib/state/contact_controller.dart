import 'package:flutter/foundation.dart';
import 'package:ketoclub/models/contact_message.dart';
import 'package:ketoclub/services/contact/contact_client.dart';

/// What is wrong with a message before it is sent.
enum ContactProblem {
  /// Nothing was written.
  empty,

  /// Longer than [contactMessageMaxLength].
  tooLong,

  /// The reply address is not an email address.
  badReplyAddress,
}

/// The contact form (architecture.md D102): checks a message, sends it once,
/// and holds how it went. What was typed stays with the screen, so a failure
/// loses nothing.
class ContactController extends ChangeNotifier {
  /// The form that sends through [client].
  new(ContactClient client) : _client = client;

  final ContactClient _client;
  bool _disposed = false;

  /// Whether this build has a contact form at all.
  bool get isConfigured => _client.isConfigured;

  /// Whether a message is on its way.
  bool get isSending => _sending;
  bool _sending = false;

  /// Whether the last message arrived.
  bool get isSent => _sent;
  bool _sent = false;

  /// What must be put right before sending, or null.
  ContactProblem? get problem => _problem;
  ContactProblem? _problem;

  /// Why the last message was not received, or null.
  ContactFailureReason? get failure => _failure;
  ContactFailureReason? _failure;

  static final RegExp _address = RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$');

  /// Sends [text] about [kind] with the [replyTo] address, if one was typed.
  /// Sends nothing while [problem] is set, or another message is on its way.
  Future<void> send({
    required ContactKind kind,
    required String text,
    required String replyTo,
    required String language,
  }) async {
    if (_sending || _sent) return;
    final message = text.trim();
    final address = replyTo.trim();
    _failure = null;
    _problem = switch (null) {
      _ when message.isEmpty => ContactProblem.empty,
      _ when message.length > contactMessageMaxLength => ContactProblem.tooLong,
      _
          when address.isNotEmpty &&
              (address.length > contactReplyMaxLength ||
                  !_address.hasMatch(address)) =>
        ContactProblem.badReplyAddress,
      _ => null,
    };
    if (_problem != null) {
      notifyListeners();
      return;
    }
    _sending = true;
    notifyListeners();
    final result = await _client.send(
      ContactMessage(
        kind: kind,
        text: message,
        language: language,
        replyTo: address.isEmpty ? null : address,
      ),
    );
    if (_disposed) return;
    _sending = false;
    switch (result) {
      case ContactSent():
        _sent = true;
      case ContactFailed(:final reason):
        _failure = reason;
    }
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
