import 'package:flutter/foundation.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/services/menu/menu_repository.dart';
import 'package:ketoclub/services/storage/settings_store.dart';
import 'package:ketoclub/services/storage/visit_history_store.dart';
import 'package:ketoclub/services/venue/venue_ref_resolver.dart';
import 'package:ketoclub/utils/menu_name.dart';
import 'package:ketoclub/utils/venue_route.dart';

/// Screen state for Explore, the page the map links to (issue #653):
/// what was typed into its website field, and the "Continue with…" row.
///
/// **Explore lists no venues (D39, D61).** It used to find Wolt's venues
/// around a position, a chosen place or a name, on a phone; since the
/// owner's decision of 2026-12-16 a phone does what a browser does, so
/// there is no location, search, chip or card state here any more. The
/// restaurant map is the list.
///
/// [setInput] records what the user typed or pasted and resolves it
/// through [VenueRefResolver] alone: [resolved] and [isInvalid] mean what
/// they always did. A Wolt or 10bis link still resolves, so it opens the
/// menu route, whose page says KetoClub does not open that platform's
/// menus (`MenuFetchFailureReason.platformNotRead`).
///
/// It also reads [AppSettings.lastVenue] (issue #55) so the screen can
/// offer a "Continue with {venue}" row instead of opening it directly on
/// launch. The name shown for that row comes from the visit history first
/// (issue #312), then from the cached menu's own
/// `CachedMenuEntry.venueName` through [MenuRepository.savedMenus] when
/// one is on hand, falling back to the platform id otherwise — the same
/// fallback `SavedScreen` and `MenuScreen` already use for a venue no one
/// named.
final class VenueSearchController extends ChangeNotifier {
  /// Creates a controller with an empty field, over [_settings] and
  /// [_repository] for [load].
  ///
  /// `visitHistory` defaults to [NoVisitHistoryStore], which remembers
  /// nothing (issue #307).
  new(
    this._settings,
    this._repository, {
    VisitHistoryStore visitHistory = const NoVisitHistoryStore(),
  }) : _history = visitHistory;

  final SettingsStore _settings;
  final MenuRepository _repository;

  /// The menus opened on this device (issue #307): the Continue row's
  /// name and city are read from it first (issue #312).
  final VisitHistoryStore _history;

  String _input = '';
  VenueRef? _resolved;
  VenueRef? _lastVenue;
  String? _lastVenueName;
  VenueOpenHint? _lastVenueHint;
  bool _disposed = false;

  /// What the user has typed or pasted.
  String get input => _input;

  /// The reference [input] resolves to, or null when it does not resolve.
  VenueRef? get resolved => _resolved;

  /// True when [input] is a paste ([isPaste]: a link or an id) that does
  /// not resolve to anything readable.
  ///
  /// A word is never invalid (issue #481): it is not a link at all, which
  /// the screen says on submit. Empty input is not invalid either: it is
  /// nothing typed yet.
  bool get isInvalid => isPaste && _resolved == null;

  /// Whether [input] is a pasted link or platform id rather than a word:
  /// it holds a `/` (any URL, readable or not) or is all digits (a 10bis
  /// id).
  bool get isPaste => _isPaste(_input);

  /// Whether [input] is a link or id the screen can open: a pasted
  /// [isPaste] that also [resolved] to a venue (see
  /// [VenueRefResolver.isExplicitLink]). A bare word, hyphenated or not,
  /// is never one; the screen shows its "open link" action only while
  /// this is true (issue #229).
  bool get isExplicitLink => VenueRefResolver.isExplicitLink(_input);

  /// The most recently opened venue, from [AppSettings.lastVenue], once
  /// [load] has completed; null before that, and null when nothing has
  /// ever been opened (issue #55).
  VenueRef? get lastVenue => _lastVenue;

  /// The name to show for [lastVenue] in the "Continue with…" row: the
  /// name the visit history holds for it, else the cached menu's own venue
  /// name when one is saved for it, else its website's host, else its
  /// platform id. A pasted or scanned menu no one named reads as its first
  /// dishes, as every other screen names it (issue #609), and is null when
  /// nothing of it is saved. Null when [lastVenue] is null.
  String? get lastVenueName => _lastVenueName;

  /// What is known about [lastVenue] to pass to its menu route (issue
  /// #312): the name and city its visit-history entry holds, else the
  /// cached menu's own venue name. Never a fallback: unlike
  /// [lastVenueName], a hint carries no platform id or host, so the menu
  /// screen never records one as the venue's name. Null exactly when
  /// [lastVenue] is null.
  VenueOpenHint? get lastVenueHint => _lastVenueHint;

  /// Records [value] and re-resolves. Notifies listeners.
  void setInput(String value) {
    _input = value;
    _resolved = VenueRefResolver.resolve(value);
    _notify();
  }

  /// Empties the field. Notifies listeners.
  void clearSearch() => setInput('');

  /// Reads [AppSettings.lastVenue] and, when set, the name to show for it
  /// (see the class doc). Notifies listeners once.
  ///
  /// Safe to call on every return to Explore, which is when the screen
  /// calls it, since this controller lives as long as the app (issue
  /// #233): it touches only the "Continue with…" row, never the field.
  Future<void> load() async {
    final settings = await _settings.read();
    final lastVenue = settings.lastVenue;
    final known = lastVenue == null ? null : await _knownFor(lastVenue);
    final name = lastVenue == null
        ? null
        : known?.name ??
              VenueRefResolver.websiteHost(lastVenue) ??
              // A pasted menu's id is a content hash: with no name it
              // reads as its first dishes (#609), or stays null so the
              // screen names its source (#288).
              (lastVenue.source == MenuSource.scan
                  ? await _dishesTitleFor(lastVenue)
                  : unnamedVenueName(lastVenue));
    _lastVenue = lastVenue;
    _lastVenueHint = known;
    _lastVenueName = name;
    _notify();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  static bool _isPaste(String value) {
    final trimmed = value.trim();
    if (trimmed.isEmpty) return false;
    return trimmed.contains('/') || _digitsOnly.hasMatch(trimmed);
  }

  /// The first dishes of [ref]'s saved menu ([dishesTitle], issue #609),
  /// or null when nothing of it is saved on this device.
  Future<String?> _dishesTitleFor(VenueRef ref) async {
    final saved = await _repository.savedMenus();
    for (final entry in saved) {
      if (entry.ref == ref) {
        return dishesTitle(entry.firstDishNames, dishCount: entry.dishCount);
      }
    }
    return null;
  }

  /// What is known about [ref] (issue #312): the name and city its
  /// visit-history entry holds, with the cached menu's
  /// `CachedMenuEntry.venueName` standing in for a name the history does
  /// not hold. Either field is null when nothing names it; [load] falls
  /// back to the website's host (D19), else [unnamedVenueName], for
  /// the name it shows.
  Future<VenueOpenHint> _knownFor(VenueRef ref) async {
    final visit = await _history.read(ref);
    final city = visit?.city;
    final remembered = visit?.name;
    if (remembered != null) {
      return VenueOpenHint(name: remembered, city: city);
    }
    final saved = await _repository.savedMenus();
    for (final entry in saved) {
      if (entry.ref == ref) {
        return VenueOpenHint(name: entry.venueName, city: city);
      }
    }
    return VenueOpenHint(city: city);
  }
}

/// Bare tokens made only of ASCII digits: a pasted 10bis id, the same
/// test [VenueRefResolver] applies.
final RegExp _digitsOnly = RegExp(r'^[0-9]+$');
