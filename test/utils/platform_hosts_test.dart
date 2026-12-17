import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/utils/platform_hosts.dart';

void main() {
  group('isPlatformLink (issue #603)', () {
    test('is true on each platform host and its subdomains', () {
      for (final url in <String>[
        'https://wolt.com/he/isr/tel-aviv/restaurant/x',
        'https://wolt.app.link/x',
        'https://www.10bis.co.il/next/restaurants/menu/delivery/1',
        'https://pay.tabit.cloud/x',
        'https://tabitisrael.co.il/tabit-order?siteName=x',
        'https://www.tabitorder.co.il/',
        'https://tabit.us/tabit-order?orgName=x',
        'https://ontopo.com/api/venue_search',
        'https://ontopo.co.il/en/x/menu',
      ]) {
        expect(isPlatformLink(Uri.parse(url)), isTrue, reason: url);
      }
    });

    test('ignores case and one trailing dot', () {
      expect(isPlatformLink(Uri.parse('https://CDN.Wolt.com./m.pdf')), isTrue);
    });

    test('is false on a lookalike or a restaurant site', () {
      for (final url in <String>[
        'https://notwolt.com/m.pdf',
        'https://wolt.com.example/menu',
        'https://10bis.co.il.example/',
        'https://cafe-noir.example/wolt.com/menu',
      ]) {
        expect(isPlatformLink(Uri.parse(url)), isFalse, reason: url);
      }
    });

    test('names Wolt, 10bis, Tabit and Ontopo, and nothing else', () {
      expect(platformHosts.toSet(), <String>{
        'wolt.com',
        'wolt.app.link',
        '10bis.co.il',
        'tabit.cloud',
        'tabitisrael.co.il',
        'tabitorder.co.il',
        'tabit.us',
        'ontopo.com',
        'ontopo.co.il',
      });
    });
  });
}
