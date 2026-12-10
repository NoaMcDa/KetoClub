import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';

/// The keyboard a field that takes a restaurant's website asks for.
///
/// On a phone, the URL keyboard. In a browser, plain text (R5 T15): a URL
/// keyboard type becomes `<input type="url">`, whose value the browser
/// strips of trailing spaces as each key is typed, so "best pizza in town"
/// typed at a normal pace arrived as "bestpizzaintown" and a typed share
/// message ran its words into the address. A person who types a name
/// there is exactly who the "not a website address" message is for, and
/// it should see their words as typed.
TextInputType websiteKeyboardType({bool runsInBrowser = kIsWeb}) =>
    runsInBrowser ? TextInputType.text : TextInputType.url;
