/// What this device still has to send of a person's own history, and which
/// copy on the backend it belongs to (architecture.md D104, issue #658).
///
/// The journal is empty and records nothing until the person switches the
/// sync on. From then on the two stores that hold the history write each
/// change here before they make it, and `HistorySyncController` sends what is
/// here and takes out what arrived. A removal is therefore always something
/// the person did: a store that was lost or cannot be read adds nothing.
library;

import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:hive/hive.dart';
import 'package:ketoclub/models/history_item.dart';

/// Which copy on the backend this device syncs with. Both fields are null
/// until the first answer.
@immutable
final class HistoryLink {
  /// Creates a link.
  const new({this.account, this.copyId});

  /// The backend's one-way mark of the account.
  final String? account;

  /// The copy's id.
  final String? copyId;

  @override
  bool operator ==(Object other) =>
      other is HistoryLink &&
      other.account == account &&
      other.copyId == copyId;

  @override
  int get hashCode => Object.hash(account, copyId);
}

/// On-device storage for the changes still to send. No method throws: a
/// broken store reads as switched off.
abstract interface class HistoryJournal {
  /// Fires after changes were added.
  Stream<void> get additions;

  /// The link, or null while the sync is off.
  Future<HistoryLink?> link();

  /// Switches the sync on, with nothing to send and no copy known yet.
  Future<void> open();

  /// Remembers [link]. Does nothing while the sync is off.
  Future<void> remember(HistoryLink link);

  /// Switches the sync off and forgets the link and everything to send.
  Future<void> close();

  /// What is still to send, by [HistoryItem.id].
  Future<Map<String, HistoryItem>> pending();

  /// Adds [items], each in place of an earlier change to the same thing.
  /// Does nothing while the sync is off. One that does not fit is left out.
  Future<void> add(Iterable<HistoryItem> items);

  /// Takes out [items], which the backend has now, unless the person changed
  /// one again since.
  Future<void> sent(Iterable<HistoryItem> items);
}

/// A [HistoryJournal] in a Hive box of JSON strings, opened on first use.
final class HiveHistoryJournal implements HistoryJournal {
  /// Creates a journal over the box [openBox] returns.
  new({required this.openBox});

  /// Opens (or creates) the backing box, on first use.
  final Future<Box<String>> Function() openBox;

  static const String _linkKey = 'link';
  static const String _itemPrefix = 'item/';

  final StreamController<void> _additions = StreamController<void>.broadcast();
  Future<Box<String>>? _box;

  @override
  Stream<void> get additions => _additions.stream;

  /// Runs [action] on the box, or answers [otherwise] when it is broken.
  Future<T> _run<T>(
    T otherwise,
    FutureOr<T> Function(Box<String> box) action,
  ) async {
    try {
      return await action(await (_box ??= openBox()));
      // A broken box is a miss, never a throw.
      // ignore: avoid_catching_errors
    } on HiveError {
      _box = null;
      return otherwise;
    } on Exception {
      _box = null;
      return otherwise;
    }
  }

  /// A key within Hive's 255 bytes, whatever the item's address is.
  static String _keyOf(HistoryItem item) =>
      '$_itemPrefix${sha256.convert(utf8.encode(item.id))}';

  static Object? _decode(String? raw) {
    if (raw == null) return null;
    try {
      return jsonDecode(raw);
    } on FormatException {
      return null;
    }
  }

  static HistoryLink? _linkIn(Box<String> box) {
    final json = _decode(box.get(_linkKey));
    if (json is! Map<String, Object?>) return null;
    final account = json['account'];
    final copyId = json['copyId'];
    return HistoryLink(
      account: account is String ? account : null,
      copyId: copyId is String ? copyId : null,
    );
  }

  static Future<void> _putLink(Box<String> box, HistoryLink link) => box.put(
    _linkKey,
    jsonEncode(<String, Object?>{
      'account': link.account,
      'copyId': link.copyId,
    }),
  );

  @override
  Future<HistoryLink?> link() => _run(null, _linkIn);

  @override
  Future<void> open() => _run(null, (box) async {
    await box.clear();
    await _putLink(box, const HistoryLink());
  });

  @override
  Future<void> remember(HistoryLink link) => _run(null, (box) async {
    if (box.containsKey(_linkKey)) await _putLink(box, link);
  });

  @override
  Future<void> close() => _run(null, (box) async {
    await box.clear();
  });

  @override
  Future<Map<String, HistoryItem>> pending() =>
      _run(const <String, HistoryItem>{}, (box) {
        final items = <String, HistoryItem>{};
        for (final key in box.keys) {
          if (key is! String || !key.startsWith(_itemPrefix)) continue;
          final item = HistoryItem.tryFrom(_decode(box.get(key)));
          if (item != null) items[item.id] = item;
        }
        return items;
      });

  @override
  Future<void> add(Iterable<HistoryItem> items) async {
    final entries = <String, String>{
      for (final item in items)
        if (item.fits) _keyOf(item): jsonEncode(item.toJson()),
    };
    if (entries.isEmpty) return;
    final added = await _run(false, (box) async {
      if (!box.containsKey(_linkKey)) return false;
      await box.putAll(entries);
      return true;
    });
    if (added) _additions.add(null);
  }

  @override
  Future<void> sent(Iterable<HistoryItem> items) => _run(null, (box) async {
    await box.deleteAll(<String>[
      for (final item in items)
        if (box.get(_keyOf(item)) == jsonEncode(item.toJson())) _keyOf(item),
    ]);
  });
}
