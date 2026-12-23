import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ketoclub/models/failures.dart';
import 'package:ketoclub/models/scanned_menu.dart';
import 'package:ketoclub/services/classifier/backend_scanned_menu_classifier.dart';
import 'package:ketoclub/services/classifier/menu_classifier.dart';
import 'package:ketoclub/services/classifier/scanned_classifier_router.dart';
import 'package:ketoclub/services/classifier/scanned_menu_classifier.dart';

import '../../fakes/fake_connectivity.dart';
import '../../fakes/fake_scanned_menu_classifier.dart';
import 'scanned_menu_classifier_contract.dart';

/// Options with the user's consent to AI analysis.
const ClassificationOptions _consented = ClassificationOptions(
  estimationConsentGiven: true,
);

/// A one-page scan.
ScannedMenu _onePage() => ScannedMenu(
  pages: <ScannedPage>[
    ScannedPage(
      mimeType: ScannedPage.jpeg,
      bytes: Uint8List.fromList(<int>[0xff, 0xd8, 0xff, 0xd9]),
    ),
  ],
);

/// A backend error body naming [reason] with [statusCode].
http.Response _error(String reason, int statusCode) => http.Response(
  jsonEncode(<String, Object?>{'reason': reason, 'status_code': statusCode}),
  statusCode,
);

/// A router over the real backend scan client, whose server answers
/// through [server] and records each request in [requests], online per
/// [online]. The server answers what it does until it has a reader that
/// needs no tokens (#506, #507, D32) unless told otherwise: 503
/// `notConfigured`.
RoutingScannedMenuClassifier _overServer({
  List<http.Request>? requests,
  Future<http.Response> Function(http.Request request)? server,
  bool online = true,
}) => RoutingScannedMenuClassifier(
  reader: BackendScannedMenuClassifier(
    client: MockClient((request) {
      requests?.add(request);
      return (server ?? (_) async => _error('notConfigured', 503))(request);
    }),
    baseUrl: Uri.parse('https://api.ketoclub.test'),
  ),
  connectivity: FakeConnectivity(online: online),
);

void main() {
  runScannedMenuClassifierContract<RoutingScannedMenuClassifier>(
    'RoutingScannedMenuClassifier (over the fake page reader)',
    () => RoutingScannedMenuClassifier(
      reader: FakeScannedMenuClassifier(),
      connectivity: FakeConnectivity(),
    ),
  );
  runScannedMenuClassifierContract<RoutingScannedMenuClassifier>(
    'RoutingScannedMenuClassifier (over the real backend scan client)',
    _overServer,
  );

  group('RoutingScannedMenuClassifier', () {
    test('consent withheld: consentWithheld, and no page is sent', () async {
      // Arrange
      final requests = <http.Request>[];
      final connectivity = FakeConnectivity();
      final vision = FakeScannedMenuClassifier();
      final router = RoutingScannedMenuClassifier(
        reader: vision,
        connectivity: connectivity,
      );

      // Act
      final result = await router.classify(
        _onePage(),
        options: const ClassificationOptions(),
      );
      final realResult = await _overServer(requests: requests)
          .classify(_onePage(), options: const ClassificationOptions());

      // Assert
      const withheld = ScannedMenuFailed(
        reason: MenuAnalysisFailureReason.consentWithheld,
      );
      expect(result, withheld);
      expect(realResult, withheld);
      expect(vision.calls, isEmpty);
      expect(requests, isEmpty);
    });

    test('a request that got no answer is offline on a device that looks '
        'offline, and backendUnreachable on one that does not', () async {
      // Arrange
      final requests = <http.Request>[];
      Future<http.Response> down(http.Request _) async =>
          throw http.ClientException('no route');

      // Act
      final offline = await _overServer(
        requests: requests,
        server: down,
        online: false,
      ).classify(_onePage(), options: _consented);
      final online = await _overServer(
        requests: requests,
        server: down,
      ).classify(_onePage(), options: _consented);

      // Assert
      expect(
        offline,
        const ScannedMenuFailed(reason: MenuAnalysisFailureReason.offline),
      );
      expect(
        online,
        const ScannedMenuFailed(
          reason: MenuAnalysisFailureReason.backendUnreachable,
        ),
      );
      expect(requests, hasLength(2));
    });

    test('an answer the server gave keeps its name on a device that looks '
        'offline', () async {
      // Act
      final result = await _overServer(online: false)
          .classify(_onePage(), options: _consented);

      // Assert
      expect(
        result,
        const ScannedMenuFailed(
          reason: MenuAnalysisFailureReason.notConfigured,
        ),
      );
    });

    test('online with consent: the reader result, as it is', () async {
      // Arrange
      final vision = FakeScannedMenuClassifier();
      final router = RoutingScannedMenuClassifier(
        reader: vision,
        connectivity: FakeConnectivity(),
      );

      // Act
      final result = await router.classify(_onePage(), options: _consented);

      // Assert
      expect(result, isA<ScannedMenuRead>());
      expect(vision.calls.single.$2, _consented);
    });

    test(
      'a server with no reader yet answers notConfigured, which reaches '
      'the caller as it is: the Scan tab says "not available yet" (D32)',
      () async {
        // Arrange
        final requests = <http.Request>[];

        // Act
        final result = await _overServer(requests: requests)
            .classify(_onePage(), options: _consented);

        // Assert
        expect(
          result,
          const ScannedMenuFailed(
            reason: MenuAnalysisFailureReason.notConfigured,
          ),
        );
        expect(requests, hasLength(1));
        expect(requests.single.url.path, '/v1/scan');
      },
    );

    test('no rules fallback: every backend failure reaches the caller as '
        'the backend client mapped it', () async {
      final cases =
          <
            String,
            (
              Future<http.Response> Function(http.Request),
              MenuAnalysisFailureReason,
            )
          >{
            '503 notConfigured': (
              (_) async => _error('notConfigured', 503),
              MenuAnalysisFailureReason.notConfigured,
            ),
            '429 rateLimited': (
              (_) async => _error('rateLimited', 429),
              MenuAnalysisFailureReason.rateLimited,
            ),
            '502 badResponse': (
              (_) async => _error('badResponse', 502),
              MenuAnalysisFailureReason.badResponse,
            ),
            'a dropped connection': (
              (_) async => throw http.ClientException('connection refused'),
              MenuAnalysisFailureReason.backendUnreachable,
            ),
          };
      for (final MapEntry(key: label, value: (server, reason))
          in cases.entries) {
        // Arrange
        final requests = <http.Request>[];

        // Act
        final result = await _overServer(
          requests: requests,
          server: server,
        ).classify(_onePage(), options: _consented);

        // Assert
        expect(result, ScannedMenuFailed(reason: reason), reason: label);
        expect(requests, hasLength(1), reason: label);
      }
    });
  });
}
