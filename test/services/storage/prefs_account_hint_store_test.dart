import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/services/storage/account_hint_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('PrefsAccountHintStore', () {
    test('remembers a sign-in and forgets it again', () async {
      // Arrange
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final store = PrefsAccountHintStore(load: SharedPreferences.getInstance);

      // Act and assert
      expect(await store.wasSignedIn(), isFalse);
      await store.setSignedIn(signedIn: true);
      expect(await store.wasSignedIn(), isTrue);
      await store.setSignedIn(signedIn: false);
      expect(await store.wasSignedIn(), isFalse);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getKeys(), isEmpty);
    });

    test('loads the preferences lazily, once', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      var loads = 0;
      final store = PrefsAccountHintStore(
        load: () {
          loads++;
          return SharedPreferences.getInstance();
        },
      );

      expect(loads, 0);
      await store.wasSignedIn();
      await store.setSignedIn(signedIn: true);
      expect(loads, 1);
    });

    test('a broken loader reads as signed out and drops writes', () async {
      final store = PrefsAccountHintStore(
        load: () async => throw Exception('no channel'),
      );

      await store.setSignedIn(signedIn: true);
      expect(await store.wasSignedIn(), isFalse);
    });
  });

  test('NoAccountHintStore remembers nothing', () async {
    const store = NoAccountHintStore();

    await store.setSignedIn(signedIn: true);
    expect(await store.wasSignedIn(), isFalse);
  });
}
