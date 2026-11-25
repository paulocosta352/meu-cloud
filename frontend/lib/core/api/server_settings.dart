import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'api_client.dart';
import 'api_exception.dart';

/// Guarda o endereço do servidor escolhido no login.
class ServerStorage {
  ServerStorage([FlutterSecureStorage? storage])
    : _storage = storage ?? const FlutterSecureStorage();

  static const _key = 'server_url';
  final FlutterSecureStorage _storage;

  Future<String?> read() => _storage.read(key: _key);

  Future<void> save(String url) => _storage.write(key: _key, value: url);
}

/// Endereço do servidor a que a app se liga (cada cliente tem o seu servidor).
class ServerSettings {
  ServerSettings(this._api, this._storage);

  final ApiClient _api;
  final ServerStorage _storage;

  String get current => _api.baseUrl;

  /// Ao abrir a app: usa o endereço guardado, se existir.
  Future<void> load() async {
    final saved = await _storage.read();
    if (saved != null && saved.isNotEmpty) _api.baseUrl = saved;
  }

  /// Converte o que o utilizador escreveu num endereço completo, ou `null` se for inválido.
  /// Ex.: "100.116.60.28:3000/" -> "http://100.116.60.28:3000".
  static String? normalize(String input) {
    var text = input.trim();
    if (text.isEmpty) return null;
    if (!text.contains('://')) text = 'http://$text';
    while (text.endsWith('/')) {
      text = text.substring(0, text.length - 1);
    }
    final uri = Uri.tryParse(text);
    if (uri == null ||
        !(uri.scheme == 'http' || uri.scheme == 'https') ||
        uri.host.isEmpty) {
      return null;
    }
    return text;
  }

  /// Muda para [url] (já normalizado) se o servidor responder; senão volta ao anterior.
  Future<void> connect(String url) async {
    if (url == _api.baseUrl) return;
    final previous = _api.baseUrl;
    _api.baseUrl = url;
    try {
      await _api.get('/health');
    } on ApiException catch (e) {
      // 503 = servidor ligado mas com o disco indisponível: o endereço está certo.
      if (e.statusCode == null) {
        _api.baseUrl = previous;
        rethrow;
      }
    }
    await _storage.save(url);
  }
}
