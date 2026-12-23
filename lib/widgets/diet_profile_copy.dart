/// What the app calls each dietary preference (D64), and the safety
/// wording some of them carry.
library;

import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/models/diet_profile.dart';

/// The preferences a person may take for a medical diet, which are always
/// shown with [dietSafetyText] (`docs/DIET_PROFILES.md` section 13): the
/// backend's `NOT_MEDICAL_PROFILES`, in the order that wording names them.
const List<DietProfile> dietSafetyProfiles = <DietProfile>[
  DietProfile.glutenFree,
  DietProfile.dairyFree,
  DietProfile.lactoseFree,
  DietProfile.noShellfish,
];

/// The name of [profile].
String dietProfileName(AppLocalizations l10n, DietProfile profile) =>
    switch (profile) {
      DietProfile.keto => l10n.dietProfileKeto,
      DietProfile.lowCarb => l10n.dietProfileLowCarb,
      DietProfile.noAddedSugar => l10n.dietProfileNoAddedSugar,
      DietProfile.highProtein => l10n.dietProfileHighProtein,
      DietProfile.dairyFree => l10n.dietProfileDairyFree,
      DietProfile.lactoseFree => l10n.dietProfileLactoseFree,
      DietProfile.glutenFree => l10n.dietProfileGlutenFree,
      DietProfile.vegetarian => l10n.dietProfileVegetarian,
      DietProfile.pescatarian => l10n.dietProfilePescatarian,
      DietProfile.noShellfish => l10n.dietProfileNoShellfish,
      DietProfile.vegan => l10n.dietProfileVegan,
      DietProfile.paleo => l10n.dietProfilePaleo,
      DietProfile.wholeFood => l10n.dietProfileWholeFood,
    };

/// One line saying what [profile] asks of a dish.
String dietProfileHint(AppLocalizations l10n, DietProfile profile) =>
    switch (profile) {
      DietProfile.keto => l10n.dietProfileKetoHint,
      DietProfile.lowCarb => l10n.dietProfileLowCarbHint,
      DietProfile.noAddedSugar => l10n.dietProfileNoAddedSugarHint,
      DietProfile.highProtein => l10n.dietProfileHighProteinHint,
      DietProfile.dairyFree => l10n.dietProfileDairyFreeHint,
      DietProfile.lactoseFree => l10n.dietProfileLactoseFreeHint,
      DietProfile.glutenFree => l10n.dietProfileGlutenFreeHint,
      DietProfile.vegetarian => l10n.dietProfileVegetarianHint,
      DietProfile.pescatarian => l10n.dietProfilePescatarianHint,
      DietProfile.noShellfish => l10n.dietProfileNoShellfishHint,
      DietProfile.vegan => l10n.dietProfileVeganHint,
      DietProfile.paleo => l10n.dietProfilePaleoHint,
      DietProfile.wholeFood => l10n.dietProfileWholeFoodHint,
    };

/// The fixed safety wording naming those of [chosen] that are
/// [dietSafetyProfiles], or null when none is.
String? dietSafetyText(AppLocalizations l10n, Set<DietProfile> chosen) {
  final names = <String>[
    if (chosen.contains(DietProfile.glutenFree)) l10n.dietSafetyNameGlutenFree,
    if (chosen.contains(DietProfile.dairyFree)) l10n.dietSafetyNameDairyFree,
    if (chosen.contains(DietProfile.lactoseFree))
      l10n.dietSafetyNameLactoseFree,
    if (chosen.contains(DietProfile.noShellfish))
      l10n.dietSafetyNameNoShellfish,
  ];
  if (names.isEmpty) return null;
  var list = names.first;
  for (var i = 1; i < names.length; i++) {
    list = i == names.length - 1
        ? l10n.dietSafetyNamesLast(list, names[i])
        : l10n.dietSafetyNamesNext(list, names[i]);
  }
  final namesGlutenOrDairy =
      chosen.contains(DietProfile.glutenFree) ||
      chosen.contains(DietProfile.dairyFree);
  return l10n.dietSafetyNotice(
    // The list opens its sentence, maybe with a quotation mark; Hebrew has
    // no capitals to change.
    list.replaceFirstMapped(RegExp('[a-z]'), (m) => m[0]!.toUpperCase()),
    names.length,
    namesGlutenOrDairy ? 'masculine' : 'feminine',
    chosen.contains(DietProfile.lactoseFree) ? 'yes' : 'no',
  );
}
