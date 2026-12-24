import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:ketoclub/models/scanned_menu.dart';
import 'package:ketoclub/services/platform/device_page_picker.dart';
import 'package:ketoclub/services/platform/image_downscaler.dart';
import 'package:ketoclub/services/platform/page_picker.dart';

import 'page_picker_contract.dart';

/// A camera and library that answer what a test queued, and record the
/// downsizing arguments they were called with.
final class _FakeImagePicker extends ImagePicker {
  new({this.photo, this.library = const <XFile>[], this.error, this.fault});

  final XFile? photo;
  final List<XFile> library;
  final Exception? error;

  /// An `Error` (not an `Exception`) the plugin throws instead of
  /// answering.
  final Error? fault;

  ImageSource? lastSource;
  double? lastMaxWidth;
  int? lastQuality;

  @override
  Future<XFile?> pickImage({
    required ImageSource source,
    double? maxWidth,
    double? maxHeight,
    int? imageQuality,
    CameraDevice preferredCameraDevice = CameraDevice.rear,
    bool requestFullMetadata = true,
  }) async {
    lastSource = source;
    lastMaxWidth = maxWidth;
    lastQuality = imageQuality;
    if (error != null) throw error!;
    if (fault != null) throw fault!;
    return photo;
  }

  @override
  Future<List<XFile>> pickMultiImage({
    double? maxWidth,
    double? maxHeight,
    int? imageQuality,
    int? limit,
    bool requestFullMetadata = true,
  }) async {
    lastMaxWidth = maxWidth;
    lastQuality = imageQuality;
    if (error != null) throw error!;
    if (fault != null) throw fault!;
    return library;
  }
}

/// A picked file that holds [bytes] under [name].
final class _FakePlatformFile extends PlatformFile {
  new(this.name, this.bytes, {this.failRead = false});

  @override
  final String name;
  final Uint8List bytes;
  final bool failRead;

  @override
  Uri get uri => Uri.parse('memory://$name');

  @override
  XFile get xFile => XFile.fromData(bytes, path: name);

  @override
  int? lengthSync() => bytes.length;

  @override
  Future<int?> length() async => bytes.length;

  @override
  Future<Uint8List> readAsBytes() async {
    if (failRead) throw PlatformException(code: 'read');
    return bytes;
  }

  @override
  Stream<Uint8List> readAsByteStream() => Stream.value(bytes);
}

final Uint8List _jpegBytes = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, 1]);
final Uint8List _pngBytes = Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 1]);

/// How a HEIC file begins.
final Uint8List _heicBytes = Uint8List.fromList([
  0,
  0,
  0,
  24,
  ...'ftypheic'.codeUnits,
]);
final Uint8List _webpBytes = Uint8List.fromList([
  ...'RIFF'.codeUnits,
  0,
  0,
  0,
  0,
  ...'WEBP'.codeUnits,
]);
final Uint8List _pdfBytes = Uint8List.fromList('%PDF-1.7'.codeUnits);

XFile _xfile(Uint8List bytes, {String name = 'page.jpg', String? mimeType}) =>
    // `path`, not `name`: the dart:io XFile ignores `name` and derives it
    // from the path.
    XFile.fromData(bytes, path: name, mimeType: mimeType);

void main() {
  runPagePickerContract(
    'DevicePagePicker',
    () => DevicePagePicker(
      imagePicker: _FakeImagePicker(),
      pdfPick: () async => null,
      downscaler: const NoImageDownscaler(),
    ),
  );

  group('DevicePagePicker', () {
    test('builds with no plugin I/O', () {
      // Act & Assert: the default plugins are only reached on a pick.
      expect(DevicePagePicker.new, returnsNormally);
    });

    group('canTakePhoto', () {
      test('is true on a phone', () {
        expect(DevicePagePicker(runsInBrowser: false).canTakePhoto, isTrue);
      });

      test('is false in a browser, which has no camera capture', () {
        expect(DevicePagePicker(runsInBrowser: true).canTakePhoto, isFalse);
      });

      test('defaults to the build target: flutter test is not web', () {
        expect(DevicePagePicker().canTakePhoto, !kIsWeb);
      });
    });

    group('takePhoto', () {
      test('asks the camera to downsize and returns the page', () async {
        // Arrange
        final images = _FakeImagePicker(
          photo: _xfile(_jpegBytes, mimeType: 'image/jpeg'),
        );
        final picker = DevicePagePicker(imagePicker: images);

        // Act
        final pages = (await picker.takePhoto()).pages;

        // Assert
        expect(images.lastSource, ImageSource.camera);
        expect(images.lastMaxWidth, pickedImageMaxWidth.toDouble());
        expect(images.lastQuality, pickedImageQuality);
        expect(pages, [
          ScannedPage(mimeType: ScannedPage.jpeg, bytes: _jpegBytes),
        ]);
      });

      test('answers empty when the user cancels', () async {
        final picker = DevicePagePicker(imagePicker: _FakeImagePicker());

        expect((await picker.takePhoto()).pages, isEmpty);
      });

      test('a refused camera is cameraDenied, not a cancel (#284)', () async {
        final picker = DevicePagePicker(
          imagePicker: _FakeImagePicker(
            error: PlatformException(code: 'camera_access_denied'),
          ),
        );

        expect(
          await picker.takePhoto(),
          const PagePickFailed(PagePickFailureReason.cameraDenied),
        );
      });
    });

    group('pickImages', () {
      test('returns every page in the order chosen', () async {
        // Arrange
        final images = _FakeImagePicker(
          library: [
            _xfile(_pngBytes, name: 'a.png', mimeType: 'image/png'),
            _xfile(_webpBytes, name: 'b.webp', mimeType: 'image/webp'),
            _xfile(_jpegBytes, name: 'c.jpg', mimeType: 'image/jpeg'),
          ],
        );
        final picker = DevicePagePicker(imagePicker: images);

        // Act
        final pages = (await picker.pickImages()).pages;

        // Assert
        expect(images.lastMaxWidth, pickedImageMaxWidth.toDouble());
        expect(images.lastQuality, pickedImageQuality);
        expect(pages.map((p) => p.mimeType), [
          ScannedPage.png,
          ScannedPage.webp,
          ScannedPage.jpeg,
        ]);
      });

      test('answers empty when the user cancels', () async {
        final picker = DevicePagePicker(imagePicker: _FakeImagePicker());

        expect((await picker.pickImages()).pages, isEmpty);
      });

      test('a refused library is libraryDenied (#284)', () async {
        final picker = DevicePagePicker(
          imagePicker: _FakeImagePicker(
            error: PlatformException(code: 'photo_access_denied'),
          ),
        );

        expect(
          await picker.pickImages(),
          const PagePickFailed(PagePickFailureReason.libraryDenied),
        );
      });

      test('leaves an unsupported type out, counts it, and keeps the others '
          '(#588)', () async {
        // Arrange
        final picker = DevicePagePicker(
          imagePicker: _FakeImagePicker(
            library: [
              _xfile(_heicBytes, name: 'menu.heic', mimeType: 'image/heic'),
              _xfile(Uint8List(3), name: 'anim.gif'),
              _xfile(_jpegBytes, name: 'ok.jpeg'),
            ],
          ),
        );

        // Act
        final picked = await picker.pickImages();

        // Assert
        expect(picked, isA<PagesPicked>());
        expect(picked.pages.single.mimeType, ScannedPage.jpeg);
        expect((picked as PagesPicked).skipped, 2);
      });

      test('an iPhone photo that Safari redrew as a PNG is kept, though it '
          'still says HEIC', () async {
        final picker = DevicePagePicker(
          imagePicker: _FakeImagePicker(
            library: [
              _xfile(
                _pngBytes,
                name: 'scaled_IMG_0001.HEIC',
                mimeType: 'image/heic',
              ),
            ],
          ),
        );

        final picked = await picker.pickImages() as PagesPicked;

        expect(picked.pages.single.mimeType, ScannedPage.png);
        expect(picked.skipped, 0);
      });

      test('accepts a known extension when no type is declared', () async {
        final picker = DevicePagePicker(
          imagePicker: _FakeImagePicker(
            library: [_xfile(_pngBytes, name: 'scan.PNG')],
          ),
        );

        expect(
          (await picker.pickImages()).pages.single.mimeType,
          ScannedPage.png,
        );
      });

      test('the bytes decide: a text file named .jpg is no photo, and a '
          'PNG declared as JPEG is a PNG (#588)', () async {
        // Arrange
        final text = Uint8List.fromList('Steak 89'.codeUnits);
        final picker = DevicePagePicker(
          imagePicker: _FakeImagePicker(
            library: [
              _xfile(text, name: 'menu.jpg', mimeType: 'image/jpeg'),
              _xfile(_pngBytes, name: 'menu2.jpg', mimeType: 'image/jpeg'),
            ],
          ),
        );

        // Act
        final picked = await picker.pickImages() as PagesPicked;

        // Assert
        expect(picked.pages.single.mimeType, ScannedPage.png);
        expect(picked.skipped, 1);
      });

      test('nothing picked is a photo: notAnImage, never a silent empty '
          'pick (#588)', () async {
        final picker = DevicePagePicker(
          imagePicker: _FakeImagePicker(
            library: [
              _xfile(Uint8List.fromList('a,b'.codeUnits), name: 'menu.txt'),
            ],
          ),
        );

        expect(
          await picker.pickImages(),
          const PagePickFailed(PagePickFailureReason.notAnImage),
        );
      });

      test('a photograph that is no picture is notAnImage (#588)', () async {
        final picker = DevicePagePicker(
          imagePicker: _FakeImagePicker(
            photo: _xfile(Uint8List(8), mimeType: 'image/jpeg'),
          ),
        );

        expect(
          await picker.takePhoto(),
          const PagePickFailed(PagePickFailureReason.notAnImage),
        );
      });

      test('sniffs the bytes when there is no type and no extension', () async {
        // Arrange
        final picker = DevicePagePicker(
          imagePicker: _FakeImagePicker(
            library: [
              _xfile(_jpegBytes, name: 'image_picker_1'),
              _xfile(_pngBytes, name: 'image_picker_2'),
              _xfile(_webpBytes, name: 'image_picker_3'),
              _xfile(Uint8List.fromList([1, 2, 3, 4]), name: 'image_picker_4'),
            ],
          ),
        );

        // Act
        final picked = await picker.pickImages() as PagesPicked;

        // Assert
        expect(picked.pages.map((p) => p.mimeType), [
          ScannedPage.jpeg,
          ScannedPage.png,
          ScannedPage.webp,
        ]);
        expect(picked.skipped, 1);
      });

      test('an empty file is no photo', () async {
        final picker = DevicePagePicker(
          imagePicker: _FakeImagePicker(
            library: [_xfile(Uint8List(0), name: 'empty.jpg')],
          ),
        );

        expect(
          await picker.pickImages(),
          const PagePickFailed(PagePickFailureReason.notAnImage),
        );
      });
    });

    group('pickPdf', () {
      test('returns the document as one pdf page', () async {
        // Arrange
        final picker = DevicePagePicker(
          pdfPick: () async => _FakePlatformFile('menu.pdf', _pdfBytes),
        );

        // Act
        final pages = (await picker.pickPdf()).pages;

        // Assert
        expect(pages, [
          ScannedPage(mimeType: ScannedPage.pdf, bytes: _pdfBytes),
        ]);
        expect(pages.single.isPdf, isTrue);
      });

      test('answers empty when the user cancels', () async {
        final picker = DevicePagePicker(pdfPick: () async => null);

        expect((await picker.pickPdf()).pages, isEmpty);
      });

      test('a file named .pdf that is no PDF is notAPdf (#588)', () async {
        final picker = DevicePagePicker(
          pdfPick: () async => _FakePlatformFile(
            'menu.pdf',
            Uint8List.fromList([0x50, 0x4B, 0x03, 0x04, 1, 2]),
          ),
        );

        expect(
          await picker.pickPdf(),
          const PagePickFailed(PagePickFailureReason.notAPdf),
        );
      });

      test('the bytes decide: a PDF with no extension, or white space '
          'before its header, is a PDF', () async {
        for (final bytes in <Uint8List>[
          _pdfBytes,
          Uint8List.fromList([0x0A, 0x20, ..._pdfBytes]),
        ]) {
          final picker = DevicePagePicker(
            pdfPick: () async => _FakePlatformFile('menu', bytes),
          );

          expect((await picker.pickPdf()).pages.single.isPdf, isTrue);
        }
      });

      test('an empty file is notAPdf', () async {
        final picker = DevicePagePicker(
          pdfPick: () async => _FakePlatformFile('menu.pdf', Uint8List(0)),
        );

        expect(
          await picker.pickPdf(),
          const PagePickFailed(PagePickFailureReason.notAPdf),
        );
      });

      test('isPdf reads only the header', () {
        expect(
          DevicePagePicker.isPdf(Uint8List.fromList('%PDF-'.codeUnits)),
          isTrue,
        );
        expect(
          DevicePagePicker.isPdf(Uint8List.fromList('%PDF'.codeUnits)),
          isFalse,
        );
        expect(
          DevicePagePicker.isPdf(Uint8List.fromList('  \t'.codeUnits)),
          isFalse,
        );
        expect(
          DevicePagePicker.isPdf(Uint8List.fromList('x%PDF-'.codeUnits)),
          isFalse,
        );
      });

      test('answers empty when the bytes cannot be read', () async {
        final picker = DevicePagePicker(
          pdfPick: () async =>
              _FakePlatformFile('menu.pdf', _pdfBytes, failRead: true),
        );

        expect((await picker.pickPdf()).pages, isEmpty);
      });

      test('a refused storage permission is libraryDenied (#284)', () async {
        final picker = DevicePagePicker(
          pdfPick: () async =>
              throw PlatformException(code: 'read_external_storage_denied'),
        );

        expect(
          await picker.pickPdf(),
          const PagePickFailed(PagePickFailureReason.libraryDenied),
        );
      });

      test('answers failed when the plugin throws', () async {
        final picker = DevicePagePicker(
          pdfPick: () async => throw PlatformException(code: 'denied'),
        );

        expect(
          await picker.pickPdf(),
          const PagePickFailed(PagePickFailureReason.failed),
        );
      });
    });

    _downscalerSuite();

    group('an Error thrown by a plugin', () {
      test('answers failed from every method, never throws', () async {
        // Arrange
        final picker = DevicePagePicker(
          imagePicker: _FakeImagePicker(fault: StateError('plugin')),
          pdfPick: () async => throw ArgumentError('plugin'),
        );
        const failed = PagePickFailed(PagePickFailureReason.failed);

        // Act & Assert
        expect(await picker.takePhoto(), failed);
        expect(await picker.pickImages(), failed);
        expect(await picker.pickPdf(), failed);
      });

      test('an Error reading one file skips it, not the others', () async {
        // Arrange
        final picker = DevicePagePicker(
          imagePicker: _FakeImagePicker(
            library: [
              _ThrowingXFile(),
              _xfile(_jpegBytes, name: 'ok.jpg'),
            ],
          ),
        );

        // Act
        final pages = (await picker.pickImages()).pages;

        // Assert
        expect(pages.single.mimeType, ScannedPage.jpeg);
      });
    });
  });
}

/// A picked image whose bytes cannot be read: the plugin throws an
/// `Error`, not an `Exception`.
final class _ThrowingXFile extends XFile {
  new() : super('broken.jpg');

  @override
  Future<Uint8List> readAsBytes() async => throw StateError('read');
}

/// A downscaler that swaps every page for a sentinel, so a test can see
/// that the picker ran its pages through the downscaler. PDFs are also
/// swapped: the picker only sends images here, so a PDF swap would show a
/// bug in the picker.
final class _StubImageDownscaler implements ImageDownscaler {
  new(this.replacement);

  final ScannedPage replacement;
  final List<ScannedPage> seen = <ScannedPage>[];

  @override
  Future<ScannedPage> downscale(ScannedPage page) async {
    seen.add(page);
    return replacement;
  }

  @override
  Future<ScannedPage> downscaleTo(
    ScannedPage page, {
    required int targetBytes,
  }) async {
    seen.add(page);
    return replacement;
  }
}

void _downscalerSuite() {
  group('downscaler', () {
    test('runs every picked image through the downscaler', () async {
      // Arrange
      final sentinel = ScannedPage(
        mimeType: ScannedPage.jpeg,
        bytes: Uint8List.fromList(const <int>[0xFF, 0xD8, 0xFF, 0xDB, 42]),
      );
      final stub = _StubImageDownscaler(sentinel);
      final picker = DevicePagePicker(
        imagePicker: _FakeImagePicker(
          library: [
            _xfile(_jpegBytes, name: 'a.jpg', mimeType: 'image/jpeg'),
            _xfile(_pngBytes, name: 'b.png', mimeType: 'image/png'),
          ],
        ),
        downscaler: stub,
      );

      // Act
      final pages = (await picker.pickImages()).pages;

      // Assert
      expect(stub.seen.map((p) => p.mimeType), [
        ScannedPage.jpeg,
        ScannedPage.png,
      ]);
      expect(pages, [sentinel, sentinel]);
    });

    test('runs a photographed page through the downscaler too', () async {
      // Arrange
      final sentinel = ScannedPage(
        mimeType: ScannedPage.jpeg,
        bytes: Uint8List.fromList(const <int>[0xFF, 0xD8, 0xFF, 0xDB, 7]),
      );
      final stub = _StubImageDownscaler(sentinel);
      final picker = DevicePagePicker(
        imagePicker: _FakeImagePicker(
          photo: _xfile(_jpegBytes, mimeType: 'image/jpeg'),
        ),
        downscaler: stub,
      );

      // Act
      final pages = (await picker.takePhoto()).pages;

      // Assert
      expect(stub.seen.single.mimeType, ScannedPage.jpeg);
      expect(pages, [sentinel]);
    });

    test('does not run a PDF through the downscaler', () async {
      // Arrange
      final sentinel = ScannedPage(
        mimeType: ScannedPage.jpeg,
        bytes: Uint8List.fromList(const <int>[0xFF, 0xD8, 0xFF, 0xDB, 1]),
      );
      final stub = _StubImageDownscaler(sentinel);
      final picker = DevicePagePicker(
        pdfPick: () async => _FakePlatformFile('menu.pdf', _pdfBytes),
        downscaler: stub,
      );

      // Act
      final pages = (await picker.pickPdf()).pages;

      // Assert
      expect(stub.seen, isEmpty);
      expect(pages.single.mimeType, ScannedPage.pdf);
      expect(pages.single.bytes, _pdfBytes);
    });
  });
}
