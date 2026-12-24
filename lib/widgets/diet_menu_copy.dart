/// What the menu screen says about a dish judged by the person's
/// preferences, and about a menu that could not be (D64).
library;

import 'package:intl/intl.dart' show DateFormat;
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/models/dish_facts.dart';
import 'package:ketoclub/models/menu_facts_failure.dart';
import 'package:ketoclub/utils/constants.dart';
import 'package:ketoclub/utils/diet_menu.dart';
import 'package:ketoclub/utils/diet_rules.dart';

/// What a dish card calls [group].
String factGroupName(AppLocalizations l10n, FactGroup group) => switch (group) {
  FactGroup.dairy => l10n.dietGroupDairy,
  FactGroup.gluten => l10n.dietGroupGluten,
  FactGroup.grains => l10n.dietGroupGrains,
  FactGroup.refinedGrain => l10n.dietGroupRefinedGrain,
  FactGroup.legumes => l10n.dietGroupLegumes,
  FactGroup.meat => l10n.dietGroupMeat,
  FactGroup.fishSeafood => l10n.dietGroupFishSeafood,
  FactGroup.shellfish => l10n.dietGroupShellfish,
  FactGroup.egg => l10n.dietGroupEgg,
  FactGroup.honey => l10n.dietGroupHoney,
  FactGroup.addedSugar => l10n.dietGroupAddedSugar,
  FactGroup.deepFried => l10n.dietGroupDeepFried,
  FactGroup.processedMeat => l10n.dietGroupProcessedMeat,
  FactGroup.gelatin => l10n.dietGroupGelatin,
};

/// One reason chip's text. The menu's own words inside it stay as the menu
/// wrote them.
String dietReasonText(AppLocalizations l10n, DietReason reason) =>
    switch (reason) {
      IngredientReason(:final group, possible: true) => l10n.dietReasonPossible(
        factGroupName(l10n, group),
      ),
      IngredientReason(:final group, evidence: '') => factGroupName(
        l10n,
        group,
      ),
      IngredientReason(:final group, :final evidence) =>
        l10n.dietReasonEvidence(factGroupName(l10n, group), evidence),
      CarbsReason() => l10n.dietReasonCarbs,
      KetoReason(:final code) => l10n.dietReasonKeto(
        (l10n.localeName == 'he' ? ketonWhyHe : ketonWhyEn)[code] ??
            l10n.dietReasonCarbs,
      ),
      ProteinReason(level: ProteinLevel.low) => l10n.dietReasonProteinLow,
      ProteinReason(level: ProteinLevel.unknown) ||
      UnknownContentsReason() => l10n.dietReasonUnknown,
      ProteinReason() => l10n.dietReasonProteinMedium,
    };

/// The sentence [note] adds to a dish, whose dairy the menu calls [dairy].
String dietNoteText(
  AppLocalizations l10n,
  DietNote note, {
  String dairy = '',
}) => switch (note) {
  DietNote.lowCarbLegumes => l10n.dietNoteLowCarbLegumes,
  DietNote.dairyCookingFat => l10n.dietNoteDairyCookingFat,
  DietNote.paleoButter => l10n.dietNotePaleoButter,
  DietNote.paleoHoney => l10n.dietNotePaleoHoney,
  DietNote.paleoSyrup => l10n.dietNotePaleoSyrup,
  DietNote.paleoProcessedMeat => l10n.dietNotePaleoProcessedMeat,
  DietNote.paleoPotato => l10n.dietNotePaleoPotato,
  DietNote.lowLactose => l10n.dietNoteLowLactose(
    dairy.isEmpty
        ? l10n.dietNoteLowLactoseCheese
        : dairy[0].toUpperCase() + dairy.substring(1),
  ),
};

/// Why a menu has no verdicts under the chosen preferences, one sentence
/// for each reason (architecture.md §10).
String menuFactsFailureMessage(
  AppLocalizations l10n,
  MenuFactsFailureReason reason, {
  DateTime? againOn,
}) => switch (reason) {
  MenuFactsFailureReason.signInRequired => l10n.dietFactsSignInRequired,
  MenuFactsFailureReason.tasteSpent => l10n.dietFactsTasteSpent,
  MenuFactsFailureReason.passSpent when againOn != null =>
    l10n.dietFactsPassSpentUntil(
      DateFormat.yMMMd(l10n.localeName).format(againOn),
    ),
  MenuFactsFailureReason.passSpent => l10n.dietFactsPassSpent,
  MenuFactsFailureReason.notConfigured => l10n.dietFactsNotConfigured,
  MenuFactsFailureReason.budgetSpent => l10n.dietFactsBudgetSpent,
  MenuFactsFailureReason.consentWithheld => l10n.dietFactsConsentWithheld,
  MenuFactsFailureReason.offline => l10n.dietFactsOffline,
  MenuFactsFailureReason.timeout => l10n.dietFactsTimeout,
  MenuFactsFailureReason.rateLimited => l10n.dietFactsRateLimited,
  MenuFactsFailureReason.nothingRead => l10n.dietFactsNothingRead,
  MenuFactsFailureReason.badResponse => l10n.dietFactsBadResponse,
  MenuFactsFailureReason.backendUnreachable => l10n.dietFactsBackendUnreachable,
  MenuFactsFailureReason.unavailable => l10n.dietFactsUnavailable,
  MenuFactsFailureReason.tooLarge => l10n.dietFactsTooLarge,
  MenuFactsFailureReason.noDishesFound => l10n.dietFactsNoDishes,
  MenuFactsFailureReason.unsupportedLanguage => l10n.dietFactsEnglish,
  MenuFactsFailureReason.otherLanguage => l10n.dietFactsOtherLanguage,
};
