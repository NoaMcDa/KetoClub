import 'package:ketoclub/models/account.dart';

/// The nickname rules of `backend/app/accounts/nickname.py` (D50, #663),
/// checked on the device before a nickname is sent so the profile can say
/// what is wrong at once. The backend's check is the one that counts:
/// this one does not normalise to NFC first, so a rare decomposed letter
/// may pass here and still be stored composed.
///
/// Returns null when [raw] is acceptable, else the reason it is refused,
/// as the [AccountFailureReason] the backend's 422 would name.
AccountFailureReason? nicknameProblem(String raw) {
  final nickname = raw.trim();
  final length = nickname.runes.length;
  if (length < minNicknameLength) return AccountFailureReason.nicknameTooShort;
  if (length > maxNicknameLength) return AccountFailureReason.nicknameTooLong;
  if (!_allowed.hasMatch(nickname) ||
      !_startsWell.hasMatch(nickname) ||
      !_hasLetter.hasMatch(nickname) ||
      nickname.contains('  ')) {
    return AccountFailureReason.nicknameCharacters;
  }
  final folded = nickname.replaceAll(_separators, '').toLowerCase();
  if (reservedNicknames.contains(folded)) {
    return AccountFailureReason.nicknameReserved;
  }
  return null;
}

final RegExp _allowed = RegExp(r'^[\p{L}\p{M}\p{Nd} _.\-]+$', unicode: true);
final RegExp _startsWell = RegExp(r'^[\p{L}\p{Nd}]', unicode: true);
final RegExp _hasLetter = RegExp(r'\p{L}', unicode: true);
final RegExp _separators = RegExp(r'[ _.\-]');

/// The names Komeet keeps, folded: the backend's `RESERVED`, which a
/// test pins this to.
const Set<String> reservedNicknames = <String>{
  'komeet',
  'komeetteam',
  'ketoclub',
  'ketoclubteam',
  'keton',
  'admin',
  'administrator',
  'moderator',
  'support',
  'anonymous',
  'anon',
  'קומיט',
  'קטוקלאב',
  'קטוקלוב',
  'אנונימי',
  'אנונימית',
  'מנהל',
  'מנהלת',
};
