import 'dart:async';

import 'package:flutter/gestures.dart';
// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/utils/legal_text.dart';
import 'package:ketoclub/widgets/app_notice.dart';
import 'package:ketoclub/widgets/content_width.dart';
import 'package:ketoclub/widgets/legal_links.dart';

/// One of the two legal texts (architecture.md D102).
enum LegalPage {
  /// The privacy policy, at [privacyRoutePath].
  privacy(privacyRoutePath),

  /// The terms of use, at [termsRoutePath].
  terms(termsRoutePath);

  new(this.path);

  /// The page's address.
  final String path;

  /// The page's name in [l10n]'s language.
  String title(AppLocalizations l10n) => switch (this) {
    LegalPage.privacy => l10n.privacyTitle,
    LegalPage.terms => l10n.termsTitle,
  };

  /// The file that holds the text in [languageCode]: Hebrew, or English for
  /// any other language.
  String asset(String languageCode) =>
      'assets/legal/${name}_${languageCode == 'he' ? 'he' : 'en'}.md';
}

/// The privacy policy or the terms of use, open to anyone without signing in
/// (architecture.md D102). The words are the owner's, word for word, from a
/// file shipped with the app, so the page needs no server.
///
/// [operatorName] is the full name of the person who runs Komeet. It comes
/// from the build, because the repository is public. A build without it shows
/// a marker in its place, and the web build that is published refuses to be
/// made without it (`deploy/firebase-hosting/build.sh`).
///
/// A plain scrolling [Column], so that a screen reader reaches every
/// paragraph without the list building it first.
class LegalScreen extends StatefulWidget {
  /// The page of [page]'s text.
  const new({required this.page, this.operatorName = '', super.key});

  /// Which text.
  final LegalPage page;

  /// Who runs Komeet; empty when the build does not say.
  final String operatorName;

  @override
  State<LegalScreen> createState() => _LegalScreenState();
}

class _LegalScreenState extends State<LegalScreen> {
  String? _asset;
  List<LegalBlock>? _blocks;
  bool _failed = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final asset = widget.page.asset(
      Localizations.localeOf(context).languageCode,
    );
    if (asset == _asset) return;
    _asset = asset;
    unawaited(_load(asset));
  }

  Future<void> _load(String asset) async {
    if (_failed) setState(() => _failed = false);
    List<LegalBlock>? blocks;
    try {
      blocks = parseLegalText(
        await DefaultAssetBundle.of(context).loadString(asset),
      );
    } on Object {
      // The file did not arrive: on the web it is fetched when first read,
      // and the bundle throws an Error, not an Exception.
      blocks = null;
    }
    if (!mounted || asset != _asset) return;
    setState(() {
      _blocks = blocks;
      _failed = blocks == null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Scaffold(
      appBar: ContentAppBar(
        appBar: AppBar(title: Text(widget.page.title(l10n))),
      ),
      body: ContentWidth(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_failed)
                AppNotice.info(
                  icon: Icons.error_outline,
                  message: l10n.legalLoadFailed,
                  actions: [
                    AppNoticeAction(
                      label: l10n.actionRetry,
                      onPressed: () => unawaited(_load(_asset!)),
                    ),
                  ],
                ),
              for (final block in _blocks ?? const <LegalBlock>[])
                switch (block) {
                  LegalHeading() => _Heading(block),
                  LegalParagraph() => _Paragraph(
                    block,
                    operatorName: widget.operatorName,
                  ),
                  LegalTable() => _Table(block),
                },
              const SizedBox(height: 24),
              LegalLinks(except: widget.page.path),
            ],
          ),
        ),
      ),
    );
  }
}

/// A heading, marked as one for a screen reader.
class _Heading extends StatelessWidget {
  const new(this.heading);

  final LegalHeading heading;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    return Padding(
      padding: EdgeInsetsDirectional.only(
        top: heading.level == 1 ? 8 : 20,
        bottom: 4,
      ),
      child: Semantics(
        header: true,
        child: Text(
          heading.text,
          style: switch (heading.level) {
            1 => theme.headlineSmall,
            2 => theme.titleLarge,
            _ => theme.titleMedium,
          },
        ),
      ),
    );
  }
}

/// A paragraph or a bullet, its tokens filled in. A link in the middle of a
/// sentence is for a finger, a mouse and a screen reader; [LegalLinks] at the
/// foot of the page is for the keyboard.
class _Paragraph extends StatefulWidget {
  const new(this.paragraph, {required this.operatorName});

  final LegalParagraph paragraph;
  final String operatorName;

  @override
  State<_Paragraph> createState() => _ParagraphState();
}

class _ParagraphState extends State<_Paragraph> {
  late final TapGestureRecognizer _contact = TapGestureRecognizer()
    ..onTap = () => _open(contactRoutePath);
  late final TapGestureRecognizer _privacy = TapGestureRecognizer()
    ..onTap = () => _open(privacyRoutePath);

  void _open(String path) => Navigator.of(context).pushNamed(path);

  @override
  void dispose() {
    _contact.dispose();
    _privacy.dispose();
    super.dispose();
  }

  TextSpan _span(LegalSpan span, AppLocalizations l10n, ThemeData theme) {
    final weight = span.bold ? FontWeight.w700 : null;
    final link = TextStyle(
      color: theme.colorScheme.primary,
      decoration: TextDecoration.underline,
      fontWeight: weight,
    );
    return switch (span.token) {
      null => TextSpan(
        text: span.text,
        style: TextStyle(fontWeight: weight),
      ),
      LegalToken.operator => TextSpan(
        text: widget.operatorName.isEmpty
            ? l10n.legalOperatorMissing
            : widget.operatorName,
        style: TextStyle(fontWeight: weight),
      ),
      LegalToken.contact => TextSpan(
        text: l10n.legalContactLink,
        style: link,
        recognizer: _contact,
      ),
      LegalToken.privacy => TextSpan(
        text: l10n.legalPrivacyLink,
        style: link,
        recognizer: _privacy,
      ),
    };
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final text = Text.rich(
      TextSpan(
        children: [
          for (final span in widget.paragraph.spans) _span(span, l10n, theme),
        ],
      ),
      style: theme.textTheme.bodyMedium?.copyWith(height: 1.45),
    );
    return Padding(
      padding: const EdgeInsetsDirectional.only(top: 8),
      child: widget.paragraph.bullet
          ? Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsetsDirectional.only(
                    start: 4,
                    end: 10,
                    top: 7,
                  ),
                  child: Icon(
                    Icons.circle,
                    size: 6,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                Expanded(child: text),
              ],
            )
          : text,
    );
  }
}

/// A table as a card per row, which fits a phone at any text size: the first
/// cell as the card's name, and each other cell under its column's.
class _Table extends StatelessWidget {
  const new(this.table);

  final LegalTable table;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final small = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final row in table.rows)
          Card(
            margin: const EdgeInsets.only(top: 8),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: MergeSemantics(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(row.first, style: theme.textTheme.titleSmall),
                    for (var i = 1; i < row.length; i++) ...[
                      const SizedBox(height: 4),
                      Text(table.header[i], style: small),
                      Text(row[i], style: theme.textTheme.bodyMedium),
                    ],
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}
