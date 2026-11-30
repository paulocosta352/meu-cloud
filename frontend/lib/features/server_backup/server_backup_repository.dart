import 'dart:convert';

import '../../core/api/api_client.dart';

/// Tipo de destino do backup.
enum ServerBackupKind { s3, folder, sftp }

ServerBackupKind _kind(Object? v) => switch (v) {
  's3' => ServerBackupKind.s3,
  'sftp' => ServerBackupKind.sftp,
  _ => ServerBackupKind.folder,
};

/// Um backup (uma "fotografia" de tudo num momento).
class ServerSnapshot {
  const ServerSnapshot(this.id, this.createdAt, this.files, this.bytes);

  factory ServerSnapshot.fromJson(Map<String, dynamic> j) => ServerSnapshot(
    j['id'] as String,
    DateTime.parse(j['createdAt'] as String),
    (j['files'] as num).toInt(),
    (j['bytes'] as num).toInt(),
  );

  final String id;
  final DateTime createdAt;
  final int files;
  final int bytes;
}

/// Um destino de backup (sem segredos: esses nunca saem do servidor).
class ServerBackupTarget {
  const ServerBackupTarget({
    required this.id,
    required this.name,
    required this.kind,
    required this.settings,
    required this.scheduleHour,
    required this.keep,
    required this.snapshots,
    this.lastRunAt,
    this.lastSuccessAt,
    this.lastError,
    this.lastSnapshot,
  });

  factory ServerBackupTarget.fromJson(Map<String, dynamic> j) =>
      ServerBackupTarget(
        id: (j['id'] as num).toInt(),
        name: j['name'] as String,
        kind: _kind(j['kind']),
        settings: (j['settings'] as Map).cast<String, dynamic>(),
        scheduleHour: (j['scheduleHour'] as num?)?.toInt(),
        keep: (j['keep'] as num).toInt(),
        snapshots: (j['snapshots'] as num).toInt(),
        lastRunAt: _date(j['lastRunAt']),
        lastSuccessAt: _date(j['lastSuccessAt']),
        lastError: j['lastError'] as String?,
        lastSnapshot: j['lastSnapshot'] == null
            ? null
            : ServerSnapshot.fromJson(
                (j['lastSnapshot'] as Map).cast<String, dynamic>(),
              ),
      );

  final int id;
  final String name;
  final ServerBackupKind kind;
  final Map<String, dynamic> settings;

  /// Hora do backup diário; `null` = só à mão.
  final int? scheduleHour;
  final int keep;
  final int snapshots;
  final DateTime? lastRunAt;
  final DateTime? lastSuccessAt;
  final String? lastError;
  final ServerSnapshot? lastSnapshot;

  /// Onde fica, numa linha (ex.: "bucket/pasta" ou "sftp://host/pasta").
  String get where => switch (kind) {
    ServerBackupKind.s3 => [
      settings['bucket'],
      if ((settings['prefix'] as String? ?? '').isNotEmpty) settings['prefix'],
    ].join('/'),
    ServerBackupKind.folder => settings['path'] as String? ?? '',
    ServerBackupKind.sftp =>
      'sftp://${settings['username']}@${settings['host']}/${settings['path'] ?? ''}',
  };
}

DateTime? _date(Object? v) => v == null ? null : DateTime.parse(v as String);

/// O que está a decorrer (backup ou restauro).
class ServerBackupJob {
  const ServerBackupJob({
    required this.targetId,
    required this.restore,
    required this.phase,
    required this.filesTotal,
    required this.filesDone,
    required this.bytesTotal,
    required this.bytesDone,
    required this.bytesUploaded,
  });

  factory ServerBackupJob.fromJson(Map<String, dynamic> j) => ServerBackupJob(
    targetId: (j['targetId'] as num).toInt(),
    restore: j['kind'] == 'restore',
    phase: j['phase'] as String,
    filesTotal: (j['filesTotal'] as num).toInt(),
    filesDone: (j['filesDone'] as num).toInt(),
    bytesTotal: (j['bytesTotal'] as num).toInt(),
    bytesDone: (j['bytesDone'] as num).toInt(),
    bytesUploaded: (j['bytesUploaded'] as num).toInt(),
  );

  final int targetId;
  final bool restore;

  /// connecting, scanning, uploading, database, finishing, restoring.
  final String phase;
  final int filesTotal;
  final int filesDone;
  final int bytesTotal;
  final int bytesDone;
  final int bytesUploaded;

  /// 0..1, ou `null` enquanto ainda não se sabe o total.
  double? get progress => bytesTotal <= 0 ? null : bytesDone / bytesTotal;
}

/// Como acabou o último trabalho.
class ServerBackupResult {
  const ServerBackupResult({
    required this.targetId,
    required this.restore,
    required this.ok,
    required this.finishedAt,
    this.error,
    this.restored = 0,
    this.unchanged = 0,
    this.renamed = 0,
  });

  factory ServerBackupResult.fromJson(Map<String, dynamic> j) {
    final r = (j['restore'] as Map?)?.cast<String, dynamic>();
    int n(String k) => (r?[k] as num?)?.toInt() ?? 0;
    return ServerBackupResult(
      targetId: (j['targetId'] as num).toInt(),
      restore: j['kind'] == 'restore',
      ok: j['ok'] == true,
      finishedAt: DateTime.parse(j['finishedAt'] as String),
      error: j['error'] as String?,
      restored: n('restored'),
      unchanged: n('unchanged'),
      renamed: n('renamed'),
    );
  }

  final int targetId;
  final bool restore;
  final bool ok;
  final DateTime finishedAt;
  final String? error;
  final int restored;
  final int unchanged;
  final int renamed;
}

/// Um ficheiro ou pasta dentro de um backup.
class ServerBackupItem {
  const ServerBackupItem(this.name, this.path, this.folder, this.size);

  final String name;
  final String path;
  final bool folder;
  final int size;
}

/// Resultado de "Verificar".
class ServerBackupVerify {
  const ServerBackupVerify(
    this.chunks,
    this.missing,
    this.checked,
    this.damaged,
  );

  final int chunks;
  final int missing;
  final int checked;
  final int damaged;

  bool get ok => missing == 0 && damaged == 0;
}

/// Backup do servidor para fora (só o admin).
class ServerBackupRepository {
  ServerBackupRepository(this._api);

  final ApiClient _api;
  static const _base = '/admin/backup';

  Future<List<ServerBackupTarget>> targets() async {
    final data = await _api.get('$_base/targets');
    return [
      for (final t in data['targets'] as List)
        ServerBackupTarget.fromJson((t as Map).cast<String, dynamic>()),
    ];
  }

  Future<({ServerBackupJob? job, ServerBackupResult? last})> status() async {
    final data = await _api.get('$_base/status');
    final job = data['job'] as Map?;
    final last = data['last'] as Map?;
    return (
      job: job == null
          ? null
          : ServerBackupJob.fromJson(job.cast<String, dynamic>()),
      last: last == null
          ? null
          : ServerBackupResult.fromJson(last.cast<String, dynamic>()),
    );
  }

  /// Junta um destino. `existing` = já lá havia um backup (servidor reinstalado).
  Future<({ServerBackupTarget target, bool existing})> create({
    required String name,
    required ServerBackupKind kind,
    required Map<String, dynamic> settings,
    Map<String, String> secrets = const {},
    required String password,
    int? scheduleHour,
    int keep = 30,
  }) async {
    final data = await _api.post(
      '$_base/targets',
      data: {
        'name': name,
        'kind': kind.name,
        'settings': settings,
        'secrets': secrets,
        'password': password,
        'scheduleHour': scheduleHour,
        'keep': keep,
      },
    );
    return (
      target: ServerBackupTarget.fromJson(
        (data['target'] as Map).cast<String, dynamic>(),
      ),
      existing: data['existing'] == true,
    );
  }

  Future<ServerBackupTarget> update(
    int id, {
    String? name,
    int? scheduleHour,
    bool manualOnly = false,
    int? keep,
  }) async => ServerBackupTarget.fromJson(
    await _api.patch(
      '$_base/targets/$id',
      data: {
        'name': ?name,
        if (manualOnly) 'scheduleHour': null else 'scheduleHour': ?scheduleHour,
        'keep': ?keep,
      },
    ),
  );

  Future<void> remove(int id) => _api.delete('$_base/targets/$id');

  Future<void> run(int id) => _api.post('$_base/targets/$id/run');

  /// O kit de recuperação do destino (nome do ficheiro e o JSON já formatado). Pede a
  /// password da conta porque leva as chaves de acesso ao destino.
  Future<({String fileName, String json})> recoveryKit(
    int id,
    String currentPassword,
  ) async {
    final d = await _api.post(
      '$_base/targets/$id/recovery-kit',
      data: {'currentPassword': currentPassword},
    );
    return (
      fileName: d['fileName'] as String,
      json: const JsonEncoder.withIndent('  ').convert(d['kit']),
    );
  }

  Future<ServerBackupVerify> verify(int id) async {
    final d = await _api.post('$_base/targets/$id/verify');
    int n(String k) => (d[k] as num).toInt();
    return ServerBackupVerify(
      n('chunks'),
      n('missing'),
      n('checked'),
      n('damaged'),
    );
  }

  Future<List<ServerSnapshot>> snapshots(int id) async {
    final data = await _api.get('$_base/targets/$id/snapshots');
    return [
      for (final s in data['snapshots'] as List)
        ServerSnapshot.fromJson((s as Map).cast<String, dynamic>()),
    ];
  }

  Future<List<ServerBackupItem>> browse(
    int id,
    String snapshot,
    String path,
  ) async {
    final data = await _api.get(
      '$_base/targets/$id/snapshots/$snapshot/browse',
      query: {'path': path},
    );
    return [
      for (final raw in data['items'] as List)
        if (raw case final Map i)
          ServerBackupItem(
            i['name'] as String,
            i['path'] as String,
            i['folder'] == true,
            (i['size'] as num).toInt(),
          ),
    ];
  }

  Future<void> restore(int id, String snapshot, String path) => _api.post(
    '$_base/targets/$id/snapshots/$snapshot/restore',
    data: {'path': path},
  );
}
