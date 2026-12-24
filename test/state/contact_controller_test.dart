import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/models/contact_message.dart';
import 'package:ketoclub/services/contact/contact_client.dart';
import 'package:ketoclub/state/contact_controller.dart';

import '../fakes/fake_contact_client.dart';

/// Sends [text] and [replyTo] through [controller].
Future<void> _send(
  ContactController controller, {
  String text = 'Hello',
  String replyTo = '',
}) => controller.send(
  kind: ContactKind.other,
  text: text,
  replyTo: replyTo,
  language: 'en',
);

void main() {
  group('ContactController (D102)', () {
    for (final (text, reply, problem) in [
      ('  ', '', ContactProblem.empty),
      ('a' * (contactMessageMaxLength + 1), '', ContactProblem.tooLong),
      ('Hello', 'someone', ContactProblem.badReplyAddress),
      ('Hello', 'some one@example.com', ContactProblem.badReplyAddress),
      ('Hello', '${'a' * 250}@b.co', ContactProblem.badReplyAddress),
    ]) {
      test('sends nothing with $problem', () async {
        final client = FakeContactClient();
        final controller = ContactController(client);
        await _send(controller, text: text, replyTo: reply);
        expect(controller.problem, problem);
        expect(client.sent, isEmpty);
      });
    }

    test('sends the message without spaces around it, and no empty '
        'address', () async {
      final client = FakeContactClient();
      final controller = ContactController(client);
      await _send(controller, text: ' Hello\n', replyTo: ' ');
      expect(controller.isSent, isTrue);
      expect(client.sent.single.text, 'Hello');
      expect(client.sent.single.replyTo, isNull);
    });

    test('a failure is held, and the next try can arrive', () async {
      final client = FakeContactClient()
        ..result = const ContactFailed(ContactFailureReason.full);
      final controller = ContactController(client);
      await _send(controller);
      expect(controller.failure, ContactFailureReason.full);
      expect(controller.isSent, isFalse);
      client.result = const ContactSent();
      await _send(controller);
      expect(controller.failure, isNull);
      expect(controller.isSent, isTrue);
    });

    test('a second tap while sending sends nothing more', () async {
      final client = FakeContactClient()..gate = Completer<void>();
      final controller = ContactController(client);
      final first = _send(controller);
      expect(controller.isSending, isTrue);
      await _send(controller);
      client.gate!.complete();
      await first;
      expect(client.sent, hasLength(1));
    });

    test('an answer after the page closed is dropped', () async {
      final client = FakeContactClient()..gate = Completer<void>();
      final controller = ContactController(client);
      final sending = _send(controller);
      controller.dispose();
      client.gate!.complete();
      await expectLater(sending, completes);
    });
  });
}
