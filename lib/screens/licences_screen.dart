import 'dart:async';

import 'package:flutter/foundation.dart';
// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/widgets/app_shell.dart';
import 'package:ketoclub/widgets/content_direction.dart';
import 'package:ketoclub/widgets/content_width.dart';

/// The route path of the open-source licences page (issue #611), opened
/// from Settings → About.
const String licencesRoutePath = '/licences';

/// One package and the licences that name it, as the licences page lists
/// it (issue #611).
typedef PackageLicences = ({String package, List<LicenseEntry> entries});

/// Every package [licences] names, each once with every licence that names
/// it, sorted by name with case ignored.
Future<List<PackageLicences>> collectPackageLicences(
  Stream<LicenseEntry> licences,
) async {
  final byPackage = <String, List<LicenseEntry>>{};
  await for (final entry in licences) {
    for (final package in entry.packages) {
      (byPackage[package] ??= <LicenseEntry>[]).add(entry);
    }
  }
  final packages = byPackage.keys.toList()
    ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
  return <PackageLicences>[
    for (final package in packages)
      (package: package, entries: byPackage[package]!),
  ];
}

/// The licences Flutter collected for this build: every package's, and the
/// fonts' `main.dart` registers.
Stream<LicenseEntry> _registeredLicences() => LicenseRegistry.licenses;

/// The start of a row in the app's [ambient] direction, for a text whose
/// own direction may differ: a package's Latin name reads left to right,
/// but keeps to the start of a Hebrew page.
TextAlign _startOf(TextDirection ambient) =>
    ambient == TextDirection.rtl ? TextAlign.right : TextAlign.left;

/// The open-source licences page (issue #611): every package this build
/// uses, with how many licences each has, in the app's own theme, capped
/// to the content column on a wide window, under the title of the
/// Settings entry that opens it ("Open-source licences"). A package opens
/// its licences on a page of their own.
///
/// It replaced Flutter's stock licence page, which drew a white page in
/// another theme across the whole window, titled "Licenses" against the
/// app's British "licences".
///
/// The licences are read once, after the first frame, so building this
/// page starts no work of its own; until they arrive the list is empty.
class LicencesScreen extends StatefulWidget {
  /// Creates the page over [licences], which defaults to every licence
  /// registered with Flutter's [LicenseRegistry]; a test passes its own.
  const new({this.licences = _registeredLicences, super.key});

  /// Where the licences come from.
  final Stream<LicenseEntry> Function() licences;

  @override
  State<LicencesScreen> createState() => _LicencesScreenState();
}

class _LicencesScreenState extends State<LicencesScreen> {
  /// Every package with its licences; null until they are read.
  List<PackageLicences>? _packages;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(_load());
    });
  }

  Future<void> _load() async {
    final packages = await collectPackageLicences(widget.licences());
    if (!mounted) return;
    setState(() => _packages = packages);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final packages = _packages ?? const <PackageLicences>[];
    final ambient = Directionality.of(context);
    return Scaffold(
      appBar: ContentAppBar(
        appBar: AppBar(title: Text(l10n.settingsAboutLicences)),
      ),
      body: ContentWidth(
        child: ListView.separated(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
          itemCount: packages.length,
          separatorBuilder: (_, _) => const Divider(height: 1),
          itemBuilder: (context, index) {
            final package = packages[index];
            return ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(
                package.package,
                textDirection: contentDirection(package.package, ambient),
                textAlign: _startOf(ambient),
              ),
              subtitle: Text(l10n.licencesPackageCount(package.entries.length)),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => unawaited(_open(context, package)),
            );
          },
        ),
      ),
    );
  }

  /// Opens [package]'s licences on a page of their own, under the same
  /// Settings tab, titled with the package's name.
  Future<void> _open(BuildContext context, PackageLicences package) {
    return Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => AppShell(
          currentIndex: AppShell.settingsIndex,
          pageTitle: package.package,
          child: PackageLicencesScreen(
            package: package.package,
            entries: package.entries,
          ),
        ),
      ),
    );
  }
}

/// One package's licences (issue #611), each paragraph in the direction of
/// its own words, in the app's theme and capped to the content column.
///
/// The paragraphs are parsed after the first frame, one licence at a time
/// as Flutter's own page does, so a long licence never stalls a frame.
class PackageLicencesScreen extends StatefulWidget {
  /// Creates the page for [package]'s [entries].
  const new({required this.package, required this.entries, super.key});

  /// The package's name, the page's title.
  final String package;

  /// The licences that name [package].
  final List<LicenseEntry> entries;

  @override
  State<PackageLicencesScreen> createState() => _PackageLicencesScreenState();
}

class _PackageLicencesScreenState extends State<PackageLicencesScreen> {
  /// Each licence's paragraphs, in order, as far as they are parsed.
  final List<List<LicenseParagraph>> _licences = <List<LicenseParagraph>>[];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(_parse());
    });
  }

  Future<void> _parse() async {
    for (final entry in widget.entries) {
      final paragraphs = await SchedulerBinding.instance
          .scheduleTask<List<LicenseParagraph>>(
            () => entry.paragraphs.toList(growable: false),
            Priority.animation,
            debugLabel: 'Licence',
          );
      if (!mounted) return;
      setState(() => _licences.add(paragraphs));
    }
  }

  @override
  Widget build(BuildContext context) {
    final ambient = Directionality.of(context);
    final theme = Theme.of(context);
    final items = <Widget>[
      for (final (index, paragraphs) in _licences.indexed) ...[
        if (index > 0)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 18),
            child: Divider(),
          ),
        for (final paragraph in paragraphs)
          _paragraph(paragraph, ambient, theme),
      ],
    ];
    return Scaffold(
      appBar: ContentAppBar(
        appBar: AppBar(
          title: Text(
            widget.package,
            textDirection: contentDirection(widget.package, ambient),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ),
      body: ContentWidth(
        child: ListView.builder(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
          itemCount: items.length,
          itemBuilder: (_, index) => items[index],
        ),
      ),
    );
  }

  /// One paragraph: centred and bold where the licence centres it (a
  /// heading), else indented by its level, in its own words' direction.
  Widget _paragraph(
    LicenseParagraph paragraph,
    TextDirection ambient,
    ThemeData theme,
  ) {
    final direction = contentDirection(paragraph.text, ambient);
    final style = theme.textTheme.bodyMedium?.copyWith(height: 1.45);
    if (paragraph.indent == LicenseParagraph.centeredIndent) {
      return Padding(
        padding: const EdgeInsets.only(top: 16),
        child: Text(
          paragraph.text,
          textDirection: direction,
          textAlign: TextAlign.center,
          style: style?.copyWith(fontWeight: FontWeight.w700),
        ),
      );
    }
    return Directionality(
      textDirection: direction,
      child: Padding(
        padding: EdgeInsetsDirectional.only(
          top: 8,
          start: 16.0 * paragraph.indent,
        ),
        child: Text(paragraph.text, style: style),
      ),
    );
  }
}
