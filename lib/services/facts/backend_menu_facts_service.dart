/// The client of KetoClub's facts route (D64, `docs/DIET_APP_PLAN.md`).
library;

import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:ketoclub/models/dish_facts.dart';
import 'package:ketoclub/models/menu.dart';
import 'package:ketoclub/models/menu_facts_failure.dart';
import 'package:ketoclub/services/classifier/backend_menu_classifier.dart';
import 'package:ketoclub/services/facts/menu_facts_service.dart';
import 'package:ketoclub/services/storage/install_id_store.dart';
import 'package:ketoclub/utils/constants.dart';

/// The reasons the backend names in an error body, by their wire name.
const Map<String, MenuFactsFailureReason> _wireReasons =
    <String, MenuFactsFailureReason>{
      'notConfigured': MenuFactsFailureReason.notConfigured,
      'budgetSpent': MenuFactsFailureReason.budgetSpent,
      'rateLimited': MenuFactsFailureReason.rateLimited,
      'badResponse': MenuFactsFailureReason.badResponse,
      'timeout': MenuFactsFailureReason.timeout,
      'noDishesFound': MenuFactsFailureReason.noDishesFound,
      'unsupportedLanguage': MenuFactsFailureReason.unsupportedLanguage,
      'otherLanguage': MenuFactsFailureReason.otherLanguage,
    };

/// A [MenuFactsService] over `POST /v1/facts`: one request per menu and no
/// retry.
///
/// Sends the anonymous install id, for rate limiting only, and never an
/// `Authorization` header. It refuses without consent but looks at neither
/// the language nor the connection: `KeptMenuFactsService` stands in front
/// of it.
final class BackendMenuFactsService implements MenuFactsService {
  /// Creates a service that posts to [baseUrl]. A build with no backend
  /// has [NoMenuFactsService] instead.
  const new({
    required this._client,
    required this.baseUrl,
    required this._installIdStore,
    required this.provider,
    this.timeout = analysisRequestTimeout,
  });

  /// The route this service posts to.
  static const String path = '/v1/facts';

  /// KetoClub's backend.
  final Uri baseUrl;

  /// The company this build's privacy text names as the one whose model
  /// reads the dishes (issue #812). Sent with each request: the backend
  /// refuses, and sends nothing on, unless it is the one it would ask.
  final String provider;

  /// How long the request is given before it is abandoned.
  final Duration timeout;

  final http.Client _client;
  final InstallIdStore _installIdStore;

  @override
  Future<MenuFactsResult> factsOf(
    Menu menu, {
    required bool consentGiven,
  }) async {
    if (!consentGiven) {
      return const MenuFactsFailed(MenuFactsFailureReason.consentWithheld);
    }
    final http.Response response;
    try {
      final installId = await _installIdStore.id();
      response = await _client
          .post(
            backendRouteUri(baseUrl, path),
            headers: <String, String>{
              'Content-Type': 'application/json',
              backendInstallIdHeader: installId,
            },
            body: jsonEncode(<String, Object?>{
              'menu': menu.toJson(),
              'provider': provider,
            }),
          )
          .timeout(timeout);
    } on TimeoutException {
      return const MenuFactsFailed(MenuFactsFailureReason.timeout);
    } on Exception {
      // A ClientException, or what IOClient lets through unwrapped (#278).
      return const MenuFactsFailed(MenuFactsFailureReason.backendUnreachable);
    }
    return _read(response, menu);
  }

  static MenuFactsResult _read(http.Response response, Menu menu) {
    final decoded = decodeBackendBody(response);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      return MenuFactsFailed(_reasonOf(decoded, response.statusCode));
    }
    final raw = decoded is Map<String, Object?> ? decoded['facts'] : null;
    final facts = raw is Map<String, Object?> ? MenuFacts.tryFrom(raw) : null;
    if (facts == null || !factsCover(facts, menu)) {
      return const MenuFactsFailed(MenuFactsFailureReason.badResponse);
    }
    return MenuFactsRead(facts);
  }

  /// The reason an error names; one that names none is a server error or
  /// a backend that does not serve the route, as on the classify route
  /// (issue #471).
  static MenuFactsFailureReason _reasonOf(Object? decoded, int statusCode) {
    if (statusCode == 413) return MenuFactsFailureReason.tooLarge;
    final name = decoded is Map<String, Object?> ? decoded['reason'] : null;
    return _wireReasons[name] ??
        (statusCode >= 500
            ? MenuFactsFailureReason.unavailable
            : MenuFactsFailureReason.backendUnreachable);
  }
}
