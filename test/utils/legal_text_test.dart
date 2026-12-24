import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/utils/legal_text.dart';

/// Every word of [source] with its marks removed, as the page must show it.
String _plain(String source) => source
    .split('\n')
    .where((line) => !RegExp(r'^\|[-| ]+\|$').hasMatch(line))
    .map((line) => line.replaceFirst(RegExp('^(#{1,3}|-) '), ''))
    .join(' ')
    .replaceAll(RegExp(r'\*\*|[\s|]+'), ' ')
    .trim();

/// Every word of [blocks], in order.
String _words(List<LegalBlock> blocks) => blocks
    .expand(
      (block) => switch (block) {
        LegalHeading(:final text) => [text],
        LegalParagraph(:final spans) => [
          for (final span in spans)
            if (span.token case final token?) '{${token.name}}' else span.text,
        ],
        LegalTable(:final header, :final rows) => [
          ...header,
          ...rows.expand((row) => row),
        ],
      },
    )
    .join(' ');

/// [text] with no white space at all, so only the words are compared.
String _squeezed(String text) => text.replaceAll(RegExp(r'\s+'), '');

void main() {
  group('parseLegalText (D102)', () {
    test('reads headings, paragraphs, bullets and a table', () {
      // Act
      final blocks = parseLegalText(
        '# Title\n\nFirst.\n\n- One\n- Two\n\n### Small\n\n'
        '| What | How long |\n|---|---|\n| A page | A day |\n',
      );

      // Assert
      expect(blocks, hasLength(6));
      expect((blocks[0] as LegalHeading).level, 1);
      expect((blocks[1] as LegalParagraph).bullet, isFalse);
      expect((blocks[2] as LegalParagraph).bullet, isTrue);
      expect((blocks[4] as LegalHeading).level, 3);
      final table = blocks[5] as LegalTable;
      expect(table.header, ['What', 'How long']);
      expect(table.rows, [
        ['A page', 'A day'],
      ]);
    });

    test('reads bold and the three tokens', () {
      expect(parseLegalSpans('**Name:** {operator}, by {contact}.'), const [
        LegalSpan.text('Name:', bold: true),
        LegalSpan.text(' '),
        LegalSpan.token(LegalToken.operator),
        LegalSpan.text(', by '),
        LegalSpan.token(LegalToken.contact),
        LegalSpan.text('.'),
      ]);
      expect(parseLegalSpans('**all {privacy}**'), const [
        LegalSpan.text('all ', bold: true),
        LegalSpan.token(LegalToken.privacy, bold: true),
      ]);
    });

    test('an unknown token stays as it is written', () {
      expect(parseLegalSpans('a {thing}'), const [LegalSpan.text('a {thing}')]);
    });
  });

  group('the legal texts (D102)', () {
    for (final name in ['privacy_he', 'privacy_en', 'terms_he', 'terms_en']) {
      final source = File('assets/legal/$name.md').readAsStringSync();

      test('$name: no word is lost, and no mark is left', () {
        final words = _words(parseLegalText(source));
        expect(_squeezed(words), _squeezed(_plain(source)));
        expect(words, isNot(contains('**')));
      });

      test('$name: every row of a table has a cell for each column', () {
        for (final table in parseLegalText(source).whereType<LegalTable>()) {
          for (final row in table.rows) {
            expect(row, hasLength(table.header.length), reason: '$row');
          }
        }
      });

      test('$name: names who is responsible and how to write, by token', () {
        expect(source, contains('{operator}'));
        expect(source, contains('{contact}'));
      });
    }

    test('both languages have the same parts, in the same order', () {
      for (final name in ['privacy', 'terms']) {
        final [he, en] = [
          for (final language in ['he', 'en'])
            parseLegalText(
                  File('assets/legal/${name}_$language.md').readAsStringSync(),
                )
                .map(
                  (block) => switch (block) {
                    LegalHeading(:final level) => 'heading $level',
                    LegalParagraph(:final bullet) =>
                      bullet ? 'bullet' : 'paragraph',
                    LegalTable(:final rows) => 'table ${rows.length}',
                  },
                )
                .toList(),
        ];
        expect(he, en, reason: name);
      }
    });
  });
}
