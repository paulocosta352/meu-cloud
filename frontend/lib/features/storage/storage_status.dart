/// Storage status (mirrors the GET /storage response).
class StorageStatus {
  const StorageStatus({
    required this.path,
    required this.diskTotal,
    required this.diskFree,
    required this.diskUsed,
    required this.cloudUsed,
    required this.cloudFiles,
    required this.personalBytes,
    required this.sharedBytes,
    required this.sharedFiles,
    required this.userCount,
    required this.cloudQuota,
    required this.myBytes,
    required this.myFiles,
    required this.myQuota,
    required this.users,
    required this.computedAt,
  });

  /// Server folder where the files live (only sent to admins).
  final String? path;
  final int diskTotal;
  final int diskFree;
  final int diskUsed;
  final int cloudUsed;
  final int cloudFiles;
  final int personalBytes;
  final int sharedBytes;
  final int sharedFiles;
  final int userCount;

  /// Limit for the whole cloud in bytes; `null` = unlimited.
  final int? cloudQuota;
  final int myBytes;
  final int myFiles;

  /// Limit for my personal space; `null` = unlimited.
  final int? myQuota;

  /// Usage per user (only sent to admins; empty otherwise).
  final List<UserUsage> users;
  final DateTime computedAt;

  /// Disk space used by things other than the cloud.
  int get otherUsed => (diskUsed - cloudUsed).clamp(0, diskUsed);

  factory StorageStatus.fromJson(Map<String, dynamic> json) {
    final location = json['location'] as Map<String, dynamic>;
    final disk = json['disk'] as Map<String, dynamic>;
    final cloud = json['cloud'] as Map<String, dynamic>;
    final me = json['me'] as Map<String, dynamic>;
    final users = (json['users'] as List<dynamic>?) ?? const [];
    return StorageStatus(
      path: location['path'] as String?,
      diskTotal: disk['totalBytes'] as int,
      diskFree: disk['freeBytes'] as int,
      diskUsed: disk['usedBytes'] as int,
      cloudUsed: cloud['usedBytes'] as int,
      cloudFiles: cloud['files'] as int,
      personalBytes: cloud['personalBytes'] as int,
      sharedBytes: cloud['sharedBytes'] as int,
      sharedFiles: cloud['sharedFiles'] as int,
      userCount: cloud['users'] as int,
      cloudQuota: cloud['quotaBytes'] as int?,
      myBytes: me['bytes'] as int,
      myFiles: me['files'] as int,
      myQuota: me['quotaBytes'] as int?,
      users: users
          .map((u) => UserUsage.fromJson(u as Map<String, dynamic>))
          .toList(),
      computedAt: DateTime.parse(json['computedAt'] as String),
    );
  }
}

class UserUsage {
  const UserUsage({
    required this.id,
    required this.username,
    required this.bytes,
    required this.files,
    required this.quotaBytes,
  });

  final int id;
  final String username;
  final int bytes;
  final int files;

  /// Personal space limit; `null` = unlimited.
  final int? quotaBytes;

  factory UserUsage.fromJson(Map<String, dynamic> json) => UserUsage(
    id: json['id'] as int,
    username: json['username'] as String,
    bytes: json['bytes'] as int,
    files: json['files'] as int,
    quotaBytes: json['quotaBytes'] as int?,
  );
}
