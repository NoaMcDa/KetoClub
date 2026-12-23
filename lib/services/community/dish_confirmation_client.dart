import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show immutable, mapEquals;
import 'package:http/http.dart' as http;
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/services/account/app_check_token_provider.dart';
import 'package:ketoclub/services/platform/app_logger.dart';
import 'package:ketoclub/services/storage/install_id_store.dart';
import 'package:ketoclub/utils/dish_identity.dart';

/// The longest category or dish name a confirmation may name, in UTF-16
/// code units: the backend's cap (300 characters) is in code points, so
/// a name this short is always within it.
const int maxConfirmationTextLength = 300;

/// "I ordered this and it worked", shared as a count (issue #656): asks
/// KetoClub's backend how many diners each dish of a restaurant on the map
/// worked for, and adds this diner to one dish's count.
///
/// No account: the backend keeps the counts, and the install id only for
/// its rate limit and to count one install once, never beside a count
/// (architecture.md D24, D54). Interface only: `di.dart` is the only file
/// that constructs a concrete implementation. Every implementation answers
/// with a sealed result and never throws.
abstract interface class DishConfirmationClient {
  /// Whether this client can reach a backend at all. False means every
  /// call is [DishConfirmationFailureReason.notConfigured] with no I/O, so
  /// the screens hide the action.
  bool get isConfigured;

  /// The counts of the restaurant whose menu the shared store keeps under
  /// [restaurant]: one request, no retries.
  Future<DishConfirmationsResult> read(VenueRef restaurant);

  /// Counts this diner for the dish [dishName] under [category] of the
  /// menu the shared store keeps under [restaurant]: one request, no
  /// retries. A repeat from this install counts nothing and says so.
  Future<DishConfirmResult> confirm(
    VenueRef restaurant, {
    required String category,
    required String dishName,
  });
}

/// How many diners each dish of one restaurant worked for (issue #656).
@immutable
final class DishConfirmations {
  /// Creates the counts: [diners] who confirmed any dish here, and
  /// [dishes], each dish's count by its [dishIdentity].
  const new({required this.diners, this.dishes = const <String, int>{}});

  /// Nothing confirmed here.
  static const DishConfirmations none = DishConfirmations(diners: 0);

  /// Reads the backend's `{"diners", "dishes": [{"category", "name",
  /// "diners"}]}`, whose category and name are normalised already, or null
  /// when [json] is of another shape. A dish entry that does not read is
  /// skipped. Never throws.
  static DishConfirmations? tryFrom(Object? json) {
    if (json is! Map<String, Object?>) return null;
    final diners = json['diners'];
    final dishes = json['dishes'];
    if (diners is! int || diners < 0 || dishes is! List<Object?>) return null;
    final counts = <String, int>{};
    for (final entry in dishes) {
      if (entry is! Map<String, Object?>) continue;
      final category = entry['category'];
      final name = entry['name'];
      final count = entry['diners'];
      if (category is! String || name is! String) continue;
      if (count is! int || count < 1) continue;
      counts[dishIdentityOf(category, name)] = count;
    }
    return DishConfirmations(
      diners: diners,
      dishes: Map<String, int>.unmodifiable(counts),
    );
  }

  /// How many diners confirmed any dish of this restaurant.
  final int diners;

  /// Each confirmed dish's count, by its [dishIdentity].
  final Map<String, int> dishes;

  /// How many diners the dish [name] under [category] worked for.
  int dinersFor(String category, String name) =>
      dishes[dishIdentity(category, name)] ?? 0;

  /// These counts after a confirmation of the dish [name] under
  /// [category]: its count is [dishDiners] and the restaurant's
  /// [restaurantDiners], as the backend answered.
  DishConfirmations withDish(
    String category,
    String name, {
    required int dishDiners,
    required int restaurantDiners,
  }) => DishConfirmations(
    diners: restaurantDiners,
    dishes: Map<String, int>.unmodifiable(<String, int>{
      ...dishes,
      dishIdentity(category, name): dishDiners,
    }),
  );

  @override
  bool operator ==(Object other) =>
      other is DishConfirmations &&
      other.diners == diners &&
      mapEquals(other.dishes, dishes);

  @override
  int get hashCode => Object.hash(
    diners,
    Object.hashAllUnordered(
      dishes.entries.map((entry) => Object.hash(entry.key, entry.value)),
    ),
  );

  @override
  String toString() =>
      'DishConfirmations($diners diners, ${dishes.length} dishes)';
}

/// What a [DishConfirmationClient.read] came to.
@immutable
sealed class DishConfirmationsResult {
  /// Const constructor so subclasses can be const.
  const new();
}

/// The restaurant's counts.
@immutable
final class DishConfirmationsRead extends DishConfirmationsResult {
  /// Creates the answer.
  const new(this.confirmations);

  /// The counts read.
  final DishConfirmations confirmations;

  @override
  bool operator ==(Object other) =>
      other is DishConfirmationsRead && other.confirmations == confirmations;

  @override
  int get hashCode => Object.hash(DishConfirmationsRead, confirmations);

  @override
  String toString() => 'DishConfirmationsRead($confirmations)';
}

/// The counts could not be read, for [reason].
@immutable
final class DishConfirmationsFailed extends DishConfirmationsResult {
  /// Creates the failure.
  const new(this.reason);

  /// Why.
  final DishConfirmationFailureReason reason;

  @override
  bool operator ==(Object other) =>
      other is DishConfirmationsFailed && other.reason == reason;

  @override
  int get hashCode => Object.hash(DishConfirmationsFailed, reason);

  @override
  String toString() => 'DishConfirmationsFailed(${reason.name})';
}

/// What a [DishConfirmationClient.confirm] came to.
@immutable
sealed class DishConfirmResult {
  /// Const constructor so subclasses can be const.
  const new();
}

/// The backend took the confirmation: [counted] is false for a repeat
/// from this install, which changed no count.
@immutable
final class DishConfirmed extends DishConfirmResult {
  /// Creates the answer.
  const new({
    required this.counted,
    required this.dishDiners,
    required this.restaurantDiners,
  });

  /// Whether this confirmation raised the count (false for a repeat).
  final bool counted;

  /// How many diners the dish worked for now.
  final int dishDiners;

  /// How many diners confirmed any dish of the restaurant now.
  final int restaurantDiners;

  @override
  bool operator ==(Object other) =>
      other is DishConfirmed &&
      other.counted == counted &&
      other.dishDiners == dishDiners &&
      other.restaurantDiners == restaurantDiners;

  @override
  int get hashCode =>
      Object.hash(DishConfirmed, counted, dishDiners, restaurantDiners);

  @override
  String toString() =>
      'DishConfirmed(counted: $counted, $dishDiners, $restaurantDiners)';
}

/// The confirmation was not counted, for [reason].
@immutable
final class DishConfirmFailed extends DishConfirmResult {
  /// Creates the failure.
  const new(this.reason);

  /// Why.
  final DishConfirmationFailureReason reason;

  @override
  bool operator ==(Object other) =>
      other is DishConfirmFailed && other.reason == reason;

  @override
  int get hashCode => Object.hash(DishConfirmFailed, reason);

  @override
  String toString() => 'DishConfirmFailed(${reason.name})';
}

/// Why a confirmation or a read did not land. Every reason is distinct,
/// and none is collapsed into another (architecture.md §10).
enum DishConfirmationFailureReason {
  /// This build has no backend; nothing was sent.
  notConfigured,

  /// The request did not complete within the client's timeout.
  timeout,

  /// The backend could not be reached at all.
  backendUnreachable,

  /// The backend answered 429: this install sent too many recently.
  rateLimited,

  /// The backend answered 404 `restaurantNotFound`: the shared store keeps
  /// no such menu on the map.
  restaurantNotFound,

  /// The backend answered 404 `dishNotFound`: the stored menu lists no dish
  /// of that category and name.
  dishNotFound,

  /// The backend answered 409 `confirmationsFull`: the restaurant counts
  /// as many dishes as it may.
  full,

  /// The backend answered 400, 413 or 422, or the dish's name was too long
  /// to send.
  rejected,

  /// The backend answered 401 `appCheckRequired` (architecture.md D52).
  appNotVerified,

  /// The backend answered 404 naming nothing this client knows: a backend
  /// without the confirmation routes (older, or with them switched off).
  notOffered,

  /// Any other status, or a body this client cannot read.
  badResponse,
}

/// [DishConfirmationClient] backed by KetoClub's backend: `POST
/// {base}/v1/confirmations` and `GET {base}/v1/confirmations/{source}/{key}`.
///
/// Sends the anonymous install id as `X-KetoClub-Install-Id` and never an
/// `Authorization` header; a confirmation also carries an App Check token
/// when the build has one (D52). The body names the menu's key and the dish
/// as the menu prints it, nothing else. Each failure logs one line naming
/// the reason and the status: never a body, a dish or the install id.
final class BackendDishConfirmationClient implements DishConfirmationClient {
  /// Creates a client of [baseUrl]'s confirmation routes through [client].
  ///
  /// A null [baseUrl] means this build has no backend: every call is
  /// [DishConfirmationFailureReason.notConfigured] with no I/O at all.
  ///
  /// `client`, `installIdStore`, `logger` and `appCheck` are assigned
  /// explicitly rather than as initializing formals, which would make the
  /// parameter names themselves private.
  new({
    required http.Client client,
    required this.baseUrl,
    required InstallIdStore installIdStore,
    required AppLogger logger,
    AppCheckTokenProvider appCheck = const NoAppCheckTokenProvider(),
    this.timeout = const Duration(seconds: 15),
  }) : // See the constructor doc for why this is not an initializing
       // formal.
       // ignore: prefer_initializing_formals
       _client = client,
       // Same reason as `_client` above.
       // ignore: prefer_initializing_formals
       _installIdStore = installIdStore,
       // Same reason as `_client` above.
       // ignore: prefer_initializing_formals
       _logger = logger,
       // Same reason as `_client` above.
       // ignore: prefer_initializing_formals
       _appCheck = appCheck;

  /// The header carrying the anonymous install id.
  static const String installIdHeader = 'X-KetoClub-Install-Id';

  /// KetoClub's backend, or null when this build has none.
  final Uri? baseUrl;

  /// How long one request is given before it is abandoned.
  final Duration timeout;

  final http.Client _client;
  final InstallIdStore _installIdStore;
  final AppLogger _logger;
  final AppCheckTokenProvider _appCheck;

  @override
  bool get isConfigured => baseUrl != null;

  @override
  Future<DishConfirmationsResult> read(VenueRef restaurant) async {
    final baseUrl = this.baseUrl;
    if (baseUrl == null) {
      return const DishConfirmationsFailed(
        DishConfirmationFailureReason.notConfigured,
      );
    }
    final installId = await _installIdStore.id();
    final http.Response response;
    try {
      response = await _client
          .get(
            _restaurantUri(baseUrl, restaurant),
            headers: <String, String>{
              'Accept': 'application/json',
              installIdHeader: installId,
            },
          )
          .timeout(timeout);
    } on TimeoutException {
      return _readFail(DishConfirmationFailureReason.timeout);
    } on Exception {
      // `services/` may not import dart:io to name the socket errors.
      return _readFail(DishConfirmationFailureReason.backendUnreachable);
    }
    if (response.statusCode == 200) {
      final confirmations = DishConfirmations.tryFrom(_decode(response));
      return confirmations == null
          ? _readFail(DishConfirmationFailureReason.badResponse, 200)
          : DishConfirmationsRead(confirmations);
    }
    return _readFail(_failureOf(response), response.statusCode);
  }

  @override
  Future<DishConfirmResult> confirm(
    VenueRef restaurant, {
    required String category,
    required String dishName,
  }) async {
    final baseUrl = this.baseUrl;
    if (baseUrl == null) {
      return const DishConfirmFailed(
        DishConfirmationFailureReason.notConfigured,
      );
    }
    if (category.isEmpty ||
        dishName.isEmpty ||
        category.length > maxConfirmationTextLength ||
        dishName.length > maxConfirmationTextLength) {
      return _confirmFail(DishConfirmationFailureReason.rejected);
    }
    final installId = await _installIdStore.id();
    // Asked for only now, as the write is about to go (D52).
    final appCheckToken = await _appCheck.token();
    final http.Response response;
    try {
      response = await _client
          .post(
            _confirmationsUri(baseUrl),
            headers: <String, String>{
              'Content-Type': 'application/json',
              installIdHeader: installId,
              appCheckHeader: ?appCheckToken,
            },
            body: jsonEncode(<String, Object?>{
              'source': restaurant.source.name,
              'platform_id': restaurant.platformId,
              'category': category,
              'dish': dishName,
            }),
          )
          .timeout(timeout);
    } on TimeoutException {
      return _confirmFail(DishConfirmationFailureReason.timeout);
    } on Exception {
      return _confirmFail(DishConfirmationFailureReason.backendUnreachable);
    }
    final statusCode = response.statusCode;
    if (statusCode == 200 || statusCode == 201) {
      final body = _decode(response);
      if (body is Map<String, Object?>) {
        final counted = body['counted'];
        final diners = body['diners'];
        final restaurantDiners = body['restaurant_diners'];
        if (counted is bool &&
            diners is int &&
            diners >= 0 &&
            restaurantDiners is int &&
            restaurantDiners >= 0) {
          return DishConfirmed(
            counted: counted,
            dishDiners: diners,
            restaurantDiners: restaurantDiners,
          );
        }
      }
      return _confirmFail(
        DishConfirmationFailureReason.badResponse,
        statusCode,
      );
    }
    return _confirmFail(_failureOf(response), statusCode);
  }

  /// The failure an error [response] stands for.
  static DishConfirmationFailureReason _failureOf(http.Response response) {
    final reason = _bodyReason(response);
    return switch (response.statusCode) {
      429 => DishConfirmationFailureReason.rateLimited,
      400 || 413 || 422 => DishConfirmationFailureReason.rejected,
      401 when reason == 'appCheckRequired' =>
        DishConfirmationFailureReason.appNotVerified,
      404 when reason == 'restaurantNotFound' =>
        DishConfirmationFailureReason.restaurantNotFound,
      404 when reason == 'dishNotFound' =>
        DishConfirmationFailureReason.dishNotFound,
      404 => DishConfirmationFailureReason.notOffered,
      409 when reason == 'confirmationsFull' =>
        DishConfirmationFailureReason.full,
      _ => DishConfirmationFailureReason.badResponse,
    };
  }

  /// The decoded JSON body of [response], or null when it is not JSON.
  static Object? _decode(http.Response response) {
    try {
      return jsonDecode(utf8.decode(response.bodyBytes));
    } on FormatException {
      return null;
    }
  }

  /// The `reason` an error [response]'s body names, or null.
  static String? _bodyReason(http.Response response) {
    final decoded = _decode(response);
    if (decoded is! Map<String, Object?>) return null;
    final reason = decoded['reason'];
    return reason is String ? reason : null;
  }

  DishConfirmationsFailed _readFail(
    DishConfirmationFailureReason reason, [
    int? statusCode,
  ]) {
    final status = statusCode == null ? '' : ' (HTTP $statusCode)';
    _logger.warn('Confirmation read failed: ${reason.name}$status');
    return DishConfirmationsFailed(reason);
  }

  DishConfirmFailed _confirmFail(
    DishConfirmationFailureReason reason, [
    int? statusCode,
  ]) {
    final status = statusCode == null ? '' : ' (HTTP $statusCode)';
    _logger.warn('Dish confirmation failed: ${reason.name}$status');
    return DishConfirmFailed(reason);
  }

  /// `{base}/v1/confirmations`, whether or not [base] ends with a slash.
  static Uri _confirmationsUri(Uri base) {
    final rendered = base.toString();
    final trimmed = rendered.endsWith('/')
        ? rendered.substring(0, rendered.length - 1)
        : rendered;
    return Uri.parse('$trimmed/v1/confirmations');
  }

  /// The counts route under [base] for [restaurant], each of the key's
  /// `/`-separated parts escaped as a path segment.
  static Uri _restaurantUri(Uri base, VenueRef restaurant) {
    final path = restaurant.platformId
        .split('/')
        .map(Uri.encodeComponent)
        .join('/');
    return Uri.parse(
      '${_confirmationsUri(base)}/${restaurant.source.name}/$path',
    );
  }
}

/// A [DishConfirmationClient] for a build with no backend: never
/// configured, and every call is
/// [DishConfirmationFailureReason.notConfigured] with no I/O.
final class NoDishConfirmationClient implements DishConfirmationClient {
  /// Creates the client.
  const new();

  @override
  bool get isConfigured => false;

  @override
  Future<DishConfirmationsResult> read(VenueRef restaurant) async =>
      const DishConfirmationsFailed(
        DishConfirmationFailureReason.notConfigured,
      );

  @override
  Future<DishConfirmResult> confirm(
    VenueRef restaurant, {
    required String category,
    required String dishName,
  }) async =>
      const DishConfirmFailed(DishConfirmationFailureReason.notConfigured);
}
