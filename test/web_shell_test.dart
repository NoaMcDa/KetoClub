import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/theme/app_tokens.dart';

/// `#RRGGBB` for [color], the way `web/` files write it.
String _hex(Color color) =>
    '#${(color.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}'
        .toUpperCase();

void main() {
  group('web shell (issue #226)', () {
    final manifest = jsonDecode(
      File('web/manifest.json').readAsStringSync(),
    ) as Map<String, Object?>;
    final index = File('web/index.html').readAsStringSync();
    // The splash's look and its removal live in files of their own, so the
    // page's Content-Security-Policy allows no inline script or style
    // (#707, architecture.md D60).
    final css = File('web/splash.css').readAsStringSync();
    final js = File('web/splash.js').readAsStringSync();

    test('the manifest colours are the light background token', () {
      expect(manifest['background_color'], _hex(AppTokens.lightBg));
      expect(manifest['theme_color'], _hex(AppTokens.lightBg));
    });

    test('the manifest does not lock the orientation', () {
      expect(manifest.containsKey('orientation'), isFalse);
    });

    test('the web app installs on a home screen as Komeet, in a window of its '
        'own, opening on the map (issue #829)', () {
      expect(manifest['name'], 'Komeet');
      expect(manifest['short_name'], 'Komeet');
      expect(manifest['display'], 'standalone');
      expect(manifest['id'], '/');
      expect(manifest['start_url'], '.');
      expect(manifest['scope'], '.');
      expect(manifest['prefer_related_applications'], isFalse);
      expect(
        index,
        contains('name="apple-mobile-web-app-title" content="Komeet"'),
      );
      expect(
        index,
        contains(
          'name="apple-mobile-web-app-status-bar-style" content="default"',
        ),
      );
      expect(index, contains('rel="apple-touch-icon"'));
    });

    test('every icon the manifest names is there, in the size it says, plain '
        'and maskable (issue #829)', () {
      final icons = (manifest['icons']! as List<Object?>)
          .cast<Map<String, Object?>>();
      final offered = <String>{};
      for (final icon in icons) {
        final png = File('web/${icon['src']}').readAsBytesSync();
        // A PNG's width and height: two 4-byte numbers from byte 16.
        final header = ByteData.sublistView(png, 16, 24);
        final size = '${header.getUint32(0)}x${header.getUint32(4)}';
        expect(icon['sizes'], size, reason: '${icon['src']}');
        offered.add('$size ${icon['purpose'] ?? 'any'}');
      }
      expect(offered, {
        '192x192 any',
        '512x512 any',
        '192x192 maskable',
        '512x512 maskable',
      });
    });

    test('the splash uses the background tokens and names the app', () {
      expect(index, contains('id="splash"'));
      expect(index, contains('>Komeet</div>'));
      expect(css, contains('background: ${_hex(AppTokens.lightBg)}'));
      expect(css, contains('background: ${_hex(AppTokens.darkBg)}'));
    });

    test('the splash draws the comet, the fork, the knife and the plate in '
        'the loader colours of both themes (issue #846)', () {
      for (final part in ['kc-orbit', 'kc-fork', 'kc-knife', 'kc-plate']) {
        expect(index, contains('class="$part"'), reason: part);
      }
      for (final token in [
        AppTokens.lightComet,
        AppTokens.lightCometGlow,
        AppTokens.lightPlate,
        AppTokens.darkComet,
        AppTokens.darkCometGlow,
        AppTokens.darkPlate,
      ]) {
        expect(css, contains(_hex(token)), reason: _hex(token));
      }
    });

    test('no food is shown to everyone: the steak, the egg and the lettuce '
        'are gone (issue #846)', () {
      for (final food in ['steak', 'egg', 'lettuce', 'leaf']) {
        expect(index, isNot(contains(food)));
        expect(css, isNot(contains(food)));
      }
    });

    test('the splash moves, and holds the finished picture still under '
        'reduced motion (issue #846)', () {
      expect(css, contains('@keyframes kc-orbit'));
      final reduced = css.substring(
        css.indexOf('prefers-reduced-motion: reduce'),
      );
      expect(reduced, contains('.kc-stage * { animation: none; }'));
    });

    test('the favicon is offered at 16px and at 32px (issue #869)', () {
      for (final (size, file) in [
        (16, 'favicon.png'),
        (32, 'icons/favicon-32.png'),
      ]) {
        expect(index, contains('sizes="${size}x$size" href="$file"'));
        final png = File('web/$file').readAsBytesSync();
        expect(ByteData.sublistView(png, 16, 20).getUint32(0), size);
      }
    });

    test('the splash makes no request of its own and announces itself '
        'once (issue #450)', () {
      final splash = index.substring(
        index.indexOf('<div id="splash"'),
        index.indexOf('<div class="kc-name">'),
      );
      expect(splash, isNot(contains('<img')));
      expect(splash, isNot(contains('href=')));
      expect(splash, isNot(contains('src=')));
      expect(index, isNot(contains('url(')));
      expect(css, isNot(contains('url(')));
      expect(index, contains('aria-label="Loading Komeet"'));
      expect(index, contains('class="kc-stage" aria-hidden="true"'));
    });

    test('the splash is removed on the first frame', () {
      expect(js, contains('flutter-first-frame'));
      expect(js, contains('splash.remove()'));
    });

    test('the page has no inline script, style or handler, so its '
        'Content-Security-Policy allows no inline script (#707)', () {
      expect(index, isNot(contains('<style')));
      expect(index, isNot(contains(' style=')));
      expect(index, isNot(contains('javascript:')));
      expect(
        RegExp(r'\son[a-z]+\s*=', caseSensitive: false).hasMatch(index),
        isFalse,
      );
      final scripts = RegExp(r'<script\b[^>]*>').allMatches(index).toList();
      expect(scripts, isNotEmpty);
      for (final script in scripts) {
        expect(script.group(0), contains('src='), reason: script.group(0));
      }
      expect(index, contains('<link rel="stylesheet" href="splash.css">'));
      // splash.js is loaded before Flutter and without async, so its
      // listener is in place before the first frame.
      expect(index, contains('<script src="splash.js"></script>'));
      expect(
        index.indexOf('splash.js'),
        lessThan(index.indexOf('flutter_bootstrap.js')),
      );
    });
  });
}
