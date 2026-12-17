import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'api_client.dart';
import 'api_exception.dart';

/// Stores the server address chosen at login.
class ServerStorage {
  ServerStorage([FlutterSecureStorage? storage])
    : _storage = storage ?? const FlutterSecureStorage();

  static const _key = 'server_url';
  final FlutterSecureStorage _storage;

  Future<String?> read() => _storage.read(key: _key);

  Future<void> save(String url) => _storage.write(key: _key, value: url);
}

/// Address of the server the app connects to (each client has its own server).
class ServerSettings {
  ServerSettings(this._api, this._storage);

  final ApiClient _api;
  final ServerStorage _storage;

  String get current => _api.baseUrl;

  /// On app start: uses the saved address, if any.
  Future<void> load() async {
    final saved = await _storage.read();
    if (saved != null && saved.isNotEmpty) _api.baseUrl = saved;
  }

  /// Turns what the user typed into a full address, or `null` if invalid.
  /// E.g. "100.116.60.28:3000/" -> "http://100.116.60.28:3000".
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

  /// Switches to [url] (already normalized) if the server responds; otherwise reverts.
  Future<void> connect(String url) async {
    if (url == _api.baseUrl) return;
    final previous = _api.baseUrl;
    _api.baseUrl = url;
    try {
      await _api.get('/health');
    } on ApiException catch (e) {
      // 503 = server is up but its disk is unavailable: the address is correct.
      if (e.statusCode == null) {
        _api.baseUrl = previous;
        rethrow;
      }
    }
    await _storage.save(url);
  }
}
