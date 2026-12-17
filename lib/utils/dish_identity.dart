import 'package:ketoclub/utils/text_normaliser.dart';

/// The identity a dish keeps across refreshes of its menu (issues #655,
/// #656): its [category] and [name], each normalised
/// ([TextNormaliser.normalise]: case, punctuation, quote marks, Hebrew
/// points and final letters folded), joined by [dishIdentityOf].
///
/// My places remembers a dish by it on the device, and KetoClub's backend
/// counts a dish's confirmations under the same two normalised parts (its
/// port of the normaliser, which the golden corpus pins to this one), so a
/// count reaches its dish whatever ids the menu was given.
String dishIdentity(String category, String name) => dishIdentityOf(
  TextNormaliser.normalise(category),
  TextNormaliser.normalise(name),
);

/// The identity of a dish whose category and name are already normalised:
/// the two joined by a line break, which normalised text never holds.
String dishIdentityOf(String normalisedCategory, String normalisedName) =>
    '$normalisedCategory\n$normalisedName';
