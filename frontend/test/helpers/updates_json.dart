/// JSON de GET /admin/updates para os testes.
Map<String, dynamic> updatesJson({
  String current = '0.2.0',
  String? latest,
  String notes = '',
  bool canInstall = true,
  bool auto = false,
  String state = 'idle',
  String? checkedAt = '2026-12-01T10:00:00.000Z',
  String? error,
}) => {
  'currentVersion': current,
  'updateAvailable': latest != null,
  'canInstall': canInstall,
  'auto': auto,
  'state': state,
  'latest': ?(latest == null ? null : {'version': latest, 'notes': notes}),
  'checkedAt': ?checkedAt,
  'error': ?error,
};
