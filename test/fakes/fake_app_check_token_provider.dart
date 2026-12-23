import 'package:ketoclub/services/account/app_check_token_provider.dart';

/// An [AppCheckTokenProvider] that answers [answer], null by default
/// (architecture.md D52).
final class FakeAppCheckTokenProvider implements AppCheckTokenProvider {
  /// A provider answering [answer].
  new({this.answer});

  /// What [token] answers; set it between calls to change the answer.
  String? answer;

  /// How many times a token was asked for.
  int calls = 0;

  @override
  Future<String?> token() async {
    calls++;
    return answer;
  }
}
