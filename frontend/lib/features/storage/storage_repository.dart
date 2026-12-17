import '../../core/api/api_client.dart';
import '../setup/setup_repository.dart';
import 'storage_status.dart';

/// Storage status and quotas.
class StorageRepository {
  StorageRepository(this._api);

  final ApiClient _api;

  /// With [refresh], the server recomputes the space from scratch instead of using the cache.
  Future<StorageStatus> status({bool refresh = false}) async =>
      StorageStatus.fromJson(
        await _api.get('/storage', query: {if (refresh) 'refresh': 'true'}),
      );

  /// Quota for the whole cloud (admin). `null` = unlimited.
  Future<void> setCloudQuota(int? bytes) async {
    await _api.put('/admin/storage/quota', data: {'quotaBytes': bytes});
  }

  /// Quota for a user's personal space (admin). `null` = unlimited.
  Future<void> setUserQuota(int userId, int? bytes) async {
    await _api.put('/users/$userId/quota', data: {'quotaBytes': bytes});
  }

  /// Disks the cloud can be placed on (admin).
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

  /// Starts moving the cloud to [path] (runs on the server; track it with [migration]).
  Future<MigrationStatus> startMigration(String path) async =>
      MigrationStatus.fromJson(
        await _api.post('/admin/storage/migration', data: {'path': path}),
      );

  Future<void> cancelMigration() => _api.delete('/admin/storage/migration');

  Future<void> dismissMigration() =>
      _api.post('/admin/storage/migration/dismiss');
}

/// Available disks and where the cloud currently is.
class MigrationDisks {
  const MigrationDisks({
    required this.current,
    required this.fixedByEnv,
    required this.disks,
  });

  final String current;

  /// The disk is set in STORAGE_DIR (.env/Docker): change it there, not in the app.
  final bool fixedByEnv;
  final List<SetupDisk> disks;
}

/// Disk migration progress (mirrors the API).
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

  /// Where the old copy from the last migration was left.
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
