import 'dart:async';

// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/models/scanned_menu.dart';
import 'package:ketoclub/widgets/app_sheet.dart';
import 'package:ketoclub/widgets/focus_ring.dart';

/// The width of one page thumbnail in [ScannedPagesSheet].
const double _thumbnailWidth = 96;

/// The height of one page thumbnail: a portrait page's proportions.
const double _thumbnailHeight = 128;

/// The pages a scanned menu was read from, as thumbnails (architecture.md
/// D33; issue #89).
///
/// The transcription's honest source: KetoClub's server read these pages,
/// and the user can check the dish names against them. An image page
/// opens full screen, zoomable, on a tap, titled "Page N of M" with
/// buttons and keys that step to the page before and after it (issue
/// #627); a PDF page is a labelled tile,
/// since rendering a PDF would need a plugin this app does not carry.
/// Shown by
/// the menu screen's "View pages" action as a dismissible bottom sheet.
///
/// With [initialPage] the sheet opens at that page (issue #250), which is
/// what tapping a page header on a scanned menu asks for: an image page is
/// already open full screen, and closing that view closes the sheet with
/// it (issue #642), so one Close ends what one tap began. A PDF page has
/// no full-screen view: its tile is outlined and the sheet stays.
///
/// [showScannedPagePreview] shows a page full screen with no sheet under
/// it, for the Scan tab's page list, where nothing has been read yet.
class ScannedPagesSheet extends StatelessWidget {
  /// Creates a sheet showing [scan]'s pages in order, opened at
  /// [initialPage] when given.
  const new({required this.scan, this.initialPage, super.key});

  /// The pages to show, in reading order.
  final ScannedMenu scan;

  /// The 0-based index of the page to open at, or null for none. An index
  /// outside [scan]'s pages is ignored.
  final int? initialPage;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(20, 8, 12, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    l10n.scannedMenuPagesTitle,
                    style: theme.textTheme.titleMedium,
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.close),
                  tooltip: l10n.scannedMenuPagesClose,
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 8),
              child: Text(
                l10n.scannedMenuPagesNote,
                style: theme.textTheme.bodySmall,
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (var i = 0; i < scan.pages.length; i++)
                  _PageTile(
                    pages: scan.pages,
                    index: i,
                    selected: i == initialPage,
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Shows the page at [initialIndex] of [pages] at full size, with the
/// other pages a step away, until it is dismissed.
///
/// A dialog of its own: closing it returns to whatever opened it, and the
/// keyboard focus to the control that did.
Future<void> showScannedPagePreview({
  required BuildContext context,
  required List<ScannedPage> pages,
  required int initialIndex,
}) => showDialog<void>(
  context: context,
  traversalEdgeBehavior: kModalTraversalEdgeBehavior,
  builder: (_) => _PagePreview(pages: pages, initialIndex: initialIndex),
);

/// The image of [page], or a broken-image icon when its bytes do not
/// decode: a page must never throw the sheet away.
Widget _pageImage(ScannedPage page, {required BoxFit fit}) => Image.memory(
  page.bytes,
  fit: fit,
  gaplessPlayback: true,
  errorBuilder: (context, _, _) => Center(
    child: Icon(
      Icons.broken_image_outlined,
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    ),
  ),
);

/// One page of [ScannedPagesSheet]: an image thumbnail that opens full
/// screen, or a PDF tile.
class _PageTile extends StatefulWidget {
  const new({required this.pages, required this.index, required this.selected});

  /// Every page of the scan, in order: the full-screen view steps through
  /// them.
  final List<ScannedPage> pages;

  /// This tile's 0-based position in [pages].
  final int index;

  /// Whether the sheet was opened at this page: it is outlined, and an
  /// image page opens full screen once the sheet is on screen.
  final bool selected;

  @override
  State<_PageTile> createState() => _PageTileState();
}

class _PageTileState extends State<_PageTile> {
  ScannedPage get page => widget.pages[widget.index];

  @override
  void initState() {
    super.initState();
    if (widget.selected && !page.isPdf) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_openAsAsked());
      });
    }
  }

  /// Shows the page the sheet was opened at and, when that view closes,
  /// closes the sheet with it (issue #642): the sheet was only what
  /// carried the page, and left behind it needed a second Close.
  ///
  /// Only a sheet shown as a modal is closed, and only while it is the
  /// route on top: one built into a page is left alone.
  Future<void> _openAsAsked() async {
    await _openFullScreen(context);
    if (!mounted) return;
    final route = ModalRoute.of(context);
    if (route is PopupRoute && route.isCurrent) route.navigator?.pop();
  }

  /// The tile with its number under it (issue #589): the semantic label
  /// already says it, so the caption is for the eye only.
  @override
  Widget build(BuildContext context) {
    final label = AppLocalizations.of(context)!
        .scannedMenuPageLabel(widget.index + 1);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _tile(context, label),
        const SizedBox(height: 4),
        ExcludeSemantics(
          child: SizedBox(
            width: _thumbnailWidth,
            child: Text(
              label,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.labelMedium,
            ),
          ),
        ),
      ],
    );
  }

  /// The thumbnail: an image that opens full screen, or a PDF tile.
  Widget _tile(BuildContext context, String label) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final border = BorderRadius.circular(8);
    final outline = widget.selected
        ? Border.all(color: theme.colorScheme.primary, width: 2)
        : null;
    if (page.isPdf) {
      return Semantics(
        label: label,
        selected: widget.selected,
        child: Container(
          width: _thumbnailWidth,
          height: _thumbnailHeight,
          decoration: BoxDecoration(
            color: theme.colorScheme.surfaceContainerHighest,
            borderRadius: border,
            border: outline,
          ),
          padding: const EdgeInsets.all(8),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                Icons.picture_as_pdf_outlined,
                color: theme.colorScheme.onSurfaceVariant,
              ),
              const SizedBox(height: 6),
              Text(
                l10n.scannedMenuPdfPage,
                textAlign: TextAlign.center,
                style: theme.textTheme.labelSmall,
              ),
            ],
          ),
        ),
      );
    }
    return Semantics(
      label: label,
      button: true,
      selected: widget.selected,
      // Over a photo the InkWell's own focus tint cannot be seen (#642).
      child: FocusRing(
        borderRadius: border,
        child: InkWell(
          borderRadius: border,
          onTap: () => unawaited(_openFullScreen(context)),
          child: Container(
            decoration: BoxDecoration(borderRadius: border, border: outline),
            child: ClipRRect(
              borderRadius: border,
              child: SizedBox(
                width: _thumbnailWidth,
                height: _thumbnailHeight,
                child: _pageImage(page, fit: BoxFit.cover),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Shows this page at full size, with the scan's other pages a step
  /// away, until dismissed.
  Future<void> _openFullScreen(BuildContext context) => showScannedPagePreview(
    context: context,
    pages: widget.pages,
    initialIndex: widget.index,
  );
}

/// One page of a scan at full size, pinch-zoomable (issue #627): titled
/// "Page N of M", so the page is known after the pages were reordered,
/// with a Previous and a Next button at its sides when the scan has more
/// than one page.
///
/// The arrow keys step too, the way the pages run (in Hebrew the next
/// page is to the left), and so do Page Up and Page Down; Escape closes
/// it, as it closes any dialog. The title is a live region, so a screen
/// reader hears the new page's number after a step. A PDF page, which
/// this app cannot draw, is shown as its labelled tile.
class _PagePreview extends StatefulWidget {
  const new({required this.pages, required this.initialIndex});

  /// The scan's pages, in order.
  final List<ScannedPage> pages;

  /// The 0-based index of the page shown first.
  final int initialIndex;

  @override
  State<_PagePreview> createState() => _PagePreviewState();
}

class _PagePreviewState extends State<_PagePreview> {
  late int _index = widget.initialIndex;

  /// Shows the page [by] places on, when there is one.
  void _step(int by) {
    final next = _index + by;
    if (next < 0 || next >= widget.pages.length) return;
    setState(() => _index = next);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final total = widget.pages.length;
    final page = widget.pages[_index];
    // The pages run in the reading direction: the next one is to the
    // left in Hebrew.
    final forward = Directionality.of(context) == TextDirection.rtl ? -1 : 1;
    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.arrowRight): () =>
            _step(forward),
        const SingleActivator(LogicalKeyboardKey.arrowLeft): () =>
            _step(-forward),
        const SingleActivator(LogicalKeyboardKey.pageDown): () => _step(1),
        const SingleActivator(LogicalKeyboardKey.pageUp): () => _step(-1),
      },
      child: Focus(
        autofocus: true,
        child: Dialog.fullscreen(
          child: SafeArea(
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsetsDirectional.fromSTEB(20, 8, 8, 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: Semantics(
                          header: true,
                          liveRegion: true,
                          child: Text(
                            l10n.scannedPageHeader(_index + 1, total),
                            style: theme.textTheme.titleMedium,
                          ),
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close),
                        tooltip: l10n.scannedMenuPagesClose,
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: Stack(
                    children: [
                      Positioned.fill(child: _page(context, l10n, page)),
                      if (total > 1) ...[
                        PositionedDirectional(
                          start: 8,
                          top: 0,
                          bottom: 0,
                          child: Center(
                            child: IconButton.filledTonal(
                              icon: const Icon(Icons.chevron_left),
                              tooltip: l10n.scannedMenuPreviousPage,
                              onPressed: _index > 0 ? () => _step(-1) : null,
                            ),
                          ),
                        ),
                        PositionedDirectional(
                          end: 8,
                          top: 0,
                          bottom: 0,
                          child: Center(
                            child: IconButton.filledTonal(
                              icon: const Icon(Icons.chevron_right),
                              tooltip: l10n.scannedMenuNextPage,
                              onPressed: _index < total - 1
                                  ? () => _step(1)
                                  : null,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// The page itself: its image, zoomable, or a PDF's labelled tile.
  Widget _page(BuildContext context, AppLocalizations l10n, ScannedPage page) {
    final label = l10n.scannedMenuPageLabel(_index + 1);
    if (page.isPdf) {
      final theme = Theme.of(context);
      return Semantics(
        label: label,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.picture_as_pdf_outlined,
              size: 48,
              color: theme.colorScheme.onSurfaceVariant,
            ),
            const SizedBox(height: 8),
            Text(l10n.scannedMenuPdfPage, style: theme.textTheme.bodyMedium),
          ],
        ),
      );
    }
    return Semantics(
      label: label,
      image: true,
      child: InteractiveViewer(
        // A new viewer per page, so a zoomed page does not leave the next
        // one zoomed.
        key: ValueKey<int>(_index),
        maxScale: 5,
        child: Center(child: _pageImage(page, fit: BoxFit.contain)),
      ),
    );
  }
}
