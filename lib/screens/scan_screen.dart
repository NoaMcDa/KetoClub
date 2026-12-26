import 'dart:async';

// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/models/failures.dart';
import 'package:ketoclub/models/scanned_menu.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/services/classifier/scanned_menu_classifier.dart';
import 'package:ketoclub/services/platform/page_picker.dart';
import 'package:ketoclub/services/platform/pdf/pdf_shrinker.dart';
import 'package:ketoclub/services/venue/qr_payload_router.dart';
import 'package:ketoclub/services/venue/venue_ref_resolver.dart';
import 'package:ketoclub/state/menu_controller.dart' show LoadPhase;
import 'package:ketoclub/state/scan_controller.dart';
import 'package:ketoclub/utils/constants.dart';
import 'package:ketoclub/utils/venue_route.dart';
import 'package:ketoclub/widgets/analysis_progress_row.dart';
import 'package:ketoclub/widgets/app_notice.dart';
import 'package:ketoclub/widgets/content_width.dart';
import 'package:ketoclub/widgets/control_semantics.dart';
import 'package:ketoclub/widgets/failure_copy.dart';
import 'package:ketoclub/widgets/focus_ring.dart';
import 'package:ketoclub/widgets/photos_question.dart';
import 'package:ketoclub/widgets/scan_failure_copy.dart';
import 'package:ketoclub/widgets/scanned_pages_sheet.dart';
import 'package:ketoclub/widgets/website_keyboard.dart';
import 'package:ketoclub/widgets/word_wrap_label.dart';
import 'package:provider/provider.dart';

/// The Scan tab (architecture.md §6.6, D15, D18; issues #11, #82, #83):
/// take a photo, choose photos or choose a PDF, list and remove the pages
/// collected, and analyse them in one go, or paste a menu's text instead.
/// Where the build has a camera scanner (not web), "Scan QR code" reads a
/// table's QR code (issue #182): a menu link opens the menu exactly as a
/// pasted one does, and a code that leads nowhere Komeet can read says
/// why and suggests photographing the menu.
///
/// A `SegmentedButton` splits these into modes (issue #247): "Photos &
/// PDF", "Paste text", "Website" (issue #598: a restaurant's own site, on
/// every platform) and, where the build can scan, "QR code". Each mode
/// shows its own inputs and exactly one `FilledButton`, so one primary
/// action is on screen at a time. Switching modes, or leaving the tab,
/// loses nothing: the mode, the pages, the pasted text and the website
/// address live in [ScanController], which outlives this screen (D112).
///
/// A scan that ends while another page is in front opens nothing there:
/// its menu opens when this screen is in front again
/// ([ScanController.takeReadyMenu]).
///
/// Pages are read on Komeet's server only (D32), so one line under
/// Analyse pages says they go there, with a link to Settings where that
/// is controlled. A failed analysis keeps every page and says why in one
/// [AppNotice] (issue #587); the primary button reads Try again only when
/// sending the same pages again can help ([scanFailureRemedy]), the notice
/// offers Settings when scanning is not allowed, and pages the server
/// named too small or unread are marked on their rows (issue #588), in
/// words the notice does not say again (issue #627). A page moved by its
/// Move up or Move down button keeps the focus on that page's button, and
/// its new place is announced (issue #627). A
/// build with no backend has no reader at all, so "Photos & PDF" says
/// reading photographs is not available yet instead of offering the
/// pickers, and so does a server that answers `notConfigured` — the
/// answer of a server with no Tesseract (D33, #506) — with no Retry. Both
/// Analyse paths store the menu through [ScanController] and then push
/// `/venue/scan/{id}`, so the menu screen loads, classifies and caches it
/// exactly like a venue from a delivery platform.
///
/// A `StatefulWidget` only to own the [TextEditingController], the
/// selected mode, the in-flight picker flag and the last page rejection;
/// the pages and the pasted text themselves live in [ScanController].
class ScanScreen extends StatefulWidget {
  /// Creates the Scan tab, collecting pages through [pagePicker].
  ///
  /// [backendConfigured] is true when the build has a Komeet backend,
  /// the only place a page can be read (D32). Without one, "Photos & PDF"
  /// says reading photographs is not available yet. [photosProvider] is the
  /// company that may receive photographs (D107), which the person is asked
  /// about before the first one is sent; null asks nothing.
  const new({
    required this.pagePicker,
    this.backendConfigured = false,
    this.photosProvider,
    super.key,
  });

  /// Where photos, images and PDFs come from.
  final PagePicker pagePicker;

  /// Whether this build has a Komeet backend (issue #330, D32).
  final bool backendConfigured;

  /// The company whose model copies the dishes off photographs (D107); null
  /// when no photograph leaves Komeet's server.
  final String? photosProvider;

  @override
  State<ScanScreen> createState() => _ScanScreenState();
}

/// What the Scan tab says about a PDF whose shrink left something out
/// ([PdfShrinkReport.lostNothing] false; D35): the pages it will not
/// read, and the picture pages past the reader's cap. Public for tests.
String shrinkLossMessage(PdfShrinkReport report, AppLocalizations l10n) {
  final pagesLeftOut = report.pagesSent < report.pageCount;
  return [
    if (pagesLeftOut)
      l10n.scanScreenPdfPagesLeftOut(report.pagesSent, report.pageCount),
    if (report.picturePagesOverCap > 0)
      l10n.scanScreenPdfPicturesNotRead(
        report.picturePagesOverCap,
        scanMaxPicturePages,
      ),
  ].join(' ');
}

class _ScanScreenState extends State<ScanScreen> {
  final TextEditingController _field = TextEditingController();

  /// The "Website" mode's address (issue #598).
  final TextEditingController _website = TextEditingController();

  /// Whether the last "Open the menu" had no website address to open,
  /// until the address is edited (issue #598).
  bool _websiteInvalid = false;
  bool _picking = false;

  /// Whether the question about photographs (D107) is being asked, so that a
  /// second tap does not ask it twice.
  bool _asking = false;
  ScanPageRejection? _rejection;

  /// Why the last picker call collected nothing although it was not
  /// cancelled (issue #284), until the next pick.
  PagePickFailureReason? _pickFailure;

  /// How many files the last pick left out because they were not photos
  /// (issue #588), until the next pick.
  int _skipped = 0;

  /// The page a Move button just moved, and which of its two buttons takes
  /// the focus in its new row (issue #627), until the frame that builds it.
  ({ScannedPage page, _MoveButton button})? _moveFocus;

  /// Whether no other page, sheet or dialog is over this one.
  bool get _isInFront => ModalRoute.isCurrentOf(context) ?? true;

  @override
  void initState() {
    super.initState();
    // What was kept from an earlier visit to the tab (D112).
    final controller = context.read<ScanController>()..startVisit();
    _field.text = controller.text;
    _website.text = controller.website;
  }

  @override
  void dispose() {
    _field.dispose();
    _website.dispose();
    super.dispose();
  }

  /// Collects pages from [source] and adds them after the pages held, or,
  /// with [replace], in their place (issue #614: "Choose photos again"
  /// after no dish was read from them). A cancelled or failed pick changes
  /// nothing, so the pages are never lost to a picker closed by mistake.
  Future<void> _pick(
    Future<PagePickResult> Function() source, {
    bool replace = false,
  }) async {
    final controller = context.read<ScanController>();
    setState(() {
      _picking = true;
      _rejection = null;
      _pickFailure = null;
      _skipped = 0;
    });
    ScanPageRejection? rejection;
    PagePickFailureReason? pickFailure;
    var skipped = 0;
    try {
      // Kept even when the person left the tab meanwhile (D112).
      final picked = await source();
      switch (picked) {
        case PagesPicked(:final pages, skipped: final left):
          skipped = left;
          if (replace && pages.isNotEmpty) controller.clearPages();
          rejection = await controller.addPickedPages(pages);
        case PagePickFailed(:final reason):
          pickFailure = reason;
      }
    } finally {
      // Reset even if a picker ever throws, so the buttons never stay
      // disabled for good.
      if (mounted) {
        setState(() {
          _picking = false;
          _rejection = rejection;
          _pickFailure = pickFailure;
          _skipped = skipped;
        });
      }
    }
  }

  /// The actions a scan failure's notice offers (issue #587): only those
  /// that can help. Allowing scanning in Settings, or pasting the text
  /// when this server reads no photographs; a retry is the primary button
  /// itself. Pages no dish was read from (too small, blank, or words with
  /// no dish in them) and pages in a language no engine reads yet (issue
  /// #627) offer "Choose photos again", which replaces them, and "Paste
  /// text instead" (issue #614), since Analyse pages stays disabled until
  /// the pages change. Pages too large to send are changed with the
  /// pickers and the rows' Remove buttons, right above.
  List<AppNoticeAction> _failureActions(
    AppLocalizations l10n,
    MenuAnalysisFailureReason failure, {
    required bool canAdd,
  }) => switch (scanFailureRemedy(failure)) {
    ScanFailureRemedy.settings => [
      AppNoticeAction(
        label: l10n.actionOpenSettings,
        onPressed: () => unawaited(_openSettingsForConsent()),
      ),
    ],
    ScanFailureRemedy.pasteText => [
      AppNoticeAction(
        label: l10n.scanScreenModePaste,
        onPressed: () => context.read<ScanController>().mode = ScanMode.paste,
      ),
    ],
    ScanFailureRemedy.otherPages
        when failure == MenuAnalysisFailureReason.noDishesFound ||
            failure == MenuAnalysisFailureReason.unsupportedLanguage ||
            failure == MenuAnalysisFailureReason.otherLanguage =>
      [
        AppNoticeAction(
          label: l10n.scanScreenActionChooseAgain,
          onPressed: canAdd
              ? () => unawaited(
                  _pick(widget.pagePicker.pickImages, replace: true),
                )
              : null,
        ),
        AppNoticeAction(
          label: l10n.scanScreenActionPasteInstead,
          onPressed: () => context.read<ScanController>().mode = ScanMode.paste,
        ),
      ],
    ScanFailureRemedy.retry ||
    ScanFailureRemedy.otherPages => const <AppNoticeAction>[],
  };

  /// Opens Settings, where scanning is allowed, and on the way back lets
  /// the pages be sent again: the consent may have changed there.
  Future<void> _openSettingsForConsent() async {
    final controller = context.read<ScanController>();
    await Navigator.pushNamed(context, '/settings');
    controller.clearFailure();
  }

  void _remove(int index) {
    context.read<ScanController>().removePageAt(index);
    if (_rejection != null) setState(() => _rejection = null);
  }

  /// Moves the page at [from] to [to] for its Move up or Move down button
  /// (issue #627). The list builds a moved row anew, which dropped the
  /// keyboard's focus to the document, so the moved page's button is given
  /// the focus in its new row: the one just pressed, or, where the page
  /// reached an end and that button is disabled, the other one. The new
  /// place is announced: nothing else tells a screen reader the press did
  /// anything.
  void _movePage(int from, int to) {
    final controller = context.read<ScanController>();
    final pages = controller.pages;
    final page = pages[from];
    // The focus is given up before the rows move and asked for again once
    // they have: in a browser the moved row's elements are taken out of
    // the page and put back, which drops the browser's own focus to the
    // document, and the web engine focuses an element again only when it
    // sees its node go from unfocused to focused. A button that kept the
    // focus through the move would be left with a focus ring and no
    // browser focus, which is what a screen reader follows.
    FocusManager.instance.primaryFocus?.unfocus();
    controller.movePage(from, to);
    final _MoveButton button;
    if (to < from) {
      button = to > 0 ? _MoveButton.up : _MoveButton.down;
    } else {
      button = to < pages.length - 1 ? _MoveButton.down : _MoveButton.up;
    }
    setState(() => _moveFocus = (page: page, button: button));
    // The request is for one build: a row built later for another reason
    // must not take the focus.
    WidgetsBinding.instance.addPostFrameCallback((_) => _moveFocus = null);
    unawaited(
      SemanticsService.sendAnnouncement(
        View.of(context),
        AppLocalizations.of(context)!
            .scanScreenPageMoved(from + 1, to + 1, pages.length),
        Directionality.of(context),
      ),
    );
  }

  /// What the row of a page [mark]ed by the last reading says under it
  /// (issue #588), or null for no line. While the notice under the list
  /// says the pages are too small and what to do about it, a row does not
  /// say it again (issue #627): one page's row says nothing, since the
  /// notice is about that page, and among several a row only names the
  /// problem, which is how the notice's "the marked pages" are found.
  String? _markLine(
    AppLocalizations l10n,
    ScanPageMark? mark, {
    required int pageCount,
    required bool noticeSaysTooSmall,
  }) => switch (mark) {
    null => null,
    ScanPageMark.tooSmall when !noticeSaysTooSmall =>
      l10n.scanScreenPageMarkTooSmall,
    ScanPageMark.tooSmall when pageCount == 1 => null,
    ScanPageMark.tooSmall => l10n.scanScreenPageMarkTooSmallShort,
    ScanPageMark.unread => l10n.scanScreenPageMarkUnread,
  };

  /// Shows the page at [index] of the pages collected so far at full
  /// size, alone (issue #642): one Close ends it, and the keyboard focus
  /// goes back to the thumbnail that opened it. The "Your pages" sheet is
  /// for a menu that was read from them; before that its line about
  /// checking the dish names means nothing.
  void _preview(List<ScannedPage> pages, int index) {
    unawaited(
      showScannedPagePreview(
        context: context,
        pages: pages,
        initialIndex: index,
      ),
    );
  }

  Future<void> _analysePages() async {
    final controller = context.read<ScanController>();
    if (_asking) return;
    final company = widget.photosProvider;
    if (company != null) {
      _asking = true;
      try {
        if (await controller.mustAskAboutPhotos(company)) {
          if (!mounted) return;
          final allowed = await askAboutPhotos(context, company);
          // Left without an answer: nothing is sent, and the pages wait.
          if (allowed == null) return;
          await controller.answerAboutPhotos(company, allowed: allowed);
        }
      } finally {
        _asking = false;
      }
      if (!mounted) return;
    }
    // [build] opens the menu once this screen is in front (D112).
    await controller.analysePages();
  }

  Future<void> _analysePaste() async {
    await context.read<ScanController>().submitPaste(
      uncategorisedName: AppLocalizations.of(context)!.sourcePasted,
    );
  }

  /// Opens the menu a scan or a paste ended in, now that this screen is in
  /// front: at once when the person stayed, else when they are back (D112).
  void _openReadyMenu() {
    if (!mounted || !_isInFront) return;
    _open(context.read<ScanController>().takeReadyMenu());
  }

  Future<void> _scanQr() async {
    final venue = await context.read<ScanController>().scanQr();
    if (venue == null || !mounted) return;
    _open(venue.ref);
  }

  /// Opens [ref]'s menu, saying it was opened from this tab, so a page
  /// that cannot open it comes back here and says so (issue #623). [link]
  /// is the address the user typed, which that page offers to copy.
  void _open(VenueRef? ref, {String? link}) {
    if (ref == null || !mounted) return;
    Navigator.pushNamed(
      context,
      venueRoutePath(ref),
      arguments: VenueOpenHint(link: link, opener: VenueOpener.scan),
    );
  }

  /// Opens the menu at the "Website" mode's address (issue #598), as
  /// Explore opens a pasted link: a restaurant's own site, or a Wolt or
  /// 10bis link, which the menu screen reads or explains. Anything that is
  /// not a link says so and opens nothing.
  void _openWebsite() {
    final text = _website.text;
    final ref = VenueRefResolver.isExplicitLink(text)
        ? VenueRefResolver.resolve(text)
        : null;
    if (ref == null) {
      setState(() => _websiteInvalid = true);
      return;
    }
    context.read<ScanController>().websiteOpened();
    _open(ref, link: VenueRefResolver.parseUrl(text)?.toString());
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final controller = context.watch<ScanController>();
    // A build without a camera scanner has no QR segment to stay on.
    final mode = controller.mode == ScanMode.qr && !controller.qrAvailable
        ? ScanMode.pages
        : controller.mode;
    if (controller.hasReadyMenu && _isInFront) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _openReadyMenu());
    }

    return Scaffold(
      appBar: ContentAppBar(appBar: AppBar(title: Text(l10n.scanTitle))),
      body: ContentWidth(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            SegmentedButton<ScanMode>(
              showSelectedIcon: false,
              expandedInsets: EdgeInsets.zero,
              style: SegmentedButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 8),
              ),
              // Each label wraps only between words, and is drawn smaller
              // when one word is wider than its segment (R5 T16).
              segments: [
                ButtonSegment(
                  value: ScanMode.pages,
                  label: _modeLabel(l10n.scanScreenModePages),
                ),
                ButtonSegment(
                  value: ScanMode.paste,
                  label: _modeLabel(l10n.scanScreenModePaste),
                ),
                ButtonSegment(
                  value: ScanMode.website,
                  label: _modeLabel(l10n.scanScreenModeWebsite),
                ),
                if (controller.qrAvailable)
                  ButtonSegment(
                    value: ScanMode.qr,
                    label: _modeLabel(l10n.scanScreenModeQr),
                  ),
              ],
              selected: <ScanMode>{mode},
              onSelectionChanged: (selection) =>
                  controller.mode = selection.single,
            ),
            const SizedBox(height: 20),
            ...switch (mode) {
              ScanMode.pages => _pagesMode(l10n, controller),
              ScanMode.paste => _pasteMode(l10n, controller),
              ScanMode.website => _websiteMode(l10n),
              ScanMode.qr => _qrMode(l10n, controller),
            },
          ],
        ),
      ),
    );
  }

  /// "Photos & PDF" in a build with no backend (D32): nothing on the
  /// device reads a page, so one notice says reading photographs is not
  /// available yet and points to pasting the text, one segment away.
  List<Widget> _photosNotAvailable(AppLocalizations l10n) => [
    AppNotice.info(
      icon: Icons.hourglass_empty,
      message: l10n.scanScreenPhotosNotAvailable,
    ),
  ];

  /// A mode's label in the row of modes: centred, wrapping only between
  /// words, and drawn smaller when one word is wider than its segment,
  /// rather than broken inside it or run into the rounded edge (R5 T16).
  static Widget _modeLabel(String text) => FocusedSegmentLabel(
    child: WordWrapLabel(text, textAlign: TextAlign.center),
  );

  /// "Photos & PDF": the three pickers, the pages collected, the analysis'
  /// progress or failure, Analyse pages, and under it the line saying
  /// where the pages go with its Settings link. With no backend, only the
  /// notice that reading photographs is not available yet.
  List<Widget> _pagesMode(AppLocalizations l10n, ScanController controller) {
    if (!widget.backendConfigured) return _photosNotAvailable(l10n);
    final theme = Theme.of(context);
    final pages = controller.pages;
    final canAdd = !controller.atPageCap && !controller.analysing && !_picking;
    final failure = controller.lastFailure;
    final noticeSaysTooSmall =
        !controller.analysing &&
        failure == MenuAnalysisFailureReason.noDishesFound &&
        controller.lastFailureProblem == ScanReadProblem.tooSmall;
    final moveFocus = _moveFocus;
    return [
      Text(
        widget.pagePicker.canTakePhoto
            ? l10n.scanScreenIntro
            : l10n.scanScreenIntroNoCamera,
        style: theme.textTheme.bodyMedium,
      ),
      const SizedBox(height: 16),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          if (widget.pagePicker.canTakePhoto)
            OutlinedButton.icon(
              onPressed: canAdd
                  ? () => unawaited(_pick(widget.pagePicker.takePhoto))
                  : null,
              icon: const Icon(Icons.photo_camera_outlined),
              label: Text(l10n.scanScreenActionTakePhoto),
            ),
          OutlinedButton.icon(
            onPressed: canAdd
                ? () => unawaited(_pick(widget.pagePicker.pickImages))
                : null,
            icon: const Icon(Icons.photo_library_outlined),
            label: Text(l10n.scanScreenActionChoosePhotos),
          ),
          OutlinedButton.icon(
            onPressed: canAdd
                ? () => unawaited(_pick(widget.pagePicker.pickPdf))
                : null,
            icon: const Icon(Icons.picture_as_pdf_outlined),
            label: Text(l10n.scanScreenActionChoosePdf),
          ),
        ],
      ),
      if (_pickFailure case final pickFailure?) ...[
        const SizedBox(height: 12),
        _ScanNotice(message: pagePickFailureMessage(pickFailure, l10n)),
      ],
      if (_skipped > 0) ...[
        const SizedBox(height: 12),
        _ScanNotice(message: l10n.scanPickSkipped(_skipped)),
      ],
      if (_rejection case final rejection?) ...[
        const SizedBox(height: 12),
        _ScanNotice(
          message: switch (rejection) {
            ScanPageRejection.tooManyPages => l10n.scanScreenTooManyPages(
              maxScanPages,
            ),
            ScanPageRejection.pageTooLarge => l10n.scanScreenPageTooLarge(
              maxScanPageBytes ~/ (1024 * 1024),
            ),
            ScanPageRejection.pdfNotShrunk => l10n.scanScreenPdfNotShrunk,
          },
        ),
      ],
      if (controller.shrinkingPdf) ...[
        const SizedBox(height: 12),
        Semantics(
          liveRegion: true,
          child: Row(
            children: [
              const SizedBox.square(
                dimension: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  l10n.scanScreenShrinkingPdf,
                  style: theme.textTheme.bodyMedium,
                ),
              ),
            ],
          ),
        ),
      ],
      for (final loss in controller.shrinkLosses) ...[
        const SizedBox(height: 12),
        AppNotice.warning(message: shrinkLossMessage(loss, l10n)),
      ],
      if (pages.isNotEmpty) ...[
        const SizedBox(height: 20),
        Text(l10n.scanScreenPagesHeading, style: theme.textTheme.titleSmall),
        const SizedBox(height: 4),
        Text(
          l10n.scanScreenPageCount(pages.length, maxScanPages),
          style: theme.textTheme.bodySmall,
        ),
        if (controller.atPageCap)
          Text(l10n.scanScreenCapReached, style: theme.textTheme.bodySmall),
        const SizedBox(height: 8),
        ReorderableListView(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          buildDefaultDragHandles: false,
          onReorderItem: controller.movePage,
          children: [
            for (var i = 0; i < pages.length; i++)
              _PageRow(
                key: ObjectKey(pages[i]),
                page: pages[i],
                index: i,
                markLine: _markLine(
                  l10n,
                  controller.markOf(i),
                  pageCount: pages.length,
                  noticeSaysTooSmall: noticeSaysTooSmall,
                ),
                reorderable: !controller.analysing && pages.length > 1,
                focusMove:
                    moveFocus != null && identical(moveFocus.page, pages[i])
                    ? moveFocus.button
                    : null,
                onPreview: () => _preview(pages, i),
                onRemove: controller.analysing ? null : () => _remove(i),
                onMoveUp: i > 0 ? () => _movePage(i, i - 1) : null,
                onMoveDown: i < pages.length - 1
                    ? () => _movePage(i, i + 1)
                    : null,
              ),
          ],
        ),
      ],
      const SizedBox(height: 16),
      if (controller.analysing)
        const AnalysisProgressRow(phase: LoadPhase.classifying),
      if (failure != null && !controller.analysing) ...[
        _ScanNotice(
          message: scanFailureMessage(
            failure,
            l10n,
            problem: controller.lastFailureProblem,
            pageCount: pages.length,
            allPdf: pages.every((page) => page.isPdf),
          ),
          actions: _failureActions(l10n, failure, canAdd: canAdd),
        ),
        const SizedBox(height: 12),
      ],
      // Pages that even shrunk do not fit one request (issue #298): sending
      // them again sends the same pages, so only removing one helps.
      if (controller.pagesTooLarge && !controller.analysing) ...[
        _ScanNotice(message: l10n.scanScreenFailurePagesTooLarge(pages.length)),
        const SizedBox(height: 12),
      ],
      // The one primary action (issue #587): Try again when sending the
      // same pages again can help, else Analyse pages, held disabled while
      // the last answer stands for these pages.
      SizedBox(
        width: double.infinity,
        child: FilledButton(
          onPressed: controller.canAnalysePages
              ? () => unawaited(_analysePages())
              : null,
          child: Text(
            controller.lastFailureRemedy == ScanFailureRemedy.retry
                ? l10n.actionRetry
                : l10n.scanScreenAnalysePages,
          ),
        ),
      ),
      const SizedBox(height: 12),
      Text(l10n.scanScreenDisclosure, style: theme.textTheme.bodySmall),
      Align(
        alignment: AlignmentDirectional.centerStart,
        child: TextButton(
          style: TextButton.styleFrom(textStyle: theme.textTheme.bodySmall),
          onPressed: () => Navigator.pushNamed(context, '/settings'),
          child: Text(l10n.scanScreenSettingsLink),
        ),
      ),
    ];
  }

  /// "Paste text": the field, the empty-paste message, Analyse and, with a
  /// backend, the line saying where the text goes with its Settings link. A
  /// paste that is one link (issue #580) says so, and its one button opens
  /// the menu the link leads to instead of analysing the link as text.
  List<Widget> _pasteMode(AppLocalizations l10n, ScanController controller) {
    final theme = Theme.of(context);
    final link = controller.pastedLink;
    return [
      Text(l10n.scanPasteIntro, style: theme.textTheme.bodyMedium),
      const SizedBox(height: 16),
      TextField(
        // A key each for this field and the address below: without one, a
        // browser kept the menu's many-line box for the address.
        key: const ValueKey<String>('scanPasteField'),
        controller: _field,
        onChanged: (value) => controller.text = value,
        keyboardType: TextInputType.multiline,
        textInputAction: TextInputAction.newline,
        minLines: 8,
        maxLines: 14,
        decoration: InputDecoration(
          labelText: l10n.scanPasteLabel,
          hintText: l10n.scanPasteHint,
          alignLabelWithHint: true,
        ),
      ),
      if (link != null) ...[
        const SizedBox(height: 12),
        Semantics(
          liveRegion: true,
          child: AppNotice.info(
            icon: Icons.link,
            message: l10n.scanPasteLinkNotice,
          ),
        ),
      ],
      if (controller.emptyPaste && link == null) ...[
        const SizedBox(height: 12),
        _ScanNotice(message: l10n.scanEmptyPaste),
      ],
      const SizedBox(height: 16),
      SizedBox(
        width: double.infinity,
        child: link != null
            ? FilledButton(
                onPressed: () {
                  controller.pastedLinkOpened();
                  _open(
                    link,
                    link: VenueRefResolver.parseUrl(controller.text)
                        ?.toString(),
                  );
                },
                child: Text(
                  link.source == MenuSource.website
                      ? l10n.scanPasteOpenSite
                      : l10n.venueSearchOpenLink,
                ),
              )
            : FilledButton(
                onPressed: controller.canAnalyse
                    ? () => unawaited(_analysePaste())
                    : null,
                child: Text(l10n.scanAnalyse),
              ),
      ),
      // Where the text goes, as "Photos & PDF" says where pages go (issue
      // #600). Worded for the switch: with analysis by the server turned
      // off, a paste is analysed on the device and nothing is sent. A build
      // with no backend sends nothing at all, so it says nothing.
      if (widget.backendConfigured) ...[
        const SizedBox(height: 12),
        Text(l10n.scanPasteDisclosure, style: theme.textTheme.bodySmall),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton(
            key: const ValueKey('scanPasteSettingsLink'),
            style: TextButton.styleFrom(textStyle: theme.textTheme.bodySmall),
            onPressed: () => Navigator.pushNamed(context, '/settings'),
            child: Text(l10n.scanScreenSettingsLink),
          ),
        ),
      ],
    ];
  }

  /// "Website" (issue #598): what it does, the address field, and "Open
  /// the menu". The menu screen reads the site and says what went wrong
  /// if it could not.
  List<Widget> _websiteMode(AppLocalizations l10n) {
    final theme = Theme.of(context);
    return [
      Text(l10n.scanWebsiteIntro, style: theme.textTheme.bodyMedium),
      const SizedBox(height: 16),
      TextField(
        key: const ValueKey<String>('scanWebsiteField'),
        controller: _website,
        keyboardType: websiteKeyboardType(),
        textInputAction: TextInputAction.go,
        autocorrect: false,
        // An address reads left to right in either language (issue #636):
        // in the Hebrew interface it was right-aligned, with the caret
        // drawn before "www" while typing went on at the other end.
        textDirection: TextDirection.ltr,
        onChanged: (value) {
          context.read<ScanController>().website = value;
          if (_websiteInvalid) setState(() => _websiteInvalid = false);
        },
        onSubmitted: (_) => _openWebsite(),
        decoration: InputDecoration(
          prefixIcon: const Icon(Icons.link),
          labelText: l10n.scanWebsiteLabel,
          hintText: l10n.scanWebsiteHint,
          hintTextDirection: TextDirection.ltr,
          // A widget, not `errorText` (issue #616): the framework gives an
          // `errorText` to the field as its description and shows it again
          // as a node of its own, so a screen reader read it twice. As a
          // widget it is one node under the field, read out when it shows.
          error: _websiteInvalid
              ? Semantics(
                  liveRegion: true,
                  child: Text(l10n.scanWebsiteInvalid),
                )
              : null,
        ),
      ),
      const SizedBox(height: 16),
      SizedBox(
        width: double.infinity,
        child: FilledButton(
          onPressed: _openWebsite,
          child: Text(l10n.scanWebsiteOpen),
        ),
      ),
    ];
  }

  /// "QR code" (only where the build has a camera scanner): what it does,
  /// "Scan QR code", and why the last code led nowhere, if it did.
  List<Widget> _qrMode(AppLocalizations l10n, ScanController controller) {
    final theme = Theme.of(context);
    final canScanQr = !controller.qrScanning && !controller.analysing;
    final qrNotice = controller.qrNotice;
    return [
      Text(l10n.scanScreenQrIntro, style: theme.textTheme.bodyMedium),
      const SizedBox(height: 16),
      SizedBox(
        width: double.infinity,
        child: FilledButton.icon(
          onPressed: canScanQr ? () => unawaited(_scanQr()) : null,
          icon: const Icon(Icons.qr_code_scanner),
          label: Text(l10n.scanQrAction),
        ),
      ),
      if (qrNotice != null) ...[
        const SizedBox(height: 12),
        Semantics(
          liveRegion: true,
          child: Text(switch (qrNotice) {
            QrUnsupportedSource(:final name) => l10n.scanQrUnsupportedSource(
              name,
            ),
            QrVenue() || QrPhotographInstead() => l10n.scanQrPhotographInstead,
          }, style: theme.textTheme.bodyMedium),
        ),
      ],
    ];
  }
}

/// What went wrong on the Scan tab, as one [AppNotice] (issue #587): a
/// pick, a page refused, a failed analysis, a paste with no dish. Read out
/// when it appears.
class _ScanNotice extends StatelessWidget {
  const new({required this.message, this.actions = const <AppNoticeAction>[]});

  final String message;
  final List<AppNoticeAction> actions;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: AppNotice.info(
      message: message,
      icon: Icons.error_outline,
      actions: actions,
    ),
  );
}

/// One of a page row's two Move buttons (issue #627).
enum _MoveButton {
  /// Move up: one place earlier.
  up,

  /// Move down: one place later.
  down,
}

/// One collected page: a thumbnail (a PDF icon for a document), its label
/// and size, Move up and Move down buttons and a drag handle that reorder
/// it (issues #250, #589, #615), a button that removes it, and under the
/// row why the last reading marked it (issue #588). Tapping the thumbnail
/// calls [onPreview]. [onRemove] is null while an analysis is reading the
/// pages, and [reorderable] false.
///
/// Stateful to own the Move buttons' focus nodes: a row built with
/// [focusMove] gives that button the focus (issue #627).
class _PageRow extends StatefulWidget {
  const new({
    required this.page,
    required this.index,
    required this.markLine,
    required this.reorderable,
    required this.focusMove,
    required this.onPreview,
    required this.onRemove,
    required this.onMoveUp,
    required this.onMoveDown,
    super.key,
  });

  final ScannedPage page;

  /// The row's 0-based position in the list; its label counts from 1.
  final int index;

  /// What the last reading said about this page, or null for no line.
  final String? markLine;

  /// Whether the Move buttons and the drag handle are shown: more than one
  /// page and no analysis.
  final bool reorderable;

  /// The Move button that takes the focus once this row is built, when
  /// the page was just moved here by one. Null otherwise.
  final _MoveButton? focusMove;
  final VoidCallback onPreview;
  final VoidCallback? onRemove;

  /// Moves the page one place up, or null on the first page.
  final VoidCallback? onMoveUp;

  /// Moves the page one place down, or null on the last page.
  final VoidCallback? onMoveDown;

  @override
  State<_PageRow> createState() => _PageRowState();
}

class _PageRowState extends State<_PageRow> {
  final FocusNode _upFocus = FocusNode(debugLabel: 'movePageUp');
  final FocusNode _downFocus = FocusNode(debugLabel: 'movePageDown');

  static const double _thumb = 56;

  ScannedPage get page => widget.page;

  @override
  void initState() {
    super.initState();
    _focusMoveButton();
  }

  @override
  void didUpdateWidget(_PageRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Every build that names a button is a move's own build (the screen
    // names one for a single frame), so it is asked for each time: the
    // same button twice running is two requests, not none.
    _focusMoveButton();
  }

  @override
  void dispose() {
    _upFocus.dispose();
    _downFocus.dispose();
    super.dispose();
  }

  /// Gives the button [_PageRow.focusMove] names the focus, after the
  /// frame that attaches its node.
  void _focusMoveButton() {
    final button = widget.focusMove;
    if (button == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      (button == _MoveButton.up ? _upFocus : _downFocus).requestFocus();
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final kb = (page.bytes.length / 1024).ceil();
    final number = widget.index + 1;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _row(context, l10n, theme, kb, number),
          // Under the whole row, not beside the buttons, so the advice is
          // not squeezed into a column a few words wide.
          if (widget.markLine case final markLine?)
            Padding(
              padding: const EdgeInsetsDirectional.only(
                start: _thumb + 12,
                top: 2,
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.error_outline,
                    size: 16,
                    color: theme.colorScheme.error,
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(
                      markLine,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.error,
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _row(
    BuildContext context,
    AppLocalizations l10n,
    ThemeData theme,
    int kb,
    int number,
  ) => Row(
    children: [
      ControlSemantics(
        // A node of its own, not folded into the reorderable row's.
        container: true,
        label: l10n.scanScreenPreviewPage(number),
        // The InkWell's tap is excluded with its children, so the node
        // carries it (issue #285), and its keyboard focus (issue #642).
        onTap: widget.onPreview,
        // Over a photo the InkWell's own focus tint cannot be seen.
        child: FocusRing(
          borderRadius: BorderRadius.circular(6),
          child: InkWell(
            borderRadius: BorderRadius.circular(6),
            onTap: widget.onPreview,
            child: SizedBox.square(
              dimension: _thumb,
              child: page.isPdf
                  ? Icon(
                      Icons.picture_as_pdf_outlined,
                      size: 32,
                      color: theme.colorScheme.onSurfaceVariant,
                    )
                  : ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: Image.memory(
                        page.bytes,
                        fit: BoxFit.cover,
                        cacheWidth: _thumb.toInt() * 2,
                        gaplessPlayback: true,
                        excludeFromSemantics: true,
                        errorBuilder: (_, _, _) => Icon(
                          Icons.image_outlined,
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
            ),
          ),
        ),
      ),
      const SizedBox(width: 12),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              page.isPdf
                  ? l10n.scanScreenPdfLabel
                  : l10n.scanScreenPageLabel(number),
              style: theme.textTheme.bodyMedium,
            ),
            Text(
              l10n.scanScreenPageSizeKb(kb),
              style: theme.textTheme.bodySmall,
            ),
          ],
        ),
      ),
      // The keyboard's and the screen reader's way to reorder (issues
      // #589, #615): two buttons in the tab order, each named, the one
      // that cannot move the page disabled. Dragging needs a pointer.
      if (widget.reorderable) ...[
        IconButton(
          focusNode: _upFocus,
          icon: const Icon(Icons.arrow_upward),
          tooltip: l10n.scanScreenMovePageUp(number),
          onPressed: widget.onMoveUp,
        ),
        IconButton(
          focusNode: _downFocus,
          icon: const Icon(Icons.arrow_downward),
          tooltip: l10n.scanScreenMovePageDown(number),
          onPressed: widget.onMoveDown,
        ),
      ],
      if (widget.reorderable)
        ReorderableDragStartListener(
          index: widget.index,
          child: Tooltip(
            message: l10n.scanScreenReorderPage(number),
            child: SizedBox.square(
              dimension: 48,
              child: Icon(
                Icons.drag_handle,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ),
      IconButton(
        icon: const Icon(Icons.close),
        tooltip: l10n.scanScreenRemovePage(number),
        onPressed: widget.onRemove,
      ),
    ],
  );
}
