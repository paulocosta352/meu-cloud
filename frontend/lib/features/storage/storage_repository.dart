import '../../core/api/api_client.dart';
import '../setup/setup_repository.dart';
import 'storage_status.dart';

/// Estado do armazenamento e quotas.
class StorageRepository {
  StorageRepository(this._api);

  final ApiClient _api;

  /// Com [refresh], o servidor recalcula o espaço de raiz em vez de usar a cache.
  Future<StorageStatus> status({bool refresh = false}) async =>
      StorageStatus.fromJson(
        await _api.get('/storage', query: {if (refresh) 'refresh': 'true'}),
      );

  /// Quota da cloud inteira (admin). `null` = sem limite.
  Future<void> setCloudQuota(int? bytes) async {
    await _api.put('/admin/storage/quota', data: {'quotaBytes': bytes});
  }

  /// Quota do espaço pessoal de um utilizador (admin). `null` = sem limite.
  Future<void> setUserQuota(int userId, int? bytes) async {
    await _api.put('/users/$userId/quota', data: {'quotaBytes': bytes});
  }

  /// Discos onde se pode pôr a cloud (admin).
  Future<MigrationDisks> disks() async {
    final data = await _api.get('/admin/storage/disks');
    return MigrationDisks(
      current: data['current'] as String,
      fixedByEnv: data['fixedByEnv'] == true,
      disks: [
        for (final d in data['disks'] as List)
          SetupDisk.fromJson(d as Map<String, dynamic>),
      ],
    );
  }

  Future<MigrationStatus> migration() async =>
      MigrationStatus.fromJson(await _api.get('/admin/storage/migration'));

  /// Começa a mudar a cloud para [path] (corre no servidor; acompanhar com [migration]).
  Future<MigrationStatus> startMigration(String path) async =>
      MigrationStatus.fromJson(
        await _api.post('/admin/storage/migration', data: {'path': path}),
      );

  Future<void> cancelMigration() => _api.delete('/admin/storage/migration');

  Future<void> dismissMigration() =>
      _api.post('/admin/storage/migration/dismiss');
}

/// Discos disponíveis e onde está a cloud agora.
class MigrationDisks {
  const MigrationDisks({
    required this.current,
    required this.fixedByEnv,
    required this.disks,
  });

  final String current;

  /// O disco está no STORAGE_DIR (.env/Docker): muda-se lá, não na app.
  final bool fixedByEnv;
  final List<SetupDisk> disks;
}

/// Como vai a mudança de disco (espelha a API).
class MigrationStatus {
  const MigrationStatus({
    required this.state,
    this.from,
    this.to,
    this.totalBytes = 0,
    this.copiedBytes = 0,
    this.totalFiles = 0,
    this.copiedFiles = 0,
    this.current,
    this.error,
    this.previous,
  });

  /// idle, copying, verifying, done, failed.
  final String state;
  final String? from;
  final String? to;
  final int totalBytes;
  final int copiedBytes;
  final int totalFiles;
  final int copiedFiles;
  final String? current;
  final String? error;

  /// Onde ficou a cópia antiga da última mudança.
  final String? previous;

  bool get running => state == 'copying' || state == 'verifying';

  double? get fraction => totalBytes > 0 ? copiedBytes / totalBytes : null;

  factory MigrationStatus.fromJson(Map<String, dynamic> j) => MigrationStatus(
    state: j['state'] as String? ?? 'idle',
    from: j['from'] as String?,
    to: j['to'] as String?,
    totalBytes: (j['totalBytes'] as num?)?.toInt() ?? 0,
    copiedBytes: (j['copiedBytes'] as num?)?.toInt() ?? 0,
    totalFiles: (j['totalFiles'] as num?)?.toInt() ?? 0,
    copiedFiles: (j['copiedFiles'] as num?)?.toInt() ?? 0,
    current: j['current'] as String?,
    error: j['error'] as String?,
    previous: (j['previous'] as Map<String, dynamic>?)?['path'] as String?,
  );
}
