/// Automatic photo backup options (chosen on the "Photo backup" screen).
///
/// Stored in a file on the phone because the background backup runs in another
/// Dart process (with no access to the app's memory) and needs to read them.
class BackupSettings {
  const BackupSettings({
    this.enabled = false,
    this.albumIds = const [],
    this.includeVideos = true,
    this.allowMobileData = false,
    this.serverUrl = '',
    this.owner = '',
  });

  /// Folder in the personal space where copies go (inside: YYYY/MM).
  static const baseFolder = 'Fotos do telemóvel';

  /// Destination folder for a photo taken on [date]. E.g. "Fotos do telemóvel/2026/03".
  static String folderFor(DateTime date) =>
      '$baseFolder/${date.year}/${date.month.toString().padLeft(2, '0')}';

  final bool enabled;

  /// Phone albums to copy (Android gallery ids).
  final List<String> albumIds;
  final bool includeVideos;

  /// `false` = upload only on Wi-Fi (or cable).
  final bool allowMobileData;

  /// Server and account this backup belongs to (`server#userId`).
  /// If someone else signs into the app, the backup won't upload the photos to their account.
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

/// Where the backup is at.
enum BackupPhase {
  /// Idle (never ran, or finished).
  idle,
  running,

  /// Uploads only on Wi-Fi and the phone is on mobile data.
  waitingWifi,
  waitingNetwork,
  noPermission,

  /// The token expired or belongs to another account: the user must sign in again.
  sessionExpired,
  error,
}

/// Backup status, written by whoever is running the backup (the app or the
/// background process) and read by the screen, which displays it.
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

  /// In this run: how many photos needed copying and how many are done.
  final int total;
  final int done;

  /// Photos still to copy at the end of the last run (0 = all copied).
  final int remaining;

  /// File being uploaded now and how much of it is done.
  final String? currentName;
  final int currentSent;
  final int currentSize;

  /// Last time the backup ran, and last time everything was copied.
  final DateTime? lastRunAt;
  final DateTime? lastCompleteAt;

  /// Error explanation ([BackupPhase.error] and similar phases).
  final String? message;

  /// Files not copied in the last run, with the reason.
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

/// Upload started but not finished (to resume after the app closes).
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
