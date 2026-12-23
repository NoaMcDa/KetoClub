/// The facts service the app uses: what the device keeps first, then the
/// backend, and only when it may be asked (D64).
library;

import 'package:ketoclub/models/failures.dart';
import 'package:ketoclub/models/menu.dart';
import 'package:ketoclub/models/menu_facts_failure.dart';
import 'package:ketoclub/services/classifier/classifier_router.dart';
import 'package:ketoclub/services/facts/menu_facts_service.dart';
import 'package:ketoclub/services/platform/connectivity.dart';
import 'package:ketoclub/services/storage/menu_facts_cache.dart';

/// A [MenuFactsService] that keeps what it was given, so a menu is asked
/// about once: opening it again, offline or with other preferences, sends
/// nothing.
///
/// In order: a menu in a language nothing reads yet is refused (D40),
/// kept facts are answered whatever the consent, as a kept analysis is
/// (issue #641), and only then are consent and the connection asked and
/// the request made.
final class KeptMenuFactsService implements MenuFactsService {
  /// Creates a service that keeps the answers of [_source].
  const new(this._source, this._cache, this._connectivity);

  final MenuFactsService _source;
  final MenuFactsCache _cache;
  final Connectivity _connectivity;

  @override
  bool get answersKeto => _source.answersKeto;

  @override
  Future<MenuFactsResult> factsOf(
    Menu menu, {
    required bool consentGiven,
  }) async {
    final unserved = unservedLanguageFailure(menu);
    if (unserved != null) {
      return MenuFactsFailed(
        unserved.reason == MenuAnalysisFailureReason.unsupportedLanguage
            ? MenuFactsFailureReason.unsupportedLanguage
            : MenuFactsFailureReason.otherLanguage,
      );
    }
    final kept = await _cache.read(menu);
    if (kept != null && factsCover(kept, menu)) return MenuFactsRead(kept);
    if (!consentGiven) {
      return const MenuFactsFailed(MenuFactsFailureReason.consentWithheld);
    }
    if (!await _connectivity.isOnline()) {
      return const MenuFactsFailed(MenuFactsFailureReason.offline);
    }
    final result = await _source.factsOf(menu, consentGiven: consentGiven);
    if (result case MenuFactsRead(:final facts)) {
      await _cache.write(menu, facts);
    }
    return result;
  }
}
