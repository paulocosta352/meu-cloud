import '../../core/api/api_client.dart';
import '../../core/api/api_exception.dart';
import '../legal/legal.dart';

/// Where the server's initial setup stands.
class SetupStatus {
  const SetupStatus({required this.needsStorage, required this.needsAdmin});

  final bool needsStorage;
  final bool needsAdmin;
}

/// A disk where the cloud can be stored (mirrors the API).
class SetupDisk {
  const SetupDisk({
    required this.mount,
    required this.suggestedPath,
    required this.totalBytes,
    required this.freeBytes,
    required this.isSystem,
    required this.isNetwork,
    required this.recommended,
  });

  final String mount;
  final String suggestedPath;
  final int totalBytes;
  final int freeBytes;
  final bool isSystem;
  final bool isNetwork;
  final bool recommended;

  factory SetupDisk.fromJson(Map<String, dynamic> j) => SetupDisk(
    mount: j['mount'] as String,
    suggestedPath: j['suggestedPath'] as String,
    totalBytes: (j['totalBytes'] as num).toInt(),
    freeBytes: (j['freeBytes'] as num).toInt(),
    isSystem: j['isSystem'] as bool,
    isNetwork: j['isNetwork'] as bool,
    recommended: j['recommended'] as bool,
  );
}

/// The server's setup wizard: code, disk and administrator.
class SetupRepository {
  SetupRepository(this._api);

  final ApiClient _api;

  /// The code shown in the server window (stored once confirmed).
  String? _code;

  Map<String, String> get _headers => {'x-setup-code': _code ?? ''};

  /// `null` = the server is already set up (or is a version without the wizard).
  Future<SetupStatus?> status() async {
    try {
      final data = await _api.get('/setup/status');
      if (data['setup'] != true) return null;
      return SetupStatus(
        needsStorage: data['needsStorage'] == true,
        needsAdmin: data['needsAdmin'] == true,
      );
    } on ApiException catch (e) {
      if (e.code == 'ROUTE_NOT_FOUND') return null;
      rethrow;
    }
  }

  Future<void> verify(String code) async {
    await _api.post('/setup/verify', data: {'code': code.trim()});
    _code = code.trim();
  }

  Future<List<SetupDisk>> disks() async {
    final data = await _api.get('/setup/disks', headers: _headers);
    return [
      for (final d in data['disks'] as List)
        SetupDisk.fromJson(d as Map<String, dynamic>),
    ];
  }

  /// Chooses the folder. Returns whether the administrator still needs creating and whether a
  /// cloud was already there (reinstall: files and accounts are kept).
  Future<({bool needsAdmin, bool existing})> chooseStorage(String path) async {
    final data = await _api.post(
      '/setup/storage',
      data: {'path': path},
      headers: _headers,
    );
    return (
      needsAdmin: data['needsAdmin'] == true,
      existing: data['existing'] == true,
    );
  }

  /// License or Terms text (the wizard serves them too).
  Future<String> legalText(LegalDoc doc, String lang) =>
      loadLegal(_api, doc, lang);

  /// Creates the administrator. Returns `{token, user}` (the session starts right away).
  Future<Map<String, dynamic>> createAdmin({
    required String username,
    required String password,
    String? email,
  }) => _api.post(
    '/setup/admin',
    data: {
      'username': username.trim(),
      'password': password,
      if (email != null && email.trim().isNotEmpty) 'email': email.trim(),
      'acceptTerms': true,
    },
    headers: _headers,
  );
}
