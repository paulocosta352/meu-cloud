import '../../core/api/api_client.dart';

/// Como juntar os discos.
enum PoolLayout { single, mirror, parity, parity2 }

PoolLayout _layout(Object? v) => PoolLayout.values.firstWhere(
  (l) => l.name == v,
  orElse: () => PoolLayout.single,
);

/// Uma partição que já existe num disco.
class DiskPartition {
  const DiskPartition(
    this.name,
    this.sizeBytes,
    this.type,
    this.label,
    this.mount,
  );

  final String name;
  final int sizeBytes;
  final String? type;
  final String? label;
  final String? mount;
}

/// Um disco físico do servidor.
class PhysicalDisk {
  const PhysicalDisk({
    required this.id,
    required this.model,
    required this.sizeBytes,
    required this.kind,
    required this.partitions,
    required this.hasData,
    this.serial,
    this.blocked,
  });

  factory PhysicalDisk.fromJson(Map<String, dynamic> j) => PhysicalDisk(
    id: j['id'] as String,
    model: j['model'] as String,
    serial: j['serial'] as String?,
    sizeBytes: (j['sizeBytes'] as num).toInt(),
    kind: j['kind'] as String? ?? 'unknown',
    partitions: [
      for (final raw in j['partitions'] as List)
        if (raw case final Map p)
          DiskPartition(
            p['name'] as String,
            (p['sizeBytes'] as num).toInt(),
            p['type'] as String?,
            p['label'] as String?,
            p['mount'] as String?,
          ),
    ],
    hasData: j['hasData'] == true,
    blocked: j['blocked'] as String?,
  );

  final String id;
  final String model;
  final String? serial;
  final int sizeBytes;

  /// hdd, ssd, nvme, usb ou unknown.
  final String kind;
  final List<DiskPartition> partitions;
  final bool hasData;

  /// system, mounted, pool ou unsupported: o disco nunca se pode escolher.
  final String? blocked;
}

/// Um conjunto de discos que já existe.
class ExistingPool {
  const ExistingPool(this.name, this.health, this.sizeBytes, this.mount);

  final String name;
  final String health;
  final int? sizeBytes;
  final String? mount;
}

class DisksOverview {
  const DisksOverview({
    required this.platform,
    required this.privileged,
    required this.missingTool,
    required this.disks,
    required this.pools,
  });

  factory DisksOverview.fromJson(Map<String, dynamic> j) => DisksOverview(
    platform: j['platform'] as String,
    privileged: j['privileged'] == true,
    missingTool: j['missingTool'] as String?,
    disks: [
      for (final d in j['disks'] as List)
        PhysicalDisk.fromJson((d as Map).cast<String, dynamic>()),
    ],
    pools: [
      for (final raw in j['pools'] as List)
        if (raw case final Map p)
          ExistingPool(
            p['name'] as String,
            p['health'] as String,
            (p['sizeBytes'] as num?)?.toInt(),
            p['mount'] as String?,
          ),
    ],
  );

  /// linux, win32 ou darwin.
  final String platform;
  final bool privileged;
  final String? missingTool;
  final List<PhysicalDisk> disks;
  final List<ExistingPool> pools;
}

/// Os tipos possíveis para [count] discos (as mesmas regras do servidor).
List<PoolLayout> availableLayouts(String platform, int count) => [
  if (count == 1) PoolLayout.single,
  if (count >= 2) PoolLayout.mirror,
  if (count >= 3 && (platform == 'linux' || platform == 'win32'))
    PoolLayout.parity,
  if (count >= 4 && platform == 'linux') PoolLayout.parity2,
];

/// O plano devolvido pelo servidor (ainda não apagou nada).
class PoolPlan {
  const PoolPlan({
    required this.planId,
    required this.name,
    required this.layout,
    required this.disks,
    required this.usableBytes,
    required this.tolerates,
    required this.commands,
    this.mount,
  });

  factory PoolPlan.fromJson(Map<String, dynamic> j) => PoolPlan(
    planId: j['planId'] as String,
    name: j['name'] as String,
    layout: _layout(j['layout']),
    disks: [
      for (final d in j['disks'] as List)
        PhysicalDisk.fromJson((d as Map).cast<String, dynamic>()),
    ],
    usableBytes: (j['usableBytes'] as num).toInt(),
    tolerates: (j['tolerates'] as num).toInt(),
    commands: [for (final c in j['commands'] as List) c as String],
    mount: j['mount'] as String?,
  );

  final String planId;
  final String name;
  final PoolLayout layout;
  final List<PhysicalDisk> disks;
  final int usableBytes;
  final int tolerates;
  final List<String> commands;
  final String? mount;
}

/// Um passo já corrido da criação.
class PoolLogEntry {
  const PoolLogEntry(this.label, this.command, this.ok, this.output);

  final String label;
  final String command;
  final bool ok;
  final String output;
}

/// A criação de um conjunto (a decorrer ou acabada).
class PoolJob {
  const PoolJob({
    required this.state,
    required this.name,
    required this.log,
    this.mount,
    this.error,
  });

  factory PoolJob.fromJson(Map<String, dynamic> j) => PoolJob(
    state: j['state'] as String,
    name: j['name'] as String,
    log: [
      for (final raw in j['log'] as List)
        if (raw case final Map e)
          PoolLogEntry(
            e['label'] as String,
            e['command'] as String,
            e['ok'] == true,
            e['output'] as String? ?? '',
          ),
    ],
    mount: j['mount'] as String?,
    error: j['error'] as String?,
  );

  /// running, done ou error.
  final String state;
  final String name;
  final List<PoolLogEntry> log;
  final String? mount;
  final String? error;

  bool get running => state == 'running';
  bool get done => state == 'done';
}

/// Discos e redundância (só o admin).
class DisksRepository {
  DisksRepository(this._api);

  final ApiClient _api;
  static const _base = '/admin/disks';

  Future<DisksOverview> overview() async =>
      DisksOverview.fromJson(await _api.get(_base));

  Future<PoolJob?> job() async {
    final data = await _api.get('$_base/job');
    final job = data['job'] as Map?;
    return job == null ? null : PoolJob.fromJson(job.cast<String, dynamic>());
  }

  Future<PoolPlan> plan({
    required List<String> diskIds,
    required PoolLayout layout,
    required String name,
    List<String> wipe = const [],
  }) async => PoolPlan.fromJson(
    await _api.post(
      '$_base/plan',
      data: {
        'diskIds': diskIds,
        'layout': layout.name,
        'name': name,
        'wipe': wipe,
      },
    ),
  );

  Future<PoolJob> create({
    required String planId,
    required String confirmName,
    required String password,
  }) async => PoolJob.fromJson(
    await _api.post(
      '$_base/create',
      data: {
        'planId': planId,
        'confirmName': confirmName,
        'password': password,
      },
    ),
  );

  Future<void> dismiss() => _api.post('$_base/job/dismiss');

  /// Passa o meu-cloud para o conjunto novo (começa a mudança de disco).
  Future<void> useForStorage() => _api.post('$_base/job/use');

  /// Os discos de um conjunto e a reconstrução em curso.
  Future<PoolDetail> poolDetail(String name) async => PoolDetail.fromJson(
    await _api.get('$_base/pools/${Uri.encodeComponent(name)}'),
  );

  /// Plano para trocar [member] por [newDiskId] (depois, `create` como na criação).
  Future<PoolPlan> planReplace({
    required String pool,
    required String member,
    required String newDiskId,
    bool wipe = false,
  }) async => PoolPlan.fromJson(
    await _api.post(
      '$_base/pools/${Uri.encodeComponent(pool)}/replace-plan',
      data: {'member': member, 'newDiskId': newDiskId, 'wipe': wipe},
    ),
  );
}

/// Um disco dentro de um conjunto.
class PoolMember {
  const PoolMember(this.id, this.name, this.state, this.ok);

  final String id;
  final String name;
  final String state;
  final bool ok;
}

/// O estado de um conjunto: os discos e a reconstrução.
class PoolDetail {
  const PoolDetail({
    required this.name,
    required this.state,
    required this.members,
    this.resilverPercent,
    this.resilverEta,
    this.resilvering = false,
  });

  factory PoolDetail.fromJson(Map<String, dynamic> j) {
    final r = (j['resilver'] as Map?)?.cast<String, dynamic>();
    return PoolDetail(
      name: j['name'] as String,
      state: j['state'] as String,
      members: [
        for (final raw in j['members'] as List)
          if (raw case final Map m)
            PoolMember(
              m['id'] as String,
              m['name'] as String,
              m['state'] as String,
              m['ok'] == true,
            ),
      ],
      resilvering: r?['active'] == true,
      resilverPercent: (r?['percent'] as num?)?.toDouble(),
      resilverEta: r?['eta'] as String?,
    );
  }

  final String name;
  final String state;
  final List<PoolMember> members;
  final bool resilvering;
  final double? resilverPercent;
  final String? resilverEta;

  bool get degraded => members.any((m) => !m.ok);
}
