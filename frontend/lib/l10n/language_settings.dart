import 'package:flutter/foundation.dart' show ValueNotifier, kIsWeb;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../core/platform/browser_storage.dart';

/// Guarda a língua escolhida em "A minha conta" (como o token: localStorage na web).
class LanguageStorage {
  LanguageStorage([FlutterSecureStorage? storage, bool? useBrowserStorage])
    : _storage = storage ?? const FlutterSecureStorage(),
      _browser = useBrowserStorage ?? kIsWeb;

  static const _key = 'language';
  final FlutterSecureStorage _storage;
  final bool _browser;

  Future<String?> read() async =>
      _browser ? browserStorageRead(_key) : _storage.read(key: _key);

  Future<void> save(String? code) async {
    if (code == null) {
      _browser ? browserStorageDelete(_key) : await _storage.delete(key: _key);
    } else {
      _browser
          ? browserStorageWrite(_key, code)
          : await _storage.write(key: _key, value: code);
    }
  }
}

/// A língua escolhida pela pessoa; `null` = a do dispositivo (por defeito).
class LanguageSettings extends ValueNotifier<String?> {
  LanguageSettings([this._storage]) : super(null);

  final LanguageStorage? _storage;

  Future<void> load() async {
    value = await _storage?.read();
  }

  Future<void> choose(String? code) async {
    value = code;
    await _storage?.save(code);
  }
}
