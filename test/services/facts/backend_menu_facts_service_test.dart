import 'dart:async';
import 'dart:convert';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ketoclub/models/menu.dart';
import 'package:ketoclub/models/menu_facts_failure.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/services/facts/backend_menu_facts_service.dart';
import 'package:ketoclub/services/facts/menu_facts_service.dart';

import '../../fakes/fake_menu_facts_service.dart';

final Menu _menu = Menu(
  venueRef: const VenueRef(source: MenuSource.scan, platformId: 'x'),
  currency: 'ILS',
  fetchedAt: DateTime.utc(2026, 12, 22),
  categories: const <MenuCategory>[
    MenuCategory(
      id: 'c',
      name: 'Mains',
      dishes: <Dish>[
        Dish(
          id: 'd1',
          name: 'סטייק',
          description: '',
          price: 0,
          options: <DishOption>[],
        ),
      ],
    ),
  ],
);

BackendMenuFactsService _service(
  Future<http.Response> Function(http.Request request) answer, {
  Future<String?> Function()? token,
}) => BackendMenuFactsService(
  client: MockClient(answer),
  baseUrl: Uri.parse('https://api.ketoclub.test/'),
  provider: 'Example AI',
  token: token ?? () async => null,
);

http.Response _json(Object? body, [int status = 200]) => http.Response.bytes(
  utf8.encode(jsonEncode(body)),
  status,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

Future<MenuFactsFailureReason?> _reason(
  Future<http.Response> Function(http.Request request) answer,
) async {
  final result = await _service(answer).factsOf(_menu, consentGiven: true);
  return result is MenuFactsFailed ? result.reason : null;
}

void main() {
  group('BackendMenuFactsService', () {
    test('posts the menu with no Authorization, and '
        'reads the facts', () async {
      final facts = menuFacts({'d1': dishFacts()});
      late http.Request sent;

      final result = await _service((request) async {
        sent = request;
        return _json({'facts': facts.toJson()});
      }).factsOf(_menu, consentGiven: true);

      expect((result as MenuFactsRead).facts, facts);
      expect(sent.method, 'POST');
      expect(sent.url.toString(), 'https://api.ketoclub.test/v1/facts');
      expect(
        sent.headers.keys.map((name) => name.toLowerCase()),
        isNot(contains('authorization')),
      );
      expect(jsonDecode(sent.body), {
        'menu': jsonDecode(jsonEncode(_menu.toJson())),
        // What the privacy text names (issue #812).
        'provider': 'Example AI',
      });
    });

    group('a new menu that needs an account (D105)', () {
      http.Response refused(String reason, int status, {String? againOn}) =>
          _json({'reason': reason, 'againOn': againOn}, status);

      test('is asked for again, once, with the token', () async {
        final facts = menuFacts({'d1': dishFacts()});
        final sent = <String?>[];

        final result = await _service((request) async {
          sent.add(request.headers['Authorization']);
          return sent.length == 1
              ? refused('signInRequired', 401)
              : _json({'facts': facts.toJson()});
        }, token: () async => 'tok').factsOf(_menu, consentGiven: true);

        expect((result as MenuFactsRead).facts, facts);
        expect(sent, [null, 'Bearer tok']);
      });

      test('a menu the backend answers never asks for the token', () async {
        final facts = menuFacts({'d1': dishFacts()});

        final result = await _service(
          (_) async => _json({'facts': facts.toJson()}),
          token: () async => fail('nobody needs it'),
        ).factsOf(_menu, consentGiven: true);

        expect(result, isA<MenuFactsRead>());
      });

      test('with nobody signed in, sign-in is the reason', () async {
        var sent = 0;

        final result = await _service((_) async {
          sent++;
          return refused('signInRequired', 401);
        }).factsOf(_menu, consentGiven: true);

        expect(
          (result as MenuFactsFailed).reason,
          MenuFactsFailureReason.signInRequired,
        );
        expect(sent, 1);
      });

      final spent = <String, (int, String?, MenuFactsFailureReason)>{
        'tasteSpent': (403, null, MenuFactsFailureReason.tasteSpent),
        'passSpent': (403, '2027-01-23', MenuFactsFailureReason.passSpent),
        'unauthorized': (401, null, MenuFactsFailureReason.signInRequired),
      };
      for (final MapEntry(key: name, value: (status, day, reason))
          in spent.entries) {
        test('$name is said as $reason, with the day it names', () async {
          var sent = 0;

          final result = await _service(
            (_) async => ++sent == 1
                ? refused('signInRequired', 401)
                : refused(name, status, againOn: day),
            token: () async => 'tok',
          ).factsOf(_menu, consentGiven: true);

          final failed = result as MenuFactsFailed;
          expect(failed.reason, reason);
          expect(failed.againOn, day == null ? null : DateTime(2027, 1, 23));
          expect(sent, 2);
        });
      }
    });

    test('sends nothing without consent', () async {
      var requests = 0;

      final result = await _service((_) async {
        requests++;
        return _json(null);
      }).factsOf(_menu, consentGiven: false);

      expect(
        (result as MenuFactsFailed).reason,
        MenuFactsFailureReason.consentWithheld,
      );
      expect(requests, 0);
    });

    test("reads each of the server's reasons by name", () async {
      const named = <(int, MenuFactsFailureReason)>[
        (503, MenuFactsFailureReason.notConfigured),
        (503, MenuFactsFailureReason.budgetSpent),
        (429, MenuFactsFailureReason.rateLimited),
        (502, MenuFactsFailureReason.badResponse),
        (502, MenuFactsFailureReason.nothingRead),
        (504, MenuFactsFailureReason.timeout),
        (422, MenuFactsFailureReason.noDishesFound),
        (422, MenuFactsFailureReason.unsupportedLanguage),
        (422, MenuFactsFailureReason.otherLanguage),
      ];
      for (final (status, reason) in named) {
        expect(
          await _reason((_) async => _json({'reason': reason.name}, status)),
          reason,
        );
      }
    });

    test('maps an error that names none by its status, and never trusts a '
        'reason only the phone can know', () async {
      expect(
        await _reason((_) async => _json({'reason': 'payloadTooLarge'}, 413)),
        MenuFactsFailureReason.tooLarge,
      );
      expect(
        await _reason((_) async => http.Response('<html>', 502)),
        MenuFactsFailureReason.unavailable,
      );
      expect(
        await _reason((_) async => _json({'detail': 'Not Found'}, 404)),
        MenuFactsFailureReason.backendUnreachable,
      );
      expect(
        await _reason((_) async => _json({'reason': 'offline'}, 400)),
        MenuFactsFailureReason.backendUnreachable,
      );
    });

    test('an answer about other dishes, another version or no facts at all '
        'is a bad one', () async {
      final right = menuFacts({'d1': dishFacts()}).toJson();
      for (final body in <Object?>[
        {'facts': menuFacts({}).toJson()},
        {
          'facts': menuFacts({'d1': dishFacts()}, unread: ['d2']).toJson(),
        },
        {
          'facts': {...right, 'schemaVersion': 2},
        },
        {'facts': null},
        [],
      ]) {
        expect(
          await _reason((_) async => _json(body)),
          MenuFactsFailureReason.badResponse,
          reason: '$body',
        );
      }
    });

    test('a broken connection is not a bad answer', () async {
      expect(
        await _reason((_) => throw http.ClientException('refused')),
        MenuFactsFailureReason.backendUnreachable,
      );
    });

    test('gives up after its timeout', () {
      fakeAsync((async) {
        MenuFactsFailureReason? reason;
        unawaited(
          _reason((_) => Completer<http.Response>().future)
              .then((value) => reason = value),
        );
        async.elapse(const Duration(seconds: 119));
        expect(reason, isNull);
        async.elapse(const Duration(seconds: 2));
        expect(reason, MenuFactsFailureReason.timeout);
      });
    });
  });

  test('NoMenuFactsService has none', () async {
    final result = await const NoMenuFactsService().factsOf(
      _menu,
      consentGiven: true,
    );
    expect(
      (result as MenuFactsFailed).reason,
      MenuFactsFailureReason.notConfigured,
    );
  });
}
