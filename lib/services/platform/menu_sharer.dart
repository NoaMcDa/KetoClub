/// Shares the classified menu's plain-text summary through the platform's
/// own share sheet (issue #54).
library;

import 'package:share_plus/share_plus.dart';

/// What became of a share (issue #586).
enum ShareOutcome {
  /// The share sheet opened and the user picked a target, or the platform
  /// cannot say what the user picked (a browser's Web Share, some Android
  /// versions): either way, there is nothing more to do.
  shared,

  /// The user closed the share sheet without sharing.
  dismissed,

  /// No share sheet could be shown: a browser with no Web Share, a share
  /// the platform refused, or a broken plugin. The caller offers another
  /// way, such as copying the text.
  unavailable,
}

/// Shares text through whatever the platform hands the user — the OS share
/// sheet on mobile and desktop, the Web Share API on web.
///
/// A hint the UI acts on, never a guarantee: the user may dismiss the
/// share sheet, or the platform may have no handler at all. [shareText]
/// never throws — a failed share reports [ShareOutcome.unavailable] rather
/// than breaking whatever screen asked for it, the same never-throw
/// contract `ExternalLinkOpener`, `Connectivity` and `ScreenBrightness`
/// keep (`external_link_opener.dart`, `connectivity.dart`,
/// `screen_brightness.dart`).
abstract interface class MenuSharer {
  /// Shares [text] through the platform's share sheet, with [subject] as
  /// the share's subject line where the platform supports one (e.g. an
  /// email's subject line), and says what became of it.
  ///
  /// Never throws.
  Future<ShareOutcome> shareText(String text, {String? subject});
}

/// A [MenuSharer] backed by the `share_plus` plugin.
final class SharePlusMenuSharer implements MenuSharer {
  /// Creates a sharer. Touches no platform channel until [shareText] is
  /// called — `SharePlus.instance` only assembles a singleton wrapper
  /// around the plugin, not yet a platform channel, so `di.dart` may build
  /// this directly while assembling the dependency graph (`di.dart`'s own
  /// doc comment, "no constructor called here may perform plugin I/O"), the
  /// same reasoning `UrlLauncherLinkOpener` and `DeviceConnectivity` rely
  /// on for their own plugin handles.
  const new();

  @override
  Future<ShareOutcome> shareText(String text, {String? subject}) async {
    try {
      final result = await SharePlus.instance.share(
        // No `mailto:` fallback (issue #586): where a browser has no Web
        // Share, the plugin would open a mail link that, with no mail
        // client, does nothing visible. It throws instead, and the screen
        // copies the text.
        ShareParams(text: text, subject: subject, mailToFallbackEnabled: false),
      );
      return outcomeOf(result.status);
      // A missing share surface or a broken plugin must not break the
      // screen that asked for it (this interface's own doc comment).
    } on Exception {
      return ShareOutcome.unavailable;
    }
  }

  /// The [ShareOutcome] of a share the plugin answered with [status].
  ///
  /// The plugin's `unavailable` status is not a failure: it is what a
  /// completed Web Share answers (the API does not say which target was
  /// picked) and what some Android versions answer once the sheet closes.
  /// A share that could not happen throws instead.
  static ShareOutcome outcomeOf(ShareResultStatus status) => switch (status) {
    ShareResultStatus.success => ShareOutcome.shared,
    ShareResultStatus.unavailable => ShareOutcome.shared,
    ShareResultStatus.dismissed => ShareOutcome.dismissed,
  };
}
