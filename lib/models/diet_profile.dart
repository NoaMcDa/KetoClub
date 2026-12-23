/// The dietary preferences a person can choose (D64).
library;

/// One dietary preference: a rule over a dish's facts, never a medical
/// claim (`docs/DIET_PROFILES.md`).
///
/// The order is the order of the preference picker and the order in which a
/// combined verdict names the profile that decided it. It equals the
/// backend's `app.facts.names.Profile`.
enum DietProfile {
  /// Very low carb: Keton's own tree.
  keto('keto'),

  /// Fewer carbs: a budget of about 30 g a dish.
  lowCarb('low_carb'),

  /// No sugar, honey or syrup that a cook or a factory added.
  noAddedSugar('no_added_sugar'),

  /// Dishes built around protein. A goal, not an avoidance.
  highProtein('high_protein'),

  /// No dairy of any kind.
  dairyFree('dairy_free'),

  /// No dairy with lactose; butter, ghee and hard cheese are accepted.
  lactoseFree('lactose_free'),

  /// No gluten ingredients listed. Not for coeliac disease.
  glutenFree('gluten_free'),

  /// No meat and no fish.
  vegetarian('vegetarian'),

  /// Fish and seafood, but no meat.
  pescatarian('pescatarian'),

  /// No shrimp, squid, mussels or other shellfish.
  noShellfish('no_shellfish'),

  /// Nothing from animals.
  vegan('vegan'),

  /// No grains, legumes, sugar or dairy, but for butter and ghee.
  paleo('paleo'),

  /// Nothing refined, deep-fried or processed.
  wholeFood('whole_food');

  /// Creates a profile stored and sent as [wire].
  new(this.wire);

  /// The name on the wire and in storage. Never change or reuse one.
  final String wire;

  /// The profile whose [wire] name is [name], or null when none is.
  static DietProfile? tryParse(String name) {
    for (final profile in DietProfile.values) {
      if (profile.wire == name) return profile;
    }
    return null;
  }
}

/// The preferences that are a goal, not an avoidance: in a combined verdict
/// a goal is reported beside it and never makes it worse.
const goalDietProfiles = <DietProfile>{DietProfile.highProtein};
