/// When KetoClub Premium's paywall may open on its own (architecture.md
/// D53, the owner's decisions of 2026-12-17), as pure decisions.
///
/// A gate opens the paywall whenever a person reaches for a Premium
/// feature: that answers their own tap and is not limited here. Unasked,
/// the paywall opens only at a [PaywallMilestone], each **once ever**, at
/// most [PaywallPolicy.maxPerYear] times in any 365 days, at least
/// [PaywallPolicy.minGap] apart, and never on a day the Support KetoClub
/// page was shown. It never opens on the menu screen or the Waiter Card:
/// a milestone reached there waits for the next time the map or Recent
/// opens, the only screens that ask [PaywallPolicy.due].
library;

import 'package:flutter/foundation.dart';
import 'package:ketoclub/utils/premium_gates.dart';

/// The moments the paywall may open unasked (owner, 2026-12-17). Each is
/// shown at most once in the life of the install; the order is the order
/// two that wait together are shown in.
enum PaywallMilestone {
  /// Signing in on a second device, when sync makes that visible (#658).
  /// Nothing reaches it until sync exists.
  secondDeviceSignIn,

  /// The third separate day on which a menu was opened.
  thirdMenuDay,

  /// The fifth liked restaurant in My places.
  fifthSavedPlace,

  /// A menu that could not load because the device was offline.
  offlineMenuFailure,
}

/// What the device remembers about the unasked paywall and the reminders:
/// milestones reached and shown, when the paywall was shown, the days a
/// menu was opened (at most three are kept: only the third counts), the
/// last day the Support page was shown, and the reminders already given.
///
/// Days are local calendar days written `yyyy-mm-dd`, as [dayOf] writes
/// them.
@immutable
final class PaywallHistory {
  /// Creates a history.
  const new({
    this.reached = const <PaywallMilestone>{},
    this.shown = const <PaywallMilestone>{},
    this.shownAt = const <DateTime>[],
    this.menuDays = const <String>{},
    this.tipDay,
    this.reminded = const <String>{},
  });

  /// The history [json] holds. Anything unreadable in it reads as nothing,
  /// so a damaged record can only make the paywall quieter, never louder:
  /// an unreadable [shown] would show a milestone twice, so any damage
  /// marks every milestone as shown.
  factory fromJson(Object? json) {
    if (json is! Map<String, Object?>) return _silenced;
    try {
      Set<PaywallMilestone> milestones(Object? raw) => {
        for (final name in raw! as List<Object?>)
          PaywallMilestone.values.byName(name! as String),
      };
      Set<String> strings(Object? raw) => {
        for (final value in raw! as List<Object?>) value! as String,
      };
      final shownAt = [
        for (final at in json['shownAt']! as List<Object?>)
          DateTime.parse(at! as String),
      ]..sort();
      return PaywallHistory(
        reached: milestones(json['reached']),
        shown: milestones(json['shown']),
        shownAt: shownAt,
        menuDays: strings(json['menuDays']),
        tipDay: json['tipDay'] as String?,
        reminded: strings(json['reminded']),
      );
    } on Object {
      return _silenced;
    }
  }

  /// A history with nothing in it: a new install.
  static const PaywallHistory empty = PaywallHistory();

  /// Milestones reached, shown or not.
  final Set<PaywallMilestone> reached;

  /// Milestones whose paywall was shown; never shown again.
  final Set<PaywallMilestone> shown;

  /// When the unasked paywall was shown, oldest first.
  final List<DateTime> shownAt;

  /// The days a menu was opened, up to three.
  final Set<String> menuDays;

  /// The last day the Support KetoClub page was shown, or null.
  final String? tipDay;

  /// The reminders already given, by the key the reminder rule writes.
  final Set<String> reminded;

  /// Milestones reached and not yet shown, in [PaywallMilestone] order.
  List<PaywallMilestone> get waiting => [
    for (final milestone in PaywallMilestone.values)
      if (reached.contains(milestone) && !shown.contains(milestone)) milestone,
  ];

  /// This history with the given fields replaced.
  PaywallHistory copyWith({
    Set<PaywallMilestone>? reached,
    Set<PaywallMilestone>? shown,
    List<DateTime>? shownAt,
    Set<String>? menuDays,
    String? tipDay,
    Set<String>? reminded,
  }) => PaywallHistory(
    reached: reached ?? this.reached,
    shown: shown ?? this.shown,
    shownAt: shownAt ?? this.shownAt,
    menuDays: menuDays ?? this.menuDays,
    tipDay: tipDay ?? this.tipDay,
    reminded: reminded ?? this.reminded,
  );

  /// This history as JSON, for the device's preferences.
  Map<String, Object?> toJson() => <String, Object?>{
    'reached': [for (final m in reached) m.name],
    'shown': [for (final m in shown) m.name],
    'shownAt': [for (final at in shownAt) at.toUtc().toIso8601String()],
    'menuDays': menuDays.toList(),
    'tipDay': tipDay,
    'reminded': reminded.toList(),
  };

  /// What a damaged record reads as: every milestone already shown.
  static final PaywallHistory _silenced = PaywallHistory(
    reached: PaywallMilestone.values.toSet(),
    shown: PaywallMilestone.values.toSet(),
  );

  @override
  bool operator ==(Object other) =>
      other is PaywallHistory &&
      setEquals(other.reached, reached) &&
      setEquals(other.shown, shown) &&
      listEquals(other.shownAt, shownAt) &&
      setEquals(other.menuDays, menuDays) &&
      other.tipDay == tipDay &&
      setEquals(other.reminded, reminded);

  @override
  int get hashCode => Object.hash(
    Object.hashAllUnordered(reached),
    Object.hashAllUnordered(shown),
    Object.hashAll(shownAt),
    Object.hashAllUnordered(menuDays),
    tipDay,
    Object.hashAllUnordered(reminded),
  );
}

/// The local calendar day of [at], written `yyyy-mm-dd`.
String dayOf(DateTime at) {
  final local = at.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${local.year.toString().padLeft(4, '0')}-${two(local.month)}-'
      '${two(local.day)}';
}

/// The rules for the unasked paywall (owner, 2026-12-17).
abstract final class PaywallPolicy {
  /// At most this many unasked paywalls in any [year].
  static const int maxPerYear = 3;

  /// The window [maxPerYear] counts in.
  static const Duration year = Duration(days: 365);

  /// At least this long between two unasked paywalls.
  static const Duration minGap = Duration(days: 14);

  /// The menu day that is a milestone: the third.
  static const int menuDaysForMilestone = 3;

  /// The liked restaurant that is a milestone: the fifth.
  static const int savedPlacesForMilestone = 5;

  /// [history] with a menu opened at [now]: the day is added, and the
  /// third separate day reaches [PaywallMilestone.thirdMenuDay].
  static PaywallHistory menuOpened(PaywallHistory history, DateTime now) {
    if (history.menuDays.length >= menuDaysForMilestone) return history;
    final days = {...history.menuDays, dayOf(now)};
    if (days.length == history.menuDays.length) return history;
    final next = history.copyWith(menuDays: days);
    return days.length >= menuDaysForMilestone
        ? reach(next, PaywallMilestone.thirdMenuDay)
        : next;
  }

  /// [history] with [milestone] reached; the same history when it was.
  static PaywallHistory reach(
    PaywallHistory history,
    PaywallMilestone milestone,
  ) => history.reached.contains(milestone)
      ? history
      : history.copyWith(reached: {...history.reached, milestone});

  /// [history] with the Support page shown at [now].
  static PaywallHistory tipShown(PaywallHistory history, DateTime now) {
    final day = dayOf(now);
    return history.tipDay == day ? history : history.copyWith(tipDay: day);
  }

  /// The milestone whose paywall may open now, or null.
  ///
  /// Null unless the free plan's limits apply ([PremiumAccess.limited]:
  /// Premium is sold and not active), a milestone is waiting, the Support
  /// page was not shown today, the last unasked paywall is at least
  /// [minGap] old, and fewer than [maxPerYear] opened in the last [year].
  static PaywallMilestone? due(
    PaywallHistory history, {
    required PremiumAccess access,
    required DateTime now,
  }) {
    if (!access.limited) return null;
    final waiting = history.waiting;
    if (waiting.isEmpty) return null;
    if (history.tipDay == dayOf(now)) return null;
    final recent = [
      for (final at in history.shownAt)
        if (now.difference(at) < year) at,
    ];
    if (recent.length >= maxPerYear) return null;
    if (recent.isNotEmpty && now.difference(recent.last) < minGap) {
      return null;
    }
    return waiting.first;
  }

  /// [history] with [milestone]'s paywall shown at [now]: never again.
  static PaywallHistory shownFor(
    PaywallHistory history,
    PaywallMilestone milestone,
    DateTime now,
  ) => history.copyWith(
    shown: {...history.shown, milestone},
    shownAt: [
      for (final at in history.shownAt)
        if (now.difference(at) < year) at,
      now,
    ],
  );
}
