import 'dart:async';

// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/models/analysis.dart';
import 'package:ketoclub/screens/diet_preferences_screen.dart';
import 'package:ketoclub/screens/licences_screen.dart';
import 'package:ketoclub/screens/moderation_screen.dart';
import 'package:ketoclub/screens/my_suggestions_screen.dart';
import 'package:ketoclub/screens/support_screen.dart';
import 'package:ketoclub/services/platform/app_info.dart';
import 'package:ketoclub/services/platform/external_link_opener.dart';
import 'package:ketoclub/services/storage/settings_store.dart';
import 'package:ketoclub/state/account_controller.dart';
import 'package:ketoclub/state/diet_preferences_controller.dart';
import 'package:ketoclub/state/history_sync_controller.dart';
import 'package:ketoclub/state/locale_controller.dart';
import 'package:ketoclub/state/premium_controller.dart';
import 'package:ketoclub/state/settings_controller.dart';
import 'package:ketoclub/state/theme_mode_controller.dart';
import 'package:ketoclub/theme/verdict_colors.dart';
import 'package:ketoclub/widgets/account_panel.dart';
import 'package:ketoclub/widgets/app_sheet.dart';
import 'package:ketoclub/widgets/content_width.dart';
import 'package:ketoclub/widgets/diet_preferences_card.dart';
import 'package:ketoclub/widgets/focus_ring.dart';
import 'package:ketoclub/widgets/history_sync_panel.dart';
import 'package:ketoclub/widgets/legal_links.dart';
import 'package:ketoclub/widgets/premium_gate.dart';
import 'package:ketoclub/widgets/premium_prompts.dart';
import 'package:ketoclub/widgets/word_wrap_label.dart';
import 'package:provider/provider.dart';

/// Scopes a test's finder to the language section's segmented control, so
/// a label the language and appearance sections happen to share (both offer
/// a "follow the device" choice) cannot make `find.text(...)` match two
/// widgets. Public so tests can reach it without a brittle text lookup.
/// The name predates the control, which was a radio list until issue #256.
const Key languageRadioGroupKey = Key('settingsLanguageRadioGroup');

/// Scopes a test's finder to the appearance section's segmented control,
/// for the same reason as [languageRadioGroupKey].
const Key appearanceRadioGroupKey = Key('settingsAppearanceRadioGroup');

/// The switch that lets hard-to-read photographs go to a company (D107).
@visibleForTesting
const ValueKey<String> photosSwitchKey = ValueKey<String>('photosMayLeave');

/// The "What leaves this device" disclosure in the AI & privacy section
/// (issue #255), collapsed by default; a test taps it to read the consent
/// body text, which is not built while the disclosure is closed.
const Key consentDisclosureKey = Key('settingsConsentDisclosure');

/// The account group's "My suggestions" row (issue #662).
const Key mySuggestionsRowKey = Key('settingsMySuggestions');

/// The About section's version row (issue #258), showing the version and
/// build number once [AppInfo.load] answers.
const Key aboutVersionKey = Key('settingsAboutVersion');

/// The About section's "Open-source licences" row (issue #258).
const Key aboutLicencesKey = Key('settingsAboutLicences');

/// The About section's "Terms of use" row (issue #604), which opens the
/// terms page at [termsRoutePath].
const Key aboutTermsKey = Key('settingsAboutTerms');

/// The About section's collapsed privacy disclosure (issue #258).
const Key aboutPrivacyKey = Key('settingsAboutPrivacy');

/// The contact form's row in the About section (architecture.md D102).
const Key aboutContactKey = Key('settingsAboutContact');

/// The About section's "Support Komeet" row (issue #676), which opens
/// the Support page at [supportRoutePath].
const Key aboutSupportKey = Key('settingsAboutSupport');

/// The About section's "Report a problem" row (issue #258).
const Key aboutReportKey = Key('settingsAboutReport');

/// The Premium group's row (issue #664), which opens the paywall at
/// [premiumRoutePath]; only in a build that sells Premium.
const Key settingsPremiumKey = Key('settingsPremium');

/// The Premium group's "Manage subscription" row (D53), with Premium on.
const Key settingsManageSubscriptionKey = Key('settingsManageSubscription');

/// The confirm button of the "Clear saved menus?" dialog (issue #596).
const Key clearCacheConfirmKey = Key('settingsClearCacheConfirm');

/// Where "Report a problem" sends the user: the repository's issue tracker.
final Uri reportProblemUri = Uri.parse(
  'https://github.com/NoaMcDa/KetoClub/issues',
);

/// The Settings screen, top to bottom (issue #255): the dietary
/// preferences, in a build that offers them (D64); the UI language, the
/// appearance, the default menu filter, "AI & privacy" (the AI-analysis consent
/// checkbox under its collapsed disclosure), the recent-menus cache and
/// its clearing (architecture.md §6.6, §11, §12, §13), and last an
/// "About" group
/// (issue #258): the app version, the open-source licences, the terms of
/// use (issue #604), the privacy policy, the contact form (D102) and where to
/// report a problem.
///
/// Reads its [SettingsController] from `provider` and calls
/// [SettingsController.load] once, after the first frame, the same way
/// `MenuScreen` calls `open`: a `StatefulWidget` with an `initState` that
/// defers to a post-frame callback, so building this screen never itself
/// starts I/O. A plain `StatelessWidget` cannot do this on its own —
/// `provider`'s `create` runs once per controller, not once per screen
/// mount, and has no hook that fires after the first frame — so this
/// screen is stateful for that one reason alone. This file's tests build
/// an unloaded controller and pump this screen exactly as the app does,
/// then let the load settle with `pumpAndSettle`, rather than pre-loading
/// the controller themselves — so a regression in this wiring fails a
/// test here, not only in a flow test.
class SettingsScreen extends StatefulWidget {
  /// Creates the Settings screen. [appInfo] supplies the About section's
  /// version, read once after the first frame; [externalLinkOpener] opens
  /// its "Report a problem" link outside the app. [backendConfigured] is
  /// true when the build has a Komeet backend, which picks the consent
  /// text: dish text goes to the server, or nothing leaves the device
  /// (issue #330, D32). [showSupport] adds About's "Support Komeet" row,
  /// in a build that takes tips (issue #676, D51). [showMySuggestions]
  /// adds "My suggestions" to the account group once someone is signed in
  /// (issue #662). [showDietPreferences] adds the "My preferences" card
  /// first (D64), which reads the app's [DietPreferencesController].
  const new({
    required this.appInfo,
    required this.externalLinkOpener,
    this.backendConfigured = false,
    this.showSupport = false,
    this.showMySuggestions = false,
    this.showDietPreferences = false,
    this.factsProvider,
    this.photosProvider,
    super.key,
  });

  /// The company the consent text names as the one whose model reads the
  /// dishes for the preferences (D64, issue #812); null names none.
  final String? factsProvider;

  /// The company that may receive hard-to-read photographs of menus (D107),
  /// with the switch that decides it; null shows none.
  final String? photosProvider;

  /// Reads the app's version and build number (issue #258).
  final AppInfo appInfo;

  /// Opens the issue tracker link outside Komeet (issue #258).
  final ExternalLinkOpener externalLinkOpener;

  /// Whether this build has a Komeet backend (issue #330), which picks
  /// the consent text (D32).
  final bool backendConfigured;

  /// Whether About offers "Support Komeet" (issue #676, D51).
  final bool showSupport;

  /// Whether the account group offers "My suggestions" (issue #662).
  final bool showMySuggestions;

  /// Whether the "My preferences" card comes first (D64).
  final bool showDietPreferences;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  /// Whether [SettingsController.clearCache] has completed since this
  /// screen was built, so [AppLocalizations.settingsCacheCleared] can be
  /// shown once. Local UI state, not part of [SettingsController]: the
  /// controller has no notion of "just cleared", only of being busy.
  bool _cacheCleared = false;

  /// The app version, null until [AppInfo.load] answers or when it cannot.
  AppVersion? _version;

  /// Whether the consent disclosure is open, for its header's semantics.
  final ExpansibleController _consentExpansion = ExpansibleController();

  @override
  void initState() {
    super.initState();
    // Deferred to after the first frame, so building this screen never
    // itself starts the load — a widget's build method must stay free of
    // side effects. See the class doc for why this must be a
    // StatefulWidget rather than provider's create.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(context.read<SettingsController>().load());
      unawaited(_loadVersion());
    });
  }

  @override
  void dispose() {
    _consentExpansion.dispose();
    super.dispose();
  }

  /// Reads the version after the first frame (issue #258), never from a
  /// constructor, so building this screen performs no plugin I/O.
  Future<void> _loadVersion() async {
    final version = await widget.appInfo.load();
    if (!mounted) return;
    setState(() => _version = version);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final controller = context.watch<SettingsController>();

    return Scaffold(
      appBar: ContentAppBar(appBar: AppBar(title: Text(l10n.settingsTitle))),
      // A plain Column, not a lazy ListView: this screen is short and
      // every section must exist in the tree up front so a test (or a
      // screen reader) can find a control without first scrolling it
      // into the sliver viewport's cache extent.
      body: ContentWidth(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            // The order of issue #255 (`docs/UX_REVIEW.md` §2.6): the
            // settings most people open this screen for come first, the
            // privacy text — once the first thing on the page — sits in
            // its own "AI & privacy" section further down, collapsed.
            children: [
              if (widget.showDietPreferences) ...[
                DietPreferencesCard(
                  profiles: context.watch<DietPreferencesController>().profiles,
                  onChange: () =>
                      Navigator.pushNamed(context, dietPreferencesRoutePath),
                ),
                const SizedBox(height: 20),
              ],
              _languageSection(context, l10n, controller),
              const SizedBox(height: 20),
              _appearanceSection(context, l10n, controller),
              const SizedBox(height: 20),
              _filterSection(context, l10n, controller),
              const SizedBox(height: 20),
              _consentSection(context, l10n, controller),
              const SizedBox(height: 20),
              _cacheSection(context, l10n, controller),
              // The contributor account (D50): only where the app provides
              // one, which `KetoClubApp` always does; a test that builds
              // this screen alone gets the screen as it was before.
              if (context.watch<AccountController?>() != null) ...[
                const SizedBox(height: 20),
                _accountSection(l10n),
              ],
              // Komeet Premium (issue #664, D53): only in a build that
              // sells it, and in its own group, never beside Support
              // Komeet's tips in About (D51).
              if (context.watch<PremiumController?>() case final premium?
                  when premium.sellsPremium) ...[
                const SizedBox(height: 20),
                _premiumSection(context, l10n, premium),
              ],
              const SizedBox(height: 20),
              _aboutSection(context, l10n, controller),
            ],
          ),
        ),
      ),
    );
  }

  /// The "Account" group (architecture.md D50, issues #658, #663): why an
  /// account exists at all, then [AccountPanel] — sign in, or the
  /// profile, sign out and account deletion.
  Widget _accountSection(AppLocalizations l10n) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _SectionLabel(l10n.accountSectionTitle),
        _SettingsGroup(
          children: [
            _GroupNote(l10n.accountSectionNote),
            const AccountPanel(),
            // Nothing in a build that does not offer it (D104).
            const HistorySyncPanel(),
            if (widget.showMySuggestions &&
                context.watch<AccountController>().isSignedIn)
              ListTile(
                key: mySuggestionsRowKey,
                leading: const Icon(Icons.edit_note),
                title: Text(l10n.mySuggestionsTitle),
                subtitle: Text(l10n.mySuggestionsSettingsHint),
                trailing: const Icon(Icons.chevron_right),
                onTap: () =>
                    Navigator.pushNamed(context, mySuggestionsRoutePath),
              ),
          ],
        ),
      ],
    );
  }

  /// The "Premium" group (issue #664, D53): one row, opening the paywall at
  /// [premiumRoutePath], which says what Premium adds and holds Subscribe
  /// and Restore purchases. With Premium on, the row says when the trial
  /// ends or the subscription renews, and a second row opens the store's
  /// own page to manage or cancel it, as both stores require.
  Widget _premiumSection(
    BuildContext context,
    AppLocalizations l10n,
    PremiumController premium,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _SectionLabel(l10n.premiumSectionTitle),
        _SettingsGroup(
          children: [
            ListTile(
              key: settingsPremiumKey,
              leading: const Icon(Icons.workspace_premium_outlined),
              title: Text(l10n.premiumTitle),
              subtitle: Text(_premiumStatus(l10n, premium)),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.pushNamed(context, premiumRoutePath),
            ),
            if (premium.isPremium)
              ListTile(
                key: settingsManageSubscriptionKey,
                leading: const Icon(Icons.manage_accounts_outlined),
                title: Text(l10n.premiumManageSubscription),
                trailing: const Icon(Icons.open_in_new),
                onTap: () => unawaited(
                  openManageSubscription(context, widget.externalLinkOpener),
                ),
              ),
          ],
        ),
      ],
    );
  }

  /// The Premium row's second line: off, on, or on with the date the
  /// trial ends or the subscription renews.
  String _premiumStatus(AppLocalizations l10n, PremiumController premium) {
    if (!premium.isPremium) return l10n.premiumSettingsHint;
    final subscription = premium.subscription;
    if (subscription == null) return l10n.premiumSettingsActive;
    final date = premiumDate(l10n, subscription.renewsAt);
    return subscription.inTrial
        ? l10n.premiumSettingsTrialEnds(date)
        : l10n.premiumSettingsRenews(date);
  }

  /// The "About" group (issue #258), last on the screen: the version and
  /// build, the open-source licences (Komeet's own themed page, issue
  /// #611, which also lists the font licence `main.dart` registers), the
  /// terms of use (issue #604, D42: what using the app accepts), the privacy
  /// policy and the contact form (D102), and a link to the issue tracker.
  Widget _aboutSection(
    BuildContext context,
    AppLocalizations l10n,
    SettingsController controller,
  ) {
    final version = _version;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _SectionLabel(l10n.settingsAboutSection),
        _SettingsGroup(
          children: [
            // First in About (issue #676, D51): the owner's story and the
            // tip jar, never pushed, so the row is the way there.
            if (widget.showSupport)
              ListTile(
                key: aboutSupportKey,
                leading: const Icon(Icons.local_cafe_outlined),
                title: Text(l10n.supportTitle),
                subtitle: Text(l10n.supportSettingsHint),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.pushNamed(context, supportRoutePath),
              ),
            ListTile(
              key: aboutVersionKey,
              leading: const Icon(Icons.info_outline),
              title: Text(l10n.settingsAboutVersion),
              // The owner's way into the review queue on a phone, where no
              // address can be typed (issue #660). Nothing on screen points
              // at it, and the queue asks for its token first.
              onLongPress: widget.backendConfigured
                  ? () => Navigator.pushNamed(context, moderationRoutePath)
                  : null,
              subtitle: version == null
                  ? null
                  : Text(
                      l10n.settingsAboutVersionValue(
                        version.version,
                        version.buildNumber,
                      ),
                    ),
            ),
            ListTile(
              key: aboutLicencesKey,
              leading: const Icon(Icons.description_outlined),
              title: Text(l10n.settingsAboutLicences),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.pushNamed(context, licencesRoutePath),
            ),
            ListTile(
              key: aboutTermsKey,
              leading: const Icon(Icons.gavel_outlined),
              title: Text(l10n.termsTitle),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.pushNamed(context, termsRoutePath),
            ),
            ListTile(
              key: aboutPrivacyKey,
              leading: const Icon(Icons.privacy_tip_outlined),
              title: Text(l10n.privacyTitle),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.pushNamed(context, privacyRoutePath),
            ),
            ListTile(
              key: aboutContactKey,
              leading: const Icon(Icons.mail_outline),
              title: Text(l10n.contactTitle),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.pushNamed(context, contactRoutePath),
            ),
            ListTile(
              key: aboutReportKey,
              leading: const Icon(Icons.bug_report_outlined),
              title: Text(l10n.settingsAboutReport),
              subtitle: Text(l10n.settingsAboutReportHint),
              trailing: const Icon(Icons.open_in_new),
              onTap: () => unawaited(_openReport(context, l10n)),
            ),
          ],
        ),
      ],
    );
  }

  /// The consent text for this build: dish text goes to Komeet's server,
  /// which analyses it itself, when the build has one; otherwise nothing
  /// leaves the device and the rules run on it (issue #330, D32).
  String _consentBody(AppLocalizations l10n) => widget.backendConfigured
      ? l10n.settingsConsentBody
      : l10n.settingsConsentBodyOnDevice;

  /// Records the consent [given] through [controller] and, when it was
  /// turned off, says what that did (issue #604): the confirmation the
  /// first-launch banner's "Turn off" gave (#592), now that the switch is
  /// the only way to turn analysis off.
  Future<void> _setConsent(
    BuildContext context,
    SettingsController controller, {
    required bool given,
  }) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    final l10n = AppLocalizations.of(context)!;
    await controller.setConsent(given: given);
    if (given || !mounted) return;
    messenger?.showSnackBar(
      SnackBar(
        content: Text(
          widget.backendConfigured
              ? l10n.consentTurnedOff
              : l10n.consentTurnedOffOnDevice,
        ),
      ),
    );
  }

  /// Opens [reportProblemUri] outside the app; says so when the platform
  /// had no handler for it.
  Future<void> _openReport(BuildContext context, AppLocalizations l10n) async {
    final messenger = ScaffoldMessenger.of(context);
    final opened = await widget.externalLinkOpener.open(reportProblemUri);
    if (opened || !mounted) return;
    messenger.showSnackBar(
      SnackBar(content: Text(l10n.settingsAboutLinkFailed)),
    );
  }

  /// The "Analysis & privacy" section's consent group (architecture.md
  /// §11, D16, D42, issue #255): a "What leaves this device" disclosure,
  /// collapsed by default; and below it the "Allow analysis" checkbox,
  /// which is always visible — collapsing the explanation never hides the
  /// choice. The checkbox starts ticked on a fresh install: using the app
  /// accepts the terms of use (D42, issue #604), and nothing asks first.
  /// Unticking it here sets consent to false, stops any dish text from
  /// leaving the device, and says so in a snack bar. The disclosure
  /// follows whether the build has a Komeet backend (D32): see
  /// [_consentBody]. Where a position goes is in the privacy
  /// policy only (issue #604).
  Widget _consentSection(
    BuildContext context,
    AppLocalizations l10n,
    SettingsController controller,
  ) {
    final busy = controller.isBusy;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _SectionLabel(l10n.settingsAiPrivacy),
        _SettingsGroup(
          children: [
            // Inside a grouped card the expansion tile's default top and
            // bottom divider lines would double the card's own edge.
            // The header is a node of its own, a button that says whether it
            // is open (issue #802): left to merge upwards it became the
            // whole card, the checkbox included, announced as a group.
            Semantics(
              container: true,
              explicitChildNodes: true,
              child: ExpansionTile(
                key: consentDisclosureKey,
                controller: _consentExpansion,
                expandedCrossAxisAlignment: CrossAxisAlignment.start,
                expandedAlignment: AlignmentDirectional.centerStart,
                shape: const Border(),
                collapsedShape: const Border(),
                title: ListenableBuilder(
                  listenable: _consentExpansion,
                  builder: (context, title) => Semantics(
                    button: true,
                    expanded: _consentExpansion.isExpanded,
                    child: title,
                  ),
                  child: Text(
                    l10n.settingsConsentTitle,
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                ),
                children: [
                  _GroupNote(_consentBody(l10n)),
                  if (widget.factsProvider case final provider?)
                    _GroupNote(l10n.factsProviderNote(provider)),
                ],
              ),
            ),
            CheckboxListTile(
              controlAffinity: ListTileControlAffinity.leading,
              value: controller.consentGiven,
              onChanged: busy
                  ? null
                  : (given) => unawaited(
                      _setConsent(context, controller, given: given ?? false),
                    ),
              title: Text(l10n.settingsConsentAccept),
            ),
            // The answer the Scan tab asks for once (D107).
            if (widget.photosProvider case final provider?)
              SwitchListTile(
                key: photosSwitchKey,
                value:
                    controller.consentGiven &&
                    controller.photosMayGoTo(provider),
                onChanged: busy || !controller.consentGiven
                    ? null
                    : (allowed) => unawaited(
                        controller.setPhotosMayGoTo(provider, allowed: allowed),
                      ),
                title: Text(l10n.settingsPhotosMayLeave(provider)),
                subtitle: Text(l10n.settingsPhotosNote(provider)),
              ),
          ],
        ),
      ],
    );
  }

  /// The three-way UI language choice: system, English, or Hebrew
  /// (architecture.md §12). "Match my device" is `null` in
  /// [SettingsController.setLanguage], never a sentinel tag.
  ///
  /// [SettingsController] stays the only writer of the persisted tag; once
  /// its write lands, [LocaleController.applyTag] is told directly, so
  /// `MaterialApp.locale` (owned by the app-level [LocaleController], not by
  /// this screen's own controller) updates without a second write path —
  /// see the class doc on `LocaleController`.
  Widget _languageSection(
    BuildContext context,
    AppLocalizations l10n,
    SettingsController controller,
  ) {
    final busy = controller.isBusy;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _SectionLabel(l10n.settingsLanguage),
        _ThreeWayControl<String?>(
          key: languageRadioGroupKey,
          selected: controller.languageTag,
          enabled: !busy,
          onChanged: (tag) => unawaited(_setLanguage(context, controller, tag)),
          options: [
            (value: null, label: l10n.settingsLanguageSystem),
            (value: 'en', label: l10n.settingsLanguageEnglish),
            (value: 'he', label: l10n.settingsLanguageHebrew),
          ],
        ),
      ],
    );
  }

  /// Persists [tag] through [controller] — the sole writer of the stored
  /// language tag — then applies it to the app-level [LocaleController], so
  /// `MaterialApp.locale` picks it up. Never the other way around: this
  /// screen never writes a locale directly, only relays a write that has
  /// already completed.
  Future<void> _setLanguage(
    BuildContext context,
    SettingsController controller,
    String? tag,
  ) async {
    await controller.setLanguage(tag);
    if (!context.mounted) return;
    context.read<LocaleController>().applyTag(tag);
  }

  /// The three-way appearance choice: system, light, or dark
  /// (issue #58). Copies [_languageSection]'s shape exactly, down to the
  /// same "persist through the screen's own controller, then relay to the
  /// app-level controller" pattern — see [_setThemeMode] and
  /// [_setLanguage].
  Widget _appearanceSection(
    BuildContext context,
    AppLocalizations l10n,
    SettingsController controller,
  ) {
    final busy = controller.isBusy;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _SectionLabel(l10n.settingsAppearance),
        _ThreeWayControl<AppThemeMode>(
          key: appearanceRadioGroupKey,
          selected: controller.themeMode,
          enabled: !busy,
          onChanged: (mode) =>
              unawaited(_setThemeMode(context, controller, mode)),
          options: [
            (value: AppThemeMode.system, label: l10n.settingsAppearanceSystem),
            (value: AppThemeMode.light, label: l10n.settingsAppearanceLight),
            (value: AppThemeMode.dark, label: l10n.settingsAppearanceDark),
          ],
        ),
      ],
    );
  }

  /// Persists [mode] through [controller] — the sole writer of the stored
  /// appearance mode — then applies it to the app-level
  /// [ThemeModeController], so `MaterialApp.themeMode` picks it up. Never
  /// the other way around, for the same reason [_setLanguage] documents.
  Future<void> _setThemeMode(
    BuildContext context,
    SettingsController controller,
    AppThemeMode? mode,
  ) async {
    if (mode == null) return;
    await controller.setThemeMode(mode);
    if (!context.mounted) return;
    context.read<ThemeModeController>().applyMode(mode);
  }

  /// The [MenuFilter] default, offering exactly the four values the menu
  /// screen's own verdict counter tiles can produce
  /// ([MenuFilter.greenOnly], [MenuFilter.yellowOnly], [MenuFilter.redOnly]
  /// and [MenuFilter.all]) — issue #35 dropped [MenuFilter.greenAndYellow]
  /// from this control since no tile can reproduce it either, and reused
  /// the tiles' own labels so the two controls read as the same vocabulary
  /// (architecture.md §6.6). [MenuFilter.greenAndYellow] itself is
  /// untouched: still a real, correctly-decoding value for a filter
  /// persisted by an install that predates issue #35, just not one this
  /// control (or any tile) offers any more.
  Widget _filterSection(
    BuildContext context,
    AppLocalizations l10n,
    SettingsController controller,
  ) {
    final busy = controller.isBusy;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _SectionLabel(l10n.settingsFilter),
        // At phone width the four segments share the row in equal quarters.
        // There is no sideways scroll behind it (it hid the last segment,
        // #482), and a label too long for its quarter wraps onto a second
        // line rather than shrinking (#583): every segment grows to the
        // tallest one's height.
        SizedBox(
          width: double.infinity,
          child: SegmentedButton<MenuFilter>(
            showSelectedIcon: false,
            style: _segmentStyle(context),
            segments: [
              ButtonSegment(
                value: MenuFilter.greenOnly,
                label: _segmentLabel(l10n.tileGreenLabel),
              ),
              ButtonSegment(
                value: MenuFilter.yellowOnly,
                label: _segmentLabel(l10n.tileYellowLabel),
              ),
              ButtonSegment(
                value: MenuFilter.redOnly,
                label: _segmentLabel(l10n.tileRedLabel),
              ),
              ButtonSegment(
                value: MenuFilter.all,
                label: _segmentLabel(l10n.filterAll),
              ),
            ],
            selected: <MenuFilter>{controller.filter},
            onSelectionChanged: busy
                ? null
                : (selection) =>
                      unawaited(controller.setFilter(selection.first)),
          ),
        ),
      ],
    );
  }

  /// The cached-menu count and its "works offline" note (issue #61), the
  /// Clear action gated by a confirmation dialog, and the one-shot
  /// confirmation line shown once clearing has actually happened.
  ///
  /// The count comes from [SettingsController.recentMenuCount], read on
  /// [SettingsController.load] and refreshed by
  /// [SettingsController.clearCache] itself, so this widget renders
  /// whatever the controller already holds and never counts anything on
  /// its own.
  Widget _cacheSection(
    BuildContext context,
    AppLocalizations l10n,
    SettingsController controller,
  ) {
    final busy = controller.isBusy;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Named after the tab it manages ("Recent", issue #251), so the
        // cache group is no longer the one group without a label (#255).
        _SectionLabel(l10n.settingsCacheSection),
        _SettingsGroup(
          children: [
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(15, 8, 6, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          l10n.settingsCacheSummary(controller.recentMenuCount),
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                        // What My places keeps is cleared too (#655).
                        if (controller.myPlacesCount > 0)
                          Text(
                            l10n.myPlacesSettingsSummary(
                              controller.myPlacesCount,
                            ),
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                      ],
                    ),
                  ),
                  // The artboard's "Clear" is a quiet `--red-ink` text
                  // action at the row's end, not a filled button: it is
                  // destructive, and the dialog behind it asks first. It
                  // has half the row to fit a long label in, and sits at
                  // the end of that half (issue #628): on a wide card it
                  // was left at the half's start, mid-card.
                  Flexible(
                    child: Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: TextButton(
                        style: TextButton.styleFrom(
                          foregroundColor: VerdictColors.of(context).red.ink,
                        ),
                        // Nothing to clear with an empty Recent list (#596).
                        // Or with nothing in My places either (#655).
                        onPressed: busy || !controller.hasHistory
                            ? null
                            : () => unawaited(
                                _confirmAndClearCache(context, controller),
                              ),
                        child: Text(l10n.settingsClearCache),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        if (_cacheCleared) ...[
          const SizedBox(height: 8),
          Text(l10n.settingsCacheCleared),
        ],
      ],
    );
  }

  /// Asks for confirmation before clearing every saved menu — an
  /// irreversible action, since a cached menu is what makes the Saved tab
  /// (issue #48) work offline in the first place. Clears through
  /// [_clearCache] only when the dialog's own confirm action is chosen;
  /// dismissing the dialog any other way (its cancel action, the barrier,
  /// or the back gesture) clears nothing.
  Future<void> _confirmAndClearCache(
    BuildContext context,
    SettingsController controller,
  ) async {
    final l10n = AppLocalizations.of(context)!;
    final synced = context.read<HistorySyncController?>()?.isOn ?? false;
    final confirmed = await showDialog<bool>(
      context: context,
      traversalEdgeBehavior: kModalTraversalEdgeBehavior,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.settingsClearCacheConfirmTitle),
        content: Text(
          synced
              ? '${l10n.settingsClearCacheConfirmBody}\n\n'
                    '${l10n.historySyncClearNote}'
              : l10n.settingsClearCacheConfirmBody,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(l10n.actionCancel),
          ),
          // Destructive, so drawn in the error colour like the red "Clear"
          // that opened this dialog, never the primary green (issue #596).
          FilledButton(
            key: clearCacheConfirmKey,
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(dialogContext).colorScheme.error,
              foregroundColor: Theme.of(dialogContext).colorScheme.onError,
            ),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(l10n.settingsClearCacheConfirmAction),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    if (!mounted) return;
    await _clearCache(controller);
  }

  /// Clears the cache through [controller], then shows the confirmation
  /// line for the rest of this screen's lifetime. The history sync goes off
  /// first (D104), or the account's copy would come straight back.
  Future<void> _clearCache(SettingsController controller) async {
    final sync = context.read<HistorySyncController?>();
    if (sync?.isOn ?? false) await sync!.turnOff();
    await controller.clearCache();
    if (!mounted) return;
    setState(() => _cacheCleared = true);
  }
}

/// One option of a [_ThreeWayControl]: the value it stands for and its label.
typedef _ThreeWayOption<T> = ({T value, String label});

/// A single-row segmented control for a short, mutually exclusive choice
/// (issue #256, audit S6): the language and appearance sections, which were
/// three-row radio lists. Styled like the Default filter's control
/// ([_segmentStyle]) so the two read as one family; a label too long for
/// its third of the row wraps onto a second line (issue #583).
///
/// [enabled] false (the screen is busy) removes [onChanged], which is how
/// [SegmentedButton] disables itself. A `null` option value is a legitimate
/// selection ("match my device"), so [selected] is passed through as is.
class _ThreeWayControl<T> extends StatelessWidget {
  const new({
    required this.selected,
    required this.options,
    required this.enabled,
    required this.onChanged,
    super.key,
  });

  /// The currently chosen option's value.
  final T selected;

  /// The options, in display order.
  final List<_ThreeWayOption<T>> options;

  /// Whether a tap may change the choice.
  final bool enabled;

  /// Called with the newly chosen value.
  final void Function(T value) onChanged;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      child: SegmentedButton<T>(
        showSelectedIcon: false,
        style: _segmentStyle(context),
        segments: [
          for (final option in options)
            ButtonSegment<T>(
              value: option.value,
              label: _segmentLabel(option.label),
            ),
        ],
        selected: <T>{selected},
        onSelectionChanged: enabled
            ? (selection) => onChanged(selection.first)
            : null,
      ),
    );
  }
}

/// The smallest text a segment label is drawn at (issue #583): the size of
/// the rows beside it, never scaled below.
const double segmentLabelFontSize = 13;

/// The one style of every segmented control on this screen:
/// [segmentLabelFontSize] labels and padding tight enough that a two-word
/// label wraps at a space, not mid-word, in a quarter of a 360px row.
///
/// The label style starts from the theme's `labelLarge`, so it keeps the
/// app's face and its Hebrew fallback: a bare [TextStyle] here replaces the
/// button's whole text style and drew the labels in the platform default.
ButtonStyle _segmentStyle(BuildContext context) => SegmentedButton.styleFrom(
  // No tap padding outside the outline: the framework sizes it for one
  // line, so it was taken out of a two-line segment's own height, whose
  // letters then touched the outline (#794). The outline is 40px high, as
  // the padded control was.
  visualDensity: VisualDensity.standard,
  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
  textStyle: Theme.of(context).textTheme.labelLarge?.copyWith(
    fontSize: segmentLabelFontSize,
    fontWeight: FontWeight.w600,
    height: 1.2,
  ),
);

/// A segment's label: centred, and wrapping onto a second line when it is
/// too long for its segment. It used to scale down to fit one line (#482),
/// which drew long Hebrew labels at about 8px (#583). It wraps only
/// between words (R5 T16): at a large text size a word wider than its
/// segment broke in the middle ("להזמי / ן"), and now the label is drawn
/// just small enough for that word instead.
Widget _segmentLabel(String text) => FocusedSegmentLabel(
  child: WordWrapLabel(text, textAlign: TextAlign.center),
);

/// A section heading in the artboard's style (`.design/Settings.dc.html`):
/// small, extra-bold, letter-spaced and muted, sitting just above its
/// group rather than a full-size title. The artboard also upper-cases it;
/// Flutter has no text-transform, and the string must stay findable
/// verbatim, so it keeps its own case. A heading one level under the
/// screen's title (issue #619), so a screen reader can jump by section.
class _SectionLabel extends StatelessWidget {
  const new(this.text);

  /// The section's title.
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsetsDirectional.only(start: 2, bottom: 8),
      child: Semantics(
        header: true,
        headingLevel: 3,
        container: true,
        child: Text(
          text,
          style: Theme.of(context).textTheme.labelSmall
              ?.copyWith(fontSize: 12, letterSpacing: 0.6),
        ),
      ),
    );
  }
}

/// One of the artboard's grouped cards: `--surface`, a `--line` edge and
/// a 15px radius, holding a section's controls. A themed [Card] (a
/// [Material]), so the list tiles inside it keep their ink splashes.
class _SettingsGroup extends StatelessWidget {
  const new({required this.children});

  /// The section's controls, top to bottom.
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: children,
        ),
      ),
    );
  }
}

/// A section's explanatory line inside its group, in the artboard's
/// muted hint style (13px `--ink2`).
class _GroupNote extends StatelessWidget {
  const new(this.text);

  /// The explanation.
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(16, 10, 16, 4),
      child: Text(
        text,
        style: Theme.of(context).textTheme.bodySmall
            ?.copyWith(fontSize: 13, height: 1.45),
      ),
    );
  }
}
