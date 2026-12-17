import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show immutable;
import 'package:http/http.dart' as http;
import 'package:ketoclub/models/account.dart';
import 'package:ketoclub/models/analysis.dart';
import 'package:ketoclub/models/menu.dart';
import 'package:ketoclub/models/place.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/services/account/app_check_token_provider.dart';
import 'package:ketoclub/services/account/auth_service.dart';
import 'package:ketoclub/services/platform/app_logger.dart';
import 'package:ketoclub/services/storage/install_id_store.dart';
import 'package:ketoclub/utils/constants.dart' show analysisRequestTimeout;

/// The largest encoded [MenuUpload] body, in UTF-8 bytes, that
/// [BackendMenuStoreClient] will send (issue #309).
///
/// A body over this size is refused on the device as
/// [MenuStoreFailureReason.tooLarge], with no request made; the backend
/// enforces the same cap and answers 413 to anything over it.
const int maxMenuUploadBytes = 768 * 1024;

/// Contributes one fetched menu, and its analysis, to KetoClub's shared
/// menu store on the backend (issue #309).
///
/// Interface only: `di.dart` is the only file that constructs a concrete
/// implementation. Every implementation answers with a [MenuStoreResult]
/// and never throws.
abstract interface class MenuStoreClient {
  /// Whether this client can reach a menu store at all.
  ///
  /// False means every [upload] resolves to
  /// [MenuStoreFailureReason.notConfigured] without any I/O, so a caller
  /// may skip building a [MenuUpload] altogether.
  bool get isConfigured;

  /// Sends [upload] to the menu store: exactly one request, no retries,
  /// and none at all while nobody is signed in
  /// ([MenuStoreFailureReason.signedOut], architecture.md D62).
  ///
  /// Never throws; every failure is a [MenuStoreFailed] naming why.
  Future<MenuStoreResult> upload(MenuUpload upload);

  /// Whether the store already holds a menu of [place] from [source]
  /// (issue #651): one request, no install id, no retries.
  ///
  /// Asks for the row [MenuUpload] would write for that place, so the
  /// "Which restaurant is this?" step can say the restaurant is already on
  /// the map before the user replaces its menu. Never throws.
  Future<StoredMenuLookup> lookup(MenuSource source, RestaurantPlace place);
}

/// What a [MenuStoreClient.lookup] found (issue #651).
@immutable
sealed class StoredMenuLookup {
  /// Const constructor so subclasses can be const.
  const new();
}

/// The store holds a menu of the place, last uploaded at [lastSeenAt].
@immutable
final class StoredMenuFound extends StoredMenuLookup {
  /// Creates the answer for a menu last uploaded at [lastSeenAt].
  const new({required this.lastSeenAt});

  /// When the stored menu was last uploaded, in UTC.
  final DateTime lastSeenAt;

  @override
  bool operator ==(Object other) =>
      other is StoredMenuFound && other.lastSeenAt == lastSeenAt;

  @override
  int get hashCode => Object.hash(StoredMenuFound, lastSeenAt);

  @override
  String toString() => 'StoredMenuFound($lastSeenAt)';
}

/// The store holds no menu of the place (HTTP 404).
@immutable
final class StoredMenuAbsent extends StoredMenuLookup {
  /// Creates the answer.
  const new();

  @override
  bool operator ==(Object other) => other is StoredMenuAbsent;

  @override
  int get hashCode => (StoredMenuAbsent).hashCode;

  @override
  String toString() => 'StoredMenuAbsent()';
}

/// The lookup did not come to an answer, for [reason].
@immutable
final class StoredMenuLookupFailed extends StoredMenuLookup {
  /// Creates a failure for [reason].
  const new({required this.reason});

  /// Why there is no answer.
  final MenuStoreFailureReason reason;

  @override
  bool operator ==(Object other) =>
      other is StoredMenuLookupFailed && other.reason == reason;

  @override
  int get hashCode => Object.hash(StoredMenuLookupFailed, reason);

  @override
  String toString() => 'StoredMenuLookupFailed(${reason.name})';
}

/// Whether a menu from [source] may go to the shared menu store
/// (architecture.md D39; issue #603): a menu the user scanned or pasted,
/// or read from a restaurant's own website, may; a Wolt, 10bis, Tabit or
/// Ontopo menu never does — those platforms' terms forbid keeping or
/// passing on their content, and the backend refuses them too.
///
/// An exhaustive switch with no `default`, so a new source has to be
/// placed on one side on purpose.
bool isStorableSource(MenuSource source) => switch (source) {
  MenuSource.wolt ||
  MenuSource.tenbis ||
  MenuSource.tabit ||
  MenuSource.ontopo => false,
  MenuSource.scan || MenuSource.website => true,
};

/// One menu to contribute to the shared menu store, with the analysis
/// the device made of it when there is one.
///
/// What leaves the device is exactly [toJson]: the venue reference, the
/// optional venue name and city, the menu, and the analysis **without**
/// its `options` — the user's own net-carb limit and dietary rules are
/// personal settings and never travel with a contribution — and, when
/// the user named the restaurant (issue #651), its [place].
@immutable
final class MenuUpload {
  /// Creates an upload of [menu] for the venue [ref], named [venueName]
  /// in [city] when either is known, with the [analysis] made of it, at
  /// the restaurant [place] the user picked, when they picked one.
  const new({
    required this.ref,
    required this.menu,
    this.venueName,
    this.city,
    this.analysis,
    this.place,
  });

  /// The venue this menu belongs to, on its platform.
  final VenueRef ref;

  /// The restaurant the user picked for this menu (issue #651), or null
  /// when there is none.
  ///
  /// With one, the store keys the menu by the place
  /// ([RestaurantPlace.storeKey]) rather than by [ref], so every menu of
  /// one restaurant lands on one row, and the body carries the place's
  /// coordinates, address and id, which put the menu on the map (#652).
  final RestaurantPlace? place;

  /// The venue's display name, when the caller knows one.
  final String? venueName;

  /// The city the venue is in, when the caller knows one.
  final String? city;

  /// The menu itself, as fetched.
  final Menu menu;

  /// The analysis the device made of [menu], or null when there is none
  /// to share.
  ///
  /// The store never keeps it (architecture.md D55): the backend checks
  /// that it places only dishes of [menu], then stores its own analysis of
  /// [menu] instead, which for an analysis the backend made is the same
  /// one, read back from its cache.
  final MenuAnalysed? analysis;

  /// The request body `POST /v1/menus` takes.
  ///
  /// `analysis` is [MenuAnalysed.toJson] with its `options` key removed,
  /// or null when [analysis] is null. With a [place], `platform_id` is
  /// its [RestaurantPlace.storeKey] and `latitude`, `longitude`,
  /// `address` and `place_id` name it; without one those four keys are
  /// left out, so the body is what it was before issue #651. A place's
  /// name and address are cut to what the store accepts
  /// ([maxPlaceNameLength], [maxPlaceAddressLength]), so a long one
  /// cannot have the whole menu refused.
  Map<String, Object?> toJson() {
    final place = this.place;
    return <String, Object?>{
      'source': ref.source.name,
      'platform_id': place?.storeKey ?? ref.platformId,
      'venue_name': place == null
          ? venueName
          : _cut(venueName, maxPlaceNameLength),
      'city': city,
      'menu': menu.toJson(),
      'analysis': _sharedAnalysis(analysis),
      if (place != null) ...<String, Object?>{
        'latitude': place.latitude,
        'longitude': place.longitude,
        'address': _cut(place.address, maxPlaceAddressLength),
        'place_id': place.id,
      },
    };
  }

  /// The longest `venue_name` the store accepts (#667's schema).
  static const int maxPlaceNameLength = 200;

  /// The longest `address` the store accepts (#667's schema).
  static const int maxPlaceAddressLength = 300;

  /// [text] cut to at most [max] UTF-16 code units, never inside a
  /// surrogate pair, and trimmed; null stays null.
  static String? _cut(String? text, int max) {
    if (text == null || text.length <= max) return text;
    var end = max;
    final last = text.codeUnitAt(end - 1);
    if (last >= 0xD800 && last <= 0xDBFF) end--;
    return text.substring(0, end).trim();
  }

  /// [analysis] as it may be shared: its JSON form without the user's
  /// `options`, or null when there is none.
  static Map<String, Object?>? _sharedAnalysis(MenuAnalysed? analysis) {
    if (analysis == null) return null;
    return analysis.toJson()..remove('options');
  }
}

/// What a [MenuStoreClient.upload] call came to.
@immutable
sealed class MenuStoreResult {
  /// Const constructor so subclasses can be const.
  const new();
}

/// The upload would replace the menu of a restaurant already on the map,
/// so it waits for KetoClub's review (HTTP 202, architecture.md D62): the
/// menu on the map stays until the owner approves it.
@immutable
final class MenuQueuedForReview extends MenuStoreResult {
  /// Creates the answer.
  const new();

  @override
  bool operator ==(Object other) => other is MenuQueuedForReview;

  @override
  int get hashCode => (MenuQueuedForReview).hashCode;

  @override
  String toString() => 'MenuQueuedForReview()';
}

/// The menu store accepted the upload.
@immutable
final class MenuStored extends MenuStoreResult {
  /// Creates a success; [created] says whether the store had no copy of
  /// this menu before.
  const new({required this.created});

  /// True when the store saved a new entry (HTTP 201); false when it
  /// already held this menu and kept or refreshed it (HTTP 200).
  final bool created;

  @override
  bool operator ==(Object other) =>
      other is MenuStored && other.created == created;

  @override
  int get hashCode => Object.hash(MenuStored, created);

  @override
  String toString() => 'MenuStored(created: $created)';
}

/// The upload did not land, for [reason].
@immutable
final class MenuStoreFailed extends MenuStoreResult {
  /// Creates a failure for [reason].
  const new({required this.reason});

  /// Why the upload did not land.
  final MenuStoreFailureReason reason;

  @override
  bool operator ==(Object other) =>
      other is MenuStoreFailed && other.reason == reason;

  @override
  int get hashCode => Object.hash(MenuStoreFailed, reason);

  @override
  String toString() => 'MenuStoreFailed(reason: ${reason.name})';
}

/// Why a [MenuStoreClient.upload] did not land. Every reason is
/// distinct, and none is collapsed into another (architecture.md §10).
enum MenuStoreFailureReason {
  /// This build has no backend configured, so there is no store to send
  /// to; nothing was sent.
  notConfigured,

  /// The encoded upload is over [maxMenuUploadBytes]: refused on the
  /// device with no request made, or answered 413 by the backend.
  tooLarge,

  /// The request did not complete within the client's timeout.
  timeout,

  /// The backend could not be reached at all: a socket, DNS or TLS
  /// failure before any HTTP status came back.
  backendUnreachable,

  /// The backend answered 429: this install has sent too many uploads
  /// recently, or the store has taken as many uploads from everyone as it
  /// takes in an hour or a day (`storeRateLimited`, architecture.md D56).
  /// Both read the same to the user: wait, then try again.
  rateLimited,

  /// The backend answered 400 or 422: it read the upload and refused its
  /// content or shape; or the upload held a value JSON cannot carry, so
  /// it was refused before sending (issue #478).
  rejected,

  /// The backend answered 401 `appCheckRequired` (architecture.md D52): it
  /// asks for proof that the upload comes from KetoClub's own app, and
  /// this device could not give it (an old or modified app, a device that
  /// failed its integrity check).
  appNotVerified,

  /// The backend answered with any other status, or a success status
  /// this client does not expect.
  badResponse,

  /// Nobody is signed in, or the backend refused the sign-in (401): only
  /// a signed-in account uploads to the shared store (architecture.md
  /// D62). Nothing was sent when nobody was signed in; the menu stays on
  /// this device.
  signedOut,
}

/// The [MenuStoreFailureReason]s a backend error body's `reason` may name
/// for a status this client does not map on its own.
///
/// [MenuStoreFailureReason.backendUnreachable] is deliberately absent: it
/// describes this client failing to reach the server at all, so a body
/// claiming it is not one this client trusts, and reads as
/// [MenuStoreFailureReason.badResponse] instead.
const Set<MenuStoreFailureReason> _wireReasons = <MenuStoreFailureReason>{
  MenuStoreFailureReason.notConfigured,
  MenuStoreFailureReason.tooLarge,
  MenuStoreFailureReason.timeout,
  MenuStoreFailureReason.rateLimited,
  MenuStoreFailureReason.rejected,
  MenuStoreFailureReason.badResponse,
};

/// [MenuStoreClient] backed by KetoClub's own backend: one
/// `POST {base}/v1/menus` per [upload].
///
/// **A signed-in account uploads (architecture.md D62).** An [upload]
/// carries the person's Firebase ID token as `Authorization: Bearer`,
/// asked of [AuthService.idToken] as the write is about to go; with no one
/// signed in nothing is sent and the answer is
/// [MenuStoreFailureReason.signedOut]. No key of any kind is sent, and the
/// anonymous install id, as `X-KetoClub-Install-Id`, read from the store
/// on every call, is used by the backend for rate-limiting alone
/// (architecture.md D8). [lookup] sends neither the token nor the id. An
/// [upload] also carries a Firebase App Check token, as [appCheckHeader],
/// when the build has one (D52): it names the app, not the person, and
/// [lookup] never sends it. A 401 `appCheckRequired` is
/// [MenuStoreFailureReason.appNotVerified].
///
/// **No retries, no pre-check.** One [upload] is exactly one request;
/// the call is the probe (architecture.md §14 D10).
///
/// **Nothing personal leaves, nothing private is logged.** The body is
/// [MenuUpload.toJson], which drops the analysis's `options`. Each
/// failure logs one line naming the reason and, when there is one, the
/// HTTP status: never a body, never the install id.
final class BackendMenuStoreClient implements MenuStoreClient {
  /// Creates a client that posts to [baseUrl]'s `/v1/menus` through
  /// [client], identifying the install with [installIdStore]'s id,
  /// proving the app with [appCheck]'s token (none by default) and
  /// logging failures through [logger].
  ///
  /// A null [baseUrl] means this build has no backend configured: every
  /// [upload] then resolves to [MenuStoreFailureReason.notConfigured]
  /// without any I/O at all — not even reading the install id.
  ///
  /// [timeout] bounds the single HTTP request; exceeding it is
  /// [MenuStoreFailureReason.timeout]. It defaults to a classify call's
  /// [analysisRequestTimeout]: the backend analyses a menu its cache does
  /// not hold before it stores it (architecture.md D55).
  ///
  /// `client`, `installIdStore` and `logger` are assigned explicitly
  /// rather than as initializing formals, which would make the parameter
  /// names themselves private.
  new({
    required http.Client client,
    required this.baseUrl,
    required InstallIdStore installIdStore,
    required AppLogger logger,
    required AuthService authService,
    AppCheckTokenProvider appCheck = const NoAppCheckTokenProvider(),
    this.timeout = analysisRequestTimeout,
  }) : // See the constructor doc for why this is not an initializing
       // formal.
       // ignore: prefer_initializing_formals
       _client = client,
       // Same reason as `_client` above.
       // ignore: prefer_initializing_formals
       _appCheck = appCheck,
       // Same reason as `_client` above.
       // ignore: prefer_initializing_formals
       _installIdStore = installIdStore,
       // Same reason as `_client` above.
       // ignore: prefer_initializing_formals
       _authService = authService,
       // Same reason as `_client` above.
       // ignore: prefer_initializing_formals
       _logger = logger;

  /// The header carrying the anonymous install id (`backend_plan.md`
  /// §3.4).
  static const String installIdHeader = 'X-KetoClub-Install-Id';

  /// KetoClub's backend, or null when this build has none.
  final Uri? baseUrl;

  /// How long the single HTTP request is given before it is abandoned.
  final Duration timeout;

  final http.Client _client;
  final InstallIdStore _installIdStore;
  final AppLogger _logger;
  final AppCheckTokenProvider _appCheck;
  final AuthService _authService;

  @override
  bool get isConfigured => baseUrl != null;

  @override
  Future<MenuStoreResult> upload(MenuUpload upload) async {
    final baseUrl = this.baseUrl;
    if (baseUrl == null) {
      return _fail(MenuStoreFailureReason.notConfigured);
    }

    final String body;
    try {
      body = jsonEncode(upload.toJson());
      // A value JSON cannot carry (a non-finite number, issue #478): the
      // upload is refused here, before anything is sent.
      // ignore: avoid_catching_errors
    } on JsonUnsupportedObjectError {
      return _fail(MenuStoreFailureReason.rejected);
    }
    if (utf8.encode(body).length > maxMenuUploadBytes) {
      return _fail(MenuStoreFailureReason.tooLarge);
    }

    // D62: only a signed-in account uploads; with none, nothing is sent.
    final String bearer;
    switch (await _authService.idToken()) {
      case IdToken(:final value):
        bearer = value;
      case NoIdToken(reason: AuthFailureReason.network):
        return _fail(MenuStoreFailureReason.backendUnreachable);
      case NoIdToken():
        return _fail(MenuStoreFailureReason.signedOut);
    }
    final installId = await _installIdStore.id();
    // Asked for only now, as the write is about to go (D52); none is none.
    final appCheckToken = await _appCheck.token();
    final http.Response response;
    try {
      response = await _client
          .post(
            _menusUri(baseUrl),
            headers: <String, String>{
              'Content-Type': 'application/json',
              installIdHeader: installId,
              'Authorization': 'Bearer $bearer',
              appCheckHeader: ?appCheckToken,
            },
            body: body,
          )
          .timeout(timeout);
    } on TimeoutException {
      return _fail(MenuStoreFailureReason.timeout);
    } on Exception {
      // http.ClientException, and what IOClient lets through unwrapped: a
      // TLS HandshakeException, a SocketException while the body is read
      // (issue #278). `services/` may not import dart:io to name them.
      return _fail(MenuStoreFailureReason.backendUnreachable);
    }

    final statusCode = response.statusCode;
    return switch (statusCode) {
      201 => const MenuStored(created: true),
      200 => const MenuStored(created: false),
      202 => const MenuQueuedForReview(),
      429 => _fail(MenuStoreFailureReason.rateLimited, statusCode),
      413 => _fail(MenuStoreFailureReason.tooLarge, statusCode),
      400 || 422 => _fail(MenuStoreFailureReason.rejected, statusCode),
      401 when _bodyReason(response) == 'appCheckRequired' => _fail(
        MenuStoreFailureReason.appNotVerified,
        statusCode,
      ),
      401 => _fail(MenuStoreFailureReason.signedOut, statusCode),
      _ => _fail(_reasonFrom(response), statusCode),
    };
  }

  /// `GET {base}/v1/menus/{source}/place/{id}`: whether the store holds a
  /// menu of [place] from [source] (issue #651).
  ///
  /// Sends no install id (the route needs none) and no body; the path is
  /// the only thing that leaves the device. `200` is [StoredMenuFound]
  /// with the row's `last_seen_at`; `404` naming `menuNotFound` is
  /// [StoredMenuAbsent]. Everything else fails as [upload]'s statuses do,
  /// and a 200 whose body names no readable `last_seen_at` is
  /// [MenuStoreFailureReason.badResponse]. Logs one line per failure,
  /// never the place.
  @override
  Future<StoredMenuLookup> lookup(
    MenuSource source,
    RestaurantPlace place,
  ) async {
    final baseUrl = this.baseUrl;
    if (baseUrl == null) {
      return _lookupFail(MenuStoreFailureReason.notConfigured);
    }
    final http.Response response;
    try {
      response = await _client
          .get(
            _storedMenuUri(baseUrl, source, place.storeKey),
            headers: const <String, String>{'Accept': 'application/json'},
          )
          .timeout(timeout);
    } on TimeoutException {
      return _lookupFail(MenuStoreFailureReason.timeout);
    } on Exception {
      // As in [upload]: `services/` may not import dart:io to name them.
      return _lookupFail(MenuStoreFailureReason.backendUnreachable);
    }
    final statusCode = response.statusCode;
    if (statusCode == 200) {
      final lastSeenAt = _lastSeenAt(response);
      return lastSeenAt == null
          ? _lookupFail(MenuStoreFailureReason.badResponse, statusCode)
          : StoredMenuFound(lastSeenAt: lastSeenAt);
    }
    if (statusCode == 404 && _bodyReason(response) == 'menuNotFound') {
      return const StoredMenuAbsent();
    }
    return _lookupFail(switch (statusCode) {
      429 => MenuStoreFailureReason.rateLimited,
      400 || 422 => MenuStoreFailureReason.rejected,
      _ => _reasonFrom(response),
    }, statusCode);
  }

  /// Logs one line for a failed [lookup] and returns its result.
  StoredMenuLookupFailed _lookupFail(
    MenuStoreFailureReason reason, [
    int? statusCode,
  ]) {
    final status = statusCode == null ? '' : ' (HTTP $statusCode)';
    _logger.warn('Menu lookup failed: ${reason.name}$status');
    return StoredMenuLookupFailed(reason: reason);
  }

  /// The stored-menu route under [base] for [source] and [key], each of
  /// the key's `/`-separated parts escaped as a path segment.
  static Uri _storedMenuUri(Uri base, MenuSource source, String key) {
    final menus = _menusUri(base).toString();
    final path = key.split('/').map(Uri.encodeComponent).join('/');
    return Uri.parse('$menus/${source.name}/$path');
  }

  /// The `last_seen_at` a stored-menu [response] names, or null when its
  /// body names none this client can read.
  static DateTime? _lastSeenAt(http.Response response) {
    final Object? decoded;
    try {
      decoded = jsonDecode(utf8.decode(response.bodyBytes));
    } on FormatException {
      return null;
    }
    if (decoded is! Map<String, Object?>) return null;
    final raw = decoded['last_seen_at'];
    return raw is String ? DateTime.tryParse(raw)?.toUtc() : null;
  }

  /// The `reason` an error [response]'s body names, or null when it names
  /// none.
  static String? _bodyReason(http.Response response) {
    final Object? decoded;
    try {
      decoded = jsonDecode(response.body);
    } on FormatException {
      return null;
    }
    if (decoded is! Map<String, Object?>) return null;
    final reason = decoded['reason'];
    return reason is String ? reason : null;
  }

  /// Logs one line for [reason] (and [statusCode], when the backend
  /// answered) and returns the matching failure.
  MenuStoreFailed _fail(MenuStoreFailureReason reason, [int? statusCode]) {
    final status = statusCode == null ? '' : ' (HTTP $statusCode)';
    _logger.warn('Menu upload failed: ${reason.name}$status');
    return MenuStoreFailed(reason: reason);
  }

  /// The menu-store endpoint under [base]: `{base}/v1/menus`, whether or
  /// not [base] itself ends with a trailing slash.
  static Uri _menusUri(Uri base) {
    final rendered = base.toString();
    final trimmed = rendered.endsWith('/')
        ? rendered.substring(0, rendered.length - 1)
        : rendered;
    return Uri.parse('$trimmed/v1/menus');
  }

  /// The wire reason an error [response]'s body names in its `reason`
  /// field, or [MenuStoreFailureReason.badResponse] when it names none
  /// this client trusts: a non-JSON body, an unknown name, or a
  /// client-only one.
  static MenuStoreFailureReason _reasonFrom(http.Response response) {
    final Object? decoded;
    try {
      decoded = jsonDecode(response.body);
    } on FormatException {
      return MenuStoreFailureReason.badResponse;
    }
    if (decoded is! Map<String, Object?>) {
      return MenuStoreFailureReason.badResponse;
    }
    final name = decoded['reason'];
    if (name is! String) return MenuStoreFailureReason.badResponse;
    for (final reason in _wireReasons) {
      if (reason.name == name) return reason;
    }
    return MenuStoreFailureReason.badResponse;
  }
}

/// A [MenuStoreClient] for a build with no menu store: never configured,
/// and every [upload] and [lookup] is
/// [MenuStoreFailureReason.notConfigured] with no I/O and nothing logged.
final class NoMenuStoreClient implements MenuStoreClient {
  /// Creates the client.
  const new();

  @override
  bool get isConfigured => false;

  @override
  Future<MenuStoreResult> upload(MenuUpload upload) async =>
      const MenuStoreFailed(reason: MenuStoreFailureReason.notConfigured);

  @override
  Future<StoredMenuLookup> lookup(
    MenuSource source,
    RestaurantPlace place,
  ) async => const StoredMenuLookupFailed(
    reason: MenuStoreFailureReason.notConfigured,
  );
}
