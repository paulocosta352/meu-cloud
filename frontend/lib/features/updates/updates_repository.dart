import '../../core/api/api_client.dart';

/// Server update status (GET /admin/updates).
class UpdateStatus {
  const UpdateStatus({
    required this.currentVersion,
    required this.updateAvailable,
    required this.canInstall,
    required this.auto,
    required this.state,
    this.latestVersion,
    this.notes = '',
    this.checkedAt,
    this.error,
  });

  factory UpdateStatus.fromJson(Map<String, dynamic> j) {
    final latest = j['latest'] as Map<String, dynamic>?;
    final checked = j['checkedAt'] as String?;
    return UpdateStatus(
      currentVersion: j['currentVersion'] as String? ?? '?',
      updateAvailable: j['updateAvailable'] as bool? ?? false,
      canInstall: j['canInstall'] as bool? ?? false,
      auto: j['auto'] as bool? ?? false,
      state: j['state'] as String? ?? 'idle',
      latestVersion: latest?['version'] as String?,
      notes: latest?['notes'] as String? ?? '',
      checkedAt: checked == null ? null : DateTime.tryParse(checked),
      error: j['error'] as String?,
    );
  }

  final String currentVersion;
  final String? latestVersion;
  final String notes;
  final bool updateAvailable;

  /// The server was installed by an official installer and can update itself.
  final bool canInstall;

  /// Installs automatically overnight.
  final bool auto;

  /// idle, checking, downloading, installing or failed.
  final String state;
  final DateTime? checkedAt;

  /// Last error code (e.g. UPDATE_CHECK_FAILED).
  final String? error;

  bool get installing => state == 'downloading' || state == 'installing';
}

/// Server updates (admin only).
class UpdatesRepository {
  UpdatesRepository(this._api);

  final ApiClient _api;
  static const _base = '/admin/updates';

  Future<UpdateStatus> status() async =>
      UpdateStatus.fromJson(await _api.get(_base));

  Future<UpdateStatus> check() async =>
      UpdateStatus.fromJson(await _api.post('$_base/check'));

  Future<UpdateStatus> install() async =>
      UpdateStatus.fromJson(await _api.post('$_base/install'));

  Future<UpdateStatus> setAuto(bool auto) async => UpdateStatus.fromJson(
    await _api.put('$_base/settings', data: {'auto': auto}),
  );
}
