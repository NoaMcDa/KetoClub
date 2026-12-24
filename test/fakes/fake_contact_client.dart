import 'dart:async';

import 'package:ketoclub/models/contact_message.dart';
import 'package:ketoclub/services/contact/contact_client.dart';

/// An in-memory [ContactClient]: answers [result] and keeps what was sent.
final class FakeContactClient implements ContactClient {
  /// A form that takes every message, unless not [isConfigured].
  new({this.isConfigured = true});

  @override
  final bool isConfigured;

  /// What every [send] answers.
  ContactResult result = const ContactSent();

  /// Holds each answer until completed, when set.
  Completer<void>? gate;

  /// The messages given to [send], in order.
  final List<ContactMessage> sent = <ContactMessage>[];

  @override
  Future<ContactResult> send(ContactMessage message) async {
    sent.add(message);
    await gate?.future;
    return result;
  }
}
