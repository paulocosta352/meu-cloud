import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../../core/platform/browser_storage.dart';

/// Guarda o token de sessão.
///
/// - Telemóvel: encriptado (Keystore no Android, Keychain no iOS).
/// - Browser: `localStorage`. O flutter_secure_storage na web precisa da WebCrypto,
///   que o browser só dá em HTTPS ou localhost — em `http://<ip>` o login falhava.
///   E na web essa "encriptação" guardava a chave ao lado do token, por isso a
///   proteção real é a mesma.
class TokenStorage {
  TokenStorage([FlutterSecureStorage? storage, bool? useBrowserStorage])
    : _storage = storage ?? const FlutterSecureStorage(),
      _browser = useBrowserStorage ?? kIsWeb;

  static const _key = 'auth_token';
  final FlutterSecureStorage _storage;
  final bool _browser;

  Future<String?> read() async =>
      _browser ? browserStorageRead(_key) : _storage.read(key: _key);

  Future<void> save(String token) async => _browser
      ? browserStorageWrite(_key, token)
      : _storage.write(key: _key, value: token);

  Future<void> clear() async =>
      _browser ? browserStorageDelete(_key) : _storage.delete(key: _key);
}
