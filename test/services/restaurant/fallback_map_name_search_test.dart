import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ketoclub/services/restaurant/map_file_tile_service.dart';
import 'package:ketoclub/services/restaurant/map_name_search.dart';
import 'package:ketoclub/services/restaurant/map_tile_service.dart';

import '../../fakes/fake_map_name_search.dart';
import '../../fakes/fake_map_tile_service.dart';

const MapNamesFailed _unreachable = MapNamesFailed(
  MapTileFailureReason.backendUnreachable,
);

/// The shipped file over [pins], written as `export_map_file.py` does.
MapFileTileService _file(String pins, {int status = 200}) => MapFileTileService(
  client: MockClient(
    (_) async => http.Response('{"version": 1, "pins": [$pins]}', status),
  ),
  uri: Uri.parse('https://web.example/map_restaurants.json'),
);

String _pin(String id, String name) =>
    '{"id": "$id", "name": "$name", "lat": 32.8, "lng": 34.99, '
    '"score": null, "green": 0, "source": "scan"}';

void main() {
  group('FallbackMapNameSearch (D101)', () {
    final grill = samplePin('place_1', name: 'Grill');

    test("the server's answer is the answer, an empty one too", () async {
      final saved = FakeMapNameSearch(answer: MapNamesFound([grill]));
      final search = FallbackMapNameSearch(
        server: FakeMapNameSearch(),
        saved: saved,
      );

      expect(await search.search('grill'), const MapNamesFound([]));
      expect(saved.calls, isEmpty);
    });

    test('the saved file answers when the server cannot, and says why '
        'the server did not', () async {
      final search = FallbackMapNameSearch(
        server: FakeMapNameSearch(answer: _unreachable),
        saved: FakeMapNameSearch(answer: MapNamesFound([grill], more: true)),
      );

      expect(
        await search.search('grill'),
        MapNamesFound(
          [grill],
          more: true,
          serverFailure: MapTileFailureReason.backendUnreachable,
        ),
      );
    });

    test('a name the file does not have stays a failure: it may be on the '
        'map', () async {
      for (final saved in [
        FakeMapNameSearch(),
        FakeMapNameSearch(
          answer: const MapNamesFailed(MapTileFailureReason.badResponse),
        ),
        FakeMapNameSearch(isConfigured: false),
      ]) {
        final search = FallbackMapNameSearch(
          server: FakeMapNameSearch(answer: _unreachable),
          saved: saved,
        );

        expect(await search.search('grill'), _unreachable);
      }
    });

    test('with no server there is no search, whatever the file has', () async {
      final saved = FakeMapNameSearch(answer: MapNamesFound([grill]));
      final search = FallbackMapNameSearch(
        server: const NoMapNameSearch(),
        saved: saved,
      );

      expect(search.isConfigured, isFalse);
      expect(
        await search.search('grill'),
        const MapNamesFailed(MapTileFailureReason.notConfigured),
      );
      expect(saved.calls, isEmpty);
    });
  });

  group('MapFileTileService.search (D101)', () {
    test('finds a name in the file, best match first', () async {
      final file = _file(
        [_pin('a', 'Bar and grill'), _pin('b', 'Grill two')].join(','),
      );

      final result = await file.search('GRILL') as MapNamesFound;

      expect(result.pins.map((pin) => pin.id), ['b', 'a']);
      expect(result.more, isFalse);
    });

    test('answers ten and says there are more', () async {
      final file = _file(
        [for (var i = 10; i < 21; i++) _pin('$i', 'Chain $i')].join(','),
      );

      final result = await file.search('chain') as MapNamesFound;

      expect(result.pins, hasLength(10));
      expect(result.more, isTrue);
    });

    test('a file that did not arrive is a failure, not an empty map', () async {
      expect(
        await _file('', status: 404).search('grill'),
        const MapNamesFailed(MapTileFailureReason.badResponse),
      );
      expect(
        await MapFileTileService(
          client: MockClient((_) => fail('nothing may be sent')),
          uri: null,
        ).search('grill'),
        const MapNamesFailed(MapTileFailureReason.notConfigured),
      );
    });
  });
}
