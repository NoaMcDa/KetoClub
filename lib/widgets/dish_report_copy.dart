import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/models/analysis.dart';
import 'package:ketoclub/models/dish_report.dart';

/// The label of a dish report's [reason] (issue #543), on the report sheet
/// and in the operator's queue.
String dishReportReasonLabel(AppLocalizations l10n, DishReportReason reason) =>
    switch (reason) {
      DishReportReason.unsuitable => l10n.dishReportUnsuitable,
      DishReportReason.suitable => l10n.dishReportSuitable,
      DishReportReason.waiterLine => l10n.dishReportWaiterLine,
      DishReportReason.misread => l10n.dishReportMisread,
      DishReportReason.other => l10n.reportReasonOther,
    };

/// The label of what a dish holds, by its reporter.
String dishContentLabel(AppLocalizations l10n, DishContent content) =>
    switch (content) {
      DishContent.sugar => l10n.dishContentSugar,
      DishContent.flour => l10n.dishContentFlour,
      DishContent.dairy => l10n.dishContentDairy,
      DishContent.egg => l10n.dishContentEgg,
      DishContent.meat => l10n.dishContentMeat,
      DishContent.fish => l10n.dishContentFish,
      DishContent.shellfish => l10n.dishContentShellfish,
    };

/// What the app showed for a dish, in plain words: its [verdict], or that it
/// was not read when null.
String dishShownLabel(AppLocalizations l10n, DishVerdict? verdict) =>
    switch (verdict) {
      DishVerdict.orderAsIs => l10n.dietVerdictSuitable,
      DishVerdict.modifiable => l10n.dishReportShownModifiable,
      DishVerdict.nonKeto => l10n.dietVerdictNotSuitable,
      null => l10n.unclassifiedBadge,
    };

/// The reasons offered for a dish shown as [verdict]: only what can be wrong
/// with it. A dish that suits cannot be reported as suiting after all.
List<DishReportReason> dishReportReasonsFor(DishVerdict? verdict) =>
    <DishReportReason>[
      if (verdict != DishVerdict.nonKeto) DishReportReason.unsuitable,
      if (verdict != DishVerdict.orderAsIs) DishReportReason.suitable,
      if (verdict == DishVerdict.modifiable) DishReportReason.waiterLine,
      DishReportReason.misread,
      DishReportReason.other,
    ];
