// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/widgets/app_sheet.dart';

/// Asks, the first time a photograph could leave Komeet's server, whether a
/// hard-to-read one may go to [company] (architecture.md D107).
///
/// True for "OK", false for reading only on Komeet's server, and null when
/// the person left without an answer: nothing is sent then.
Future<bool?> askAboutPhotos(BuildContext context, String company) =>
    showDialog<bool>(
      context: context,
      barrierDismissible: false,
      traversalEdgeBehavior: kModalTraversalEdgeBehavior,
      builder: (dialogContext) {
        final l10n = AppLocalizations.of(dialogContext)!;
        return AlertDialog(
          scrollable: true,
          title: Text(l10n.photosQuestionTitle(company)),
          content: Text(l10n.photosQuestionBody(company)),
          // Drawn alike: neither answer is the one to prefer.
          actions: [
            OutlinedButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: Text(l10n.photosQuestionServerOnly),
            ),
            OutlinedButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: Text(l10n.photosQuestionAllow),
            ),
          ],
        );
      },
    );
