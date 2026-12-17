import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../../core/platform/browser_storage.dart';

/// Stores the session token.
///
/// - Mobile: encrypted (Keystore on Android, Keychain on iOS).
/// - Browser: `localStorage`. flutter_secure_storage on the web needs WebCrypto,
///   which browsers only expose over HTTPS or localhost — on `http://<ip>` login failed.
///   And on the web that "encryption" stored the key next to the token, so the
///   real protection is the same.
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
