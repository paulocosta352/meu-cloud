import 'package:flutter/foundation.dart' show ValueNotifier, kIsWeb;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:material_ui/material_ui.dart' show ThemeMode;

import '../core/platform/browser_storage.dart';

/// Guarda o tema escolhido em "A minha conta" (como a língua: localStorage na
/// web). Guarda `'light'` ou `'dark'`; sem nada guardado = o do dispositivo.
class ThemeStorage {
  ThemeStorage([FlutterSecureStorage? storage, bool? useBrowserStorage])
    : _storage = storage ?? const FlutterSecureStorage(),
      _browser = useBrowserStorage ?? kIsWeb;

  static const _key = 'theme';
  final FlutterSecureStorage _storage;
  final bool _browser;

  Future<String?> read() async =>
      _browser ? browserStorageRead(_key) : _storage.read(key: _key);

  Future<void> save(String? value) async {
    if (value == null) {
      _browser ? browserStorageDelete(_key) : await _storage.delete(key: _key);
    } else {
      _browser
          ? browserStorageWrite(_key, value)
          : await _storage.write(key: _key, value: value);
    }
  }
}

/// O tema escolhido pela pessoa; [ThemeMode.system] = o do dispositivo.
class ThemeSettings extends ValueNotifier<ThemeMode> {
  ThemeSettings([this._storage]) : super(ThemeMode.system);

  final ThemeStorage? _storage;

  Future<void> load() async {
    value = switch (await _storage?.read()) {
      'light' => ThemeMode.light,
      'dark' => ThemeMode.dark,
      _ => ThemeMode.system, // nada guardado ou valor desconhecido
    };
  }

  Future<void> choose(ThemeMode mode) async {
    value = mode;
    await _storage?.save(switch (mode) {
      ThemeMode.light => 'light',
      ThemeMode.dark => 'dark',
      ThemeMode.system => null,
    });
  }
}
