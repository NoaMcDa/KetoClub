// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/l10n/generated/app_localizations_en.dart';
import 'package:ketoclub/l10n/generated/app_localizations_he.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/utils/direction_isolate.dart';
import 'package:ketoclub/utils/menu_name.dart';
import 'package:ketoclub/widgets/menu_name_copy.dart';

final AppLocalizations _en = AppLocalizationsEn();
final AppLocalizations _he = AppLocalizationsHe();

const VenueRef _scan = VenueRef(source: MenuSource.scan, platformId: 'ab12');
const VenueRef _wolt = VenueRef(source: MenuSource.wolt, platformId: 'inventa');
const VenueRef _site = VenueRef(
  source: MenuSource.website,
  platformId: 'https://cafe-noir.co.il/menu',
);

/// A seeded website menu as a map pin opens it, by its place (issue #722).
const VenueRef _placeSite = VenueRef(
  source: MenuSource.website,
  platformId: 'place/overture:0b5e1c',
);

/// A scan as a map pin opens it, by an OpenStreetMap place (issue #722).
const VenueRef _placeScan = VenueRef(
  source: MenuSource.scan,
  platformId: 'place/osm:node/42',
);

/// An invented Hebrew city with a hyphen, as the rename dialog takes one.
const String _hebrewCity = 'גבעת אורן-צפון';

/// Where [part] is drawn inside the one-line text [whole] on screen.
Rect _drawnAt(WidgetTester tester, String whole, String part) {
  final paragraph = tester.renderObject<RenderParagraph>(find.text(whole));
  final start = whole.indexOf(part);
  expect(start, isNot(-1), reason: '"$part" is not in "$whole"');
  final boxes = paragraph.getBoxesForSelection(
    TextSelection(baseOffset: start, extentOffset: start + part.length),
  );
  return boxes
      .map((box) => box.toRect())
      .reduce((a, b) => a.expandToInclude(b));
}

/// Draws [line] alone, in a line of [direction].
Future<void> _draw(WidgetTester tester, String line, TextDirection direction) =>
    tester.pumpWidget(
      Directionality(
        textDirection: direction,
        child: Center(child: Text(line)),
      ),
    );

void main() {
  group('menuName (issue #609)', () {
    test('a non-blank name wins on every source', () {
      for (final ref in [_scan, _wolt, _site]) {
        expect(
          menuName(ref, _en, name: 'Café Noam', firstDishNames: ['A']),
          'Café Noam',
        );
      }
    });

    test('an unnamed scan or paste is called by its first dishes', () {
      expect(
        menuName(
          _scan,
          _en,
          name: '  ',
          firstDishNames: ['Steak', 'Salad'],
          dishCount: 7,
        ),
        'Steak, Salad…',
      );
    });

    test('with no dishes, by what its origin is called', () {
      expect(menuName(_scan, _en, origin: ScanOrigin.pages), _en.sourceScanned);
      expect(menuName(_scan, _en, origin: ScanOrigin.paste), _en.sourcePasted);
      expect(menuName(_scan, _en), _en.sourceScanOrPaste);
    });

    test('a website by its host, a platform by its reference: a Wolt slug '
        'in words (#695), a 10bis id as it is', () {
      expect(menuName(_site, _en), 'cafe-noir.co.il');
      expect(menuName(_wolt, _en), 'Inventa');
      expect(
        menuName(
          const VenueRef(
            source: MenuSource.wolt,
            platformId: 'bon-bon-hertzliya',
          ),
          _en,
        ),
        'Bon Bon Hertzliya',
      );
      expect(
        menuName(
          const VenueRef(source: MenuSource.tenbis, platformId: '12'),
          _en,
        ),
        '12',
      );
    });
  });

  group('scanSourceName (issue #609)', () {
    test('a scan reads Scanned menu, never Pasted menu', () {
      expect(scanSourceName(ScanOrigin.pages, _en), 'Scanned menu');
      expect(scanSourceName(ScanOrigin.paste, _en), 'Pasted menu');
      expect(scanSourceName(ScanOrigin.unknown, _en), 'Scanned or pasted menu');
    });

    test('the three read apart in Hebrew too', () {
      final names = {
        for (final origin in ScanOrigin.values) scanSourceName(origin, _he),
      };
      expect(names, hasLength(3));
      expect(scanSourceName(ScanOrigin.pages, _he), _he.sourceScanned);
    });
  });

  group('menuSourceName', () {
    test('names each platform by its brand and a website by its host', () {
      expect(menuSourceName(_wolt, _en), 'Wolt');
      expect(
        menuSourceName(
          const VenueRef(source: MenuSource.tenbis, platformId: '1'),
          _en,
        ),
        '10bis',
      );
      expect(menuSourceName(_site, _en), 'cafe-noir.co.il');
      expect(
        menuSourceName(_scan, _en, origin: ScanOrigin.pages),
        _en.sourceScanned,
      );
    });
  });

  group('menuSourceLabel (issue #609)', () {
    test('a named menu is labelled with its source and city', () {
      expect(
        menuSourceLabel(_wolt, _en, title: 'Inventa', city: 'Tel Aviv'),
        _en.sourceWithCity('Wolt', 'Tel Aviv'),
      );
      expect(
        menuSourceLabel(_site, _en, title: 'Café Noir'),
        'cafe-noir.co.il',
      );
    });

    test('a website named by its host is labelled Restaurant website', () {
      expect(
        menuSourceLabel(_site, _en, title: 'cafe-noir.co.il'),
        _en.sourceWebsite,
      );
    });

    test('a scan named by its source is not labelled with it again', () {
      expect(
        menuSourceLabel(
          _scan,
          _en,
          title: _en.sourcePasted,
          origin: ScanOrigin.paste,
        ),
        isNull,
      );
      expect(
        menuSourceLabel(
          _scan,
          _en,
          title: _en.sourcePasted,
          origin: ScanOrigin.paste,
          city: 'Haifa',
        ),
        directionIsolated('Haifa'),
      );
    });

    test('a scan named by its dishes is labelled with its origin', () {
      expect(
        menuSourceLabel(
          _scan,
          _en,
          title: 'Steak, Salad',
          origin: ScanOrigin.pages,
          city: ' ',
        ),
        _en.sourceScanned,
      );
    });
  });

  group('a menu the map opened by its place (issue #722)', () {
    test('is called by the name given, else as an unnamed pin is, never '
        'by its store key', () {
      for (final ref in [_placeSite, _placeScan]) {
        expect(menuName(ref, _en, name: 'Example grill'), 'Example grill');
        expect(menuName(ref, _en), _en.mapUnnamedRestaurant);
        expect(
          menuName(ref, _en, firstDishNames: ['Steak'], name: ' '),
          _en.mapUnnamedRestaurant,
        );
        expect(menuName(ref, _he), _he.mapUnnamedRestaurant);
      }
    });

    test('a website one is labelled Restaurant website, never its key', () {
      expect(menuSourceName(_placeSite, _en), _en.sourceWebsite);
      expect(menuSourceName(_placeSite, _he), _he.sourceWebsite);
      expect(
        menuSourceLabel(_placeSite, _en, title: 'Example grill'),
        _en.sourceWebsite,
      );
      expect(
        menuSourceLabel(
          _placeSite,
          _en,
          title: 'Example grill',
          city: 'Tel Aviv',
        ),
        _en.sourceWithCity(_en.sourceWebsite, 'Tel Aviv'),
      );
    });

    test('a scanned one keeps the word for its origin', () {
      expect(
        menuSourceName(_placeScan, _en, origin: ScanOrigin.pages),
        _en.sourceScanned,
      );
      expect(
        menuSourceLabel(_placeScan, _en, title: 'Example grill'),
        _en.sourceScanOrPaste,
      );
    });
  });

  group('menuSourceLine', () {
    test('joins the label and the time, or shows the time alone', () {
      expect(menuSourceLine('Wolt', 'just now', _en), 'Wolt · just now');
      expect(menuSourceLine(null, 'just now', _en), 'just now');
    });
  });

  group('a city of the other direction in the source line (issue #638)', () {
    test('the city is direction-isolated, beside a source and alone, in '
        'both languages', () {
      for (final l10n in [_en, _he]) {
        // Act
        final withSource = menuSourceLabel(
          _wolt,
          l10n,
          title: 'Inventa',
          city: _hebrewCity,
        );
        final alone = menuSourceLabel(
          _scan,
          l10n,
          title: l10n.sourcePasted,
          origin: ScanOrigin.paste,
          city: _hebrewCity,
        );

        // Assert
        expect(withSource, 'Wolt · ${directionIsolated(_hebrewCity)}');
        expect(alone, directionIsolated(_hebrewCity));
      }
    });

    testWidgets('unisolated, a Hebrew city in an English line pulls the '
        "age's number to its far side: the defect", (tester) async {
      // Arrange: the line as it was joined before the fix.
      final age = _en.ageMinutes(14);
      final line = '${_en.sourcePasted} · $_hebrewCity · $age';

      // Act
      await _draw(tester, line, TextDirection.ltr);

      // Assert: "14" is drawn before the city, not after it.
      expect(
        _drawnAt(tester, line, '14').right,
        lessThanOrEqualTo(_drawnAt(tester, line, _hebrewCity).left),
      );
    });

    testWidgets('an English line reads label, Hebrew city, age, in that '
        'order, on the menu and on a Recent row', (tester) async {
      // Arrange
      final label = menuSourceLabel(
        _scan,
        _en,
        title: 'Steak, Salad',
        origin: ScanOrigin.paste,
        city: _hebrewCity,
      );
      final ages = [_en.ageMinutes(14), _en.savedOpenedAgo(_en.ageMinutes(14))];

      for (final age in ages) {
        // Act
        final line = menuSourceLine(label, age, _en);
        await _draw(tester, line, TextDirection.ltr);

        // Assert: left to right, each part ends where the next begins.
        final source = _drawnAt(tester, line, _en.sourcePasted);
        final city = _drawnAt(tester, line, _hebrewCity);
        final when = _drawnAt(tester, line, age);
        expect(source.right, lessThanOrEqualTo(city.left), reason: line);
        expect(city.right, lessThanOrEqualTo(when.left), reason: line);
        // The age's own words stay in order, the number among them.
        expect(
          _drawnAt(tester, line, '14').left,
          greaterThanOrEqualTo(when.left),
          reason: line,
        );
      }
    });

    testWidgets('the city alone, a menu named as its source, keeps the age '
        'after it', (tester) async {
      // Arrange
      final age = _en.ageMinutes(14);
      final line = menuSourceLine(
        menuSourceLabel(
          _scan,
          _en,
          title: _en.sourcePasted,
          origin: ScanOrigin.paste,
          city: _hebrewCity,
        ),
        age,
        _en,
      );

      // Act
      await _draw(tester, line, TextDirection.ltr);

      // Assert
      expect(
        _drawnAt(tester, line, _hebrewCity).right,
        lessThanOrEqualTo(_drawnAt(tester, line, '14').left),
      );
    });

    testWidgets('a Hebrew line reads label, Latin city, age from the '
        'right', (tester) async {
      // Arrange
      final age = _he.ageMinutes(14);
      final line = menuSourceLine(
        menuSourceLabel(
          _scan,
          _he,
          title: 'סטייק, סלט',
          origin: ScanOrigin.paste,
          city: 'Oren Hill 2',
        ),
        age,
        _he,
      );

      // Act
      await _draw(tester, line, TextDirection.rtl);

      // Assert: right to left, each part begins where the last one ended.
      final source = _drawnAt(tester, line, _he.sourcePasted);
      final city = _drawnAt(tester, line, 'Oren Hill 2');
      final when = _drawnAt(tester, line, age);
      expect(city.right, lessThanOrEqualTo(source.left));
      expect(when.right, lessThanOrEqualTo(city.left));
    });
  });
}
