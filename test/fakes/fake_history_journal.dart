import 'dart:async';

import 'package:ketoclub/models/history_item.dart';
import 'package:ketoclub/services/storage/history_journal.dart';

/// A [HistoryJournal] in memory, switched off until [open] (D104).
final class FakeHistoryJournal implements HistoryJournal {
  final StreamController<void> _additions = StreamController<void>.broadcast();
  final Map<String, HistoryItem> _items = <String, HistoryItem>{};
  HistoryLink? _link;

  @override
  Stream<void> get additions => _additions.stream;

  @override
  Future<HistoryLink?> link() async => _link;

  @override
  Future<void> open() async {
    _items.clear();
    _link = const HistoryLink();
  }

  @override
  Future<void> remember(HistoryLink link) async {
    if (_link != null) _link = link;
  }

  @override
  Future<void> close() async {
    _items.clear();
    _link = null;
  }

  @override
  Future<Map<String, HistoryItem>> pending() async =>
      Map<String, HistoryItem>.of(_items);

  @override
  Future<void> add(Iterable<HistoryItem> items) async {
    final fitting = items.where((item) => item.fits).toList();
    if (_link == null || fitting.isEmpty) return;
    for (final item in fitting) {
      _items[item.id] = item;
    }
    _additions.add(null);
  }

  @override
  Future<void> sent(Iterable<HistoryItem> items) async {
    for (final item in items) {
      if (_items[item.id] == item) _items.remove(item.id);
    }
  }
}
