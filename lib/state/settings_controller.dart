import 'package:flutter/foundation.dart';
import 'package:ketoclub/models/analysis.dart';
import 'package:ketoclub/services/menu/menu_repository.dart';
import 'package:ketoclub/services/storage/my_places_store.dart';
import 'package:ketoclub/services/storage/settings_store.dart';
import 'package:ketoclub/services/storage/visit_history_store.dart';

/// Screen state for the Settings screen (architecture.md §6.6).
///
/// Reads and writes the user's preferences — including whether dish text
/// may be sent to Komeet's server for analysis — through a
/// [SettingsStore], and delegates cache clearing to a [MenuRepository].
///
/// Never throws — every service behind it already returns values instead
/// of throwing, or promises not to (architecture.md §18.1).
final class SettingsController extends ChangeNotifier {
  /// Creates a controller over a [SettingsStore] and a [MenuRepository].
  ///
  /// The services are positional and private, matching
  /// `MenuController`: private because a widget reaches a service only
  /// through a controller's own API (architecture.md §5) and a public
  /// field would hand it a way around this class; positional, because a
  /// private field cannot be a named initializing formal in Dart and the
  /// alternative was suppressing a lint on every field. The distinct
  /// types mean a misordered call does not compile.
  /// The visit history defaults to [NoVisitHistoryStore], which remembers
  /// nothing (issue #307), and My places to [NoMyPlacesStore] (issue
  /// #655).
  new(
    this._settings,
    this._repository, [
    this._history = const NoVisitHistoryStore(),
    this._myPlaces = const NoMyPlacesStore(),
  ]);

  final SettingsStore _settings;
  final MenuRepository _repository;

  /// The menus opened on this device (issue #307). [clearCache] empties it
  /// along with the saved menus (issue #314, D23).
  final VisitHistoryStore _history;

  /// The liked restaurants and marked dishes (issue #655). [clearCache]
  /// empties it with the history.
  final MyPlacesStore _myPlaces;

  bool _isBusy = false;
  int _myPlacesCount = 0;
  AppSettings _appSettings = const AppSettings();
  int _recentMenuCount = 0;

  /// Whether an operation is currently reading from or writing to a
  /// store.
  bool get isBusy => _isBusy;

  /// Whether the user has allowed analysis: dish text sent to Komeet's
  /// server, which analyses it itself (D25, D32).
  bool get consentGiven => _appSettings.estimationConsentGiven;

  /// The UI language, as a BCP-47 tag, or null to follow the device
  /// locale.
  String? get languageTag => _appSettings.languageTag;

  /// Which verdicts the menu view keeps by default.
  MenuFilter get filter => _appSettings.filter;

  /// The appearance choice: system, light, or dark (issue #58).
  AppThemeMode get themeMode => _appSettings.themeMode;

  /// How many menus the Recent tab lists (issue #61's Settings section,
  /// #488): the visit history, never the raw cache (D23). A count of
  /// entries, never a byte figure.
  int get recentMenuCount => _recentMenuCount;

  /// How many restaurants My places keeps something about: a like, a
  /// marked dish or a usual order (issue #655).
  int get myPlacesCount => _myPlacesCount;

  /// Whether the Clear action has anything to clear: a menu in the Recent
  /// list or anything in My places.
  bool get hasHistory => _recentMenuCount > 0 || _myPlacesCount > 0;

  /// Reads the [SettingsStore] and the cached-menu count, populating every
  /// other getter.
  Future<void> load() async {
    _isBusy = true;
    notifyListeners();

    _appSettings = await _settings.read();
    _recentMenuCount = (await _history.entries()).length;
    _myPlacesCount = (await _myPlaces.entries()).length;

    _isBusy = false;
    notifyListeners();
  }

  /// Records whether the user agrees to the disclosure in Settings that dish
  /// text is sent to Komeet's server for analysis (architecture.md §11).
  ///
  /// Named rather than positional so a call site reads as a sentence, which
  /// also avoids suppressing `avoid_positional_boolean_parameters`.
  Future<void> setConsent({required bool given}) async {
    _isBusy = true;
    notifyListeners();

    await _change((latest) => latest.copyWith(estimationConsentGiven: given));

    _isBusy = false;
    notifyListeners();
  }

  /// Whether photographs that are hard to read may go to [company]
  /// (architecture.md D107): false until the person says yes.
  bool photosMayGoTo(String company) =>
      _appSettings.photosAnswerFor(company) ?? false;

  /// Records whether photographs may go to [company].
  Future<void> setPhotosMayGoTo(String company, {required bool allowed}) async {
    _isBusy = true;
    notifyListeners();

    await _change(
      (latest) =>
          latest.copyWith(photosAskedAbout: company, photosMayLeave: allowed),
    );

    _isBusy = false;
    notifyListeners();
  }

  /// Sets the UI language to [tag], or clears it — meaning "follow the
  /// device locale" — when [tag] is null.
  ///
  /// [tag] is always passed through to [AppSettings.copyWith]
  /// explicitly, including when it is null, so the sentinel that
  /// `copyWith` uses to mean "leave this field alone" is never mistaken
  /// for a real value: passing null here always clears the tag.
  Future<void> setLanguage(String? tag) async {
    _isBusy = true;
    notifyListeners();

    await _change((latest) => latest.copyWith(languageTag: tag));

    _isBusy = false;
    notifyListeners();
  }

  /// Sets the default menu filter to [filter].
  Future<void> setFilter(MenuFilter filter) async {
    _isBusy = true;
    notifyListeners();

    await _change((latest) => latest.copyWith(filter: filter));

    _isBusy = false;
    notifyListeners();
  }

  /// Sets the appearance mode to [mode] (issue #58).
  Future<void> setThemeMode(AppThemeMode mode) async {
    _isBusy = true;
    notifyListeners();

    await _change((latest) => latest.copyWith(themeMode: mode));

    _isBusy = false;
    notifyListeners();
  }

  /// Applies [change] to the **latest stored** settings, not to the copy
  /// this controller read when Settings opened, and holds what was saved
  /// (issue #287): a field another screen wrote since — the last venue,
  /// the last filter, the place chosen on Explore — is never reverted by
  /// a toggle here.
  Future<void> _change(AppSettings Function(AppSettings latest) change) async {
    _appSettings = await _settings.update(change);
  }

  /// Forgets every cached menu and analysis, through the repository, and
  /// empties the Recent list (the visit history, D23, issue #314) and My
  /// places (the liked restaurants and marked dishes, issue #655), then
  /// re-reads [recentMenuCount] so the Settings screen's count reflects
  /// the clear immediately, without a second [load] call. Also clears the
  /// last-opened venue and last-used filter (issue #55) — a stale
  /// [AppSettings.lastVenue] would otherwise offer to resume a venue whose
  /// cached menu this call just removed.
  Future<void> clearCache() async {
    _isBusy = true;
    notifyListeners();

    await _repository.clearCache();
    await _history.clear();
    await _myPlaces.clear();
    _recentMenuCount = (await _history.entries()).length;
    _myPlacesCount = (await _myPlaces.entries()).length;
    await _change(
      (latest) => latest.copyWith(lastVenue: null, lastFilter: null),
    );

    _isBusy = false;
    notifyListeners();
  }
}
