import 'package:flutter/foundation.dart' show ValueNotifier, kIsWeb;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../../core/platform/browser_storage.dart';

/// Stores, on this device, that the welcome tutorial has been seen (like the
/// theme: localStorage on the web, secure storage on mobile).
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

/// Whether the tutorial has been seen on this device (`true`) or not yet (`false`).
class OnboardingSettings extends ValueNotifier<bool> {
  OnboardingSettings([this._storage]) : super(false);

  final OnboardingStorage? _storage;

  Future<void> load() async {
    value = await _storage?.read() ?? false;
  }

  /// Seen (or skipped): won't show again on its own.
  Future<void> markSeen() async {
    value = true;
    await _storage?.save();
  }
}
