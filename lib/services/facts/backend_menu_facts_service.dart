/// The client of Komeet's facts route (D64, `docs/DIET_APP_PLAN.md`).
library;

import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:ketoclub/models/account.dart';
import 'package:ketoclub/models/dish_facts.dart';
import 'package:ketoclub/models/menu.dart';
import 'package:ketoclub/models/menu_facts_failure.dart';
import 'package:ketoclub/services/classifier/backend_menu_classifier.dart';
import 'package:ketoclub/services/facts/menu_facts_service.dart';
import 'package:ketoclub/utils/constants.dart';

/// The reasons the backend names in an error body, by their wire name.
const Map<String, MenuFactsFailureReason> _wireReasons =
    <String, MenuFactsFailureReason>{
      'notConfigured': MenuFactsFailureReason.notConfigured,
      'budgetSpent': MenuFactsFailureReason.budgetSpent,
      'signInRequired': MenuFactsFailureReason.signInRequired,
      // The token was refused: signing in again is the way on.
      'unauthorized': MenuFactsFailureReason.signInRequired,
      'tasteSpent': MenuFactsFailureReason.tasteSpent,
      'passSpent': MenuFactsFailureReason.passSpent,
      'rateLimited': MenuFactsFailureReason.rateLimited,
      'badResponse': MenuFactsFailureReason.badResponse,
      'nothingRead': MenuFactsFailureReason.nothingRead,
      'timeout': MenuFactsFailureReason.timeout,
      'noDishesFound': MenuFactsFailureReason.noDishesFound,
      'unsupportedLanguage': MenuFactsFailureReason.unsupportedLanguage,
      'otherLanguage': MenuFactsFailureReason.otherLanguage,
    };

/// A [MenuFactsService] over `POST /v1/facts`: one request per menu and no
/// retry.
///
/// Sends nothing about the install, and first nothing about the person. Only
/// when the backend answers that this menu is new and needs an account
/// (architecture.md D105) is it asked once more, with the account's token: so
/// the backend never learns who opened a menu that it knows. It refuses
/// without consent but looks at neither the language nor the connection:
/// `KeptMenuFactsService` stands in front of it.
final class BackendMenuFactsService implements MenuFactsService {
  /// Creates a service that posts to [baseUrl]. A build with no backend
  /// has [NoMenuFactsService] instead.
  const new({
    required this._client,
    required this.baseUrl,
    required this.provider,
    this.token = _noToken,
    this.timeout = analysisRequestTimeout,
  });

  /// The route this service posts to.
  static const String path = '/v1/facts';

  /// Komeet's backend.
  final Uri baseUrl;

  /// The company this build's privacy text names as the one whose model
  /// reads the dishes (issue #812). Sent with each request: the backend
  /// refuses, and sends nothing on, unless it is the one it would ask.
  final String provider;

  /// The signed-in person's token, or null when nobody is signed in.
  final Future<String?> Function() token;

  static Future<String?> _noToken() async => null;

  /// How long the request is given before it is abandoned.
  final Duration timeout;

  final http.Client _client;

  @override
  bool get answersKeto => true;

  @override
  Future<MenuFactsResult> factsOf(
    Menu menu, {
    required bool consentGiven,
  }) async {
    if (!consentGiven) {
      return const MenuFactsFailed(MenuFactsFailureReason.consentWithheld);
    }
    final first = await _ask(menu, null);
    if (first case MenuFactsFailed(
      reason: MenuFactsFailureReason.signInRequired,
    )) {
      final bearer = await token();
      if (bearer != null) return await _ask(menu, bearer);
    }
    return first;
  }

  Future<MenuFactsResult> _ask(Menu menu, String? bearer) async {
    final http.Response response;
    try {
      response = await _client
          .post(
            backendRouteUri(baseUrl, path),
            headers: <String, String>{
              'Content-Type': 'application/json',
              if (bearer != null) 'Authorization': 'Bearer $bearer',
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
      return MenuFactsFailed(
        _reasonOf(decoded, response.statusCode),
        againOn: decoded is Map<String, Object?>
            ? dayFrom(decoded['againOn'])
            : null,
      );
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
