import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ketoclub/models/contact_message.dart';
import 'package:ketoclub/services/contact/contact_client.dart';

final Uri _inbox = Uri.parse(
  'https://form.example/v1/projects/example-web/databases/(default)/documents',
);

const ContactMessage _message = ContactMessage(
  kind: ContactKind.restaurant,
  text: 'נא להסיר את המסעדה לדוגמה',
  language: 'he',
  replyTo: 'someone@example.com',
);

/// The form over [handler], naming every message the same.
DatabaseContactClient _client(
  Future<http.Response> Function(http.Request) handler, {
  Duration timeout = const Duration(seconds: 1),
}) => DatabaseContactClient(
  client: MockClient(handler),
  inbox: _inbox,
  newId: () => 'A' * 20,
  timeout: timeout,
);

void main() {
  group('DatabaseContactClient (D102)', () {
    test('sends one new document, as the rules test posts it', () async {
      // Arrange
      late http.Request request;
      final client = _client((r) async {
        request = r;
        return http.Response('{"commitTime":"2026-01-01T00:00:00Z"}', 200);
      });

      // Act
      final result = await client.send(_message);

      // Assert
      expect(result, isA<ContactSent>());
      expect(request.method, 'POST');
      expect(request.url.toString(), '$_inbox:commit');
      expect(
        jsonDecode(utf8.decode(request.bodyBytes)),
        jsonDecode(
          File('test/fixtures/contact/commit.json').readAsStringSync(),
        ),
      );
      // Nothing that names the person, and no question from the browser first.
      expect(request.headers.keys.map((k) => k.toLowerCase()), [
        'content-type',
      ]);
      expect(request.headers.values.single, startsWith('text/plain'));
    });

    test('leaves out an address that was not given', () async {
      late String body;
      final client = _client((r) async {
        body = r.body;
        return http.Response('{"commitTime":"2026-01-01T00:00:00Z"}', 200);
      });
      await client.send(
        const ContactMessage(
          kind: ContactKind.other,
          text: 'Hello',
          language: 'en',
        ),
      );
      expect(body, isNot(contains('reply_to')));
    });

    for (final (status, body, reason) in [
      (429, '{}', ContactFailureReason.full),
      (403, '{}', ContactFailureReason.refused),
      (401, '{}', ContactFailureReason.refused),
      (404, '{}', ContactFailureReason.badResponse),
      (500, 'x', ContactFailureReason.badResponse),
      (
        200,
        '<html>Sign in to the Wi-Fi</html>',
        ContactFailureReason.badResponse,
      ),
      (200, '{}', ContactFailureReason.badResponse),
    ]) {
      test('$status with "$body" is $reason', () async {
        final client = _client((_) async => http.Response(body, status));
        expect(await client.send(_message), ContactFailed(reason));
      });
    }

    test('no connection is unreachable', () async {
      final client = _client((_) => throw http.ClientException('no route'));
      expect(
        await client.send(_message),
        const ContactFailed(ContactFailureReason.unreachable),
      );
    });

    test('an answer that never comes is a timeout', () async {
      final client = _client(
        (_) => Completer<http.Response>().future,
        timeout: Duration.zero,
      );
      expect(
        await client.send(_message),
        const ContactFailed(ContactFailureReason.timeout),
      );
    });
  });

  test('NoContactClient sends nothing', () async {
    const client = NoContactClient();
    expect(client.isConfigured, isFalse);
    expect(
      await client.send(_message),
      const ContactFailed(ContactFailureReason.notConfigured),
    );
  });

  test('a new name is 20 letters and digits, and never the same', () {
    final names = {for (var i = 0; i < 100; i++) newContactId()};
    expect(names, hasLength(100));
    expect(names, everyElement(matches(r'^[A-Za-z0-9]{20}$')));
  });
}
