/// Opções do backup automático de fotos (escolhidas no ecrã "Backup de fotos").
///
/// Ficam num ficheiro no telemóvel porque o backup em segundo plano corre noutro
/// processo Dart (sem acesso à memória da app) e precisa de as ler.
class BackupSettings {
  const BackupSettings({
    this.enabled = false,
    this.albumIds = const [],
    this.includeVideos = true,
    this.allowMobileData = false,
    this.serverUrl = '',
    this.owner = '',
  });

  /// Pasta do espaço pessoal onde ficam as cópias (dentro: AAAA/MM).
  static const baseFolder = 'Fotos do telemóvel';

  /// Pasta de destino de uma foto tirada em [date]. Ex.: "Fotos do telemóvel/2026/03".
  static String folderFor(DateTime date) =>
      '$baseFolder/${date.year}/${date.month.toString().padLeft(2, '0')}';

  final bool enabled;

  /// Álbuns do telemóvel a copiar (ids da galeria do Android).
  final List<String> albumIds;
  final bool includeVideos;

  /// `false` = só envia em Wi-Fi (ou cabo).
  final bool allowMobileData;

  /// Servidor e conta a que este backup pertence (`servidor#idDoUtilizador`).
  /// Se outra pessoa entrar na app, o backup não envia as fotos para a conta dela.
  final String serverUrl;
  final String owner;

  BackupSettings copyWith({
    bool? enabled,
    List<String>? albumIds,
    bool? includeVideos,
    bool? allowMobileData,
    String? serverUrl,
    String? owner,
  }) => BackupSettings(
    enabled: enabled ?? this.enabled,
    albumIds: albumIds ?? this.albumIds,
    includeVideos: includeVideos ?? this.includeVideos,
    allowMobileData: allowMobileData ?? this.allowMobileData,
    serverUrl: serverUrl ?? this.serverUrl,
    owner: owner ?? this.owner,
  );

  Map<String, dynamic> toJson() => {
    'enabled': enabled,
    'albumIds': albumIds,
    'includeVideos': includeVideos,
    'allowMobileData': allowMobileData,
    'serverUrl': serverUrl,
    'owner': owner,
  };

  factory BackupSettings.fromJson(Map<String, dynamic> json) => BackupSettings(
    enabled: json['enabled'] as bool? ?? false,
    albumIds: [for (final id in json['albumIds'] as List? ?? const []) '$id'],
    includeVideos: json['includeVideos'] as bool? ?? true,
    allowMobileData: json['allowMobileData'] as bool? ?? false,
    serverUrl: json['serverUrl'] as String? ?? '',
    owner: json['owner'] as String? ?? '',
  );
}

/// Em que ponto está o backup.
enum BackupPhase {
  /// Parado (nunca correu, ou terminou).
  idle,
  running,

  /// Só envia em Wi-Fi e o telemóvel está em dados móveis.
  waitingWifi,
  waitingNetwork,
  noPermission,

  /// O token expirou ou é de outra conta: é preciso entrar outra vez na app.
  sessionExpired,
  error,
}

/// Estado do backup, escrito por quem está a fazer o backup (a app ou o processo em
/// segundo plano) e lido pelo ecrã, que o mostra.
class BackupStatus {
  const BackupStatus({
    this.phase = BackupPhase.idle,
    this.total = 0,
    this.done = 0,
    this.remaining = 0,
    this.currentName,
    this.currentSent = 0,
    this.currentSize = 0,
    this.lastRunAt,
    this.lastCompleteAt,
    this.message,
    this.failures = const [],
  });

  final BackupPhase phase;

  /// Nesta execução: quantas fotos havia por copiar e quantas já foram.
  final int total;
  final int done;

  /// Fotos ainda por copiar no fim da última execução (0 = tudo copiado).
  final int remaining;

  /// Ficheiro a ser enviado agora e quanto dele já foi.
  final String? currentName;
  final int currentSent;
  final int currentSize;

  /// Última vez que o backup correu, e última vez que ficou tudo copiado.
  final DateTime? lastRunAt;
  final DateTime? lastCompleteAt;

  /// Explicação do erro (fases [BackupPhase.error] e afins).
  final String? message;

  /// Ficheiros que não foram copiados na última execução, com o motivo.
  final List<String> failures;

  bool get isRunning => phase == BackupPhase.running;

  BackupStatus copyWith({
    BackupPhase? phase,
    int? total,
    int? done,
    int? remaining,
    String? currentName,
    bool clearCurrent = false,
    int? currentSent,
    int? currentSize,
    DateTime? lastRunAt,
    DateTime? lastCompleteAt,
    String? message,
    bool clearMessage = false,
    List<String>? failures,
  }) => BackupStatus(
    phase: phase ?? this.phase,
    total: total ?? this.total,
    done: done ?? this.done,
    remaining: remaining ?? this.remaining,
    currentName: clearCurrent ? null : (currentName ?? this.currentName),
    currentSent: currentSent ?? this.currentSent,
    currentSize: currentSize ?? this.currentSize,
    lastRunAt: lastRunAt ?? this.lastRunAt,
    lastCompleteAt: lastCompleteAt ?? this.lastCompleteAt,
    message: clearMessage ? null : (message ?? this.message),
    failures: failures ?? this.failures,
  );

  Map<String, dynamic> toJson() => {
    'phase': phase.name,
    'total': total,
    'done': done,
    'remaining': remaining,
    'currentName': currentName,
    'currentSent': currentSent,
    'currentSize': currentSize,
    'lastRunAt': lastRunAt?.toIso8601String(),
    'lastCompleteAt': lastCompleteAt?.toIso8601String(),
    'message': message,
    'failures': failures,
  };

  factory BackupStatus.fromJson(Map<String, dynamic> json) {
    DateTime? date(Object? v) => v is String ? DateTime.tryParse(v) : null;
    return BackupStatus(
      phase: BackupPhase.values.asNameMap()[json['phase']] ?? BackupPhase.idle,
      total: json['total'] as int? ?? 0,
      done: json['done'] as int? ?? 0,
      remaining: json['remaining'] as int? ?? 0,
      currentName: json['currentName'] as String?,
      currentSent: json['currentSent'] as int? ?? 0,
      currentSize: json['currentSize'] as int? ?? 0,
      lastRunAt: date(json['lastRunAt']),
      lastCompleteAt: date(json['lastCompleteAt']),
      message: json['message'] as String?,
      failures: [for (final f in json['failures'] as List? ?? const []) '$f'],
    );
  }
}

/// Envio começado e ainda não terminado (para continuar depois de a app fechar).
class PendingUpload {
  const PendingUpload({required this.uploadId, required this.size});

  final String uploadId;
  final int size;

  Map<String, dynamic> toJson() => {'uploadId': uploadId, 'size': size};

  factory PendingUpload.fromJson(Map<String, dynamic> json) => PendingUpload(
    uploadId: json['uploadId'] as String,
    size: json['size'] as int,
  );
}
