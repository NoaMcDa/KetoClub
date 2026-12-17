import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/services/storage/paywall_history_store.dart';
import 'package:ketoclub/utils/paywall_milestones.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('PrefsPaywallHistoryStore (D53)', () {
    test('reads empty, then what it wrote', () async {
      // Arrange
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final store = PrefsPaywallHistoryStore(
        load: SharedPreferences.getInstance,
      );
      final history = PaywallPolicy.reach(
        PaywallHistory.empty,
        PaywallMilestone.offlineMenuFailure,
      );

      // Act and assert
      expect(await store.read(), PaywallHistory.empty);
      await store.write(history);
      expect(await store.read(), history);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getKeys(), {paywallHistoryKey});
    });

    test('loads the preferences lazily, once', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      var loads = 0;
      final store = PrefsPaywallHistoryStore(
        load: () {
          loads++;
          return SharedPreferences.getInstance();
        },
      );

      expect(loads, 0);
      await store.read();
      await store.write(PaywallHistory.empty);
      expect(loads, 1);
    });

    test('a damaged record and a broken loader show nothing', () async {
      // Arrange
      SharedPreferences.setMockInitialValues(<String, Object>{
        paywallHistoryKey: '{not json',
      });
      final damaged = PrefsPaywallHistoryStore(
        load: SharedPreferences.getInstance,
      );
      final broken = PrefsPaywallHistoryStore(
        load: () => Future<SharedPreferences>.error(Exception('no prefs')),
      );

      // Act
      final fromDamaged = await damaged.read();
      final fromBroken = await broken.read();
      await broken.write(PaywallHistory.empty);

      // Assert
      expect(fromDamaged.waiting, isEmpty);
      expect(fromDamaged.shown, PaywallMilestone.values.toSet());
      expect(fromBroken.waiting, isEmpty);
    });
  });

  test('the memory and no-op stores', () async {
    final memory = MemoryPaywallHistoryStore();
    final history = PaywallPolicy.reach(
      PaywallHistory.empty,
      PaywallMilestone.thirdMenuDay,
    );
    await memory.write(history);
    expect(await memory.read(), history);

    const none = NoPaywallHistoryStore();
    await none.write(history);
    expect(await none.read(), PaywallHistory.empty);
  });
}
