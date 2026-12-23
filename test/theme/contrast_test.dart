// Pins WCAG AA contrast (issue #64, the contrast half) for every colour
// pair `StatusBadge`, the counter tiles and the theme's own ink tokens
// actually draw, by computing relative luminance and the contrast ratio
// itself — see `app_tokens.dart`'s "Contrast fixes" note for the three
// pairs this test was written to pin.

import 'dart:math' as math;

// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/theme/app_theme.dart';
import 'package:ketoclub/theme/app_tokens.dart';
import 'package:ketoclub/theme/loader_colors.dart';
import 'package:ketoclub/theme/verdict_colors.dart';
import 'package:ketoclub/utils/diet_menu.dart';
import 'package:ketoclub/widgets/diet_menu_widgets.dart';
import 'package:ketoclub/widgets/keto_score_badge.dart';

/// WCAG AA's minimum contrast ratio for normal-weight/small text — the
/// bar every pair below must clear.
const double _aaMinimum = 4.5;

/// Converts one gamma-encoded sRGB channel (`Color.r`/`.g`/`.b`, each
/// already 0.0-1.0) to linear light — the transfer function WCAG 2.x's
/// relative luminance formula is defined over.
double _linearise(double channel) {
  if (channel <= 0.04045) return channel / 12.92;
  return math.pow((channel + 0.055) / 1.055, 2.4).toDouble();
}

/// The WCAG 2.x relative luminance of [color]: 0.0 (black) to 1.0
/// (white).
double _relativeLuminance(Color color) {
  final red = _linearise(color.r);
  final green = _linearise(color.g);
  final blue = _linearise(color.b);
  return 0.2126 * red + 0.7152 * green + 0.0722 * blue;
}

/// The WCAG 2.x contrast ratio between [a] and [b]: 1.0 (identical
/// luminance) to 21.0 (black on white). Symmetric in its two arguments.
double _contrastRatio(Color a, Color b) {
  final lumA = _relativeLuminance(a) + 0.05;
  final lumB = _relativeLuminance(b) + 0.05;
  return lumA >= lumB ? lumA / lumB : lumB / lumA;
}

/// One drawn pair to check: a description, the foreground and the
/// background it is drawn on.
class _Pair {
  const new(this.description, this.foreground, this.background);

  final String description;
  final Color foreground;
  final Color background;
}

/// The pairs `StatusBadge` actually renders for [colors]: `on` on `pill`
/// for green and amber, but `ink` on `pill` for red, because red's
/// `pill` is itself a tint rather than the loud saturated colour — see
/// `VerdictTone`'s class doc comment and `StatusBadge.build`, which
/// special-cases the foreground for `DishVerdict.nonKeto` accordingly.
List<_Pair> _statusBadgePairs(VerdictColors colors) => [
  _Pair('green on/pill', colors.green.on, colors.green.pill),
  _Pair('amber on/pill', colors.amber.on, colors.amber.pill),
  _Pair('red ink/pill', colors.red.ink, colors.red.pill),
];

/// Each tone's `ink` against [background] — the colour `KetoScoreBadge`,
/// the waiter-script disclosure and the active counter tile draw text
/// and icons in.
List<_Pair> _inkOnBackgroundPairs(VerdictColors colors, Color background) => [
  _Pair('green ink/bg', colors.green.ink, background),
  _Pair('amber ink/bg', colors.amber.ink, background),
  _Pair('red ink/bg', colors.red.ink, background),
];

/// Registers one `test` per pair in [pairs] asserting it clears
/// `_aaMinimum`.
void _expectAllPass(List<_Pair> pairs) {
  for (final pair in pairs) {
    test('${pair.description} clears AA', () {
      final ratio = _contrastRatio(pair.foreground, pair.background);
      expect(ratio, greaterThanOrEqualTo(_aaMinimum));
    });
  }
}

/// The three tones `scoreTone` can return for [colors] and [muted] — one
/// per band of `KetoScoreBadge` (issue #241) — against [background].
List<_Pair> _scoreBandPairs(
  VerdictColors colors,
  Color muted,
  Color background,
) => [
  for (final (band, score) in [('high', 9.0), ('mid', 5.0), ('low', 2.0)])
    _Pair(
      'keto score $band band/bg',
      scoreTone(score, verdicts: colors, muted: muted),
      background,
    ),
];

/// The "Closed" tag over a venue photo (issue #227): the theme's `ink` on
/// its `surface`, the pair `VenueCard`'s closed pill draws.
List<_Pair> _closedTagPairs(Color ink, Color surface) => [
  _Pair('closed tag ink/surface', ink, surface),
];

/// The Saved row's remove icon (issue #254): the red `ink` drawn on the
/// card, which is the theme's `surface`.
List<_Pair> _removeIconPairs(VerdictColors colors, Color surface) => [
  _Pair('saved remove icon red ink/surface', colors.red.ink, surface),
];

/// The offline notice (issue #260): an `AppNotice.warning` draws its icon
/// and text in the amber tone's `ink` on its `tint`.
List<_Pair> _warningNoticePairs(VerdictColors colors) => [
  _Pair('offline notice amber ink/tint', colors.amber.ink, colors.amber.tint),
];

/// The drinks guide's carb chips (issue #259): `ink` on the card surface
/// for green and on the tint for amber and red, as `NetCarbsChip` draws.
List<_Pair> _carbChipPairs(VerdictColors colors, Color surface) => [
  _Pair('green carb chip ink/surface', colors.green.ink, surface),
  _Pair('amber carb chip ink/tint', colors.amber.ink, colors.amber.tint),
  _Pair('red carb chip ink/tint', colors.red.ink, colors.red.tint),
];

/// The menu header's "60% FIT YOU" badge in each of its bands (#778).
List<_Pair> _fitBadgePairs(VerdictColors colors) => [
  for (final (band, percent) in [
    ('high', 100),
    ('middle', dietFitAmberFloor),
    ('low', 0),
  ])
    _Pair(
      'fit badge $band band',
      dietFitBadgeColors(percent, colors).foreground,
      dietFitBadgeColors(percent, colors).background,
    ),
];

/// A segmented control's words, chosen and not (#789): what
/// `SegmentedButton` draws from the scheme.
List<_Pair> _segmentPairs(ColorScheme scheme) => [
  _Pair(
    'chosen segment',
    scheme.onSecondaryContainer,
    scheme.secondaryContainer,
  ),
  _Pair('other segment', scheme.onSurface, scheme.surface),
];

/// The keyboard focus rings against the fill each one is drawn on, and the
/// plain chip's against the page round it (#790). WCAG 1.4.11 asks 3:1 of
/// them; the text bar the rest of this file holds is the stricter one.
List<_Pair> _focusRingPairs(ColorScheme scheme, Color background) => [
  _Pair('ring on a chip or segment', scheme.primary, scheme.surface),
  _Pair('ring on the page', scheme.primary, background),
  _Pair('ring in a chosen chip', scheme.onPrimary, scheme.primary),
];

void main() {
  group('relative luminance and contrast ratio (self-test)', () {
    test('identical colours have a ratio of 1.0', () {
      expect(_contrastRatio(AppTokens.lightBg, AppTokens.lightBg), 1.0);
    });

    test('black on white is the maximum ratio, 21.0', () {
      const black = Color(0xFF000000);
      const white = Color(0xFFFFFFFF);
      expect(_contrastRatio(black, white), closeTo(21.0, 0.01));
    });

    test('the ratio is symmetric in its two arguments', () {
      final forward = _contrastRatio(AppTokens.lightGreen, AppTokens.lightBg);
      final backward = _contrastRatio(AppTokens.lightBg, AppTokens.lightGreen);
      expect(forward, backward);
    });
  });

  group('VerdictColors.light()', () {
    final colors = VerdictColors.light();
    const background = AppTokens.lightBg;

    _expectAllPass([
      ..._statusBadgePairs(colors),
      ..._inkOnBackgroundPairs(colors, background),
      ..._scoreBandPairs(colors, AppTokens.lightInk3, background),
      ..._closedTagPairs(AppTokens.lightInk, AppTokens.lightSurface),
      ..._removeIconPairs(colors, AppTokens.lightSurface),
      ..._warningNoticePairs(colors),
      ..._carbChipPairs(colors, AppTokens.lightSurface),
      ..._segmentPairs(AppTheme.light().colorScheme),
      ..._focusRingPairs(AppTheme.light().colorScheme, background),
      ..._fitBadgePairs(colors),
    ]);

    test('ink1, ink2 and ink3 all clear AA on the background', () {
      for (final ink in [
        AppTokens.lightInk,
        AppTokens.lightInk2,
        AppTokens.lightInk3,
      ]) {
        expect(
          _contrastRatio(ink, background),
          greaterThanOrEqualTo(_aaMinimum),
        );
      }
    });

    test('the green pill text was 4.08:1, now 4.97:1 (issue #64)', () {
      final ratio = _contrastRatio(colors.green.on, colors.green.pill);
      expect(ratio, closeTo(4.97, 0.05));
    });

    test('ink3 on the background was 2.78:1, now 4.57:1 (issue #64)', () {
      final ratio = _contrastRatio(AppTokens.lightInk3, background);
      expect(ratio, closeTo(4.57, 0.05));
    });
  });

  group('VerdictColors.dark()', () {
    final colors = VerdictColors.dark();
    const background = AppTokens.darkBg;

    _expectAllPass([
      ..._statusBadgePairs(colors),
      ..._inkOnBackgroundPairs(colors, background),
      ..._scoreBandPairs(colors, AppTokens.darkInk3, background),
      ..._closedTagPairs(AppTokens.darkInk, AppTokens.darkSurface),
      ..._removeIconPairs(colors, AppTokens.darkSurface),
      ..._warningNoticePairs(colors),
      ..._carbChipPairs(colors, AppTokens.darkSurface),
      ..._segmentPairs(AppTheme.dark().colorScheme),
      ..._focusRingPairs(AppTheme.dark().colorScheme, background),
      ..._fitBadgePairs(colors),
    ]);

    test('ink1, ink2 and ink3 all clear AA on the background', () {
      for (final ink in [
        AppTokens.darkInk,
        AppTokens.darkInk2,
        AppTokens.darkInk3,
      ]) {
        expect(
          _contrastRatio(ink, background),
          greaterThanOrEqualTo(_aaMinimum),
        );
      }
    });

    test('ink3 on the background was 4.02:1, now 5.08:1 (issue #64)', () {
      final ratio = _contrastRatio(AppTokens.darkInk3, background);
      expect(ratio, closeTo(5.08, 0.05));
    });

    // QA round 2 (#619) thought the dark "Skip" pill looked faint by eye.
    // Its 10px capitals are small text, so 4.5:1 is the bar; measured in
    // a release web build's screenshot, it draws exactly these two tokens
    // (#FF968A on #461D1A).
    test('the Skip pill, red ink on its pill, measures 6.88:1 (issue '
        '#619)', () {
      expect(colors.red.pill, AppTokens.darkRedTint);
      expect(colors.red.ink, AppTokens.darkRedInk);
      final ratio = _contrastRatio(colors.red.ink, colors.red.pill);
      expect(ratio, closeTo(6.88, 0.05));
      expect(ratio, greaterThanOrEqualTo(_aaMinimum));
    });
  });

  // The mark and the loader (issues #846, #869). Not text: WCAG 1.4.11 asks
  // 3:1 of a graphic's own shape. The comet carries it; the amber eye,
  // streaks and cutlery are decoration on top of it.
  group('the comet clears 3:1 on every ground it is drawn on', () {
    for (final (name, colors, grounds) in [
      (
        'light',
        const LoaderColors.light(),
        [AppTokens.lightBg, AppTokens.lightSurface],
      ),
      (
        'dark',
        const LoaderColors.dark(),
        [AppTokens.darkBg, AppTokens.darkSurface],
      ),
    ]) {
      test(name, () {
        for (final ground in grounds) {
          expect(_contrastRatio(colors.comet, ground), greaterThanOrEqualTo(3));
        }
      });
    }
  });
}
