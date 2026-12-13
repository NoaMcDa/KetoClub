import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/services/account/firebase_config.dart';

const Map<String, String> _required = <String, String>{
  'KETOCLUB_FIREBASE_API_KEY': 'key',
  'KETOCLUB_FIREBASE_APP_ID': '1:2:web:3',
  'KETOCLUB_FIREBASE_SENDER_ID': '2',
  'KETOCLUB_FIREBASE_PROJECT_ID': 'ketoclub-test',
};

void main() {
  group('FirebaseConfig.tryFrom', () {
    test('reads the four required values and the optional ones', () {
      final config = FirebaseConfig.tryFrom(<String, String>{
        ..._required,
        'KETOCLUB_FIREBASE_AUTH_DOMAIN': ' ketoclub-test.firebaseapp.com ',
        'KETOCLUB_GOOGLE_SERVER_CLIENT_ID': 'web-client',
        'KETOCLUB_GOOGLE_CLIENT_ID': '',
      })!;

      expect(config.apiKey, 'key');
      expect(config.appId, '1:2:web:3');
      expect(config.messagingSenderId, '2');
      expect(config.projectId, 'ketoclub-test');
      expect(config.authDomain, 'ketoclub-test.firebaseapp.com');
      expect(config.googleServerClientId, 'web-client');
      expect(config.googleClientId, isNull);
      expect(config.iosBundleId, isNull);
    });

    test('answers null when any required value is missing or blank', () {
      expect(FirebaseConfig.tryFrom(const <String, String>{}), isNull);
      for (final name in _required.keys) {
        expect(
          FirebaseConfig.tryFrom(<String, String>{..._required, name: '  '}),
          isNull,
          reason: name,
        );
      }
    });

    test('never prints the API key', () {
      final config = FirebaseConfig.tryFrom(_required)!;

      expect(config.toString(), isNot(contains('key')));
      expect(config.toString(), contains('ketoclub-test'));
    });
  });
}
