import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/models/moderation.dart';
import 'package:ketoclub/services/community/moderation_client.dart';
import 'package:ketoclub/state/moderation_controller.dart';

import '../fakes/fake_moderation_client.dart';

void main() {
  late FakeModerationClient client;
  late ModerationController controller;

  setUp(() {
    client = FakeModerationClient()
      ..items = <ModerationItem>[
        fakeModerationItem(id: 'a', overdue: true),
        fakeModerationItem(id: 'b'),
      ];
    controller = ModerationController(client: client);
  });

  tearDown(() => controller.dispose());

  test('starts locked and reads nothing', () {
    expect(controller.phase, ModerationPhase.locked);
    expect(controller.isAvailable, isTrue);
    expect(controller.queue, isNull);
    expect(client.tokens, isEmpty);
  });

  test('a blank token is not sent', () async {
    await controller.unlock('   ');

    expect(controller.phase, ModerationPhase.locked);
    expect(client.tokens, isEmpty);
  });

  test('an accepted token opens the queue', () async {
    await controller.unlock(' $fakeOperatorToken ');

    expect(controller.phase, ModerationPhase.ready);
    expect(controller.queue!.items.map((item) => item.id), <String>['a', 'b']);
    expect(client.tokens, <String>[fakeOperatorToken]);
  });

  test('a refused token locks the queue again and says why', () async {
    await controller.unlock('wrong');

    expect(controller.phase, ModerationPhase.locked);
    expect(controller.failure, ModerationFailureReason.tokenRejected);
    expect(controller.queue, isNull);

    // Nothing more is sent with the refused token.
    await controller.refresh();
    await controller.loadLog();
    expect(client.tokens, <String>['wrong']);
  });

  test('a queue that cannot be read keeps the token for a retry', () async {
    client.queueFailure = ModerationFailureReason.timeout;
    await controller.unlock(fakeOperatorToken);

    expect(controller.phase, ModerationPhase.failed);
    expect(controller.failure, ModerationFailureReason.timeout);

    client.queueFailure = null;
    await controller.refresh();
    expect(controller.phase, ModerationPhase.ready);
  });

  test('a decided item leaves the queue', () async {
    await controller.unlock(fakeOperatorToken);
    final item = controller.queue!.items.first;

    final done = await controller.review(
      item,
      ReviewAction.approve,
      note: 'spam',
    );

    expect(done, isTrue);
    expect(controller.queue!.items.map((each) => each.id), <String>['b']);
    expect(client.reviews.single, (
      id: 'a',
      action: ReviewAction.approve,
      note: 'spam',
    ));
    expect(controller.isBusy('a'), isFalse);
  });

  test('only an approval that went through says the map changed (issue '
      '#830)', () async {
    var changes = 0;
    final telling = ModerationController(
      client: client,
      onMapChanged: () => changes++,
    );
    addTearDown(telling.dispose);
    await telling.unlock(fakeOperatorToken);
    final [first, second] = telling.queue!.items;

    client.reviewFailure = ModerationFailureReason.timeout;
    await telling.review(first, ReviewAction.approve);
    client.reviewFailure = null;
    await telling.review(second, ReviewAction.reject);
    expect(changes, 0);

    await telling.review(first, ReviewAction.approve);
    expect(changes, 1);
  });

  test('an edited item stays in the queue with its new words', () async {
    await controller.unlock(fakeOperatorToken);
    final item = controller.queue!.items.last;

    await controller.review(item, ReviewAction.edit);

    expect(controller.queue!.items.map((each) => each.id), <String>['a', 'b']);
  });

  test('a failed action says why and keeps the item', () async {
    await controller.unlock(fakeOperatorToken);
    client.reviewFailure = ModerationFailureReason.alreadyDecided;

    final done = await controller.review(
      controller.queue!.items.first,
      ReviewAction.reject,
    );

    expect(done, isFalse);
    expect(controller.actionFailure, ModerationFailureReason.alreadyDecided);
    expect(controller.queue!.items, hasLength(2));
  });

  test('an action whose token is refused locks the queue', () async {
    await controller.unlock(fakeOperatorToken);
    client.token = 'rotated';

    await controller.review(controller.queue!.items.first, ReviewAction.remove);

    expect(controller.phase, ModerationPhase.locked);
    expect(controller.failure, ModerationFailureReason.tokenRejected);
    expect(controller.queue, isNull);
  });

  test('without a token an action sends nothing', () async {
    final done = await controller.review(
      fakeModerationItem(),
      ReviewAction.approve,
    );

    expect(done, isFalse);
    expect(client.reviews, isEmpty);
  });

  test('reads the log, and drops it after an action', () async {
    await controller.unlock(fakeOperatorToken);
    client.entries = <ModerationLogEntry>[
      ModerationLogEntry(
        contributionId: 'a',
        kind: restaurantReportKind,
        action: 'reported',
        toStatus: 'pending',
        at: DateTime.utc(2026, 12, 15),
      ),
    ];

    await controller.loadLog();
    expect(controller.log, hasLength(1));

    await controller.review(controller.queue!.items.first, ReviewAction.reject);
    expect(controller.log, isNull);
  });

  test('a log that cannot be read says why', () async {
    await controller.unlock(fakeOperatorToken);
    client.logFailure = ModerationFailureReason.backendUnreachable;

    await controller.loadLog();

    expect(controller.logFailure, ModerationFailureReason.backendUnreachable);
    expect(controller.phase, ModerationPhase.ready);
  });

  test('a log whose token is refused locks the queue', () async {
    await controller.unlock(fakeOperatorToken);
    client.token = 'rotated';

    await controller.loadLog();

    expect(controller.phase, ModerationPhase.locked);
  });

  test('lock forgets the token and the queue', () async {
    await controller.unlock(fakeOperatorToken);

    controller.lock();
    await controller.refresh();

    expect(controller.phase, ModerationPhase.locked);
    expect(controller.queue, isNull);
    expect(controller.failure, isNull);
    expect(client.tokens, <String>[fakeOperatorToken]);
  });

  group('codes for passes (D105)', () {
    test('shows the code made, and forgets it when locked', () async {
      await controller.unlock(fakeOperatorToken);

      await controller.makePassCode(PassKind.days30);

      expect(client.passCodes, [PassKind.days30]);
      expect(controller.passCode, 'ABCD-EFGH-JKM2');
      expect(controller.isMakingPassCode, isFalse);

      controller.lock();
      expect(controller.passCode, isNull);
    });

    test('a failure is kept, and the queue stays open', () async {
      client.passCodeFailure = ModerationFailureReason.passesOff;
      await controller.unlock(fakeOperatorToken);

      await controller.makePassCode(PassKind.year);

      expect(controller.passCode, isNull);
      expect(controller.passCodeFailure, ModerationFailureReason.passesOff);
      expect(controller.phase, ModerationPhase.ready);
    });

    test('a refused token locks, and no token sends nothing', () async {
      await controller.makePassCode(PassKind.year);
      expect(client.tokens, isEmpty);

      await controller.unlock(fakeOperatorToken);
      client.token = 'another';
      await controller.makePassCode(PassKind.year);

      expect(controller.phase, ModerationPhase.locked);
    });
  });

  group('trusted contributors (D62)', () {
    test('marking a sender reads the queue and the list again', () async {
      // Arrange
      client.items = <ModerationItem>[
        fakeModerationItem(id: 'c1', author: 'Noa', fromAccount: true),
      ];
      await controller.unlock(fakeOperatorToken);

      // Act
      final done = await controller.setAuthorTrust(
        controller.queue!.items.single,
        trusted: true,
      );

      // Assert
      expect(done, isTrue);
      expect(controller.queue!.items.single.authorTrusted, isTrue);
      expect(controller.trusted!.single.nickname, 'Noa');

      // Act
      final undone = await controller.untrust(controller.trusted!.single);

      // Assert
      expect(undone, isTrue);
      expect(controller.trusted, isEmpty);
    });

    test('a refusal is kept in its own words', () async {
      // Arrange
      client.items = <ModerationItem>[fakeModerationItem(id: 'r1')];
      await controller.unlock(fakeOperatorToken);

      // Act
      final done = await controller.setAuthorTrust(
        controller.queue!.items.single,
        trusted: true,
      );

      // Assert
      expect(done, isFalse);
      expect(controller.trustFailure, ModerationFailureReason.notEditable);
    });

    test('a refused token locks the queue again', () async {
      // Arrange
      await controller.unlock(fakeOperatorToken);
      client.token = 'another';

      // Act
      await controller.loadTrusted();

      // Assert
      expect(controller.phase, ModerationPhase.locked);
      expect(controller.trusted, isNull);
    });
  });
}
