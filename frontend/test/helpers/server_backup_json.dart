/// Um backup (snapshot) de exemplo.
Map<String, dynamic> snapshotJson({
  String id = '2025-03-04T03-00-00-000Z',
  String createdAt = '2025-03-04T03:00:00.000Z',
  int files = 120,
  int bytes = 5 * 1024 * 1024,
}) => {'id': id, 'createdAt': createdAt, 'files': files, 'bytes': bytes};

/// Um destino de backup de exemplo (como o devolve o servidor, sem segredos).
Map<String, dynamic> backupTargetJson({
  int id = 1,
  String name = 'Disco USB',
  String kind = 'folder',
  Map<String, dynamic>? settings,
  int? scheduleHour = 3,
  int keep = 30,
  int snapshots = 2,
  String? lastRunAt = '2025-03-04T03:00:00.000Z',
  String? lastSuccessAt = '2025-03-04T03:05:00.000Z',
  String? lastError,
  Map<String, dynamic>? lastSnapshot,
}) => {
  'id': id,
  'name': name,
  'kind': kind,
  'settings': settings ?? {'path': '/mnt/usb/backup'},
  'scheduleHour': scheduleHour,
  'keep': keep,
  'createdAt': '2025-01-01T00:00:00.000Z',
  'lastRunAt': lastRunAt,
  'lastSuccessAt': lastSuccessAt,
  'lastError': lastError,
  'snapshots': snapshots,
  'lastSnapshot': snapshots == 0 ? null : (lastSnapshot ?? snapshotJson()),
};

/// Um trabalho a decorrer.
Map<String, dynamic> backupJobJson({
  int targetId = 1,
  String kind = 'backup',
  String phase = 'uploading',
  int filesTotal = 10,
  int filesDone = 4,
  int bytesTotal = 2048,
  int bytesDone = 1024,
  int bytesUploaded = 512,
}) => {
  'targetId': targetId,
  'kind': kind,
  'phase': phase,
  'startedAt': '2025-03-04T03:00:00.000Z',
  'filesTotal': filesTotal,
  'filesDone': filesDone,
  'bytesTotal': bytesTotal,
  'bytesDone': bytesDone,
  'bytesUploaded': bytesUploaded,
};

/// O resultado do último trabalho.
Map<String, dynamic> backupResultJson({
  int targetId = 1,
  String kind = 'backup',
  bool ok = true,
  String? error,
  Map<String, dynamic>? restore,
}) => {
  'targetId': targetId,
  'kind': kind,
  'finishedAt': '2025-03-04T03:10:00.000Z',
  'ok': ok,
  'error': error,
  'restore': ?restore,
};

/// Um item dentro de um backup.
Map<String, dynamic> backupItemJson(
  String name,
  String path, {
  bool folder = false,
  int size = 100,
}) => {'name': name, 'path': path, 'folder': folder, 'size': size};
