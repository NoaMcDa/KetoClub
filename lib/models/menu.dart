import 'package:flutter/foundation.dart';
import 'package:ketoclub/models/venue.dart';

/// Element-wise list equality, used by every `==` in this file.
///
/// Not shared with other model files: each keeps its own copy so it stays
/// self-contained (architecture.md §18.2).
bool _listEquals<T>(List<T> a, List<T> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

/// One option group offered with a dish, e.g. a choice of side
/// (architecture.md §7).
///
/// [required] and [paid] are facts only Wolt supplies today (#516): every
/// other source, and every entry cached before they existed, leaves both
/// null. Neither is part of `dishSearchText`, so neither changes a menu's
/// fingerprint.
@immutable
final class DishOption {
  /// Creates an option group labelled [name], offering [values].
  ///
  /// [required] says whether the diner must choose from the group, and
  /// [paid] whether each value costs extra, parallel to [values]; both
  /// are null when the source says nothing.
  const new({
    required this.name,
    required this.values,
    this.required,
    this.paid,
  });

  /// Reads an option group written by [toJson].
  ///
  /// Returns null for any shape mismatch of `name` or `values` and never
  /// throws. `required` and `paid` are read tolerantly, as
  /// `Dish.page` is: `required` is null unless it is a bool, `paid`
  /// is null unless it is a list of bools as long as [values]. A wrong
  /// type never fails the entry, and an entry written before these
  /// fields existed reads with both null.
  static DishOption? tryFrom(Map<String, Object?> json) {
    final name = json['name'];
    final rawValues = json['values'];
    if (name is! String || name.isEmpty) return null;
    if (rawValues is! List<Object?>) return null;
    final values = <String>[];
    for (final value in rawValues) {
      if (value is! String) return null;
      values.add(value);
    }
    final rawRequired = json['required'];
    return DishOption(
      name: name,
      values: values,
      required: rawRequired is bool ? rawRequired : null,
      paid: _tryPaid(json['paid'], values.length),
    );
  }

  /// [raw] as a list of [length] bools, or null for anything else.
  static List<bool>? _tryPaid(Object? raw, int length) {
    if (raw is! List<Object?> || raw.length != length) return null;
    final paid = <bool>[];
    for (final entry in raw) {
      if (entry is! bool) return null;
      paid.add(entry);
    }
    return paid;
  }

  /// The option group label, e.g. "Choice of side".
  final String name;

  /// The value labels offered, e.g. `["Potato purée", "Green salad"]`.
  ///
  /// Callers must not mutate the list passed to the constructor.
  final List<String> values;

  /// Whether the diner must choose from this group: true when the source
  /// says at least one choice is needed, false when none is, null when
  /// the source says nothing.
  final bool? required;

  /// Whether each of [values] costs extra, in the same order and of the
  /// same length; null when the source says nothing about prices.
  ///
  /// Callers must not mutate the list passed to the constructor.
  final List<bool>? paid;

  /// Writes a form [tryFrom] can read back. Always writes `required` and
  /// `paid`, after `values`, null included.
  Map<String, Object?> toJson() => <String, Object?>{
    'name': name,
    'values': values,
    'required': required,
    'paid': paid,
  };

  @override
  bool operator ==(Object other) {
    if (other is! DishOption) return false;
    final otherPaid = other.paid;
    final ownPaid = paid;
    final samePaid = otherPaid == null || ownPaid == null
        ? identical(otherPaid, ownPaid)
        : _listEquals(otherPaid, ownPaid);
    return other.name == name &&
        _listEquals(other.values, values) &&
        other.required == required &&
        samePaid;
  }

  @override
  int get hashCode {
    final ownPaid = paid;
    return Object.hash(
      name,
      Object.hashAll(values),
      required,
      ownPaid == null ? null : Object.hashAll(ownPaid),
    );
  }

  @override
  String toString() =>
      'DishOption($name: $values, required: $required, paid: $paid)';
}

/// One menu item (architecture.md §7).
@immutable
final class Dish {
  /// Creates a dish. [description] should be `''`, never null, when the
  /// platform did not supply one. A dish carries no photo: Komeet
  /// shows no platform's photographs (architecture.md D39). [page] is the
  /// 1-based page of a scanned menu the dish is printed on, and null for
  /// every platform menu and whenever the page is unknown.
  const new({
    required this.id,
    required this.name,
    required this.description,
    required this.price,
    required this.options,
    this.page,
    this.unsure = false,
    this.copied = false,
  });

  /// Reads a dish written by [toJson].
  ///
  /// Returns null for any shape mismatch — including a negative
  /// [price] or a malformed option — and never throws. `page` is read
  /// tolerantly: absent, null, non-int or below 1 all decode to a null
  /// [page], never to a failure of the whole entry. An `imageUrl` key,
  /// which entries cached before D39 hold, is ignored.
  static Dish? tryFrom(Map<String, Object?> json) {
    final id = json['id'];
    final name = json['name'];
    final rawDescription = json['description'];
    final rawPrice = json['price'];
    final rawOptions = json['options'];
    final rawPage = json['page'];
    if (id is! String || id.isEmpty) return null;
    if (name is! String || name.isEmpty) return null;
    if (rawDescription != null && rawDescription is! String) return null;
    final description = rawDescription is String ? rawDescription : '';
    if (rawPrice is! num || rawPrice < 0) return null;
    if (rawOptions is! List<Object?>) return null;
    final options = <DishOption>[];
    for (final rawOption in rawOptions) {
      if (rawOption is! Map<String, Object?>) return null;
      final option = DishOption.tryFrom(rawOption);
      if (option == null) return null;
      options.add(option);
    }
    return Dish(
      id: id,
      name: name,
      description: description,
      price: rawPrice.toDouble(),
      options: options,
      page: rawPage is int && rawPage >= 1 ? rawPage : null,
      unsure: json['unsure'] == true,
      copied: json['copied'] == true,
    );
  }

  /// The platform id, stable across refetches.
  final String id;

  /// The dish name, exactly as printed on the menu.
  final String name;

  /// The dish description. `''` when the platform supplied none, never
  /// null.
  final String description;

  /// The price in major units (ILS), already converted from the
  /// platform's own units (e.g. agorot).
  final double price;

  /// Option groups offered with the dish, e.g. a choice of side.
  ///
  /// Callers must not mutate the list passed to the constructor.
  final List<DishOption> options;

  /// The 1-based page of a scanned menu this dish is printed on. Null for
  /// a platform menu, and whenever the page is unknown or was not a
  /// positive integer.
  final int? page;

  /// Whether the dish may have been misread off a photograph (architecture.md
  /// D107), or may not be on the menu at all. The card then says to check it
  /// on the menu, and it is never "order as it is" (`withoutUnsureGreens`).
  final bool unsure;

  /// Whether a company's model copied the dish off a photograph (D107). It
  /// does not say when it is unsure, so the card of every such dish says to
  /// check it on the menu.
  final bool copied;

  /// Writes a form [tryFrom] can read back. `unsure` and `copied` are written
  /// only when true.
  Map<String, Object?> toJson() => <String, Object?>{
    'id': id,
    'name': name,
    'description': description,
    'price': price,
    'options': options.map((option) => option.toJson()).toList(),
    'page': page,
    if (unsure) 'unsure': true,
    if (copied) 'copied': true,
  };

  @override
  bool operator ==(Object other) =>
      other is Dish &&
      other.id == id &&
      other.name == name &&
      other.description == description &&
      other.price == price &&
      _listEquals(other.options, options) &&
      other.page == page &&
      other.unsure == unsure &&
      other.copied == copied;

  @override
  int get hashCode => Object.hash(
    id,
    name,
    description,
    price,
    Object.hashAll(options),
    page,
    unsure,
    copied,
  );

  @override
  String toString() =>
      page == null ? 'Dish($id: $name)' : 'Dish($id: $name, page $page)';
}

/// One menu section, e.g. "Steaks" (architecture.md §7).
@immutable
final class MenuCategory {
  /// Creates a category named [name], containing [dishes].
  const new({required this.id, required this.name, required this.dishes});

  /// Reads a category written by [toJson].
  ///
  /// Returns null for any shape mismatch, including a malformed dish,
  /// and never throws.
  static MenuCategory? tryFrom(Map<String, Object?> json) {
    final id = json['id'];
    final name = json['name'];
    final rawDishes = json['dishes'];
    if (id is! String || id.isEmpty) return null;
    if (name is! String || name.isEmpty) return null;
    if (rawDishes is! List<Object?>) return null;
    final dishes = <Dish>[];
    for (final rawDish in rawDishes) {
      if (rawDish is! Map<String, Object?>) return null;
      final dish = Dish.tryFrom(rawDish);
      if (dish == null) return null;
      dishes.add(dish);
    }
    return MenuCategory(id: id, name: name, dishes: dishes);
  }

  /// The platform id of this category.
  final String id;

  /// The category name, exactly as printed on the menu.
  final String name;

  /// The dishes in this category, in menu order.
  ///
  /// Callers must not mutate the list passed to the constructor.
  final List<Dish> dishes;

  /// Writes a form [tryFrom] can read back.
  Map<String, Object?> toJson() => <String, Object?>{
    'id': id,
    'name': name,
    'dishes': dishes.map((dish) => dish.toJson()).toList(),
  };

  @override
  bool operator ==(Object other) =>
      other is MenuCategory &&
      other.id == id &&
      other.name == name &&
      _listEquals(other.dishes, dishes);

  @override
  int get hashCode => Object.hash(id, name, Object.hashAll(dishes));

  @override
  String toString() => 'MenuCategory($id: $name, ${dishes.length} dishes)';
}

/// A menu fetched from one platform for one venue (architecture.md §7).
@immutable
final class Menu {
  /// Creates a menu for [venueRef], fetched at [fetchedAt]. [venueName]
  /// is optional: a pasted or scanned menu does not name its venue, and a
  /// menu with no name is still a valid menu.
  const new({
    required this.venueRef,
    required this.currency,
    required this.fetchedAt,
    required this.categories,
    this.venueName,
  });

  /// Reads a menu written by [toJson].
  ///
  /// Returns null for any shape mismatch, including a malformed
  /// [VenueRef], category, or timestamp, and never throws. `venueName`
  /// is read tolerantly: absent (as in every entry cached before this
  /// field existed) or null both decode to a null [venueName], and only
  /// a present-but-non-string value fails the whole entry.
  static Menu? tryFrom(Map<String, Object?> json) {
    final rawVenueRef = json['venueRef'];
    final currency = json['currency'];
    final rawFetchedAt = json['fetchedAt'];
    final rawCategories = json['categories'];
    final rawVenueName = json['venueName'];
    if (rawVenueRef is! Map<String, Object?>) return null;
    final venueRef = VenueRef.tryFrom(rawVenueRef);
    if (venueRef == null) return null;
    if (currency is! String || currency.isEmpty) return null;
    if (rawFetchedAt is! String) return null;
    final fetchedAt = DateTime.tryParse(rawFetchedAt);
    if (fetchedAt == null) return null;
    if (rawCategories is! List<Object?>) return null;
    if (rawVenueName != null && rawVenueName is! String) return null;
    final categories = <MenuCategory>[];
    for (final rawCategory in rawCategories) {
      if (rawCategory is! Map<String, Object?>) return null;
      final category = MenuCategory.tryFrom(rawCategory);
      if (category == null) return null;
      categories.add(category);
    }
    return Menu(
      venueRef: venueRef,
      currency: currency,
      fetchedAt: fetchedAt,
      categories: categories,
      venueName: rawVenueName is String ? rawVenueName : null,
    );
  }

  /// How to fetch this menu again.
  final VenueRef venueRef;

  /// The currency dish prices are in, e.g. "ILS".
  final String currency;

  /// When this menu was fetched from the platform.
  final DateTime fetchedAt;

  /// The menu's sections, in menu order.
  ///
  /// Callers must not mutate the list passed to the constructor.
  final List<MenuCategory> categories;

  /// The restaurant's name, when the platform payload named it. Null
  /// when the source did not carry a name — the menu screen's header
  /// falls back to the pasted reference in that case, never to a
  /// placeholder guessed here.
  final String? venueName;

  /// Every dish in the menu, flattened, category order preserved.
  Iterable<Dish> get allDishes =>
      categories.expand((category) => category.dishes);

  /// The name of the category containing the dish with id [dishId], or
  /// null when this menu has no such dish.
  String? categoryNameOf(String dishId) {
    for (final category in categories) {
      for (final dish in category.dishes) {
        if (dish.id == dishId) return category.name;
      }
    }
    return null;
  }

  /// Writes a form [tryFrom] can read back.
  Map<String, Object?> toJson() => <String, Object?>{
    'venueRef': venueRef.toJson(),
    'currency': currency,
    'fetchedAt': fetchedAt.toUtc().toIso8601String(),
    'categories': categories.map((category) => category.toJson()).toList(),
    'venueName': venueName,
  };

  @override
  bool operator ==(Object other) =>
      other is Menu &&
      other.venueRef == venueRef &&
      other.currency == currency &&
      other.fetchedAt == fetchedAt &&
      _listEquals(other.categories, categories) &&
      other.venueName == venueName;

  @override
  int get hashCode => Object.hash(
    venueRef,
    currency,
    fetchedAt,
    Object.hashAll(categories),
    venueName,
  );

  @override
  String toString() =>
      'Menu(${venueRef.cacheKey}, ${venueName ?? '?'}, '
      '${categories.length} categories)';
}
