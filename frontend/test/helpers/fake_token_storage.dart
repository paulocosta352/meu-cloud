import 'package:meu_cloud/features/auth/token_storage.dart';

/// TokenStorage em memória.
class FakeTokenStorage implements TokenStorage {
  FakeTokenStorage([this.token]);

  String? token;
  int clearCalls = 0;

  @override
  Future<String?> read() async => token;

  @override
  Future<void> save(String token) async => this.token = token;

  @override
  Future<void> clear() async {
    clearCalls++;
    token = null;
  }
}
