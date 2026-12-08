import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/l10n/generated/app_localizations_en.dart';
import 'package:ketoclub/l10n/generated/app_localizations_he.dart';
import 'package:ketoclub/models/venue.dart';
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

    test('a website by its host, a platform by its reference', () {
      expect(menuName(_site, _en), 'cafe-noir.co.il');
      expect(menuName(_wolt, _en), 'inventa');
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
        'Haifa',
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

  group('menuSourceLine', () {
    test('joins the label and the time, or shows the time alone', () {
      expect(menuSourceLine('Wolt', 'just now', _en), 'Wolt · just now');
      expect(menuSourceLine(null, 'just now', _en), 'just now');
    });
  });
}
