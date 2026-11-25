import 'package:meu_cloud/core/api/server_settings.dart';

/// ServerStorage em memória.
class FakeServerStorage implements ServerStorage {
  FakeServerStorage([this.url]);

  String? url;

  @override
  Future<String?> read() async => url;

  @override
  Future<void> save(String url) async => this.url = url;
}
