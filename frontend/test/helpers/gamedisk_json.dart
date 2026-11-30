/// Um disco de jogos, como o devolve GET /admin/game-disks.
Map<String, dynamic> gameDiskJson({
  String name = 'jogos',
  String kind = 'zvol',
  String path = 'tank/jogos',
  int? sizeBytes = 500 * 1024 * 1024 * 1024,
  String? initiator = 'iqn.1991-05.com.microsoft:o-meu-pc',
  bool connected = false,
}) => {
  'name': name,
  'target': 'iqn.2026-11.pt.meucloud:$name',
  'backing': {'kind': kind, 'path': path},
  'sizeBytes': sizeBytes,
  'initiator': initiator,
  'chapUser': name,
  'connected': connected,
};

/// Resposta de exemplo de GET /admin/game-disks.
Map<String, dynamic> gameOverviewJson({
  bool supported = true,
  String? reason,
  bool privileged = true,
  List<Map<String, dynamic>>? disks,
  List<String> pools = const ['tank'],
  List<String> addresses = const ['192.168.1.10'],
}) => {
  'platform': 'linux',
  'supported': supported,
  'reason': reason,
  'privileged': privileged,
  'disks': disks ?? [gameDiskJson()],
  'pools': pools,
  'addresses': addresses,
};
