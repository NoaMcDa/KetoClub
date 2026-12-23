import 'package:ketoclub/models/menu.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/utils/constants.dart';

/// Whether [menu] reached the most dishes KetoClub keeps from a menu it
/// reads itself (issue #581): a pasted or scanned one ([MenuSource.scan])
/// or a restaurant's own website ([MenuSource.website]), whose readers on
/// the device and on the server stop at [maxAnalysedDishes] dishes.
///
/// Such a menu may go on past its last dish, and the menu screen says so
/// rather than letting the cut pass in silence. A menu of exactly
/// [maxAnalysedDishes] dishes reads the same, which is why the notice says
/// only that dishes after the last one were not read. A Wolt or 10bis menu
/// is never cut, so it never reaches this, however long.
bool reachedDishCap(Menu menu) {
  final source = menu.venueRef.source;
  if (source != MenuSource.scan && source != MenuSource.website) return false;
  return menu.allDishes.length >= maxAnalysedDishes;
}
