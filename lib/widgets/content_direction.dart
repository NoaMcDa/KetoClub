import 'package:flutter/widgets.dart';

/// Matches one letter of a script written right to left: Hebrew, Arabic,
/// Syriac, Thaana, N'Ko, Samaritan, Mandaic and the Arabic extensions and
/// presentation forms (U+0590-U+08FF, U+FB1D-U+FDFF, U+FE70-U+FEFF), and
/// the historic right-to-left blocks above the BMP.
final RegExp _rtlLetter = RegExp(
  r'[֐-ࣿיִ-﷿ﹰ-﻿\u{10800}-\u{10FFF}'
  r'\u{1E800}-\u{1EFFF}]',
  unicode: true,
);

/// Matches one letter of any script: with no right-to-left letter, one is
/// enough for text to read left to right (Latin, Cyrillic, Greek, ...).
final RegExp _anyLetter = RegExp(r'\p{L}', unicode: true);

/// The direction a piece of **menu content** reads in — a dish name, a
/// description, a waiter-script line — which follows the menu's own
/// language, not the UI's (architecture.md §12).
///
/// Text with a letter of a right-to-left script (Hebrew, Arabic, ...) is
/// right to left, text with letters and none of those (English, Russian,
/// Greek, ...) is left to right, and anything else (digits, punctuation,
/// empty) keeps [ambient]. Without this, an English description in the
/// Hebrew UI was laid out right to left and its closing full stop jumped
/// to the start of the line (".butter, grilled onion"), and a Hebrew one
/// in the English UI did the mirror image — found by the visual audit
/// (`docs/VISUAL_AUDIT.md`). Until R5 T17 only Hebrew and Latin letters
/// counted, so a Russian menu took the Hebrew UI's direction and an
/// Arabic one the English UI's.
TextDirection contentDirection(String text, TextDirection ambient) {
  if (_rtlLetter.hasMatch(text)) return TextDirection.rtl;
  if (_anyLetter.hasMatch(text)) return TextDirection.ltr;
  return ambient;
}

/// Opens a left-to-right isolate (U+2066 LEFT-TO-RIGHT ISOLATE).
const String _lri = '\u2066';

/// Opens a right-to-left isolate (U+2067 RIGHT-TO-LEFT ISOLATE).
const String _rli = '\u2067';

/// Closes an isolate (U+2069 POP DIRECTIONAL ISOLATE).
const String _pdi = '\u2069';

/// [text], a piece of menu content placed inside a sentence of the UI, in
/// a direction isolate of its own direction ([contentDirection]), as the
/// website sentences isolate a host (issue #636).
///
/// Without it a Hebrew menu name in an English sentence lent its neutral
/// characters to the sentence: its closing "…" was laid out left to right
/// and stood at the far right, before the name's first word.
String isolateContent(String text, TextDirection ambient) {
  final open = contentDirection(text, ambient) == TextDirection.rtl
      ? _rli
      : _lri;
  return '$open$text$_pdi';
}
