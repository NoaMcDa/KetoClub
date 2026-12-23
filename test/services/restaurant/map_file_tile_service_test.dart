import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ketoclub/services/restaurant/map_file_tile_service.dart';
import 'package:ketoclub/services/restaurant/map_tile_service.dart';

final Uri _uri = Uri.parse('https://web.example/map_restaurants.json');

const MapTileFailed _noFile = MapTileFailed(MapTileFailureReason.badResponse);

/// A file as the tool writes it, of two restaurants in cell `sv8wr` and one
/// in `sv8wx`, beside a pin that does not read.
String _file({Object? version = 1}) => jsonEncode(<String, Object?>{
  'version': version,
  'made_at': '2026-12-23T10:00:00Z',
  'pins': <Object?>[
    _pin('place_1', 'גריל', 32.07, 34.78),
    _pin('place_2', 'Cafe', 32.08, 34.79),
    _pin('place_3', 'Sushi', 32.085, 34.78),
    <String, Object?>{'id': 'broken'},
  ],
});

Map<String, Object?> _pin(String id, String name, double lat, double lng) =>
    <String, Object?>{
      'id': id,
      'name': name,
      'lat': lat,
      'lng': lng,
      'score': 7.5,
      'green': 3,
      'source': 'scan',
    };

void main() {
  late List<http.BaseRequest> requests;

  setUp(() => requests = <http.BaseRequest>[]);

  MapFileTileService service(
    FutureOr<http.Response> Function() answer, {
    bool noFile = false,
  }) => MapFileTileService(
    client: MockClient((request) async {
      requests.add(request);
      return await answer();
    }),
    uri: noFile ? null : _uri,
    timeout: const Duration(milliseconds: 20),
  );

  http.Response ok(String body) => http.Response.bytes(utf8.encode(body), 200);

  group('MapFileTileService (D72)', () {
    test('answers the pins of a cell, fetching the file once', () async {
      // Arrange
      final file = service(() => ok(_file()));

      // Act
      final cells = await Future.wait(<Future<PinTileResult>>[
        file.pins('sv8wr'),
        file.pins('sv8wx'),
      ]);

      // Assert
      expect(file.isConfigured, isTrue);
      final [wr as PinTileRead, wx as PinTileRead] = cells;
      expect(wr.stale, isTrue);
      expect(wr.tile.pins.map((pin) => pin.name), ['גריל', 'Cafe']);
      expect(wx.tile.pins.map((pin) => pin.id), ['place_3']);
      expect(requests.single.url, _uri);
      expect(requests.single.headers, isEmpty);
    });

    test('counts the restaurants of a wider cell by their own', () async {
      // Act
      final result = await service(() => ok(_file())).clusters('sv8w');

      // Assert
      final clusters = (result as ClusterTileRead).tile.clusters;
      expect(clusters.map((c) => (c.cell, c.count)), [
        ('sv8wr', 2),
        ('sv8wx', 1),
      ]);
      expect(clusters.first.latitude, closeTo(32.075, 1e-9));
      expect(clusters.first.longitude, closeTo(34.785, 1e-9));
    });

    test('says nothing of a cell it holds no restaurant in', () async {
      // Act
      final file = service(() => ok(_file()));

      // Assert
      expect(await file.pins('sv8wz'), _noFile);
      expect(await file.clusters('sv9x'), _noFile);
    });

    final notFiles = <String, http.Response Function()>{
      'a missing file': () => http.Response('', 404),
      "the app's own page in its place": () => ok('<!DOCTYPE html>'),
      'a broken file': () => ok(_file().substring(0, 60)),
      'bytes that are not UTF-8': () => http.Response.bytes([0xff], 200),
      'another format': () => ok(_file(version: 2)),
      'a file with no version': () => ok(_file(version: null)),
      'a list': () => ok('[]'),
      'no pins': () => ok('{"version":1}'),
    };
    for (final MapEntry(key: name, value: answer) in notFiles.entries) {
      test('$name is no file, and is asked for once', () async {
        // Arrange
        final file = service(answer);

        // Act and assert
        expect(await file.pins('sv8wr'), _noFile);
        expect(await file.clusters('sv8w'), _noFile);
        expect(requests, hasLength(1));
      });
    }

    test('a file that did not arrive is asked for again', () async {
      // Arrange
      final answers = <FutureOr<http.Response> Function()>[
        () => throw http.ClientException('no network'),
        () => Completer<http.Response>().future,
        () => ok(_file()),
      ];
      final file = service(() => answers.removeAt(0)());

      // Act and assert
      expect(await file.pins('sv8wr'), _noFile);
      expect(await file.pins('sv8wr'), _noFile);
      expect(await file.pins('sv8wr'), isA<PinTileRead>());
    });

    test('with no address it asks for nothing', () async {
      // Arrange
      final file = service(() => ok(_file()), noFile: true);

      // Assert
      expect(file.isConfigured, isFalse);
      expect(
        await file.pins('sv8wr'),
        const MapTileFailed(MapTileFailureReason.notConfigured),
      );
      expect(requests, isEmpty);
    });
  });
}
