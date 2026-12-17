import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:image_picker/image_picker.dart';
import 'package:ketoclub/models/scanned_menu.dart';
import 'package:ketoclub/services/platform/image_downscaler.dart';
import 'package:ketoclub/services/platform/page_picker.dart';

/// Picks one PDF, or answers null when cancelled. The seam over
/// `file_picker`'s static API, so a test can answer without a plugin.
typedef PdfFilePick = Future<PlatformFile?> Function();

/// The longest edge, in pixels, the photo plugins downsize a picked image
/// to (issue #82). About 1600 px keeps a printed menu legible to the
/// model while holding a page well under `maxScanPageBytes`.
const int pickedImageMaxWidth = 1600;

/// The JPEG quality, 0 to 100, the photo plugins re-encode a picked image
/// with (issue #82).
const int pickedImageQuality = 80;

/// The [PagePicker] for a real device or browser, over `image_picker` and
/// `file_picker` (architecture.md D15; issue #82).
///
/// Bytes are read through `XFile.readAsBytes()` and
/// `PlatformFile.readAsBytes()`, never `dart:io`, so this file builds for
/// the web. Every method never throws: a cancelled picker answers
/// [PagesPicked.none], a refused permission a [PagePickFailed] naming the
/// camera or the library ([isPermissionDenial]), and any other plugin
/// error (an `Exception` or an `Error`) [PagePickFailureReason.failed]
/// (issue #284). A picked
/// file that is not one KetoClub sends on (JPEG, PNG, WebP, or a PDF for
/// [pickPdf]) is never sent to be read, and never dropped in silence
/// (issue #588): its bytes decide, so a text file named `.jpg` is no
/// photograph. When nothing picked was one, the answer is
/// [PagePickFailureReason.notAnImage] or [PagePickFailureReason.notAPdf];
/// when some were, [PagesPicked.skipped] counts the others.
///
/// The constructor performs no plugin I/O — `ImagePicker` is a plain
/// object and the file picker is reached only when [pickPdf] runs — so
/// `di.dart` can build it at start-up (`di_test` asserts this).
final class DevicePagePicker implements PagePicker {
  /// Creates a picker over [imagePicker] and [pdfPick]; each defaults to
  /// the real plugin. Tests pass fakes. [runsInBrowser] defaults to
  /// [kIsWeb]: `image_picker` has no camera capture on web, so
  /// [canTakePhoto] is false there (issue #249). [downscaler] shrinks a
  /// picked photograph larger than [inlineImageByteTarget] before it is
  /// handed back; it defaults to a [JpegImageDownscaler] and is replaceable
  /// in tests with [NoImageDownscaler] so the fakes do not need a decoder.
  new({
    ImagePicker? imagePicker,
    PdfFilePick? pdfPick,
    ImageDownscaler? downscaler,
    this.runsInBrowser = kIsWeb,
  }) : _images = imagePicker ?? ImagePicker(),
       _pdfPick = pdfPick ?? _pickPdfFile,
       _downscaler = downscaler ?? const JpegImageDownscaler();

  /// Whether this instance runs in a browser (defaults to [kIsWeb]).
  final bool runsInBrowser;

  final ImagePicker _images;
  final PdfFilePick _pdfPick;
  final ImageDownscaler _downscaler;

  static Future<PlatformFile?> _pickPdfFile() => FilePicker.pickFile(
    type: FileType.custom,
    allowedExtensions: const <String>['pdf'],
  );

  @override
  bool get canTakePhoto => !runsInBrowser;

  @override
  Future<PagePickResult> takePhoto() async {
    try {
      final photo = await _images.pickImage(
        source: ImageSource.camera,
        maxWidth: pickedImageMaxWidth.toDouble(),
        imageQuality: pickedImageQuality,
      );
      if (photo == null) return PagesPicked.none;
      return await _pagesFrom(<XFile>[photo]);
    } on Object catch (error) {
      return _failed(error, PagePickFailureReason.cameraDenied);
    }
  }

  @override
  Future<PagePickResult> pickImages() async {
    try {
      final photos = await _images.pickMultiImage(
        maxWidth: pickedImageMaxWidth.toDouble(),
        imageQuality: pickedImageQuality,
      );
      return await _pagesFrom(photos);
    } on Object catch (error) {
      return _failed(error, PagePickFailureReason.libraryDenied);
    }
  }

  @override
  Future<PagePickResult> pickPdf() async {
    try {
      final file = await _pdfPick();
      if (file == null) return PagesPicked.none;
      final bytes = await file.readAsBytes();
      // The bytes decide, as the server's reader does: a file named
      // `.pdf` that is not one is said to be so, never sent (#588).
      if (!isPdf(bytes)) {
        return const PagePickFailed(PagePickFailureReason.notAPdf);
      }
      return PagesPicked(<ScannedPage>[
        ScannedPage(mimeType: ScannedPage.pdf, bytes: bytes),
      ]);
    } on Object catch (error) {
      return _failed(error, PagePickFailureReason.libraryDenied);
    }
  }

  /// Whether [bytes] begin as a PDF does: `%PDF-`, after any leading white
  /// space, as KetoClub's server reads it.
  static bool isPdf(Uint8List bytes) {
    var start = 0;
    while (start < bytes.length && _isSpace(bytes[start])) {
      start++;
    }
    const magic = <int>[0x25, 0x50, 0x44, 0x46, 0x2D]; // %PDF-
    if (bytes.length - start < magic.length) return false;
    for (var i = 0; i < magic.length; i++) {
      if (bytes[start + i] != magic[i]) return false;
    }
    return true;
  }

  /// Python's `bytes.lstrip()` white space: space, tab, newline, vertical
  /// tab, form feed, carriage return.
  static bool _isSpace(int byte) =>
      byte == 0x20 || (byte >= 0x09 && byte <= 0x0D);

  /// [error] as a failure: [denied] when it is a refused permission, else
  /// [PagePickFailureReason.failed].
  static PagePickFailed _failed(Object error, PagePickFailureReason denied) =>
      PagePickFailed(
        isPermissionDenial(error) ? denied : PagePickFailureReason.failed,
      );

  /// Whether [error] is a refused permission. `services/` may not import
  /// `package:flutter/services.dart` to name `PlatformException`, so its
  /// code is read from its text: `image_picker` throws
  /// `camera_access_denied` and `photo_access_denied`, and `file_picker`
  /// `read_external_storage_denied`.
  static bool isPermissionDenial(Object error) =>
      _denied.hasMatch(error.toString());

  static final RegExp _denied = RegExp(
    'access_denied|storage_denied|permission',
    caseSensitive: false,
  );

  /// Reads each of [files], keeping those that are an accepted image. A
  /// file that cannot be read is skipped, not fatal to the others. Every
  /// kept page passes through [_downscaler], which the real
  /// [JpegImageDownscaler] uses to shrink a photograph larger than
  /// [inlineImageByteTarget] below it, for a quicker upload.
  ///
  /// A file read but not an accepted image is counted in
  /// [PagesPicked.skipped]; when no file is kept and one was such a file,
  /// the answer is [PagePickFailureReason.notAnImage] (issue #588).
  Future<PagePickResult> _pagesFrom(List<XFile> files) async {
    final pages = <ScannedPage>[];
    var skipped = 0;
    for (final file in files) {
      try {
        final bytes = await file.readAsBytes();
        final mimeType = _imageMimeType(file, bytes);
        if (mimeType == null) {
          skipped++;
          continue;
        }
        pages.add(
          await _downscaler.downscale(
            ScannedPage(mimeType: mimeType, bytes: bytes),
          ),
        );
      } on Object {
        continue;
      }
    }
    if (pages.isEmpty && skipped > 0) {
      return const PagePickFailed(PagePickFailureReason.notAnImage);
    }
    return PagesPicked(pages, skipped: skipped);
  }

  /// The accepted image type of [file], or null when it is none of them.
  ///
  /// The bytes decide (issue #588): a file whose first bytes are no JPEG,
  /// PNG or WebP is never one, whatever it is called, and its type is
  /// the one its bytes show. A declared type or an extension that names
  /// something else (a HEIC, a GIF) is not second-guessed by the bytes.
  /// On Android the plugin's own re-encode can leave a name with no
  /// extension and no declared type; the bytes alone decide then.
  static String? _imageMimeType(XFile file, Uint8List bytes) {
    final sniffed = _sniff(bytes);
    if (sniffed == null) return null;
    final declared = file.mimeType?.toLowerCase();
    if (declared != null && declared.isNotEmpty) {
      return _imageTypes.contains(declared) ? sniffed : null;
    }
    final extension = _extensionOf(file.name)?.toLowerCase();
    if (extension != null) {
      return _typeByExtension.containsKey(extension) ? sniffed : null;
    }
    return sniffed;
  }

  static const Set<String> _imageTypes = <String>{
    ScannedPage.jpeg,
    ScannedPage.png,
    ScannedPage.webp,
  };

  static const Map<String, String> _typeByExtension = <String, String>{
    'jpg': ScannedPage.jpeg,
    'jpeg': ScannedPage.jpeg,
    'png': ScannedPage.png,
    'webp': ScannedPage.webp,
  };

  /// The extension after the last dot of [name], or null when there is none.
  static String? _extensionOf(String name) {
    final dot = name.lastIndexOf('.');
    if (dot < 0 || dot == name.length - 1) return null;
    return name.substring(dot + 1);
  }

  /// The image type [bytes] begin with, or null when unrecognised.
  static String? _sniff(Uint8List bytes) {
    if (bytes.length >= 3 &&
        bytes[0] == 0xFF &&
        bytes[1] == 0xD8 &&
        bytes[2] == 0xFF) {
      return ScannedPage.jpeg;
    }
    if (bytes.length >= 4 &&
        bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4E &&
        bytes[3] == 0x47) {
      return ScannedPage.png;
    }
    if (bytes.length >= 12 &&
        bytes[0] == 0x52 && // R
        bytes[1] == 0x49 && // I
        bytes[2] == 0x46 && // F
        bytes[3] == 0x46 && // F
        bytes[8] == 0x57 && // W
        bytes[9] == 0x45 && // E
        bytes[10] == 0x42 && // B
        bytes[11] == 0x50) {
      // P
      return ScannedPage.webp;
    }
    return null;
  }
}
