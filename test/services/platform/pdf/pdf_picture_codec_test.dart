import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/services/platform/pdf/pdf_picture_codec.dart';
import 'package:ketoclub/services/platform/pdf/pdf_shrinker.dart';

/// [width] x [height] samples of [components] a pixel: a smooth ramp.
PdfSamplePicture _samples(int width, int height, int components) {
  final samples = Uint8List(width * height * components);
  for (var i = 0; i < samples.length; i++) {
    samples[i] = (i ~/ components) % width * 255 ~/ width;
  }
  return PdfSamplePicture(
    samples: samples,
    width: width,
    height: height,
    components: components,
  );
}

bool _isJpeg(Uint8List bytes) =>
    bytes.length > 4 && bytes[0] == 0xFF && bytes[1] == 0xD8;

void main() {
  group('ImagePdfPictureCodec', () {
    const codec = ImagePdfPictureCodec();

    for (final components in <int>[1, 3, 4]) {
      test('decodes $components-component samples and writes a grey JPEG '
          'inside the edge asked for', () async {
        // Arrange
        final source = _samples(400, 200, components);

        // Act
        final picture = await codec.decode(source, maxLongEdge: 300);
        final jpeg = await picture!.greyJpeg(maxLongEdge: 150, quality: 70);

        // Assert
        final (bytes, width, height) = jpeg!;
        expect(_isJpeg(bytes), isTrue);
        expect((width, height), (150, 75));
      });
    }

    test('decodes a JPEG picture', () async {
      // Arrange: a JPEG this codec wrote.
      final first = await codec.decode(_samples(64, 64, 1), maxLongEdge: 64);
      final (jpeg, _, _) = (await first!.greyJpeg(
        maxLongEdge: 64,
        quality: 90,
      ))!;

      // Act
      final picture = await codec.decode(PdfJpegPicture(jpeg), maxLongEdge: 32);
      final again = await picture!.greyJpeg(maxLongEdge: 32, quality: 60);

      // Assert
      expect(again!.$2, 32);
    });

    test('answers null for what it cannot decode', () async {
      // Act & Assert
      expect(
        await codec.decode(
          PdfJpegPicture(Uint8List.fromList(<int>[1, 2, 3])),
          maxLongEdge: 100,
        ),
        isNull,
      );
      expect(await codec.decode(_samples(10, 10, 2), maxLongEdge: 100), isNull);
    });
  });
}
