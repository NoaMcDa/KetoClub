import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:ketoclub/models/contact_message.dart';

/// Sends a message to Komeet's owner (architecture.md D102). It does not go
/// through Komeet's server, which the monthly spending limit can close: a
/// request to remove a restaurant or to see personal details must still
/// arrive then. Interface only: `di.dart` picks the implementation. Never
/// throws.
abstract interface class ContactClient {
  /// Whether this build has a place to send a message to. False: every
  /// [send] is [ContactFailureReason.notConfigured] with no I/O.
  bool get isConfigured;

  /// Sends [message]: one request.
  Future<ContactResult> send(ContactMessage message);
}

/// Why a message was not received. Every reason has its own copy.
enum ContactFailureReason {
  /// This build has no contact form; nothing was sent.
  notConfigured,

  /// The form could not be reached: nothing was sent.
  unreachable,

  /// No answer came in time: the message may have arrived, or not.
  timeout,

  /// The form took all the messages it can for today.
  full,

  /// The form refused the message.
  refused,

  /// The form answered in a way the app could not read.
  badResponse,
}

/// What sending a message came to.
@immutable
sealed class ContactResult {
  /// Const constructor so subclasses can be const.
  const new();
}

/// The message is kept, and the owner can read it.
@immutable
final class ContactSent extends ContactResult {
  /// The answer.
  const new();
}

/// The message was not received, for [reason].
@immutable
final class ContactFailed extends ContactResult {
  /// The answer naming [reason].
  const new(this.reason);

  /// Why.
  final ContactFailureReason reason;

  @override
  bool operator ==(Object other) =>
      other is ContactFailed && other.reason == reason;

  @override
  int get hashCode => reason.hashCode;
}

/// [ContactClient] over the REST interface of the database in the web app's
/// own project, which has no card and so can never cost money.
///
/// One `commit` that makes one document and asks the database for the time.
/// The rules (`deploy/firebase-hosting/contact.rules`) let anyone make such a
/// document and nobody read, change or delete one. No account, install id or
/// App Check token is sent.
///
/// The body goes as `text/plain`, as the database's own web library sends it,
/// so that a browser asks no question first.
final class DatabaseContactClient implements ContactClient {
  /// A client that writes through [client] under [inbox], the address of the
  /// database's documents (`…/v1/projects/<id>/databases/(default)/documents`).
  /// [newId] names each document.
  new({
    required http.Client client,
    required this.inbox,
    String Function() newId = newContactId,
    this.timeout = const Duration(seconds: 15),
  })
    // The fields are private and the parameters are not.
    // ignore: prefer_initializing_formals
    : _client = client,
       // Same reason as above.
       // ignore: prefer_initializing_formals
       _newId = newId;

  /// The collection the messages are in, as the rules name it.
  static const String collection = 'contact_messages';

  /// The address of the database's documents.
  final Uri inbox;

  /// How long one request waits.
  final Duration timeout;

  final http.Client _client;
  final String Function() _newId;

  @override
  bool get isConfigured => true;

  @override
  Future<ContactResult> send(ContactMessage message) async {
    final http.Response response;
    try {
      response = await _client
          .post(
            Uri.parse('$inbox:commit'),
            headers: const <String, String>{'Content-Type': 'text/plain'},
            body: utf8.encode(jsonEncode(_commit(message))),
          )
          .timeout(timeout);
    } on TimeoutException {
      return const ContactFailed(ContactFailureReason.timeout);
    } on Exception {
      // http.ClientException and what IOClient lets through unwrapped;
      // `services/` may not import dart:io to name them.
      return const ContactFailed(ContactFailureReason.unreachable);
    }
    return switch (response.statusCode) {
      200 when _committed(response) => const ContactSent(),
      429 => const ContactFailed(ContactFailureReason.full),
      401 || 403 => const ContactFailed(ContactFailureReason.refused),
      _ => const ContactFailed(ContactFailureReason.badResponse),
    };
  }

  /// The request's body: one new document, its time set by the database.
  Map<String, Object?> _commit(ContactMessage message) {
    final documents = inbox.path.substring(inbox.path.indexOf('projects/'));
    return <String, Object?>{
      'writes': <Object?>[
        <String, Object?>{
          'update': <String, Object?>{
            'name': '$documents/$collection/${_newId()}',
            'fields': <String, Object?>{
              'kind': _string(message.kind.name),
              'message': _string(message.text),
              'language': _string(message.language),
              if (message.replyTo case final address?)
                'reply_to': _string(address),
            },
          },
          'updateTransforms': <Object?>[
            <String, Object?>{
              'fieldPath': 'sent_at',
              'setToServerValue': 'REQUEST_TIME',
            },
          ],
          'currentDocument': <String, Object?>{'exists': false},
        },
      ],
    };
  }

  static Map<String, Object?> _string(String value) => <String, Object?>{
    'stringValue': value,
  };

  /// Whether the database says that it kept the document: a page that some
  /// network puts in the way also answers 200.
  static bool _committed(http.Response response) {
    try {
      final body = jsonDecode(utf8.decode(response.bodyBytes));
      return body is Map<String, Object?> && body['commitTime'] is String;
    } on FormatException {
      return false;
    }
  }
}

/// The [ContactClient] of a build with no contact form: sends nothing.
final class NoContactClient implements ContactClient {
  /// The client that is never configured.
  const new();

  @override
  bool get isConfigured => false;

  @override
  Future<ContactResult> send(ContactMessage message) async =>
      const ContactFailed(ContactFailureReason.notConfigured);
}

/// A new document's name: 20 random letters and digits, as the rules ask.
String newContactId() {
  const letters =
      'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789';
  final random = Random.secure();
  return String.fromCharCodes([
    for (var i = 0; i < 20; i++)
      letters.codeUnitAt(random.nextInt(letters.length)),
  ]);
}
