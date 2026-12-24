// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';

/// The Terms of use page's route path (issue #604, architecture.md D42).
const String termsRoutePath = '/terms';

/// The privacy policy page's route path (architecture.md D102).
const String privacyRoutePath = '/privacy';

/// The contact form's route path (architecture.md D102).
const String contactRoutePath = '/contact';

/// The link to the privacy policy in [LegalLinks].
const Key legalPrivacyLinkKey = Key('legalPrivacyLink');

/// The link to the terms of use in [LegalLinks].
const Key legalTermsLinkKey = Key('legalTermsLink');

/// The link to the contact form in [LegalLinks].
const Key legalContactLinkKey = Key('legalContactLink');

/// Links to the privacy policy, the terms of use and the contact form
/// (architecture.md D102), each a button that the keyboard reaches. At the
/// foot of Explore, of the sign-in sheet and of each of these pages, which
/// leaves out the link to itself ([except]).
class LegalLinks extends StatelessWidget {
  /// The links, but for the one that opens [except].
  const new({this.except, super.key});

  /// The route path of the page the links are on, or null.
  final String? except;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Wrap(
      alignment: WrapAlignment.center,
      spacing: 4,
      children: [
        for (final (key, path, label) in [
          (legalPrivacyLinkKey, privacyRoutePath, l10n.privacyTitle),
          (legalTermsLinkKey, termsRoutePath, l10n.termsTitle),
          (legalContactLinkKey, contactRoutePath, l10n.contactTitle),
        ])
          if (path != except)
            TextButton(
              key: key,
              onPressed: () => Navigator.of(context).pushNamed(path),
              child: Text(label),
            ),
      ],
    );
  }
}
