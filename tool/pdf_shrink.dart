/// Shrinks PDF files the way the Scan tab does before it sends one over
/// the upload limit (architecture.md D35), and reports size and time.
///
/// A person-run measuring tool, like `tool/perf_menu.dart`; nothing here
/// leaves the machine. Writes each shrunk file beside an output prefix:
///
/// ```bash
/// dart run tool/pdf_shrink.dart --out /tmp/shrunk menu.pdf other.pdf
/// ```
///
/// `--target BYTES` changes the target (default `maxScanPageBytes`), and
/// `--no-pictures` leaves pictures as they are (no re-encoding).
library;

import 'dart:io';

import 'package:ketoclub/services/platform/pdf/pdf_picture_codec.dart';
import 'package:ketoclub/services/platform/pdf/pdf_shrinker.dart';
import 'package:ketoclub/utils/constants.dart';

Future<void> main(List<String> args) async {
  var target = maxScanPageBytes;
  var out = Directory.systemTemp.path;
  var pictures = true;
  final files = <String>[];
  for (var i = 0; i < args.length; i++) {
    switch (args[i]) {
      case '--target':
        target = int.parse(args[++i]);
      case '--out':
        out = args[++i];
      case '--no-pictures':
        pictures = false;
      default:
        files.add(args[i]);
    }
  }
  final shrinker = RewritingPdfShrinker(
    codec: pictures ? const ImagePdfPictureCodec() : null,
  );
  for (final path in files) {
    final bytes = File(path).readAsBytesSync();
    final watch = Stopwatch()..start();
    final result = await shrinker.shrink(bytes, targetBytes: target);
    watch.stop();
    final name = path.split(RegExp(r'[\\/]')).last;
    switch (result) {
      case PdfShrunk(bytes: final shrunk, :final report):
        final written = '$out/$name.shrunk.pdf';
        File(written).writeAsBytesSync(shrunk);
        stdout.writeln(
          '$name: ${bytes.length} -> ${shrunk.length} bytes in '
          '${watch.elapsedMilliseconds} ms; $report; $written',
        );
      case PdfNotShrunk(:final readable):
        stdout.writeln(
          '$name: not shrunk (readable: $readable) after '
          '${watch.elapsedMilliseconds} ms',
        );
    }
  }
}
