import '../../core/api/api_client.dart';
import '../../core/api/api_exception.dart';
import '../legal/legal.dart';

/// Em que ponto está a configuração inicial do servidor.
class SetupStatus {
  const SetupStatus({required this.needsStorage, required this.needsAdmin});

  final bool needsStorage;
  final bool needsAdmin;
}

/// Um disco onde se pode guardar a cloud (espelha a API).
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

/// O assistente inicial do servidor: código, disco e administrador.
class SetupRepository {
  SetupRepository(this._api);

  final ApiClient _api;

  /// O código mostrado na janela do servidor (guardado depois de confirmado).
  String? _code;

  Map<String, String> get _headers => {'x-setup-code': _code ?? ''};

  /// `null` = o servidor já está configurado (ou é uma versão sem assistente).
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

  /// Escolhe a pasta. Devolve se ainda falta criar o administrador e se já lá havia uma
  /// cloud (reinstalação: os ficheiros e contas continuam).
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

  /// Texto da Licença ou dos Termos (o assistente também os serve).
  Future<String> legalText(LegalDoc doc, String lang) =>
      loadLegal(_api, doc, lang);

  /// Cria o administrador. Devolve `{token, user}` (a sessão já começa).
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
