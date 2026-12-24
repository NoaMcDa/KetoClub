// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/widgets/content_width.dart';

/// The route path of the Terms of use page (architecture.md D42, issue
/// #604), opened from Settings → About.
const String termsRoutePath = '/terms';

/// The Terms of use page (architecture.md D42, issue #604): what happens to
/// the menus the user opens, pastes or scans, and where their position
/// goes. Using the app accepts these terms, so analysis by Komeet's
/// server is on from the start with no first-run prompt; the Settings
/// switch still turns it off.
///
/// It replaced the first-launch consent banner on Explore (D16) and the
/// location sentences that sat under Settings' consent text (#592). Every
/// paragraph is true of the build that shows it: [backendConfigured] picks
/// the menus section ([termsMenuParagraphs]) and the street search's line
/// in the position section ([termsLocationParagraphs]), which is the same
/// on a phone and in a browser since D61.
///
/// A plain scrolling [Column]: the page is short, and a screen reader
/// reaches every paragraph without the list building it first.
class TermsScreen extends StatelessWidget {
  /// Creates the page for a build with or without a Komeet backend
  /// ([backendConfigured]), naming the [factsProvider] when it has one, and
  /// the history sync where it is offered ([syncOffered]).
  const new({
    this.backendConfigured = false,
    this.factsProvider,
    this.syncOffered = false,
    super.key,
  });

  /// Whether this build has a Komeet backend (issue #330, D32): menus go
  /// to its server to be analysed, or every menu stays on the device.
  final bool backendConfigured;

  /// The company whose model reads the dishes for the preferences (D64,
  /// issue #812); null when no dish is sent to one.
  final String? factsProvider;

  /// Whether this build offers the history sync (D104).
  final bool syncOffered;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Scaffold(
      appBar: ContentAppBar(appBar: AppBar(title: Text(l10n.termsTitle))),
      body: ContentWidth(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _Paragraph(l10n.termsIntro),
              _Heading(l10n.termsMenusHeading),
              for (final paragraph in termsMenuParagraphs(
                l10n,
                backendConfigured: backendConfigured,
                factsProvider: factsProvider,
                syncOffered: syncOffered,
              ))
                _Paragraph(paragraph),
              _Heading(l10n.termsLocationHeading),
              for (final paragraph in termsLocationParagraphs(
                l10n,
                backendConfigured: backendConfigured,
              ))
                _Paragraph(paragraph),
            ],
          ),
        ),
      ),
    );
  }
}

/// The menus section's paragraphs for a build (D42). With a backend: what
/// is sent to Komeet's server to be analysed (D25, D32), what it keeps
/// (D24, D31, D39), the install id (D12, D24) and what turning analysis off
/// in Settings does, and, in a build that names a [factsProvider], who
/// reads the dishes for the preferences (issue #812), and, with
/// [syncOffered], what the history sync keeps (D104). Without one: every
/// menu stays on the device.
List<String> termsMenuParagraphs(
  AppLocalizations l10n, {
  required bool backendConfigured,
  String? factsProvider,
  bool syncOffered = false,
}) => backendConfigured
    ? [
        l10n.termsMenusServer,
        if (factsProvider != null) l10n.factsProviderNote(factsProvider),
        l10n.termsMenusKept,
        if (syncOffered) l10n.historySyncTerms,
        l10n.termsMenusInstallId,
        l10n.termsMenusTurnOff(l10n.settingsAiPrivacy),
      ]
    : [l10n.termsMenusOnDevice];

/// The position section's paragraphs for a build (D42), the same on a
/// phone and in a browser (D61): the position is read only for the map's
/// "centre on me" and stays on the device, and a street search goes to
/// Komeet's server and Photon, or Photon alone (D28). Until D61 a phone's
/// nearby search sent the position to Wolt (D17, D39).
List<String> termsLocationParagraphs(
  AppLocalizations l10n, {
  required bool backendConfigured,
}) => [
  l10n.termsLocationMap,
  if (backendConfigured)
    l10n.termsStreetSearchServer
  else
    l10n.termsStreetSearchDirect,
];

/// A section heading, marked as one for a screen reader.
class _Heading extends StatelessWidget {
  const new(this.text);

  /// The heading's text.
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsetsDirectional.only(top: 20, bottom: 4),
      child: Semantics(
        header: true,
        child: Text(text, style: Theme.of(context).textTheme.titleMedium),
      ),
    );
  }
}

/// One paragraph of the terms.
class _Paragraph extends StatelessWidget {
  const new(this.text);

  /// The paragraph's text.
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsetsDirectional.only(top: 8),
      child: Text(
        text,
        style: Theme.of(context).textTheme.bodyMedium?.copyWith(height: 1.45),
      ),
    );
  }
}
