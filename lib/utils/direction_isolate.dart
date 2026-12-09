/// Direction isolates for text placed inside a line of another direction
/// (issue #638).
///
/// A Hebrew city in an English line pulled the number after it to its far
/// side: "Pasted menu · 14 · תל אביב-יפו minutes ago" for "Pasted menu ·
/// תל אביב-יפו · 14 minutes ago". The bidirectional algorithm reads the
/// digits as the tail of the right-to-left run. Between a first-strong
/// isolate and its pop the text is laid out in its own direction and the
/// line around it treats it as one neutral object, so what follows keeps
/// its place.
///
/// A sentence with a placeholder carries the two marks in its ARB message
/// (`sourceWithCity`, `savedRemovedMessage`); [directionIsolated] is for
/// text joined in Dart.
library;

/// U+2068 FIRST STRONG ISOLATE: what follows, up to
/// [popDirectionalIsolate], reads in the direction of its own first
/// strong letter.
const String firstStrongIsolate = '\u2068';

/// U+2069 POP DIRECTIONAL ISOLATE: ends what [firstStrongIsolate] began.
const String popDirectionalIsolate = '\u2069';

/// [text] between [firstStrongIsolate] and [popDirectionalIsolate]: drawn
/// in its own direction, wherever it is placed.
String directionIsolated(String text) =>
    '$firstStrongIsolate$text$popDirectionalIsolate';
