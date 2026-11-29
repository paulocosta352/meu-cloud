/// Resposta de exemplo de GET /admin/health (tudo bem).
Map<String, dynamic> healthJson({
  String? source = 'smartctl',
  bool storageAvailable = true,
  List<Map<String, dynamic>>? disks,
  List<Map<String, dynamic>> pools = const [],
  List<Map<String, dynamic>>? space,
  List<Map<String, dynamic>> active = const [],
  List<Map<String, dynamic>> resolved = const [],
}) => {
  'checkedAt': '2025-03-04T10:30:00.000Z',
  'source': source,
  'storageAvailable': storageAvailable,
  'disks':
      disks ??
      [
        {
          'id': 'sda',
          'name': 'WDC Red',
          'serial': 'SER1',
          'kind': 'hdd',
          'sizeBytes': 4 * 1024 * 1024 * 1024,
          'status': 'ok',
          'temperatureC': 38,
          'powerOnHours': 1200,
          'wearPercent': null,
          'badSectors': 0,
        },
      ],
  'pools': pools,
  'space':
      space ??
      [
        {
          'name': 'meu-cloud',
          'path': '/data',
          'totalBytes': 1000 * 1024 * 1024,
          'freeBytes': 600 * 1024 * 1024,
          'status': 'ok',
        },
      ],
  'alerts': {'active': active, 'resolved': resolved},
};

Map<String, dynamic> alertJson(
  String message, {
  String severity = 'warning',
  String firstSeen = '2025-03-04T09:00:00.000Z',
  String? resolvedAt,
}) => {
  'id': 1,
  'key': 'k',
  'severity': severity,
  'message': message,
  'firstSeen': firstSeen,
  'lastSeen': firstSeen,
  'resolvedAt': resolvedAt,
};
