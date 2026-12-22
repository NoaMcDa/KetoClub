import 'package:ketoclub/services/storage/settings_store.dart';

/// A [SettingsStore] backed by an in-memory field, defaulting to
/// [AppSettings] defaults like a virgin store.
final class FakeSettingsStore implements SettingsStore {
  /// Creates a store seeded with [initial], or with defaults when
  /// omitted.
  new({AppSettings? initial})
    : _settings = initial ?? const AppSettings(),
      _saved = initial != null;

  AppSettings _settings;

  /// What [hasSaved] answers: true once seeded or saved to.
  bool _saved;

  /// How many times the settings were saved, by [write] or by [update].
  int writeCallCount = 0;

  @override
  Future<AppSettings> read() async => _settings;

  @override
  Future<bool> hasSaved() async => _saved;

  @override
  Future<void> write(AppSettings settings) async {
    writeCallCount++;
    _saved = true;
    _settings = settings;
  }

  @override
  Future<AppSettings> update(
    AppSettings Function(AppSettings latest) change,
  ) async {
    writeCallCount++;
    _saved = true;
    return _settings = change(_settings);
  }
}
