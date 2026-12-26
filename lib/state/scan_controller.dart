import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:ketoclub/models/failures.dart';
import 'package:ketoclub/models/scanned_menu.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/services/classifier/menu_classifier.dart';
import 'package:ketoclub/services/classifier/scanned_menu_classifier.dart';
import 'package:ketoclub/services/menu/menu_repository.dart';
import 'package:ketoclub/services/menu/text/text_menu_source.dart';
import 'package:ketoclub/services/platform/clock.dart';
import 'package:ketoclub/services/platform/image_downscaler.dart';
import 'package:ketoclub/services/platform/pdf/pdf_shrinker.dart';
import 'package:ketoclub/services/platform/qr_scanner.dart';
import 'package:ketoclub/services/platform/scan_budget.dart';
import 'package:ketoclub/services/storage/settings_store.dart';
import 'package:ketoclub/services/venue/qr_payload_router.dart';
import 'package:ketoclub/services/venue/venue_ref_resolver.dart';
import 'package:ketoclub/state/scanned_pages_registry.dart';
import 'package:ketoclub/utils/constants.dart';

/// Why [ScanController.addPages] refused pages (issue #82).
enum ScanPageRejection {
  /// Adding the pages would pass `maxScanPages`.
  tooManyPages,

  /// A page is larger than `maxScanPageBytes` and could not be shrunk
  /// under it.
  pageTooLarge,

  /// A PDF is larger than `maxScanPageBytes` and could not be shrunk under
  /// it: it is not a PDF the shrinker can read, or even its first page is
  /// too large (D35).
  pdfNotShrunk,
}

/// What can help after a scan failed (issue #587), so the Scan tab offers
/// only an action that can: sending the same pages again helps only when
/// the failure was the network's or the server's at that moment.
enum ScanFailureRemedy {
  /// Sending the same pages again may work: the Scan tab's one primary
  /// button reads Try again.
  retry,

  /// Scanning is not allowed in Settings: the way out is there, and
  /// sending the pages again would be refused the same way.
  settings,

  /// The pages themselves are the problem (no dish on them, too small,
  /// too large): only other pages can change the answer, so sending these
  /// again is not offered until they change.
  otherPages,

  /// This server cannot read photographs at all: pasting the text is the
  /// way to a menu.
  pasteText,
}

/// What can help after a scan failed for [reason] (issue #587).
///
/// An exhaustive switch with no `default` (architecture.md §10): a new
/// reason must say whether a retry can help it.
ScanFailureRemedy scanFailureRemedy(MenuAnalysisFailureReason reason) =>
    switch (reason) {
      MenuAnalysisFailureReason.offline ||
      MenuAnalysisFailureReason.timeout ||
      MenuAnalysisFailureReason.rateLimited ||
      MenuAnalysisFailureReason.badResponse ||
      MenuAnalysisFailureReason.unavailable ||
      MenuAnalysisFailureReason.backendUnreachable => ScanFailureRemedy.retry,
      MenuAnalysisFailureReason.consentWithheld => ScanFailureRemedy.settings,
      // Pages in a language no engine answers yet (D40): only other pages
      // can change the answer.
      MenuAnalysisFailureReason.noDishesFound ||
      MenuAnalysisFailureReason.tooLarge ||
      MenuAnalysisFailureReason.unsupportedLanguage ||
      MenuAnalysisFailureReason.otherLanguage => ScanFailureRemedy.otherPages,
      MenuAnalysisFailureReason.notConfigured => ScanFailureRemedy.pasteText,
    };

/// Why one page of the Scan tab is marked (issue #588): the last reading
/// of the pages named it, so the user knows which one to take again.
enum ScanPageMark {
  /// The photo was too small to read (well): take it again, closer.
  tooSmall,

  /// Nothing was read from the page at all.
  unread,
}

/// The ways into a menu the Scan tab offers, one at a time (issue #598).
enum ScanMode {
  /// Photographs and PDFs.
  pages,

  /// The menu's own text.
  paste,

  /// The address of a restaurant's website.
  website,

  /// The QR code on the table.
  qr,
}

/// Screen state for the Scan tab (architecture.md D15, D18; issues #82,
/// #83): the paste field and the pages of a photographed or PDF menu.
///
/// **Lives as long as the app, not the screen** (D112). What a person
/// collected and did not send is there when they come back to the tab, and a
/// scan goes on while they are elsewhere: its failure waits in [lastFailure],
/// and its menu until the screen, in front again, asks [takeReadyMenu].
/// [startVisit] drops what was already read into a menu. Everything here is
/// in memory only and goes when the app closes.
///
/// **Paste.** Holds the pasted [text]; [submitPaste] turns it into a menu
/// with [TextMenuSource], stores it through the [MenuRepository] and hands
/// the caller the [VenueRef] to open, so the menu screen loads it like any
/// other venue. Classification is the menu screen's job, not this
/// controller's: a scan is a venue, and a venue is classified when it is
/// opened.
///
/// **Pages.** [addPages] collects up to `maxScanPages` pages of at most
/// `maxScanPageBytes` each — the bounds are enforced here, not by the
/// pickers, so the screen can say which one a page broke. The Scan tab
/// adds what a picker returns through [addPickedPages], which first
/// shrinks a page over the limit with [scanBudget] (a PDF menu is never
/// refused for its size, D35) and keeps, per page, what the shrink left
/// out ([shrinkLosses]). [analysePages]
/// hands every page to the [ScannedMenuClassifier] in one call, stores the
/// menu and its analysis, puts the pages in the [ScannedPagesRegistry]
/// under that menu's reference (so the menu screen offers "View pages"),
/// and returns the [VenueRef] to open. The pages are never discarded by a
/// failure, so Retry is calling [analysePages] again; they live in memory
/// only and are never written to the cache. A failure a retry cannot fix
/// ([scanFailureRemedy]) holds [canAnalysePages] false until the pages
/// change (issue #587), and the pages the server named too small or unread
/// are marked ([markOf], issue #588) until the next analysis.
///
/// **QR codes.** [scanQr] reads a table's QR code through the [QrScanner]
/// and classifies it with [QrPayloadRouter]; a venue is handed to the
/// caller to open, and the two outcomes with no menu behind them (a
/// platform not supported yet, a code that is not a menu link) are kept as
/// [qrNotice] for the screen to explain (issue #182).
///
/// Never throws — the repository, classifier and scanner do not, and
/// [TextMenuSource.parse] and [QrPayloadRouter.classify] are pure.
final class ScanController extends ChangeNotifier {
  /// Creates a controller that stores pasted and scanned menus in
  /// `repository` and stamps pasted ones with the time `clock` reports.
  /// [classifier] reads scanned pages (issue #89) under the options
  /// `settingsStore` gives: consent, with the rest at its defaults
  /// (`ClassificationOptions.fromSettings`), as the menu screen
  /// classifies with. The pages of
  /// a successful read are put in `pagesRegistry` (issue #89), when one is
  /// given, so the menu screen can show them. [scanBudget] keeps every
  /// page under the per-page limit (D35); its default shrinks nothing, so
  /// it only refuses a page already over the limit.
  new({
    required this.classifier,
    required this._repository,
    required this._clock,
    required this._settingsStore,
    this._pagesRegistry,
    this.qrScanner = const NoQrScanner(),
    this.scanBudget = const ScanBudget(downscaler: NoImageDownscaler()),
  });

  /// Reads and classifies scanned pages in one request (architecture.md
  /// D15). Used by [analysePages]; the paste flow does not call it.
  final ScannedMenuClassifier classifier;

  /// Reads a table's QR code (issue #182). Used by [scanQr]; defaults to
  /// [NoQrScanner], which is unavailable, so a controller built without a
  /// scanner shows no QR action.
  final QrScanner qrScanner;

  /// Shrinks a picked page over the per-page limit before it is added
  /// ([addPickedPages], D35), and checks every page again before
  /// [analysePages] sends them.
  final ScanBudget scanBudget;

  final MenuRepository _repository;
  final Clock _clock;
  final SettingsStore _settingsStore;
  final ScannedPagesRegistry? _pagesRegistry;

  final List<ScannedPage> _pages = <ScannedPage>[];
  bool _analysing = false;
  MenuAnalysisFailureReason? _lastFailure;
  ScanReadProblem? _lastProblem;
  bool _pagesTooLarge = false;
  bool _shrinkingPdf = false;
  final Map<ScannedPage, PdfShrinkReport> _losses =
      Map<ScannedPage, PdfShrinkReport>.identity();
  final Map<ScannedPage, ScanPageMark> _marks =
      Map<ScannedPage, ScanPageMark>.identity();

  ScanMode _mode = ScanMode.pages;
  String _website = '';
  String _text = '';
  VenueRef? _readyMenu;

  /// Whether the pages, the text and the address as they are now already led
  /// to a menu, so that the next visit starts without them.
  bool _pagesUsed = false;
  bool _textUsed = false;
  bool _websiteUsed = false;
  VenueRef? _pastedLink;
  bool _emptyPaste = false;
  bool _isSubmitting = false;
  bool _disposed = false;
  bool _qrScanning = false;
  QrTarget? _qrNotice;

  /// The way into a menu the tab shows.
  ScanMode get mode => _mode;

  /// Shows another way into a menu.
  set mode(ScanMode value) {
    if (value == _mode) return;
    _mode = value;
    _notify();
  }

  /// The address in the "Website" field. No listener is told of a change: the
  /// field shows it already.
  String get website => _website;

  set website(String value) {
    if (value == _website) return;
    _website = value;
    _websiteUsed = false;
  }

  /// Remembers that [website] was opened as a menu.
  void websiteOpened() => _websiteUsed = true;

  /// Remembers that the link in [text] ([pastedLink]) was opened as a menu.
  void pastedLinkOpened() => _textUsed = true;

  /// Whether a menu is ready to open ([takeReadyMenu]).
  bool get hasReadyMenu => _readyMenu != null;

  /// The menu the last scan or paste ended in, once: the screen takes it to
  /// open it, and only while it is the page in front, so a scan that ends
  /// while the person is on another tab waits for them (D112).
  VenueRef? takeReadyMenu() {
    final ready = _readyMenu;
    _readyMenu = null;
    return ready;
  }

  /// Begins a visit to the tab: drops the pages, the text and the address
  /// that already led to a menu, so the next restaurant starts clean, and
  /// keeps the rest. A menu still waiting to be opened keeps its pages.
  ///
  /// Called while the screen is being built, so no listener is told, except
  /// when analysis was allowed in Settings since the pages were refused for
  /// it: then they can be sent again.
  void startVisit() {
    if (_readyMenu == null) {
      if (_pagesUsed && !_analysing) {
        _pages.clear();
        _losses.clear();
        _marks.clear();
        _clearOutcome();
      }
      if (_textUsed) {
        _text = '';
        _pastedLink = null;
        _textUsed = false;
      }
    }
    if (_websiteUsed) website = '';
    _qrNotice = null;
    // A way in with nothing kept in it gives way to the first one.
    _mode = switch (_mode) {
      ScanMode.paste when _text.isNotEmpty => ScanMode.paste,
      ScanMode.website when _website.isNotEmpty => ScanMode.website,
      _ => ScanMode.pages,
    };
    if (_lastFailure == MenuAnalysisFailureReason.consentWithheld) {
      unawaited(_recheckConsent());
    }
  }

  Future<void> _recheckConsent() async {
    final settings = await _settingsStore.read();
    if (settings.estimationConsentGiven &&
        _lastFailure == MenuAnalysisFailureReason.consentWithheld) {
      clearFailure();
    }
  }

  /// The text currently in the paste field.
  String get text => _text;

  /// Replaces the pasted text, clearing a previous [emptyPaste] message
  /// because the user is editing what it complained about.
  set text(String value) {
    if (value == _text) return;
    _text = value;
    _pastedLink = _linkIn(value);
    _textUsed = false;
    _emptyPaste = false;
    _qrNotice = null;
    notifyListeners();
  }

  /// The venue [text] links to, when the paste is one line carrying a web
  /// address Komeet can open (issue #580): a restaurant's own site, or a
  /// Wolt or 10bis page, read as Explore reads a pasted link
  /// ([VenueRefResolver.resolve]). Null for a menu's text, for more than
  /// one line, and for a bare id or slug, which is no address. The screen
  /// offers to open it instead of analysing it, since a link is not a
  /// menu's text.
  VenueRef? get pastedLink => _pastedLink;

  static final RegExp _lineBreak = RegExp(r'[\r\n]');

  /// The venue [text] links to, as [pastedLink] describes.
  static VenueRef? _linkIn(String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty || _lineBreak.hasMatch(trimmed)) return null;
    if (VenueRefResolver.parseUrl(trimmed) == null) return null;
    return VenueRefResolver.resolve(trimmed);
  }

  /// Whether the Analyse button may be pressed: there is text other than
  /// whitespace and no submit is in flight.
  bool get canAnalyse => _text.trim().isNotEmpty && !_isSubmitting;

  /// Whether the last [submitPaste] found no dish in [text].
  bool get emptyPaste => _emptyPaste;

  /// Whether [submitPaste] is currently storing a menu.
  bool get isSubmitting => _isSubmitting;

  /// Parses [text] into a menu, stores it and returns its reference, or
  /// returns null and sets [emptyPaste] when no dish could be read from it
  /// (or the text is blank). The menu waits in [takeReadyMenu] too.
  /// [uncategorisedName] names the category that
  /// holds dishes before any header — see [TextMenuSource.parse].
  Future<VenueRef?> submitPaste({String? uncategorisedName}) async {
    if (!canAnalyse) return null;
    final menu = uncategorisedName == null
        ? TextMenuSource.parse(_text, now: _clock.now())
        : TextMenuSource.parse(
            _text,
            now: _clock.now(),
            uncategorisedName: uncategorisedName,
          );
    if (menu == null) {
      _emptyPaste = true;
      notifyListeners();
      return null;
    }
    _isSubmitting = true;
    notifyListeners();
    final submitted = _text;
    await _repository.store(menu);
    _isSubmitting = false;
    _emptyPaste = false;
    _textUsed = _text == submitted;
    _readyMenu = menu.venueRef;
    _notify();
    return menu.venueRef;
  }

  /// Whether this build can scan a QR code, so the screen offers the
  /// action. False on web, where pasting the link already works.
  bool get qrAvailable => qrScanner.isAvailable;

  /// Whether [scanQr] is waiting on the camera.
  bool get qrScanning => _qrScanning;

  /// What the last [scanQr] found when it was not a venue: a
  /// [QrUnsupportedSource] (a platform Komeet cannot read yet) or a
  /// [QrPhotographInstead] (a code with no menu link in it). Null before a
  /// scan, after a cancelled or venue scan, and once the user edits the
  /// pages or the paste.
  QrTarget? get qrNotice => _qrNotice;

  /// Opens the camera, reads one QR code and classifies it, returning the
  /// [QrVenue] to open, or null when there is nothing to open.
  ///
  /// Null covers a cancelled or denied camera (nothing else changes) and the
  /// two outcomes that carry a message, which are left in [qrNotice]. Clears
  /// the previous [qrNotice] first. A no-op while a scan is already open.
  Future<QrVenue?> scanQr() async {
    if (_qrScanning) return null;
    _qrScanning = true;
    _qrNotice = null;
    notifyListeners();

    final payload = await qrScanner.scan();
    QrVenue? venue;
    if (payload != null) {
      switch (QrPayloadRouter.classify(payload)) {
        case final QrVenue target:
          venue = target;
        case final QrTarget notice:
          _qrNotice = notice;
      }
    }
    _qrScanning = false;
    _notify();
    return venue;
  }

  /// The pages collected so far, in the order added. Unmodifiable.
  List<ScannedPage> get pages => List<ScannedPage>.unmodifiable(_pages);

  /// Whether [maxScanPages] pages are already held, so nothing more can
  /// be added.
  bool get atPageCap => _pages.length >= maxScanPages;

  /// Whether [analysePages] is currently reading the pages.
  bool get analysing => _analysing;

  /// Why the last [analysePages] found no menu, or null before one has
  /// failed and again once a later attempt succeeds or the pages change.
  MenuAnalysisFailureReason? get lastFailure => _lastFailure;

  /// Why the last [analysePages] read no dish, when the server said
  /// (issue #588): set only beside a [lastFailure] of
  /// [MenuAnalysisFailureReason.noDishesFound], and cleared with it.
  ScanReadProblem? get lastFailureProblem => _lastProblem;

  /// What can help after [lastFailure] ([scanFailureRemedy]), or null when
  /// there is none.
  ScanFailureRemedy? get lastFailureRemedy => switch (_lastFailure) {
    final reason? => scanFailureRemedy(reason),
    null => null,
  };

  /// Forgets [lastFailure], as when the user has gone to Settings to allow
  /// scanning (issue #587), so the pages can be sent again. The marks stay:
  /// they describe the pages, not the failure.
  void clearFailure() {
    if (_lastFailure == null) return;
    _lastFailure = null;
    _lastProblem = null;
    _notify();
  }

  /// Whether the last [analysePages] refused the pages because one of
  /// them could not be shrunk under the per-page limit (D35; issue #298
  /// before it). Pages added through [addPickedPages] are already under
  /// it, so this is a safety net. Not a [lastFailure]: nothing was sent,
  /// and Retry would refuse them again, so the user has to remove a page.
  /// Cleared with [lastFailure].
  bool get pagesTooLarge => _pagesTooLarge;

  /// Whether the pages can be analysed now: at least one is held, no
  /// analysis or shrink is in flight, and the last answer was not one that
  /// sending the same pages again cannot change (issue #587): pages too
  /// large to send, or a [lastFailure] whose [scanFailureRemedy] is not
  /// [ScanFailureRemedy.retry]. Adding, removing or moving a page, or
  /// [clearFailure], makes them sendable again.
  bool get canAnalysePages =>
      _pages.isNotEmpty &&
      !_analysing &&
      !_shrinkingPdf &&
      !_pagesTooLarge &&
      switch (lastFailureRemedy) {
        null || ScanFailureRemedy.retry => true,
        ScanFailureRemedy.settings ||
        ScanFailureRemedy.otherPages ||
        ScanFailureRemedy.pasteText => false,
      };

  /// Why the page at [index] of [pages] is marked (issue #588): the last
  /// reading named it too small to read or read nothing from it. Null for
  /// an unmarked page and an out-of-range index. A mark stays with its page
  /// when the pages are moved, goes with it when it is removed, and every
  /// mark is cleared when the pages are analysed again.
  ScanPageMark? markOf(int index) =>
      index < 0 || index >= _pages.length ? null : _marks[_pages[index]];

  /// Whether [addPickedPages] is shrinking a PDF over the per-page limit,
  /// which takes a few seconds on a phone (D35).
  bool get shrinkingPdf => _shrinkingPdf;

  /// What shrinking each held PDF left out, for the pages whose shrink
  /// lost something the reader would have read, in page order (D35). A
  /// PDF that shrank with nothing left out is not here: the user is told
  /// nothing about it.
  List<PdfShrinkReport> get shrinkLosses => <PdfShrinkReport>[
    for (final page in _pages) ?_losses[page],
  ];

  /// Adds the pages a picker returned, first shrinking any page over
  /// `maxScanPageBytes` with [scanBudget] (D35): a PDF menu is rewritten
  /// to keep what the server's reader reads, a photograph re-encoded.
  ///
  /// Answers as [addPages] does, except that a page over the limit is
  /// refused only when it cannot be shrunk under it:
  /// [ScanPageRejection.pdfNotShrunk] for a PDF,
  /// [ScanPageRejection.pageTooLarge] for an image. The pages before it
  /// are kept. Pages past `maxScanPages` are not shrunk at all. A no-op
  /// while an analysis or another shrink is in flight.
  Future<ScanPageRejection?> addPickedPages(List<ScannedPage> more) async {
    if (_analysing || _shrinkingPdf) return null;
    final room = maxScanPages - _pages.length;
    final pdfOver = more
        .take(room < 0 ? 0 : room)
        .any((page) => page.isPdf && page.bytes.length > scanBudget.pageBytes);
    if (pdfOver) {
      _shrinkingPdf = true;
      _notify();
    }
    final fitted = <ScannedPage>[];
    ScanPageRejection? rejection;
    try {
      pages:
      for (final (index, page) in more.indexed) {
        if (index >= room) {
          rejection = ScanPageRejection.tooManyPages;
          break;
        }
        switch (await scanBudget.fitPage(page)) {
          case PageFitted(page: final fittedPage, :final report):
            fitted.add(fittedPage);
            if (report != null && !report.lostNothing) {
              _losses[fittedPage] = report;
            }
          case PageNotFitted(:final isPdf):
            rejection = isPdf
                ? ScanPageRejection.pdfNotShrunk
                : ScanPageRejection.pageTooLarge;
            break pages;
        }
      }
    } finally {
      _shrinkingPdf = false;
    }
    if (_disposed) return rejection;
    final added = fitted.isEmpty ? null : addPages(fitted);
    if (fitted.isEmpty) _notify();
    return added ?? rejection;
  }

  /// Adds [more] after the pages already held, returning null when all of
  /// them fit.
  ///
  /// A page larger than `maxScanPageBytes` answers
  /// [ScanPageRejection.pageTooLarge]; a page that would take the count
  /// past `maxScanPages` answers [ScanPageRejection.tooManyPages]. Either
  /// way the pages before the offending one are kept and it and every one
  /// after it are not, so what the user picked first is what they get.
  /// Clears [lastFailure]: the pages it described have changed. A no-op
  /// while an analysis is in flight.
  ScanPageRejection? addPages(List<ScannedPage> more) {
    if (_analysing) return null;
    ScanPageRejection? rejection;
    var added = false;
    for (final page in more) {
      if (page.bytes.length > maxScanPageBytes) {
        rejection = ScanPageRejection.pageTooLarge;
        break;
      }
      if (_pages.length >= maxScanPages) {
        rejection = ScanPageRejection.tooManyPages;
        break;
      }
      _pages.add(page);
      added = true;
    }
    if (added) {
      _clearOutcome();
      _qrNotice = null;
      _notify();
    }
    return rejection;
  }

  /// Removes the page at [index], with its mark; an out-of-range index and
  /// a call during an analysis do nothing. Clears [lastFailure].
  void removePageAt(int index) {
    if (_analysing || index < 0 || index >= _pages.length) return;
    final removed = _pages.removeAt(index);
    _losses.remove(removed);
    _marks.remove(removed);
    _clearOutcome();
    notifyListeners();
  }

  /// Removes every page, with its mark and what its shrink left out, as
  /// "Choose photos again" does once photos are picked to replace pages no
  /// dish was read from (issue #614). Clears [lastFailure]. A no-op during
  /// an analysis or a shrink, and with no page.
  void clearPages() {
    if (_analysing || _shrinkingPdf || _pages.isEmpty) return;
    _pages.clear();
    _losses.clear();
    _marks.clear();
    _clearOutcome();
    _notify();
  }

  /// Forgets what the last analysis answered about the pages as they
  /// were: they have changed, so it may no longer hold.
  void _clearOutcome() {
    _pagesUsed = false;
    _lastFailure = null;
    _lastProblem = null;
    _pagesTooLarge = false;
  }

  /// Moves the page at [from] so it ends at index [to] of [pages] (the
  /// position it has afterwards, as `List.insert` after removal), so
  /// [pages], and the order [analysePages] sends them in, is the order the
  /// user arranged (issue #250). An out-of-range index, a move to the same
  /// place and a call during an analysis do nothing. Clears [lastFailure].
  void movePage(int from, int to) {
    final last = _pages.length - 1;
    if (_analysing || from == to) return;
    if (from < 0 || from > last || to < 0 || to > last) return;
    _pages.insert(to, _pages.removeAt(from));
    _clearOutcome();
    notifyListeners();
  }

  /// Whether to ask, before [analysePages], if photographs may go to
  /// [company] (architecture.md D107): there is one among the pages, analysis
  /// is allowed at all, and the person was not asked about it yet.
  Future<bool> mustAskAboutPhotos(String company) async {
    if (_pages.every((page) => page.mimeType == ScannedPage.pdf)) return false;
    final settings = await _settingsStore.read();
    return settings.estimationConsentGiven &&
        settings.photosAnswerFor(company) == null;
  }

  /// Remembers on this device whether photographs may go to [company].
  Future<void> answerAboutPhotos(
    String company, {
    required bool allowed,
  }) async {
    await _settingsStore.update(
      (latest) =>
          latest.copyWith(photosAskedAbout: company, photosMayLeave: allowed),
    );
  }

  /// Reads every page in one [classifier] call, stores the resulting menu
  /// and its analysis and returns the [VenueRef] to open, so the menu
  /// screen reuses the analysis instead of classifying again. The menu waits
  /// in [takeReadyMenu] too, for a screen that is not in front now. The pages
  /// that were read go into the pages registry under that reference, so
  /// the menu screen can offer them for checking; a failure puts nothing.
  ///
  /// Every page is first checked against the per-page limit by
  /// [scanBudget]; what is sent, and what the registry keeps, is the
  /// fitted scan, while [pages] keeps what was added. When a page cannot
  /// be fitted, nothing is sent: this returns null and sets
  /// [pagesTooLarge] instead of [lastFailure].
  ///
  /// Returns null, and sets [lastFailure], when the classifier could not
  /// read the pages; the pages are kept, so calling this again is Retry.
  /// Also null when there are no pages or an analysis is already running.
  ///
  /// When the server is judging the dishes past its limit in a second pass
  /// (D38), the job is put in the pages registry beside them, stamped with
  /// the time [_clock] reports, for the menu screen to follow.
  Future<VenueRef?> analysePages() async {
    if (!canAnalysePages) return null;
    _analysing = true;
    _clearOutcome();
    _marks.clear();
    _readyMenu = null;
    // The pages as sent: the server numbers them in this order, so its
    // page numbers mark these, even if the list is edited meanwhile.
    final sent = List<ScannedPage>.of(_pages);
    notifyListeners();

    // [analysing] is cleared on every way out, a throw included: the
    // classifier never throws by contract, but if anything below it ever
    // breaks that, the Scan tab must not stay on "analysing" (issue #278).
    try {
      final settings = await _settingsStore.read();
      // An unmodifiable copy: the registry keeps exactly the pages that were
      // read, even if the user edits the list afterwards.
      final ScannedMenu scan;
      switch (await scanBudget.fit(ScannedMenu(pages: _pages))) {
        case ScanFitted(scan: final fitted):
          scan = fitted;
        case ScanTooLarge():
          _pagesTooLarge = true;
          return null;
      }
      final result = await classifier.classify(
        scan,
        options: ClassificationOptions.fromSettings(settings),
      );

      VenueRef? ref;
      switch (result) {
        case ScannedMenuRead(
          :final menu,
          :final analysis,
          :final tooSmallPages,
          :final unreadPages,
          :final doubtfulPages,
          :final improvement,
        ):
          ref = menu.venueRef;
          // Marked for the menu screen's "Take again", which comes back
          // here with these pages (issue #588).
          _mark(sent, tooSmallPages, unreadPages);
          await _repository.store(menu);
          await _repository.saveAnalysis(ref, analysis);
          _pagesRegistry?.put(
            ref,
            scan,
            tooSmallPages: tooSmallPages,
            unreadPages: unreadPages,
            doubtfulPages: doubtfulPages,
          );
          // The server is judging the dishes past its limit (D38): the menu
          // screen follows it while the menu is open.
          if (improvement != null) {
            _pagesRegistry?.putImprovement(
              ref,
              PendingImprovement(id: improvement.id, since: _clock.now()),
            );
          }
          // Last, so a menu that waits is one that can be opened.
          _pagesUsed = true;
          _readyMenu = ref;
        case ScannedMenuFailed(
          :final reason,
          :final problem,
          :final tooSmallPages,
          :final unreadPages,
        ):
          _lastFailure = reason;
          _lastProblem = problem;
          _mark(sent, tooSmallPages, unreadPages);
      }
      return ref;
    } finally {
      _analysing = false;
      _notify();
    }
  }

  /// Marks the pages of [sent] the server numbered (from 1) in
  /// [tooSmall] and [unread]. A number past [sent] marks nothing.
  void _mark(List<ScannedPage> sent, List<int> tooSmall, List<int> unread) {
    for (final (numbers, mark) in <(List<int>, ScanPageMark)>[
      (tooSmall, ScanPageMark.tooSmall),
      (unread, ScanPageMark.unread),
    ]) {
      for (final number in numbers) {
        if (number >= 1 && number <= sent.length) {
          _marks[sent[number - 1]] = mark;
        }
      }
    }
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
