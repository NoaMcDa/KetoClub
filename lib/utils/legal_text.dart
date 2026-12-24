import 'package:flutter/foundation.dart';

/// Reads the privacy policy and the terms of use from the small part of
/// Markdown they are written in (`assets/legal/`, architecture.md D102):
/// headings, paragraphs, bullets, tables, `**bold**` and the three tokens of
/// [LegalToken]. Anything else is plain text, so no word is ever lost.

/// What a `{…}` in a legal text stands for, filled in by the page.
enum LegalToken {
  /// `{operator}`: the full name of the person who runs Komeet, which only
  /// the build knows.
  operator,

  /// `{contact}`: a link to the contact form.
  contact,

  /// `{privacy}`: a link to the privacy policy.
  privacy,
}

/// A piece of a line: a [text], or a [token] in its place.
@immutable
final class LegalSpan {
  /// Plain or [bold] text.
  const new text(this.text, {this.bold = false}) : token = null;

  /// A [token], [bold] or not.
  const new token(LegalToken this.token, {this.bold = false}) : text = '';

  /// The words; empty for a token.
  final String text;

  /// What stands here instead of words, or null.
  final LegalToken? token;

  /// Whether it is written bold.
  final bool bold;

  @override
  bool operator ==(Object other) =>
      other is LegalSpan &&
      other.text == text &&
      other.token == token &&
      other.bold == bold;

  @override
  int get hashCode => Object.hash(text, token, bold);

  @override
  String toString() => 'LegalSpan(${token ?? text}${bold ? ', bold' : ''})';
}

/// One block of a legal text, top to bottom.
sealed class LegalBlock {
  /// Const constructor so subclasses can be const.
  const new();
}

/// A heading: [level] 1 is the page's title.
final class LegalHeading extends LegalBlock {
  /// The heading [text] at [level].
  const new(this.level, this.text);

  /// 1 for `#`, 2 for `##`, 3 for `###`.
  final int level;

  /// Its words.
  final String text;
}

/// A paragraph, or a [bullet] of a list.
final class LegalParagraph extends LegalBlock {
  /// The paragraph made of [spans].
  const new(this.spans, {this.bullet = false});

  /// Its words, in order.
  final List<LegalSpan> spans;

  /// Whether it is an item of a list.
  final bool bullet;
}

/// A table with one [header] row.
final class LegalTable extends LegalBlock {
  /// The table of [rows] under [header].
  const new(this.header, this.rows);

  /// The names of the columns.
  final List<String> header;

  /// Each row's cells, as many as [header] has.
  final List<List<String>> rows;
}

final RegExp _heading = RegExp(r'^(#{1,3}) (.+)$');
final RegExp _rule = RegExp(r'^\|(?:\s*-{3,}\s*\|)+$');
final RegExp _inline = RegExp(r'\*\*|\{(operator|contact|privacy)\}');

/// The blocks of [source].
List<LegalBlock> parseLegalText(String source) {
  final blocks = <LegalBlock>[];
  List<String>? header;
  var rows = <List<String>>[];
  void closeTable() {
    if (header case final names?) blocks.add(LegalTable(names, rows));
    header = null;
    rows = <List<String>>[];
  }

  for (final line in source.split('\n').map((line) => line.trim())) {
    if (line.startsWith('|') && line.endsWith('|')) {
      if (_rule.hasMatch(line)) continue;
      final cells = _cells(line);
      if (header == null) {
        header = cells;
      } else {
        rows.add(cells);
      }
      continue;
    }
    closeTable();
    if (line.isEmpty) continue;
    if (_heading.firstMatch(line) case final match?) {
      blocks.add(LegalHeading(match[1]!.length, match[2]!));
    } else if (line.startsWith('- ')) {
      blocks.add(
        LegalParagraph(parseLegalSpans(line.substring(2)), bullet: true),
      );
    } else {
      blocks.add(LegalParagraph(parseLegalSpans(line)));
    }
  }
  closeTable();
  return blocks;
}

List<String> _cells(String line) => [
  for (final cell in line.substring(1, line.length - 1).split('|')) cell.trim(),
];

/// The spans of one [line]: its bold parts and its tokens.
List<LegalSpan> parseLegalSpans(String line) {
  final spans = <LegalSpan>[];
  var bold = false;
  var from = 0;
  void addText(int to) {
    if (to <= from) return;
    spans.add(LegalSpan.text(line.substring(from, to), bold: bold));
  }

  for (final match in _inline.allMatches(line)) {
    addText(match.start);
    if (match[1] case final name?) {
      spans.add(LegalSpan.token(LegalToken.values.byName(name), bold: bold));
    } else {
      bold = !bold;
    }
    from = match.end;
  }
  addText(line.length);
  return spans;
}
