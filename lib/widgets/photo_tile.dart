// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:ketoclub/theme/app_theme.dart';
import 'package:ketoclub/theme/app_tokens.dart';

/// The fixed-size block at the top of a venue card where the artboard
/// draws a photo (`.design/Discovery.dc.html`, issue #50), filled with the
/// theme's placeholder gradient.
///
/// **It never shows a picture (architecture.md D39).** KetoClub shows no
/// platform's photographs — Wolt's and 10bis's terms reserve them — and no
/// venue or dish carries a photo address any more, so there is nothing to
/// load. The block stays because the card's pills (the green count, the
/// "Closed" tag) sit on it and the grid's layout is built around it.
///
/// The tile's footprint is always [width] by [size]. Decorative: the venue
/// name is always printed below it, so it carries no semantics of its own
/// ([ExcludeSemantics]).
class PhotoTile extends StatelessWidget {
  /// Creates a tile [size] logical pixels tall — and as wide, unless
  /// [width] says otherwise.
  const new({
    required this.size,
    this.width,
    this.borderRadius = const BorderRadius.all(Radius.circular(12)),
    super.key,
  });

  /// The tile's fixed height, and its width when [width] is null.
  /// `double.infinity` fills a parent that fixes the height itself, as
  /// the venue card's `AspectRatio` block does in the Discovery grid
  /// (issue #222).
  final double size;

  /// The tile's width, when it is not square: `double.infinity` fills the
  /// parent's width, as the venue card's full-bleed block does
  /// (`.design/Discovery.dc.html`: `width: 100%; height: 118px`).
  final double? width;

  /// The tile's corner radius. Defaults to 12.
  final BorderRadius borderRadius;

  @override
  Widget build(BuildContext context) {
    final placeholder = _placeholderOf(context);
    return ExcludeSemantics(
      child: SizedBox(
        width: width ?? size,
        height: size,
        child: ClipRRect(
          borderRadius: borderRadius,
          child: DecoratedBox(
            key: const ValueKey('photoTilePlaceholder'),
            decoration: BoxDecoration(gradient: placeholder.gradient),
            child: Center(
              child: Icon(
                Icons.restaurant_outlined,
                color: placeholder.ink,
                size: 20,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Reads the [PhotoPlaceholder] registered on the ambient [Theme], falling
/// back to the light theme's own tokens the same way `app_theme.dart`'s
/// other theme-extension readers do, for a bare [MaterialApp] with no
/// `theme:` — many existing widget tests pump one.
PhotoPlaceholder _placeholderOf(BuildContext context) {
  final extension = Theme.of(context).extension<PhotoPlaceholder>();
  if (extension != null) return extension;
  return const PhotoPlaceholder(
    gradient: LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [AppTokens.lightPhotoStart, AppTokens.lightPhotoEnd],
    ),
    ink: AppTokens.lightPhotoInk,
  );
}
