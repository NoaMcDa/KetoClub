import 'package:flutter/foundation.dart';

/// What a message in the contact form is about (architecture.md D102). The
/// names are stored with the message, and the rules that guard it list them.
enum ContactKind {
  /// Seeing, correcting or deleting personal details.
  privacy,

  /// Correcting or removing a restaurant.
  restaurant,

  /// Anything else.
  other,
}

/// The longest message, in UTF-16 units. The same number is in
/// `deploy/firebase-hosting/contact.rules`.
const int contactMessageMaxLength = 4000;

/// The longest reply address, as in `contact.rules`.
const int contactReplyMaxLength = 254;

/// One message to Komeet's owner. It holds all that is sent.
@immutable
final class ContactMessage {
  /// The message [text] about [kind], written in the app's [language].
  const new({
    required this.kind,
    required this.text,
    required this.language,
    this.replyTo,
  });

  /// What it is about.
  final ContactKind kind;

  /// The message.
  final String text;

  /// The app's language, `he` or `en`, so that the answer is in it.
  final String language;

  /// Where to answer, or null when the person gave no address.
  final String? replyTo;
}
