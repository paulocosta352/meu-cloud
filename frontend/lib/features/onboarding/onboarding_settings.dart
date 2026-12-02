import 'package:flutter/foundation.dart' show ValueNotifier, kIsWeb;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../../core/platform/browser_storage.dart';

/// Guarda, neste aparelho, que o tutorial de boas-vindas já foi visto (como o
/// tema: localStorage na web, armazenamento seguro no telemóvel).
class OnboardingStorage {
  OnboardingStorage([FlutterSecureStorage? storage, bool? useBrowserStorage])
    : _storage = storage ?? const FlutterSecureStorage(),
      _browser = useBrowserStorage ?? kIsWeb;

  static const _key = 'onboarding_seen';
  final FlutterSecureStorage _storage;
  final bool _browser;

  Future<bool> read() async =>
      (_browser ? browserStorageRead(_key) : await _storage.read(key: _key)) ==
      'yes';

  Future<void> save() async => _browser
      ? browserStorageWrite(_key, 'yes')
      : _storage.write(key: _key, value: 'yes');
}

/// O tutorial já foi visto neste aparelho (`true`) ou ainda não (`false`).
class OnboardingSettings extends ValueNotifier<bool> {
  OnboardingSettings([this._storage]) : super(false);

  final OnboardingStorage? _storage;

  Future<void> load() async {
    value = await _storage?.read() ?? false;
  }

  /// Visto (ou saltado): não volta a aparecer sozinho.
  Future<void> markSeen() async {
    value = true;
    await _storage?.save();
  }
}
