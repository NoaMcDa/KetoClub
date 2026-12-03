/// Shrinks a PDF menu that is over the scan upload limit, keeping what the
/// server's reader reads (architecture.md D35; the owner's decision of
/// 2026-12-03: "shrink it and send it").
///
/// The server reads a PDF page from its text layer when the page has one
/// and with Tesseract when it does not (D33), at most [scanPdfMaxPages]
/// pages and [scanMaxPicturePages] pictures a request. So the rewrite
/// keeps exactly what that reads and drops what it never looks at:
///
/// 1. **Lossless for the reader.** Only the objects the pages still use
///    are written (old revisions of an edited file, outlines, thumbnails,
///    XMP and private application data are not), identical streams are
///    written once, uncompressed streams are deflated, pages past
///    [scanPdfMaxPages] are left out, and a picture drawn only on pages
///    whose text the reader takes from the text layer is replaced by an
///    empty one. Fonts, content streams and every text page's text layer
///    are carried over byte for byte, so such a page reads the same words.
///    Picture pages past [scanMaxPicturePages] lose their pictures, which
///    the reader would not have read.
/// 2. **Lossy, only when still too large.** The pictures on pages with no
///    text layer are re-encoded as grey JPEGs down [pdfPictureLadder].
/// 3. **Last.** Pages are left out from the end until the file fits.
///
/// Pure Dart: runs the same on the web, iOS and Android, and needs no PDF
/// engine on the device. Never throws.
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:ketoclub/services/platform/pdf/pdf_file.dart';
import 'package:ketoclub/services/platform/pdf/pdf_syntax.dart';
import 'package:ketoclub/utils/constants.dart';

/// What a shrink left out of a PDF, for the Scan tab to say plainly.
final class PdfShrinkReport {
  /// Creates a report of a [pageCount]-page PDF of which [pagesSent] went.
  const new({
    required this.pageCount,
    required this.pagesSent,
    this.pagesOverPageCap = 0,
    this.picturePagesOverCap = 0,
    this.pagesLeftOutForSize = 0,
  });

  /// How many pages the PDF had.
  final int pageCount;

  /// How many of them are in the shrunk file.
  final int pagesSent;

  /// Pages past [scanPdfMaxPages], which the reader does not read.
  final int pagesOverPageCap;

  /// Pages with no text layer past [scanMaxPicturePages], sent without
  /// their pictures: the reader would not have read them.
  final int picturePagesOverCap;

  /// Pages left out from the end so that the file fits.
  final int pagesLeftOutForSize;

  /// Whether the reader will read everything it would have read from the
  /// original: nothing was left out.
  bool get lostNothing =>
      pagesOverPageCap == 0 &&
      picturePagesOverCap == 0 &&
      pagesLeftOutForSize == 0;

  @override
  String toString() =>
      'PdfShrinkReport(pages $pagesSent/$pageCount, over page cap '
      '$pagesOverPageCap, pictures over cap $picturePagesOverCap, left out '
      'for size $pagesLeftOutForSize)';
}

/// The outcome of [PdfShrinker.shrink].
sealed class PdfShrinkResult {
  const new();
}

/// The PDF was rewritten to [bytes], at or under the target.
final class PdfShrunk extends PdfShrinkResult {
  /// Creates the outcome carrying the shrunk [bytes] and its [report].
  const new(this.bytes, this.report);

  /// The shrunk PDF.
  final Uint8List bytes;

  /// What was left out, if anything.
  final PdfShrinkReport report;
}

/// The PDF could not be brought under the target.
final class PdfNotShrunk extends PdfShrinkResult {
  /// Creates the outcome; [readable] is false when the file could not be
  /// read as a PDF at all.
  const new({required this.readable});

  /// Whether the file was read; when it was, even its first page alone,
  /// with every picture at the smallest size, is over the target.
  final bool readable;
}

/// Shrinks a PDF towards a byte target.
abstract interface class PdfShrinker {
  /// [pdf] rewritten at or under [targetBytes] (see the library doc), or
  /// [PdfNotShrunk]. Never throws.
  Future<PdfShrinkResult> shrink(Uint8List pdf, {required int targetBytes});
}

/// The [PdfShrinker] that shrinks nothing: every PDF is [PdfNotShrunk].
/// The default of callers whose tests are not about PDFs.
final class NoPdfShrinker implements PdfShrinker {
  /// Creates the no-op shrinker.
  const new();

  @override
  Future<PdfShrinkResult> shrink(
    Uint8List pdf, {
    required int targetBytes,
  }) async => const PdfNotShrunk(readable: false);
}

/// The source of one picture drawn in a PDF, for [PdfPictureCodec].
sealed class PdfPictureSource {
  const new();
}

/// A picture stored as a JPEG (`/DCTDecode`).
final class PdfJpegPicture extends PdfPictureSource {
  /// Creates the source of a JPEG's [bytes].
  const new(this.bytes);

  /// The JPEG file.
  final Uint8List bytes;
}

/// A picture stored as raw 8-bit samples: [components] a pixel (1 grey, 3
/// RGB, 4 CMYK), rows top to bottom.
final class PdfSamplePicture extends PdfPictureSource {
  /// Creates the source of [width] x [height] [samples].
  const new({
    required this.samples,
    required this.width,
    required this.height,
    required this.components,
  });

  /// The samples, `width * height * components` bytes.
  final Uint8List samples;

  /// Pixels a row.
  final int width;

  /// Rows.
  final int height;

  /// Samples a pixel.
  final int components;
}

/// A decoded picture, ready to be written at several sizes.
abstract interface class PdfPicture {
  /// The picture as a grey JPEG whose long edge is at most [maxLongEdge],
  /// at [quality] (0 to 100), with its pixel size; null on failure.
  Future<(Uint8List, int, int)?> greyJpeg({
    required int maxLongEdge,
    required int quality,
  });
}

/// Decodes pictures drawn in a PDF so they can be re-encoded smaller.
abstract interface class PdfPictureCodec {
  /// [source] decoded in grey, its long edge at most [maxLongEdge], or
  /// null when it cannot be decoded. Never throws.
  Future<PdfPicture?> decode(
    PdfPictureSource source, {
    required int maxLongEdge,
  });
}

/// The [PdfShrinker] that rewrites the file in pure Dart (see the library
/// doc). [codec] re-encodes pictures for step 2; without one, step 2 is
/// skipped.
final class RewritingPdfShrinker implements PdfShrinker {
  /// Creates a shrinker; the caps default to the server reader's.
  const new({
    this.codec,
    this.maxPages = scanPdfMaxPages,
    this.maxPicturePages = scanMaxPicturePages,
    this.textPageMinGlyphs = scanTextPageMinLetters,
  });

  /// Re-encodes pictures, or null to leave every picture as it is.
  final PdfPictureCodec? codec;

  /// The most pages sent: the reader's PDF page cap.
  final int maxPages;

  /// The most pages with no text layer sent with their pictures: the
  /// reader's OCR page cap.
  final int maxPicturePages;

  /// How many glyphs a page must show to count as a text page, whose
  /// pictures the reader never looks at: the reader's own threshold
  /// (`MIN_TEXT_LETTERS`).
  final int textPageMinGlyphs;

  @override
  Future<PdfShrinkResult> shrink(
    Uint8List pdf, {
    required int targetBytes,
  }) async {
    try {
      return await _shrink(pdf, targetBytes);
    } on Object {
      return const PdfNotShrunk(readable: false);
    }
  }

  Future<PdfShrinkResult> _shrink(Uint8List pdf, int targetBytes) async {
    final file = PdfFile.open(pdf);
    if (file == null) return const PdfNotShrunk(readable: false);
    final rewrite = _Rewrite.of(file);
    if (rewrite == null) return const PdfNotShrunk(readable: false);
    final pageCount = rewrite.pages.length;
    final capped = pageCount < maxPages ? pageCount : maxPages;
    for (var i = 0; i < capped; i++) {
      rewrite.pages[i].kind = rewrite.kindOf(
        rewrite.pages[i],
        textPageMinGlyphs,
      );
      if (i % 4 == 3) await _yield();
    }

    PdfShrunk shrunk(Uint8List bytes, int sent, int pictureOverflow) =>
        PdfShrunk(
          bytes,
          PdfShrinkReport(
            pageCount: pageCount,
            pagesSent: sent,
            pagesOverPageCap: pageCount - capped,
            picturePagesOverCap: pictureOverflow,
            pagesLeftOutForSize: capped - sent,
          ),
        );

    // 1. Lossless for the reader.
    var written = rewrite.write(capped, maxPicturePages, const {});
    if (written.bytes.length <= targetBytes) {
      return shrunk(written.bytes, capped, written.pictureOverflow);
    }

    // 2. The pictures the reader reads, re-encoded smaller.
    var recoded = const <int, PdfStream>{};
    final codec = this.codec;
    if (codec != null) {
      final pictures = await _decodePictures(
        rewrite,
        written.neededImages,
        codec,
      );
      for (final (edge, quality) in pdfPictureLadder) {
        recoded = await _recode(pictures, edge, quality);
        written = rewrite.write(capped, maxPicturePages, recoded);
        if (written.bytes.length <= targetBytes) {
          return shrunk(written.bytes, capped, written.pictureOverflow);
        }
        await _yield();
      }
    }

    // 3. Pages left out from the end until the file fits.
    var low = 1;
    var high = capped - 1;
    _Written? best;
    var bestPages = 0;
    while (low <= high) {
      final middle = (low + high) ~/ 2;
      final attempt = rewrite.write(middle, maxPicturePages, recoded);
      if (attempt.bytes.length <= targetBytes) {
        best = attempt;
        bestPages = middle;
        low = middle + 1;
      } else {
        high = middle - 1;
      }
      await _yield();
    }
    if (best == null) return const PdfNotShrunk(readable: true);
    return shrunk(best.bytes, bestPages, best.pictureOverflow);
  }

  static Future<void> _yield() => Future<void>.delayed(Duration.zero);

  /// Every picture in [numbers] decoded once, at the ladder's largest
  /// edge; pictures too small to matter or not decodable are left out.
  static Future<Map<int, (PdfPicture, PdfStream)>> _decodePictures(
    _Rewrite rewrite,
    Set<int> numbers,
    PdfPictureCodec codec,
  ) async {
    final pictures = <int, (PdfPicture, PdfStream)>{};
    final firstEdge = pdfPictureLadder.first.$1;
    for (final number in numbers) {
      final stream = rewrite.file.object(number);
      if (stream is! PdfStream) continue;
      if (stream.data.length < pdfPictureMinRecodeBytes) continue;
      final source = rewrite.pictureSource(stream);
      if (source == null) continue;
      final picture = await codec.decode(source, maxLongEdge: firstEdge);
      if (picture != null) pictures[number] = (picture, stream);
      await _yield();
    }
    return pictures;
  }

  static Future<Map<int, PdfStream>> _recode(
    Map<int, (PdfPicture, PdfStream)> pictures,
    int edge,
    int quality,
  ) async {
    final recoded = <int, PdfStream>{};
    for (final MapEntry(key: number, value: (picture, original))
        in pictures.entries) {
      final jpeg = await picture.greyJpeg(maxLongEdge: edge, quality: quality);
      if (jpeg == null) continue;
      final (bytes, width, height) = jpeg;
      if (bytes.length >= original.data.length) continue;
      recoded[number] = PdfStream(
        PdfDict(<String, PdfObject>{
          'Type': const PdfName('XObject'),
          'Subtype': const PdfName('Image'),
          'Width': PdfInt(width),
          'Height': PdfInt(height),
          // Grey pixels in a three-component JPEG (the encoder writes
          // YCbCr only), so the colour space names three components.
          'ColorSpace': const PdfName('DeviceRGB'),
          'BitsPerComponent': const PdfInt(8),
          'Filter': const PdfName('DCTDecode'),
          if (original.dict['SMask'] case final PdfObject mask) 'SMask': mask,
        }),
        bytes,
      );
    }
    return recoded;
  }
}

/// How the reader will read a page.
enum _Kind {
  /// Its text layer: its pictures are never looked at.
  text,

  /// Tesseract, on the rendered page: its pictures matter.
  picture,

  /// Not known (a content stream this file cannot decode): its pictures
  /// are kept, and it is not counted against the picture page cap.
  unknown,
}

/// One page of the original file, with the attributes it inherits.
final class _Page {
  new(this.number, this.generation, this.dict);

  final int number;
  final int generation;
  final PdfDict dict;
  _Kind kind = _Kind.unknown;
}

/// What [_Rewrite.write] produced.
final class _Written {
  const new(this.bytes, this.neededImages, this.pictureOverflow);

  final Uint8List bytes;

  /// The pictures the reader reads: those of the picture pages sent.
  final Set<int> neededImages;

  /// Picture pages sent without their pictures (past the cap).
  final int pictureOverflow;
}

/// The page keys never needed to read a page.
const Set<String> _droppedPageKeys = <String>{
  'Thumb',
  'PieceInfo',
  'Metadata',
  'B',
  'AA',
  'LastModified',
  'SeparationInfo',
};

/// The catalog keys never needed to read the pages.
const Set<String> _droppedCatalogKeys = <String>{
  'Metadata',
  'PieceInfo',
  'Outlines',
  'Threads',
  'OpenAction',
  'AA',
  'StructTreeRoot',
  'MarkInfo',
  'Names',
  'AcroForm',
  'SpiderInfo',
  'Perms',
  'Legal',
  'DSS',
  'AF',
  'Collection',
  'URI',
  'Dests',
  'PageLabels',
};

/// The page attributes a page inherits from its ancestors (§7.7.3.4).
const List<String> _inherited = <String>[
  'Resources',
  'MediaBox',
  'CropBox',
  'Rotate',
];

/// The rewrite of one file: its pages in order and how to write any
/// prefix of them.
final class _Rewrite {
  new _(this.file, this.catalogNumber, this.pages, this.treeNodes);

  final PdfFile file;
  final int catalogNumber;
  final List<_Page> pages;

  /// Every object of the original page tree: its `/Pages` nodes and pages.
  final Set<int> treeNodes;

  static _Rewrite? of(PdfFile file) {
    final root = file.trailer['Root'];
    if (root is! PdfRef) return null;
    final catalog = file.catalog;
    if (catalog == null) return null;
    final pages = <_Page>[];
    final treeNodes = <int>{};
    void walk(PdfObject? node, Map<String, PdfObject> inherited, int depth) {
      if (depth > 32 || pages.length > 100000) return;
      if (node is! PdfRef || !treeNodes.add(node.number)) return;
      final dict = file.resolve(node);
      if (dict is! PdfDict) return;
      final here = Map<String, PdfObject>.of(inherited);
      for (final key in _inherited) {
        final value = dict[key];
        if (value != null) here[key] = value;
      }
      final kids = file.resolve(dict['Kids']);
      if (dict.name('Type') == 'Pages' || kids is PdfArray) {
        if (kids is! PdfArray) return;
        for (final kid in kids.items) {
          walk(kid, here, depth + 1);
        }
        return;
      }
      final entries = Map<String, PdfObject>.of(dict.entries);
      for (final key in _inherited) {
        if (!entries.containsKey(key) && here.containsKey(key)) {
          entries[key] = here[key]!;
        }
      }
      pages.add(_Page(node.number, node.generation, PdfDict(entries)));
    }

    walk(catalog['Pages'], const <String, PdfObject>{}, 0);
    if (pages.isEmpty) return null;
    return _Rewrite._(file, root.number, pages, treeNodes);
  }

  // --- reading a page -------------------------------------------------------

  _Kind kindOf(_Page page, int minGlyphs) {
    if (file.encrypted) return _Kind.unknown;
    final counter = _GlyphCounter(file, minGlyphs);
    final glyphs = counter.countPage(page.dict);
    if (glyphs == null) return _Kind.unknown;
    return glyphs >= minGlyphs ? _Kind.text : _Kind.picture;
  }

  /// Every picture reachable from [dict] without passing through another
  /// page or the page tree.
  Set<int> imagesOf(PdfDict dict) {
    final images = <int>{};
    final seen = <int>{};
    final stack = <PdfObject>[dict];
    while (stack.isNotEmpty) {
      final value = stack.removeLast();
      switch (value) {
        case PdfRef(:final number):
          if (treeNodes.contains(number) || !seen.add(number)) continue;
          final target = file.object(number);
          if (target is PdfStream && target.dict.name('Subtype') == 'Image') {
            images.add(number);
          }
          if (target != null) stack.add(target);
        case PdfDict(:final entries):
          for (final MapEntry(:key, value: item) in entries.entries) {
            if (key != 'Parent' && key != 'P') stack.add(item);
          }
        case PdfArray(:final items):
          stack.addAll(items);
        case PdfStream(:final dict):
          stack.add(dict);
        case _:
          break;
      }
    }
    return images;
  }

  /// [stream]'s picture for [PdfPictureCodec], or null when it is not one
  /// the codec can be given faithfully: a stencil mask, a picture with a
  /// `/Decode` array or an indexed or unusual colour space, one that is not
  /// 8 bits a sample, or a filter other than a JPEG or deflate.
  PdfPictureSource? pictureSource(PdfStream stream) {
    final dict = stream.dict;
    if (file.resolve(dict['ImageMask']) case PdfBool(value: true)) {
      return null;
    }
    if (dict['Decode'] != null) return null;
    if (file.integer(dict['BitsPerComponent']) != 8) return null;
    final width = file.integer(dict['Width']);
    final height = file.integer(dict['Height']);
    if (width == null || height == null || width < 1 || height < 1) {
      return null;
    }
    final filter = file.resolve(dict['Filter']);
    final filterName = switch (filter) {
      PdfName(:final name) => name,
      PdfArray(:final items) when items.length == 1 => switch (file.resolve(
        items.single,
      )) {
        PdfName(:final name) => name,
        _ => '?',
      },
      null || PdfNull() => '',
      _ => '?',
    };
    final components = _components(file.resolve(dict['ColorSpace']));
    if (components == null) return null;
    if (filterName == 'DCTDecode' || filterName == 'DCT') {
      return PdfJpegPicture(stream.data);
    }
    if (filterName != '' && filterName != 'FlateDecode' && filterName != 'Fl') {
      return null;
    }
    final samples = file.decodeStream(stream);
    if (samples == null || samples.length < width * height * components) {
      return null;
    }
    return PdfSamplePicture(
      samples: samples,
      width: width,
      height: height,
      components: components,
    );
  }

  int? _components(PdfObject? space) {
    switch (space) {
      case PdfName(:final name):
        return switch (name) {
          'DeviceGray' || 'G' || 'CalGray' => 1,
          'DeviceRGB' || 'RGB' || 'CalRGB' => 3,
          'DeviceCMYK' || 'CMYK' => 4,
          _ => null,
        };
      case PdfArray(:final items) when items.isNotEmpty:
        final family = file.resolve(items.first);
        if (family is! PdfName) return null;
        switch (family.name) {
          case 'ICCBased' when items.length > 1:
            final profile = file.resolve(items[1]);
            if (profile is! PdfStream) return null;
            final n = file.integer(profile.dict['N']);
            return n == 1 || n == 3 || n == 4 ? n : null;
          case 'CalGray':
            return 1;
          case 'CalRGB':
            return 3;
        }
        return null;
      default:
        return null;
    }
  }

  // --- writing --------------------------------------------------------------

  /// The file with only the first [count] pages; the pictures of picture
  /// pages past [maxPicturePages], and of text pages, emptied; pictures
  /// in [recoded] replaced by their re-encoding.
  _Written write(int count, int maxPicturePages, Map<int, PdfStream> recoded) {
    final kept = pages.take(count).toList();
    final keptNumbers = <int>{for (final page in kept) page.number};
    var pictures = 0;
    var overflow = 0;
    final needed = <int>{};
    for (final page in kept) {
      switch (page.kind) {
        case _Kind.text:
          break;
        case _Kind.picture:
          pictures++;
          if (pictures > maxPicturePages) {
            overflow++;
          } else {
            needed.addAll(imagesOf(page.dict));
          }
        case _Kind.unknown:
          needed.addAll(imagesOf(page.dict));
      }
    }

    final catalog = file.catalog!;
    final pagesRoot = switch (catalog['Pages']) {
      PdfRef(:final number) => number,
      _ => file.maxObjectNumber + 1,
    };
    final replaced = <int, PdfObject>{};
    final generations = <int, int>{};
    for (final page in kept) {
      final entries = Map<String, PdfObject>.of(page.dict.entries)
        ..removeWhere((key, _) => _droppedPageKeys.contains(key))
        ..['Parent'] = PdfRef(pagesRoot, 0);
      replaced[page.number] = PdfDict(entries);
      generations[page.number] = page.generation;
    }
    replaced[pagesRoot] = PdfDict(<String, PdfObject>{
      'Type': const PdfName('Pages'),
      'Kids': PdfArray(<PdfObject>[
        for (final page in kept) PdfRef(page.number, page.generation),
      ]),
      'Count': PdfInt(kept.length),
    });
    generations[pagesRoot] = 0;
    final catalogEntries = Map<String, PdfObject>.of(catalog.entries)
      ..removeWhere((key, _) => _droppedCatalogKeys.contains(key))
      ..['Pages'] = PdfRef(pagesRoot, 0);
    replaced[catalogNumber] = PdfDict(catalogEntries);

    PdfObject? objectOf(int number) {
      final replacement = replaced[number];
      if (replacement != null) return replacement;
      if (treeNodes.contains(number)) return null;
      final original = file.object(number);
      if (original is PdfStream &&
          original.dict.name('Subtype') == 'Image' &&
          !needed.contains(number)) {
        return _emptyPicture;
      }
      if (original is PdfStream) {
        return recoded[number] ?? _compressed(original);
      }
      return original;
    }

    final graph = _Graph(objectOf, keptNumbers, pagesRoot, catalogNumber);
    final roots = <PdfObject>[
      PdfRef(catalogNumber, 0),
      if (file.trailer['Encrypt'] case final PdfObject encrypt) encrypt,
    ];
    final live = graph.collect(roots, generations);
    final canonical = file.encrypted
        ? const <int, int>{}
        : graph.dedupe(live, generations);

    final out = PdfWriter()
      ..ascii('%PDF-1.7\n')
      ..raw(const <int>[0x25, 0xE2, 0xE3, 0xCF, 0xD3, 0x0A]);
    PdfObject mapRef(PdfRef ref) {
      final number = canonical[ref.number] ?? ref.number;
      if (!live.contains(number)) return PdfNull.instance;
      return PdfRef(number, generations[number] ?? ref.generation);
    }

    final offsets = <int, int>{};
    final numbers = live.where((n) => !canonical.containsKey(n)).toList()
      ..sort();
    for (final number in numbers) {
      final value = objectOf(number);
      if (value == null) continue;
      offsets[number] = out.length;
      out
        ..ascii('$number ${generations[number] ?? 0} obj\n')
        ..object(value, mapRef)
        ..ascii('\nendobj\n');
    }
    final size = (numbers.isEmpty ? 0 : numbers.last) + 1;
    final xref = out.length;
    out.ascii('xref\n0 1\n0000000000 65535 f\r\n');
    var run = <int>[];
    void flush() {
      if (run.isEmpty) return;
      out.ascii('${run.first} ${run.length}\n');
      for (final number in run) {
        final offset = offsets[number]!.toString().padLeft(10, '0');
        final generation = (generations[number] ?? 0).toString().padLeft(
          5,
          '0',
        );
        out.ascii('$offset $generation n\r\n');
      }
      run = <int>[];
    }

    for (final number in offsets.keys.toList()..sort()) {
      if (number == 0) continue;
      if (run.isNotEmpty && number != run.last + 1) flush();
      run.add(number);
    }
    flush();
    final trailer = <String, PdfObject>{
      'Size': PdfInt(size),
      'Root': PdfRef(catalogNumber, generations[catalogNumber] ?? 0),
      if (file.trailer['Encrypt'] case final PdfObject encrypt)
        'Encrypt': encrypt,
      if (file.trailer['ID'] case final PdfObject id) 'ID': id,
    };
    out
      ..ascii('trailer\n')
      ..object(PdfDict(trailer), mapRef)
      ..ascii('\nstartxref\n$xref\n%%EOF\n');
    return _Written(out.out.takeBytes(), needed, overflow);
  }

  /// [stream] deflated when it has no filter and deflating makes it
  /// smaller; otherwise [stream] itself. An encrypted file's streams are
  /// left alone: their bytes are not the data.
  PdfStream _compressed(PdfStream stream) {
    if (file.encrypted || stream.data.length < 256) return stream;
    final filter = stream.dict['Filter'];
    if (filter != null && filter is! PdfNull) return stream;
    if (stream.dict['DecodeParms'] != null) return stream;
    final packed = _deflated[stream] ??= deflate(stream.data);
    if (packed.length >= stream.data.length) return stream;
    final entries = Map<String, PdfObject>.of(stream.dict.entries)
      ..['Filter'] = const PdfName('FlateDecode');
    return PdfStream(PdfDict(entries), packed);
  }

  final Map<PdfStream, Uint8List> _deflated =
      Map<PdfStream, Uint8List>.identity();
}

/// The picture written in place of one the reader never looks at: a 1x1
/// stencil mask whose one sample paints nothing, so the page renders as
/// if the picture were transparent.
final PdfStream _emptyPicture = PdfStream(
  const PdfDict(<String, PdfObject>{
    'Type': PdfName('XObject'),
    'Subtype': PdfName('Image'),
    'Width': PdfInt(1),
    'Height': PdfInt(1),
    'ImageMask': PdfBool(value: true),
    'BitsPerComponent': PdfInt(1),
  }),
  Uint8List.fromList(const <int>[0xFF]),
);

/// The objects a write reaches, and which of them are the same.
final class _Graph {
  new(this.objectOf, this.keptPages, this.pagesRoot, this.catalog);

  final PdfObject? Function(int number) objectOf;
  final Set<int> keptPages;
  final int pagesRoot;
  final int catalog;

  /// Every object number reachable from [roots], recording each one's
  /// generation from the reference that reached it.
  Set<int> collect(List<PdfObject> roots, Map<int, int> generations) {
    final live = <int>{};
    final stack = <PdfObject>[...roots];
    while (stack.isNotEmpty) {
      final value = stack.removeLast();
      switch (value) {
        case PdfRef(:final number, :final generation):
          if (live.contains(number)) continue;
          final target = objectOf(number);
          if (target == null) continue;
          live.add(number);
          generations.putIfAbsent(number, () => generation);
          stack.add(target);
        case PdfDict(:final entries):
          stack.addAll(entries.values);
        case PdfArray(:final items):
          stack.addAll(items);
        case PdfStream(:final dict):
          for (final MapEntry(:key, value: item) in dict.entries.entries) {
            if (key != 'Length') stack.add(item);
          }
        case _:
          break;
      }
    }
    return live;
  }

  /// Duplicates among [live]: each object number written as another
  /// that is the same, byte for byte, after its own references are
  /// mapped. Pages, the page tree and the catalog are never merged.
  Map<int, int> dedupe(Set<int> live, Map<int, int> generations) {
    final canonical = <int, int>{};
    PdfObject mapRef(PdfRef ref) {
      final number = canonical[ref.number] ?? ref.number;
      return PdfRef(number, generations[number] ?? ref.generation);
    }

    final candidates = <int>[
      for (final number in live)
        if (!keptPages.contains(number) &&
            number != pagesRoot &&
            number != catalog)
          number,
    ]..sort();
    for (var pass = 0; pass < 6; pass++) {
      final seen = <String, List<(int, Uint8List)>>{};
      var merged = 0;
      for (final number in candidates) {
        if (canonical.containsKey(number)) continue;
        final value = objectOf(number);
        if (value == null || value is PdfInt || value is PdfReal) continue;
        final writer = PdfWriter()..object(value, mapRef);
        final bytes = writer.out.takeBytes();
        final key = '${bytes.length}:${_hash(bytes)}';
        final bucket = seen.putIfAbsent(key, () => <(int, Uint8List)>[]);
        var duplicate = false;
        for (final (other, otherBytes) in bucket) {
          if (_same(bytes, otherBytes)) {
            canonical[number] = other;
            merged++;
            duplicate = true;
            break;
          }
        }
        if (!duplicate) bucket.add((number, bytes));
      }
      if (merged == 0) break;
    }
    return canonical;
  }

  static int _hash(Uint8List bytes) {
    var hash = 0x811C9DC5;
    final step = bytes.length > 4096 ? bytes.length ~/ 4096 : 1;
    for (var i = 0; i < bytes.length; i += step) {
      hash = ((hash ^ bytes[i]) * 0x01000193) & 0x3FFFFFFF;
    }
    return hash;
  }

  static bool _same(Uint8List a, Uint8List b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}

/// Counts the glyphs a page shows (§9.4.3), through the form XObjects it
/// draws, stopping once [enough] are found.
final class _GlyphCounter {
  new(this.file, this.enough);

  final PdfFile file;
  final int enough;
  int _glyphs = 0;
  final Set<int> _forms = <int>{};

  /// The glyphs [page] shows (at least [enough] when it shows more), or
  /// null when one of its content streams cannot be decoded.
  int? countPage(PdfDict page) {
    final resources = _dict(page['Resources']);
    final contents = file.resolve(page['Contents']);
    final streams = <PdfStream>[
      if (contents is PdfStream) contents,
      if (contents is PdfArray)
        for (final item in contents.items)
          if (file.resolve(item) case final PdfStream stream) stream,
    ];
    final parts = <Uint8List>[];
    for (final stream in streams) {
      final data = file.decodeStream(stream);
      if (data == null) return null;
      parts.add(data);
    }
    final joined = BytesBuilder(copy: false);
    for (final part in parts) {
      joined
        ..add(part)
        ..addByte(0x0A);
    }
    if (!_scan(joined.takeBytes(), resources, 0)) return null;
    return _glyphs;
  }

  PdfDict? _dict(PdfObject? value) => switch (file.resolve(value)) {
    final PdfDict dict => dict,
    _ => null,
  };

  /// Scans one content stream; false when a form it draws cannot be
  /// decoded.
  bool _scan(Uint8List content, PdfDict? resources, int depth) {
    final lexer = PdfLexer(content);
    final operands = <PdfObject>[];
    var twoByte = false;
    final fonts = _dict(resources?['Font']);
    final xObjects = _dict(resources?['XObject']);
    while (_glyphs < enough) {
      final token = lexer.readObject();
      if (token == null) break;
      if (token is! PdfKeyword) {
        if (operands.length < 16) operands.add(token);
        continue;
      }
      switch (token.word) {
        case 'Tf':
          if (operands.isNotEmpty && operands.first is PdfName) {
            final font = _dict(fonts?[(operands.first as PdfName).name]);
            twoByte = font?.name('Subtype') == 'Type0';
          }
        case 'Tj' || "'":
          if (operands.isNotEmpty) _count(operands.last, twoByte);
        case '"':
          if (operands.isNotEmpty) _count(operands.last, twoByte);
        case 'TJ':
          if (operands.isNotEmpty && operands.last is PdfArray) {
            for (final item in (operands.last as PdfArray).items) {
              _count(item, twoByte);
            }
          }
        case 'Do':
          if (depth < 6 && operands.isNotEmpty && operands.last is PdfName) {
            final ref = xObjects?[(operands.last as PdfName).name];
            final form = file.resolve(ref);
            if (form is PdfStream &&
                form.dict.name('Subtype') == 'Form' &&
                (ref is! PdfRef || _forms.add(ref.number))) {
              final data = file.decodeStream(form);
              if (data == null) return false;
              final inner = _dict(form.dict['Resources']) ?? resources;
              if (!_scan(data, inner, depth + 1)) return false;
            }
          }
        case 'BI':
          _skipInlineImage(lexer);
      }
      operands.clear();
    }
    return true;
  }

  void _count(PdfObject value, bool twoByte) {
    if (value is! PdfString) return;
    _glyphs += twoByte ? value.bytes.length ~/ 2 : value.bytes.length;
  }

  /// Moves [lexer] past an inline image's `ID … EI`.
  static void _skipInlineImage(PdfLexer lexer) {
    while (true) {
      final token = lexer.readObject();
      if (token == null) return;
      if (token is PdfKeyword && token.word == 'ID') break;
    }
    final bytes = lexer.bytes;
    var at = lexer.position + 1;
    while (at + 2 <= bytes.length) {
      if (bytes[at] == 0x45 &&
          bytes[at + 1] == 0x49 &&
          isPdfSpace(bytes[at - 1]) &&
          (at + 2 == bytes.length ||
              isPdfSpace(bytes[at + 2]) ||
              isPdfDelimiter(bytes[at + 2]))) {
        lexer.position = at + 2;
        return;
      }
      at++;
    }
    lexer.position = bytes.length;
  }
}
