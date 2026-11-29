/// JSON de exemplo das respostas de /admin/disks.
const tib = 1024 * 1024 * 1024 * 1024;

Map<String, dynamic> diskJson(
  String id, {
  String? model,
  int size = 2 * tib,
  String kind = 'hdd',
  String? serial,
  bool hasData = false,
  String? blocked,
  List<Map<String, dynamic>>? partitions,
}) => {
  'id': id,
  'stableId': id,
  'model': model ?? 'Disco ${id.split('/').last}',
  'serial': serial ?? 'SN-${id.split('/').last}',
  'sizeBytes': size,
  'kind': kind,
  'partitions': partitions ?? [],
  'hasData': hasData,
  'blocked': blocked,
};

Map<String, dynamic> partitionJson({
  String name = '/dev/sde1',
  int size = 1024 * 1024 * 1024,
  String? type = 'ext4',
  String? label = 'Fotos',
  String? mount,
}) => {
  'name': name,
  'sizeBytes': size,
  'type': type,
  'label': label,
  'mount': mount,
};

Map<String, dynamic> overviewJson({
  String platform = 'linux',
  bool privileged = true,
  String? missingTool,
  List<Map<String, dynamic>>? disks,
  List<Map<String, dynamic>> pools = const [],
}) => {
  'platform': platform,
  'privileged': privileged,
  'missingTool': missingTool,
  'disks':
      disks ??
      [
        diskJson('/dev/sda', model: 'Sistema', blocked: 'system'),
        diskJson('/dev/sdb', model: 'Disco B'),
        diskJson('/dev/sdc', model: 'Disco C'),
        diskJson('/dev/sdd', model: 'Disco D', size: tib),
      ],
  'pools': pools,
};

Map<String, dynamic> planJson({
  String planId = 'abcdef0123456789abcdef0123456789',
  String name = 'meucloud',
  String layout = 'mirror',
  List<Map<String, dynamic>>? disks,
  int usableBytes = 2 * tib,
  int tolerates = 1,
  List<String>? commands,
  String? mount = '/srv/meucloud',
}) => {
  'planId': planId,
  'name': name,
  'layout': layout,
  'disks': disks ?? [diskJson('/dev/sdb'), diskJson('/dev/sdc')],
  'usableBytes': usableBytes,
  'tolerates': tolerates,
  'commands': commands ?? ['zpool create -f meucloud mirror /dev/sdb /dev/sdc'],
  'expiresAt': '2026-11-29T12:10:00.000Z',
  'mount': mount,
};

Map<String, dynamic> jobJson({
  String state = 'running',
  String name = 'meucloud',
  List<Map<String, dynamic>> log = const [],
  String? mount,
  String? error,
}) => {
  'state': state,
  'name': name,
  'log': log,
  'mount': mount,
  'error': error,
};

Map<String, dynamic> logEntryJson({
  String label = 'Criar o pool ZFS "meucloud"',
  String command = 'zpool create meucloud',
  bool ok = true,
  String output = '',
}) => {'label': label, 'command': command, 'ok': ok, 'output': output};
