import 'package:flutter/foundation.dart';

/// OpenStreetMap's own raster tiles: the map's default tile source
/// (issue #653). Free, no key, best effort, and bound by the OSM
/// Foundation's tile usage policy (attribution shown on the map, an
/// identifying User-Agent, no bulk or offline download). A build that
/// outgrows it names another with its tile define (`di.dart`).
const String defaultMapTileUrl =
    'https://tile.openstreetmap.org/{z}/{x}/{y}.png';

/// The credit OpenStreetMap's tiles require, shown on the map.
const String defaultMapAttribution = '© OpenStreetMap contributors';

/// Where the map's background tiles come from (issue #653): a URL
/// template with `{z}`, `{x}` and `{y}`, and the credit its provider
/// requires, always drawn on the map.
///
/// `di.dart` builds it from the build's tile URL and attribution
/// defines, so the provider changes without a code change, as the OSM
/// policy asks.
@immutable
final class MapTileSource {
  /// Creates a source fetching [urlTemplate], credited as [attribution],
  /// identifying the app as [userAgentPackageName] where the platform
  /// lets the app set its User-Agent (phones; a browser sends its own).
  const new({
    required this.urlTemplate,
    required this.attribution,
    this.userAgentPackageName = 'club.keto.app',
  });

  /// The source for [url] and [attribution] as a build defines them: a
  /// blank [url] is [defaultMapTileUrl], and a blank [attribution] is
  /// [defaultMapAttribution] for that URL and the URL's host otherwise, so
  /// a map never shows tiles without a credit.
  // A named constructor still needs its class name (see `VerdictTone.lerp`).
  // ignore: unnecessary_type_name_in_constructor
  factory MapTileSource.fromDefines({
    required String url,
    required String attribution,
  }) {
    final template = url.trim().isEmpty ? defaultMapTileUrl : url.trim();
    final credit = attribution.trim().isNotEmpty
        ? attribution.trim()
        : template == defaultMapTileUrl
        ? defaultMapAttribution
        : Uri.tryParse(template)?.host ?? template;
    return MapTileSource(urlTemplate: template, attribution: credit);
  }

  /// The source KetoClub's backend names (its map config route, D63), or
  /// null when it is not one the map may use: the backend checks the same
  /// rules at its start, and the app does not trust it to have. The
  /// template must be `https` with a host and no user part, carry `{z}`,
  /// `{x}` and `{y}`, hold no whitespace and be at most
  /// [maxServedTemplateLength] characters; the credit must be 1 to
  /// [maxServedAttributionLength] characters once trimmed.
  /// [userAgentPackageName] carries over from the build's own source.
  static MapTileSource? fromServer({
    required String urlTemplate,
    required String attribution,
    String userAgentPackageName = 'club.keto.app',
  }) {
    final template = urlTemplate.trim();
    final credit = attribution.trim();
    if (!isUsableServedTemplate(template)) return null;
    if (credit.isEmpty || credit.length > maxServedAttributionLength) {
      return null;
    }
    return MapTileSource(
      urlTemplate: template,
      attribution: credit,
      userAgentPackageName: userAgentPackageName,
    );
  }

  /// The longest template [fromServer] accepts, as the backend's
  /// `MAP_TILE_TEMPLATE_MAX_LENGTH`.
  static const int maxServedTemplateLength = 512;

  /// The longest credit [fromServer] accepts, as the backend's
  /// `MAP_TILE_ATTRIBUTION_MAX_LENGTH`.
  static const int maxServedAttributionLength = 200;

  /// Whether [template] passes [fromServer]'s template rules.
  static bool isUsableServedTemplate(String template) {
    if (template.isEmpty || template.length > maxServedTemplateLength) {
      return false;
    }
    if (RegExp(r'\s').hasMatch(template)) return false;
    const scheme = 'https://';
    if (!template.toLowerCase().startsWith(scheme)) return false;
    final host = template.substring(scheme.length).split('/').first;
    if (host.isEmpty || host.contains('@')) return false;
    return template.contains('{z}') &&
        template.contains('{x}') &&
        template.contains('{y}');
  }

  /// The tile URL template.
  final String urlTemplate;

  /// The provider's credit, drawn on the map.
  final String attribution;

  /// The app's id in the tile requests' User-Agent.
  final String userAgentPackageName;

  @override
  bool operator ==(Object other) =>
      other is MapTileSource &&
      other.urlTemplate == urlTemplate &&
      other.attribution == attribution &&
      other.userAgentPackageName == userAgentPackageName;

  @override
  int get hashCode =>
      Object.hash(urlTemplate, attribution, userAgentPackageName);
}
