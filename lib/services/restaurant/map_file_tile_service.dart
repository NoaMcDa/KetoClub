import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:ketoclub/models/map_tile.dart';
import 'package:ketoclub/services/restaurant/map_name_search.dart';
import 'package:ketoclub/services/restaurant/map_tile_service.dart';
import 'package:ketoclub/utils/geohash.dart';
import 'package:ketoclub/utils/restaurant_name_search.dart';

/// The map's restaurants from the small file that ships beside the web app
/// (issue #823, architecture.md D72), so the map has pins before the server
/// answers, and when it does not. `backend/tools/export_map_file.py` makes
/// the file as part of a deploy; a phone reads it from the web address.
///
/// The map reads the file through [MapTileService], as it reads the server,
/// and shows a cell of it only until the server has answered for that cell.
/// The file is fetched once, on the first cell asked. One that did not
/// arrive is asked for again by a later read; one that is missing, does not
/// read or is of another [version] is no file, and is not asked for again.
///
/// A cell the file holds nothing in is a failure, never an empty tile: only
/// the server may say that a cell is empty. Never throws.
///
/// It also finds a restaurant by name in the file, for when the server
/// cannot (D101).
final class MapFileTileService implements MapTileService, MapNameSearch {
  /// Creates the service, reading [uri] through [client]; a null [uri]
  /// means this build has no file.
  new({
    required http.Client client,
    required this.uri,
    this.timeout = const Duration(seconds: 10),
  })
    // The field is private and the parameter is not.
    // ignore: prefer_initializing_formals
    : _client = client;

  /// The file format this build reads: `VERSION` in the tool that writes it.
  static const int version = 1;

  /// Where the file is, or null when this build has none.
  final Uri? uri;

  /// How long the file is waited for.
  final Duration timeout;

  final http.Client _client;
  Future<List<TilePin>?>? _reading;

  @override
  bool get isConfigured => uri != null;

  @override
  Future<PinTileResult> pins(String cell) async {
    final (:held, :failure) = await _in(cell);
    return failure ?? PinTileRead(PinTile(cell: cell, pins: held), stale: true);
  }

  @override
  Future<ClusterTileResult> clusters(String cell) async {
    final (:held, :failure) = await _in(cell);
    if (failure != null) return failure;
    final children = <String, List<TilePin>>{};
    for (final pin in held) {
      children.putIfAbsent(_cellOf(pin), () => <TilePin>[]).add(pin);
    }
    return ClusterTileRead(
      ClusterTile(
        cell: cell,
        clusters: <MapCluster>[
          for (final MapEntry(key: child, value: pins) in children.entries)
            MapCluster(
              cell: child,
              count: pins.length,
              latitude: _mean(pins.map((pin) => pin.latitude)),
              longitude: _mean(pins.map((pin) => pin.longitude)),
            ),
        ],
      ),
      stale: true,
    );
  }

  @override
  Future<MapNameResult> search(String name) async {
    final file = uri;
    if (file == null) {
      return const MapNamesFailed(MapTileFailureReason.notConfigured);
    }
    final all = await (_reading ??= _read(file));
    if (all == null) {
      return const MapNamesFailed(MapTileFailureReason.badResponse);
    }
    final found = NameQuery(name).find(
      all.where((pin) => pin.name != null),
      nameOf: (pin) => pin.name ?? '',
      idOf: (pin) => pin.id,
    );
    return MapNamesFound(
      List<TilePin>.unmodifiable(found.take(nameSearchMaxResults)),
      more: found.length > nameSearchMaxResults,
    );
  }

  static String _cellOf(TilePin pin) =>
      geohashEncode(pin.latitude, pin.longitude, 5);

  static double _mean(Iterable<double> values) =>
      values.reduce((a, b) => a + b) / values.length;

  /// The file's pins in [cell], or why there are none.
  Future<({List<TilePin> held, MapTileFailed? failure})> _in(
    String cell,
  ) async {
    const none = <TilePin>[];
    final file = uri;
    if (file == null) {
      return (
        held: none,
        failure: const MapTileFailed(MapTileFailureReason.notConfigured),
      );
    }
    final all = await (_reading ??= _read(file));
    final held = <TilePin>[
      for (final pin in all ?? none)
        if (_cellOf(pin).startsWith(cell)) pin,
    ];
    return (
      held: held,
      failure: held.isEmpty
          ? const MapTileFailed(MapTileFailureReason.badResponse)
          : null,
    );
  }

  Future<List<TilePin>?> _read(Uri file) async {
    final http.Response response;
    try {
      response = await _client.get(file).timeout(timeout);
    } on Exception {
      // A timeout, http.ClientException, and what IOClient lets through
      // unwrapped (`services/` may not import dart:io to name it).
      _reading = null;
      return null;
    }
    if (response.statusCode != 200) return null;
    final Object? json;
    try {
      json = jsonDecode(utf8.decode(response.bodyBytes));
    } on FormatException {
      // The host answers a missing file with the app's own page.
      return null;
    }
    if (json is! Map<String, Object?> || json['version'] != version) {
      return null;
    }
    final pins = json['pins'];
    if (pins is! List<Object?>) return null;
    return List<TilePin>.unmodifiable(pins.map(TilePin.tryFrom).nonNulls);
  }
}
