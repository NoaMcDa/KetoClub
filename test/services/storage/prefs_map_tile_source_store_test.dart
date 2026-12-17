import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/services/storage/map_tile_source_store.dart';
import 'package:ketoclub/utils/map_tiles.dart';
import 'package:shared_preferences/shared_preferences.dart';

const MapTileSource _source = MapTileSource(
  urlTemplate: 'https://tiles.example.org/{z}/{x}/{y}.png',
  attribution: '© Example',
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('PrefsMapTileSourceStore (D63)', () {
    test('keeps a source and forgets it again', () async {
      // Arrange
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final store = PrefsMapTileSourceStore(
        load: SharedPreferences.getInstance,
      );

      // Act and assert
      expect(await store.read(), isNull);
      await store.write(_source);
      expect(await store.read(), _source);
      await store.clear();
      expect(await store.read(), isNull);
      expect((await SharedPreferences.getInstance()).getKeys(), isEmpty);
    });

    test('a kept source the app no longer accepts reads as none', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'ketoclub_map_tile_url_template':
            'http://tiles.example.org/{z}/{x}/{y}',
        'ketoclub_map_tile_attribution': '© Example',
      });
      final store = PrefsMapTileSourceStore(
        load: SharedPreferences.getInstance,
      );

      expect(await store.read(), isNull);
    });

    test('loads the preferences lazily, once', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      var loads = 0;
      final store = PrefsMapTileSourceStore(
        load: () {
          loads++;
          return SharedPreferences.getInstance();
        },
      );

      expect(loads, 0);
      await store.read();
      await store.write(_source);
      await store.clear();
      expect(loads, 1);
    });

    test('a broken loader reads as nothing kept and drops writes', () async {
      final store = PrefsMapTileSourceStore(
        load: () => Future<SharedPreferences>.error(Exception('no prefs')),
      );

      await store.write(_source);
      await store.clear();
      expect(await store.read(), isNull);
    });

    test('NoMapTileSourceStore keeps nothing', () async {
      const store = NoMapTileSourceStore();
      await store.write(_source);
      await store.clear();
      expect(await store.read(), isNull);
    });
  });
}
