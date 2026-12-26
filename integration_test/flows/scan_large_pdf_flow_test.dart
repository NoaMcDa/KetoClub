// Flow test (FLOW_TEST_CONVENTIONS.md, architecture.md D35): the journey of
// choosing a PDF menu larger than the scan upload limit. The owner's
// decision: shrink it and send it, never refuse it. The real PDF shrinker
// runs on the picked file; the scripted `POST /v1/scan` (FlowScanServer)
// must receive one `application/pdf` page under `maxScanPageBytes` that
// still carries the menu's text layer, and the user is told nothing extra,
// because nothing the reader reads was left out.

import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/l10n/generated/app_localizations_en.dart';
import 'package:ketoclub/models/scanned_menu.dart';
import 'package:ketoclub/services/platform/image_downscaler.dart';
import 'package:ketoclub/services/platform/pdf/pdf_file.dart';
import 'package:ketoclub/services/platform/pdf/pdf_picture_codec.dart';
import 'package:ketoclub/services/platform/pdf/pdf_shrinker.dart';
import 'package:ketoclub/services/platform/pdf/pdf_syntax.dart';
import 'package:ketoclub/services/platform/scan_budget.dart';
import 'package:ketoclub/utils/constants.dart';
import 'package:ketoclub/widgets/dish_card.dart';

import 'flow_support.dart';

/// The English strings this test reads expected copy from, computed the
/// same way the app itself does.
final AppLocalizations _en = AppLocalizationsEn();

/// The line the menu's one page shows in its text layer.
const String _menuLine = 'Grilled salmon with lemon butter and greens';

/// A one-page PDF menu over the upload limit: its text in a text layer,
/// behind a background picture of grey noise (1800 x 1800 raw samples,
/// about 3.1 MiB) that the server's reader never looks at on a text page.
Uint8List _oversizedMenu() {
  final random = Random(7);
  final picture = Uint8List.fromList(
    List<int>.generate(1800 * 1800, (_) => random.nextInt(256)),
  );
  final content = latin1.encode(
    'q 420 0 0 595 0 0 cm /Im1 Do Q '
    'BT /F1 12 Tf 40 500 Td ($_menuLine) Tj ET',
  );
  final out = BytesBuilder()..add(latin1.encode('%PDF-1.7\n'));
  final offsets = <int>[];
  void object(String head, [List<int>? stream]) {
    offsets.add(out.length);
    out.add(latin1.encode('${offsets.length} 0 obj\n$head'));
    if (stream != null) {
      out
        ..add(latin1.encode('\nstream\n'))
        ..add(stream)
        ..add(latin1.encode('\nendstream'));
    }
    out.add(latin1.encode('\nendobj\n'));
  }

  object('<< /Type /Catalog /Pages 2 0 R >>');
  object('<< /Type /Pages /Kids [3 0 R] /Count 1 >>');
  object(
    '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 420 595] /Contents 4 0 R '
    '/Resources << /Font << /F1 5 0 R >> /XObject << /Im1 6 0 R >> >> >>',
  );
  object('<< /Length ${content.length} >>', content);
  object('<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>');
  object(
    '<< /Type /XObject /Subtype /Image /Width 1800 /Height 1800 '
    '/ColorSpace /DeviceGray /BitsPerComponent 8 '
    '/Length ${picture.length} >>',
    picture,
  );
  final xref = out.length;
  out.add(latin1.encode('xref\n0 7\n0000000000 65535 f\r\n'));
  for (final offset in offsets) {
    out.add(latin1.encode('${offset.toString().padLeft(10, '0')} 00000 n\r\n'));
  }
  out.add(
    latin1.encode(
      'trailer\n<< /Size 7 /Root 1 0 R >>\nstartxref\n$xref\n%%EOF\n',
    ),
  );
  return out.takeBytes();
}

/// Every content stream of [pdf]'s pages, decoded and joined.
String _pageText(Uint8List pdf) {
  final file = PdfFile.open(pdf)!;
  final tree = file.resolve(file.catalog!['Pages'])! as PdfDict;
  final text = StringBuffer();
  for (final kid in (file.resolve(tree['Kids'])! as PdfArray).items) {
    final page = file.resolve(kid)! as PdfDict;
    final content = file.resolve(page['Contents'])! as PdfStream;
    text.write(latin1.decode(file.decodeStream(content)!));
  }
  return text.toString();
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  group('Scan large PDF flow', () {
    testWidgets(
      'a PDF over the upload limit is shrunk on the device, sent and read',
      (tester) async {
        // Setup: tall enough for both dishes, since the menu's list is built
        // lazily.
        tester.view.physicalSize = const Size(800, 1000);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        // The real scan path and the real shrinker, over a server
        // that can read the PDF.
        final fakes = FakeAppDependencies()
          ..scanBudgetOverride = const ScanBudget(
            downscaler: NoImageDownscaler(),
            pdfShrinker: RewritingPdfShrinker(codec: ImagePdfPictureCodec()),
          );
        final server = FlowScanServer()..enqueueRead(2);
        wireScanServer(fakes, server);
        final original = _oversizedMenu();
        expect(original.length, greaterThan(maxScanPageBytes));
        fakes.pagePicker.pdf = [
          ScannedPage(mimeType: ScannedPage.pdf, bytes: original),
        ];
        await pumpApp(tester, fakes);

        // Act: open the Scan tab and choose the PDF.
        await tapAndSettle(tester, navDestination(_en.navScan));
        await tapAndSettle(tester, find.text(_en.scanScreenModePages));
        await tapAndSettle(tester, find.text(_en.scanScreenActionChoosePdf));

        // Assert: the PDF was added, not refused, and nothing was said
        // about it, since the reader loses nothing.
        expect(find.text(_en.scanScreenPageCount(1, 6)), findsOneWidget);
        expect(find.text(_en.scanScreenPdfNotShrunk), findsNothing);
        expect(find.text(_en.scanScreenShrinkingPdf), findsNothing);

        // Act: analyse it.
        await tapAndSettle(
          tester,
          find.widgetWithText(FilledButton, _en.scanScreenAnalysePages),
        );

        // Assert: one request, one PDF page under the limit, its text
        // layer intact.
        expect(server.requests, hasLength(1));
        final sent = server.requests.single.pages.single;
        expect(sent.mimeType, ScannedPage.pdf);
        expect(sent.bytes.length, lessThanOrEqualTo(maxScanPageBytes));
        expect(sent.bytes.length, lessThan(original.length ~/ 100));
        expect(_pageText(sent.bytes), contains('($_menuLine) Tj'));

        // Assert: the menu screen shows what the server read.
        expect(find.byType(DishCard), findsNWidgets(2));
        expect(find.text(scannedReplyDishNames[0]), findsOneWidget);
      },
    );
  });
}
