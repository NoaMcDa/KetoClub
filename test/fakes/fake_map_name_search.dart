import 'package:ketoclub/services/restaurant/map_name_search.dart';

/// A scripted [MapNameSearch] for tests (architecture.md D101): answers
/// [answers] for a name, else [answer], and records every call. [gate],
/// when set, holds every answer until it completes.
class FakeMapNameSearch implements MapNameSearch {
  /// Creates a fake answering [answer], configured unless [isConfigured]
  /// is false.
  new({this.answer = const MapNamesFound([]), this.isConfigured = true});

  @override
  final bool isConfigured;

  /// What every name without an entry in [answers] comes to.
  MapNameResult answer;

  /// One name's answer, by the text searched.
  final Map<String, MapNameResult> answers = <String, MapNameResult>{};

  /// When non-null, every call waits for it before answering.
  Future<void>? gate;

  /// Every name searched, in order.
  final List<String> calls = <String>[];

  @override
  Future<MapNameResult> search(String name) async {
    calls.add(name);
    await gate;
    return answers[name] ?? answer;
  }
}
