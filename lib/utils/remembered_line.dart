/// What a dish remembered from an earlier visit may say to the waiter now
/// (issue #655), when the person's dietary preferences may have changed.
library;

import 'package:ketoclub/models/analysis.dart';
import 'package:ketoclub/models/diet_profile.dart';

/// Whether a remembered dish can be ordered now, and with what line.
typedef RememberedOrder = ({bool safe, String? line});

/// What to say for a dish whose [line] was written under [writtenFor].
///
/// The line stands when it was written under every preference that is on
/// [now]. Null [writtenFor] means nobody knows (another device wrote it): it
/// stands for keto alone, the one preference there was before the others.
/// Otherwise the line may leave in what the person avoids now, so the dish's
/// verdict today, [verdict], answers instead: its own script, nothing to
/// change, or that the dish is not one to order unseen.
RememberedOrder rememberedOrder({
  required String? line,
  required Set<DietProfile>? writtenFor,
  required Set<DietProfile> now,
  required AnalysedDish? verdict,
}) {
  const unknown = <DietProfile>{DietProfile.keto};
  if ((writtenFor ?? unknown).containsAll(now)) return (safe: true, line: line);
  final script = verdict?.modification;
  return switch (verdict?.verdict) {
    DishVerdict.orderAsIs => (safe: true, line: null),
    DishVerdict.modifiable when script != null => (safe: true, line: script),
    DishVerdict.modifiable ||
    DishVerdict.nonKeto ||
    null => (safe: false, line: null),
  };
}
