// Architecture test: the import graph of lib/ is a DAG with a fixed layer
// order (architecture.md §5 and §18.2).
//
// This file is checked in before any application code so that the first
// import that breaks the layering fails CI. Adding a layer or a services
// sub-package means editing the rank tables below in the same pull request.
//
// It also holds the network-boundary checks (issue #98, folded into #102):
// each outside address the app talks to is named in exactly one file, so a
// change of endpoint touches one place and a stray call to somewhere else
// fails CI.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The Dart package name, as declared in pubspec.yaml.
const packageName = 'ketoclub';

/// Top-level layers under lib/, lowest first. A file may import only files
/// whose layer rank is less than or equal to its own.
const layerRank = <String, int>{
  'models': 0,
  'l10n': 0,
  'utils': 1,
  'services': 2,
  'state': 3,
  'theme': 4,
  'widgets': 4,
  'screens': 5,
};

/// Files that live directly under lib/ (not in a layer directory).
const rootFileRank = <String, int>{'app.dart': 6, 'di.dart': 7, 'main.dart': 7};

/// Sub-packages under lib/services/. A sub-package may import only
/// sub-packages of equal or lower rank. Cycles within one sub-package are
/// still caught by the cycle test.
const serviceRank = <String, int>{
  'platform': 0,
  'storage': 0,
  'location': 0,
  'venue': 0,
  'community': 0,
  // The location picker's street search (issue #449, D28).
  'place': 0,
  // The restaurant map's stored restaurants (issue #653).
  'restaurant': 0,
  // Accounts for contributors (architecture.md D50): sign-in and the
  // profile's client.
  'account': 0,
  // Support Komeet's tip jar (issue #676, D51).
  'support': 0,
  // Komeet Premium's entitlement (issue #664, D53).
  'premium': 0,
  // The contact form, apart from the backend (architecture.md D102).
  'contact': 0,
  'menu': 1,
  'classifier': 1,
  // What each dish of a menu holds (architecture.md D64).
  'facts': 2,
};

/// Paths under lib/ that hold generated code, as lib-relative prefixes.
///
/// These rules police the layering of code a person wrote. `flutter gen-l10n`
/// emits a base class and one subclass per locale that import each other, so
/// its output contains a cycle no author can remove. The same directory is
/// already excluded from the analyzer (analysis_options.yaml), from the
/// coverage gate (tool/coverage_gate.sh) and from the all-imports helper
/// (tool/gen_coverage_helper.sh); excluding it here keeps the four gates
/// consistent. Regenerate it with `flutter gen-l10n`, never by hand.
const generatedPrefixes = <String>['l10n/generated/'];

/// Whether [relativePath] is generated output rather than authored code.
bool isGenerated(String relativePath) =>
    generatedPrefixes.any(relativePath.startsWith);

/// Layers that must not import Flutter beyond foundation.dart.
const pureDartLayers = <String>{'models', 'utils', 'services'};

/// The only Flutter import allowed in the pure-Dart layers.
const allowedFlutterImport = 'package:flutter/foundation.dart';

final _directive = RegExp(
  r'''^\s*(?:import|export|part)\s+['"]([^'"]+)['"]''',
  multiLine: true,
);

/// A file under lib/, identified by its path relative to lib/ using `/`.
class _LibFile {
  new(this.relativePath, this.imports);

  final String relativePath;
  final List<String> imports;

  String get layer {
    final slash = relativePath.indexOf('/');
    return slash == -1 ? '' : relativePath.substring(0, slash);
  }

  /// The services sub-package, or null when not under services/.
  String? get servicePackage {
    if (layer != 'services') return null;
    final parts = relativePath.split('/');
    return parts.length >= 3 ? parts[1] : null;
  }

  int? get rank =>
      layer.isEmpty ? rootFileRank[relativePath] : layerRank[layer];

  /// A short label for messages: the layer, or the file name at lib/ root.
  String get label => layer.isEmpty ? relativePath : layer;
}

/// Reads every .dart file under lib/ and resolves the imports that point
/// inside this package to lib-relative paths. Imports of other packages and
/// of dart: libraries are dropped.
Map<String, _LibFile> _readLib() {
  final lib = Directory('lib');
  if (!lib.existsSync()) return <String, _LibFile>{};

  final dartFiles =
      lib
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => f.path.endsWith('.dart'))
          .toList()
        ..sort((a, b) => a.path.compareTo(b.path));

  final files = <String, _LibFile>{};
  for (final file in dartFiles) {
    final relative = _toLibRelative(file.path);
    if (isGenerated(relative)) continue;
    final source = file.readAsStringSync();
    final resolved = <String>[];
    for (final m in _directive.allMatches(source)) {
      final target = m.group(1);
      if (target == null) continue;
      final path = _resolve(target, relative);
      if (path != null) resolved.add(path);
    }
    files[relative] = _LibFile(relative, resolved);
  }
  return files;
}

String _toLibRelative(String path) {
  final normalised = path.replaceAll(r'\', '/');
  final idx = normalised.indexOf('lib/');
  return normalised.substring(idx + 'lib/'.length);
}

/// Resolves an import URI to a lib-relative path, or null if it is not part
/// of this package.
String? _resolve(String uri, String importerRelative) {
  if (uri.startsWith('dart:')) return null;
  if (uri.startsWith('package:')) {
    const prefix = 'package:$packageName/';
    return uri.startsWith(prefix) ? uri.substring(prefix.length) : null;
  }
  // Relative import: resolve against the importer's directory.
  final base = importerRelative.split('/')..removeLast();
  for (final segment in uri.split('/')) {
    if (segment == '.' || segment.isEmpty) continue;
    if (segment == '..') {
      if (base.isEmpty) return null; // escapes lib/
      base.removeLast();
    } else {
      base.add(segment);
    }
  }
  return base.join('/');
}

/// Raw (unresolved) Flutter imports of a file, for the pure-Dart check.
List<String> _flutterImportsOf(String relativePath) {
  final source = File('lib/$relativePath').readAsStringSync();
  return _directive
      .allMatches(source)
      .map((m) => m.group(1) ?? '')
      .where((uri) => uri.startsWith('package:flutter/'))
      .toList();
}

/// A string that may appear in the source of at most the files listed in
/// [allowedIn] (lib-relative paths), and in no other file under lib/.
class _Boundary {
  const new(this.needle, this.allowedIn, {this.caseSensitive = true});

  /// The text being policed.
  final String needle;

  /// The only files allowed to contain [needle]; empty means none may.
  final Set<String> allowedIn;

  /// Whether [needle] is matched case-sensitively.
  final bool caseSensitive;

  /// Whether [source] contains [needle].
  bool foundIn(String source) => caseSensitive
      ? source.contains(needle)
      : source.toLowerCase().contains(needle.toLowerCase());
}

/// The network boundaries of the app (issue #98): where each outside
/// address may be named, and which may not be named at all.
///
/// The two forbidden names of the removed bring-your-own-key gateway are
/// written as adjacent string literals so this file itself does not
/// contain them: a repository-wide grep for either must come back empty.
const _boundaries = <_Boundary>[
  // No device reads Wolt or 10bis (architecture.md D39, D61): neither
  // platform's API host, menu endpoint or discovery path may be named
  // anywhere under lib/. A Wolt or 10bis link is still parsed
  // (`venue_ref_resolver.dart`), only to open the page saying Komeet does
  // not read it.
  _Boundary('restaurant-api.wolt.com', <String>{}),
  _Boundary('consumer-api.wolt.com', <String>{}),
  _Boundary('/consumer-assortment/', <String>{}),
  _Boundary('x-wolt-web-clientid', <String>{}, caseSensitive: false),
  // Komeet's backend fetches nothing from Wolt or 10bis (architecture.md
  // D39): no part of the app may name the raw proxy routes it once had.
  _Boundary('/v1/proxy/', <String>{}),
  // Wolt's retired menu endpoint answers every anonymous caller with a
  // zero-byte body (#22, #168); nothing under lib/ may name its path.
  _Boundary('menu/data', <String>{}),
  _Boundary('/v1/pages/', <String>{}),
  // 10bis's menu endpoint: nothing reads it (D61, D69).
  _Boundary('NextApi/GetRestaurantMenu', <String>{}),
  _Boundary('www.10bis.co.il', {
    // The "open on 10bis" link (issue #53) is a literal 10bis URL, not a
    // fetch endpoint, but it names the same host.
    'services/venue/venue_ref_resolver.dart',
  }),
  // The backend's chat route is gone with Gemini (architecture.md D32):
  // no part of the app may name it.
  _Boundary('/v1/chat', <String>{}),
  // The shared menu store (issue #309): one client posts to it.
  _Boundary('/v1/menus', {'services/community/menu_store_client.dart'}),
  // "I ordered this and it worked", as a count (issue #656): one client.
  _Boundary('/v1/confirmations', {
    'services/community/dish_confirmation_client.dart',
  }),
  // The contact form's messages (architecture.md D102): one client.
  _Boundary('contact_messages', {'services/contact/contact_client.dart'}),
  // Only the server reads a restaurant's website (architecture.md D73): the
  // app asks `/v1/website-menu` below, and nothing under lib/ may fetch a
  // page, through the backend's raw fetch route or as the named crawler.
  _Boundary('/v1/website/fetch', <String>{}),
  // The thin client's complete-result routes (architecture.md D25, issue
  // #321), each pinned to the one Backend* service that calls it. The
  // backend's Wolt and 10bis routes are gone (D39): no part of the app may
  // name them. The venue routes are named in full, as they were while a
  // bare `/v1/venues/` was also part of Wolt's own menu path (gone, D61).
  _Boundary('/v1/venue-menus', <String>{}),
  _Boundary('/v1/venues/nearby', <String>{}),
  _Boundary('/v1/venues/search', <String>{}),
  _Boundary('/v1/website-menu', {
    'services/menu/backend/backend_menu_adapter.dart',
  }),
  _Boundary('/v1/classify', {
    'services/classifier/backend_menu_classifier.dart',
  }),
  // A menu's facts, for the preferences other than keto (D64): one client.
  _Boundary('/v1/facts', {'services/facts/backend_menu_facts_service.dart'}),
  // `/v1/scan` is also the prefix of the better reading's status route
  // (issue #568), so the one client of that route names it too.
  _Boundary('/v1/scan', {
    'services/classifier/backend_scanned_menu_classifier.dart',
    'services/classifier/scan_improvement_client.dart',
  }),
  _Boundary('/v1/scan/improvements', {
    'services/classifier/scan_improvement_client.dart',
  }),
  // The location picker's street search (issue #449, D28): the backend's
  // route in its one client, and Photon, the geocoder called directly
  // without a backend or when it cannot answer, in its one client.
  _Boundary('/v1/places/search', {
    'services/place/backend_place_search_service.dart',
  }),
  // The restaurant map (issue #653): the backend's restaurants route in
  // its one client, the map package in the one widget that draws the
  // map, and the tile define read in the composition root only.
  _Boundary('/v1/restaurants', {
    'services/restaurant/backend_restaurant_map_service.dart',
  }),
  // The review queue (issue #660): a diner's report and the operator's
  // routes, each in its one client.
  _Boundary('/v1/reports', {'services/community/report_client.dart'}),
  _Boundary("'/v1/admin", {'services/community/moderation_client.dart'}),
  _Boundary('/v1/admin/', <String>{}),
  // Suggestions (issue #662), in their one client.
  _Boundary('/v1/suggestions', {'services/community/suggestion_client.dart'}),
  // The map's tiles (D48): both routes in their one client.
  _Boundary('/v1/map/tiles/', {
    'services/restaurant/backend_map_tile_client.dart',
  }),
  _Boundary('/v1/map/clusters/', {
    'services/restaurant/backend_map_tile_client.dart',
  }),
  // The map's search by name (D101), in its one client.
  _Boundary('/v1/map/search', {
    'services/restaurant/backend_map_name_search.dart',
  }),
  // The map's tile source, switchable on the backend (D63): one client.
  _Boundary('/v1/map/config', {
    'services/restaurant/map_tile_config_client.dart',
  }),
  _Boundary('package:flutter_map/', {'widgets/restaurant_map_view.dart'}),
  _Boundary('KETOCLUB_MAP_TILE_URL', {'di.dart'}),
  _Boundary('tile.openstreetmap.org', {'utils/map_tiles.dart'}),
  _Boundary('photon.komoot.io', {
    'services/place/photon/photon_place_search_service.dart',
  }),
  _Boundary('KomeetBot', <String>{}),
  _Boundary('github.com/NoaMcDa', {
    // The User-Agent a phone sends to Photon (issue #449, D28).
    'services/place/photon/photon_place_search_service.dart',
    // The issue tracker "Report a problem" opens (issue #258).
    'screens/settings_screen.dart',
  }),
  _Boundary('KETOCLUB_BACKEND_URL', {'di.dart'}),
  _Boundary('package:geolocator/geolocator.dart', {
    'services/location/geolocator_location_service.dart',
  }),
  _Boundary(
    'open'
    'router',
    <String>{},
    caseSensitive: false,
  ),
  _Boundary(
    'sk-'
    'or-',
    <String>{},
  ),
  // No request to Google's Gemini API from any app code path
  // (architecture.md D32, issue #557): its host, its key header and its
  // name appear nowhere. [_forbiddenEverywhere] checks the same names in
  // every file under lib/, ARB and generated l10n included.
  _Boundary('googleapis.com', <String>{}),
  _Boundary('generativelanguage', <String>{}, caseSensitive: false),
  _Boundary('x-goog-api-key', <String>{}, caseSensitive: false),
  _Boundary('gemini', <String>{}, caseSensitive: false),
  // The Scan tab's camera, photo-library and PDF plugins (issue #82); one
  // file touches each, so a page never reaches the widget tree by another
  // route than the PagePicker seam.
  _Boundary('package:image_picker/', {
    'services/platform/device_page_picker.dart',
  }),
  _Boundary('package:file_picker/', {
    'services/platform/device_page_picker.dart',
  }),
  // The pure-Dart image decode/re-encode behind the Scan tab's downscaler
  // and the PDF shrinker's picture codec (D35); the heavy codec is reached
  // from these two files only.
  _Boundary('package:image/', {
    'services/platform/image_downscaler.dart',
    'services/platform/pdf/pdf_picture_codec.dart',
  }),
  // zlib for the PDF shrinker (D35): one file inflates and deflates.
  _Boundary('package:archive/', {'services/platform/pdf/pdf_file.dart'}),
  // The Scan tab's QR camera (issue #182). It sits in widgets/, not
  // services/platform/, because it owns a full-screen page; one file
  // touches the plugin either way.
  _Boundary('package:mobile_scanner/', {'widgets/mobile_qr_scanner.dart'}),
  // One button hierarchy and one field style (issue #248,
  // architecture.md §6.6): no ElevatedButton anywhere, and the field
  // border is drawn once, by the theme's inputDecorationTheme.
  _Boundary('ElevatedButton', <String>{}),
  _Boundary('OutlineInputBorder(', {'theme/app_theme.dart'}),
  // Accounts for contributors (architecture.md D50). The profile route in
  // its one client, quoted so `/v1/menus` does not match. The sign-in
  // plugins in the one file that signs in. The Firebase project comes
  // from defines read in the composition root and parsed in one pure
  // file; no config file is committed.
  _Boundary("'/v1/me'", {'services/account/account_client.dart'}),
  _Boundary('package:firebase_core/', {
    'services/account/firebase_auth_service.dart',
  }),
  _Boundary('package:firebase_auth/', {
    'services/account/firebase_auth_service.dart',
  }),
  // App Check on the writes (D52) starts the same Firebase app, in the
  // same file; the header's name is written once, beside its interface.
  _Boundary('package:firebase_app_check/', {
    'services/account/firebase_auth_service.dart',
  }),
  _Boundary("'X-Firebase-AppCheck'", {
    'services/account/app_check_token_provider.dart',
  }),
  _Boundary('package:google_sign_in/', {
    'services/account/firebase_auth_service.dart',
  }),
  _Boundary('package:sign_in_with_apple/', {
    'services/account/firebase_auth_service.dart',
  }),
  _Boundary('KETOCLUB_FIREBASE_', {
    'di.dart',
    'services/account/firebase_config.dart',
  }),
  // The install id goes out with a dish confirmation alone, so that one
  // install counts once (D74): the header, and the store that holds the id,
  // are named by that client.
  _Boundary('X-KetoClub-Install-Id', {
    'services/community/dish_confirmation_client.dart',
  }),
  _Boundary('InstallIdStore', {
    'di.dart',
    'services/community/dish_confirmation_client.dart',
    'services/storage/install_id_store.dart',
  }),
  // The person's synced history (D104): its route in its one client, and
  // whether a build offers it read in the composition root only.
  _Boundary('/v1/me/history', {'services/account/history_client.dart'}),
  _Boundary('KETOCLUB_HISTORY_SYNC', {'di.dart'}),
  // No client of Komeet's backend sends an `Authorization` header (D25),
  // except the ones below. The first is the account's own sender, which
  // puts a Firebase ID token on `/v1/me` (D50) and `/v1/me/history` (D104)
  // alone: the header's name as a literal appears in that one file.
  // The operator's review queue (issue #660) is the second: its routes
  // take the operator's token as `Bearer`.
  _Boundary("'Authorization'", {
    'services/account/account_requests.dart',
    'services/community/moderation_client.dart',
    // A signed-in diner's suggestions (issue #662), the account client's
    // Firebase ID token, never on the public read.
    'services/community/suggestion_client.dart',
    // An upload to the shared menu store (D62): only a signed-in account
    // uploads, with its Firebase ID token; never on the lookup.
    'services/community/menu_store_client.dart',
    // A signed-in diner's report of a contribution (D63): the token says
    // only whether the owner trusts the reporter; never on a restaurant's.
    'services/community/report_client.dart',
    // A menu the backend does not know, once it answered that a new one
    // needs an account (D105); never on the first request.
    'services/facts/backend_menu_facts_service.dart',
  }),
  _Boundary('"Authorization"', <String>{}),
  _Boundary('authorizationHeader', <String>{}),
  // Support Komeet's tips (issue #676, D51): the store plugin in its one
  // wrapper, and the owner's tip page read in the composition root only.
  _Boundary('package:in_app_purchase/', {
    'services/support/store_tip_store.dart',
  }),
  _Boundary('KETOCLUB_TIP_URL', {'di.dart'}),
  // Komeet Premium (issue #664, D53): whether a build sells it is read
  // in the composition root only, and no file sells it through a store
  // yet (the store plugin stays in the tip wrapper above).
  _Boundary('KETOCLUB_PREMIUM', {'di.dart'}),
  // The dietary preferences (D64): whether a build offers them is read in
  // the composition root only, and passed on as a dependency.
  _Boundary('KETOCLUB_DIET_PREFERENCES', {'di.dart'}),
  // Apple sign-in, off by default (D70): read in the composition root only.
  _Boundary('KETOCLUB_APPLE_SIGN_IN', {'di.dart'}),
  // The secure storage plugin held the user's Gemini key (D17); it went
  // with the key (D32), and nothing may bring it back unannounced.
  _Boundary('package:flutter_secure_storage/', <String>{}),
];

/// Names no file under lib/ may contain, in any case — authored Dart, the
/// ARB files and the generated l10n alike (architecture.md D32, issue
/// #557): a Gemini request, the user's key for it, the chat route that
/// forwarded to it, and the copy that described them.
const _forbiddenEverywhere = <String>[
  'gemini',
  'googleapis.com',
  'generativelanguage',
  'x-goog-api-key',
  '/v1/chat',
  'flutter_secure_storage',
];

/// Every file under lib/, of any kind, generated output included, as
/// lib-relative path to its text. Bytes that are not UTF-8 are read as
/// replacement characters rather than failing, so a binary asset is still
/// searched for any ASCII name it carries.
Map<String, String> _readAllLibFiles() {
  final lib = Directory('lib');
  if (!lib.existsSync()) return <String, String>{};
  return <String, String>{
    for (final file in lib.listSync(recursive: true).whereType<File>())
      _toLibRelative(file.path): utf8.decode(
        file.readAsBytesSync(),
        allowMalformed: true,
      ),
  };
}

/// Every authored .dart file under lib/, as lib-relative path to source.
/// Generated code is skipped, as it is for the import rules.
Map<String, String> _readLibSources() {
  final lib = Directory('lib');
  if (!lib.existsSync()) return <String, String>{};
  final sources = <String, String>{};
  for (final file in lib.listSync(recursive: true).whereType<File>()) {
    if (!file.path.endsWith('.dart')) continue;
    final relative = _toLibRelative(file.path);
    if (isGenerated(relative)) continue;
    sources[relative] = file.readAsStringSync();
  }
  return sources;
}

/// Finds one cycle in the graph, or null if the graph is acyclic.
List<String>? _findCycle(Map<String, _LibFile> files) {
  const white = 0;
  const grey = 1;
  const black = 2;
  final colour = <String, int>{};
  final stack = <String>[];

  List<String>? visit(String node) {
    colour[node] = grey;
    stack.add(node);
    final file = files[node];
    if (file != null) {
      for (final next in file.imports) {
        final c = colour[next] ?? white;
        if (c == grey) {
          return stack.sublist(stack.indexOf(next))..add(next);
        }
        if (c == white) {
          final found = visit(next);
          if (found != null) return found;
        }
      }
    }
    stack.removeLast();
    colour[node] = black;
    return null;
  }

  for (final node in files.keys) {
    if ((colour[node] ?? white) == white) {
      final found = visit(node);
      if (found != null) return found;
    }
  }
  return null;
}

void main() {
  final files = _readLib();

  test('every file under lib/ is in a known layer', () {
    final unknown = files.values
        .where((f) => f.rank == null)
        .map((f) => f.relativePath)
        .toList();
    expect(
      unknown,
      isEmpty,
      reason:
          'Files outside the layer tables in import_rules_test.dart: '
          '$unknown. Add the layer to architecture.md §5 and to this test.',
    );
  });

  test('every services sub-package has a rank', () {
    final unknown = files.values
        .where((f) => f.layer == 'services')
        .where((f) => !serviceRank.containsKey(f.servicePackage))
        .map((f) => f.relativePath)
        .toList();
    expect(
      unknown,
      isEmpty,
      reason:
          'Files under lib/services/ must live in a ranked sub-package: '
          '$unknown. See architecture.md §5.',
    );
  });

  test('imports only point to the same or a lower layer', () {
    final violations = <String>[];
    for (final importer in files.values) {
      final from = importer.rank;
      if (from == null) continue;
      for (final target in importer.imports) {
        final importee = files[target];
        final to = importee?.rank;
        if (importee == null || to == null) continue; // reported above
        if (to > from) {
          violations.add(
            '${importer.relativePath} -> $target '
            '(${importer.label} may not import ${importee.label})',
          );
        }
      }
    }
    expect(violations, isEmpty, reason: violations.join('\n'));
  });

  test('services sub-packages import only equal or lower ranked ones', () {
    final violations = <String>[];
    for (final importer in files.values) {
      final fromPkg = importer.servicePackage;
      if (fromPkg == null) continue;
      final from = serviceRank[fromPkg] ?? -1;
      for (final target in importer.imports) {
        final toPkg = files[target]?.servicePackage;
        if (toPkg == null) continue;
        final to = serviceRank[toPkg] ?? -1;
        if (to > from) {
          violations.add(
            '${importer.relativePath} -> $target '
            '(services/$fromPkg may not import services/$toPkg)',
          );
        }
      }
    }
    expect(violations, isEmpty, reason: violations.join('\n'));
  });

  test('models, utils and services do not import Flutter widgets', () {
    final violations = <String>[];
    for (final f in files.values) {
      if (!pureDartLayers.contains(f.layer)) continue;
      for (final uri in _flutterImportsOf(f.relativePath)) {
        if (uri != allowedFlutterImport) {
          violations.add('${f.relativePath} imports $uri');
        }
      }
    }
    expect(
      violations,
      isEmpty,
      reason:
          'Only $allowedFlutterImport is allowed below state/:\n'
          '${violations.join('\n')}',
    );
  });

  test('the import graph of lib/ has no cycles', () {
    final cycle = _findCycle(files);
    expect(cycle, isNull, reason: 'Import cycle: ${cycle?.join(' -> ')}');
  });

  group('network boundaries (issue #98)', () {
    final sources = _readLibSources();

    test('lib/ has authored sources to check', () {
      expect(sources, isNotEmpty);
    });

    for (final boundary in _boundaries) {
      final where = boundary.allowedIn.isEmpty
          ? 'nowhere under lib/'
          : 'only in ${boundary.allowedIn.join(', ')}';
      test('"${boundary.needle}" appears $where', () {
        final offenders = <String>[
          for (final MapEntry(key: path, value: source) in sources.entries)
            if (boundary.foundIn(source) && !boundary.allowedIn.contains(path))
              path,
        ]..sort();
        expect(
          offenders,
          isEmpty,
          reason:
              '"${boundary.needle}" must appear $where, but was found in: '
              '${offenders.join(', ')}',
        );
      });
    }

    test('no Gemini name is in any file under lib/, ARB and l10n '
        'included (D32)', () {
      final all = _readAllLibFiles();
      expect(all.keys, contains('l10n/app_en.arb'));
      expect(all.keys, contains('l10n/generated/app_localizations.dart'));
      final offenders = <String>[
        for (final MapEntry(key: path, value: text) in all.entries)
          for (final needle in _forbiddenEverywhere)
            if (text.toLowerCase().contains(needle)) '$path: "$needle"',
      ]..sort();
      expect(offenders, isEmpty, reason: offenders.join('\n'));
    });

    test('every file a boundary allows still exists under lib/', () {
      final missing = <String>[
        for (final boundary in _boundaries)
          for (final path in boundary.allowedIn)
            if (!sources.containsKey(path)) path,
      ];
      expect(
        missing,
        isEmpty,
        reason:
            'A boundary names a file that no longer exists: '
            '${missing.join(', ')}. Update _boundaries in the same change.',
      );
    });
  });
}
