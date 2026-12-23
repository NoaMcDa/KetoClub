// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:ketoclub/theme/app_tokens.dart';

/// The colours of Komeet's mark and its loaders (issues #846, #869,
/// architecture.md D79): the comet that is a map pin, the amber of its eye,
/// its streaks and the cutlery they become, the plate, and the highlight
/// that sweeps across a loading placeholder.
///
/// A [ThemeExtension] like `NeutralSurfaces`, so a widget reads
/// [LoaderColors.of] and both themes stay correct with no colour of its
/// own (`test/architecture/theme_tokens_test.dart`).
@immutable
final class LoaderColors extends ThemeExtension<LoaderColors> {
  /// Creates the colours from explicit values.
  const new({
    required this.comet,
    required this.glow,
    required this.plate,
    required this.sweep,
  });

  /// The light theme's loader colours.
  const new light()
    : comet = AppTokens.lightComet,
      glow = AppTokens.lightCometGlow,
      plate = AppTokens.lightPlate,
      sweep = AppTokens.lightSweep;

  /// The dark theme's loader colours.
  const new dark()
    : comet = AppTokens.darkComet,
      glow = AppTokens.darkCometGlow,
      plate = AppTokens.darkPlate,
      sweep = AppTokens.darkSweep;

  /// The comet's body, and the plate's rim.
  final Color comet;

  /// The comet's eye and streaks, the fork, the knife and the food on the
  /// plate.
  final Color glow;

  /// The plate the comet's eye becomes.
  final Color plate;

  /// The highlight that sweeps across a loading placeholder.
  final Color sweep;

  /// The [LoaderColors] registered on the ambient [Theme], or the light
  /// theme's for a bare `MaterialApp` with no `theme:`, as the other
  /// extensions' readers fall back.
  // ignore: prefer_constructors_over_static_methods
  static LoaderColors of(BuildContext context) =>
      Theme.of(context).extension<LoaderColors>() ?? const LoaderColors.light();

  @override
  LoaderColors copyWith({
    Color? comet,
    Color? glow,
    Color? plate,
    Color? sweep,
  }) {
    return LoaderColors(
      comet: comet ?? this.comet,
      glow: glow ?? this.glow,
      plate: plate ?? this.plate,
      sweep: sweep ?? this.sweep,
    );
  }

  @override
  LoaderColors lerp(ThemeExtension<LoaderColors>? other, double t) {
    if (other is! LoaderColors) return this;
    Color mix(Color a, Color b) => Color.lerp(a, b, t) ?? a;
    return LoaderColors(
      comet: mix(comet, other.comet),
      glow: mix(glow, other.glow),
      plate: mix(plate, other.plate),
      sweep: mix(sweep, other.sweep),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is LoaderColors &&
      other.comet == comet &&
      other.glow == glow &&
      other.plate == plate &&
      other.sweep == sweep;

  @override
  int get hashCode => Object.hash(comet, glow, plate, sweep);
}
