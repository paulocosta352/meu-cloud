import '../../core/api/api_client.dart';

/// How to combine the disks.
enum PoolLayout { single, mirror, parity, parity2 }

PoolLayout _layout(Object? v) => PoolLayout.values.firstWhere(
  (l) => l.name == v,
  orElse: () => PoolLayout.single,
);

/// A partition that already exists on a disk.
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

/// A physical disk on the server.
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

  /// hdd, ssd, nvme, usb or unknown.
  final String kind;
  final List<DiskPartition> partitions;
  final bool hasData;

  /// system, mounted, pool or unsupported: the disk can never be selected.
  final String? blocked;
}

/// An existing disk set.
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

  /// linux, win32 or darwin.
  final String platform;
  final bool privileged;
  final String? missingTool;
  final List<PhysicalDisk> disks;
  final List<ExistingPool> pools;
}

/// The possible types for [count] disks (same rules as the server).
List<PoolLayout> availableLayouts(String platform, int count) => [
  if (count == 1) PoolLayout.single,
  if (count >= 2) PoolLayout.mirror,
  if (count >= 3 && (platform == 'linux' || platform == 'win32'))
    PoolLayout.parity,
  if (count >= 4 && platform == 'linux') PoolLayout.parity2,
];

/// The plan returned by the server (nothing deleted yet).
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

/// A completed step of the creation.
class PoolLogEntry {
  const PoolLogEntry(this.label, this.command, this.ok, this.output);

  final String label;
  final String command;
  final bool ok;
  final String output;
}

/// Creation of a set (in progress or finished).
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

  /// running, done or error.
  final String state;
  final String name;
  final List<PoolLogEntry> log;
  final String? mount;
  final String? error;

  bool get running => state == 'running';
  bool get done => state == 'done';
}

/// Disks and redundancy (admin only).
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

  /// Moves meu-cloud to the new set (starts the disk migration).
  Future<void> useForStorage() => _api.post('$_base/job/use');

  /// The disks of a set and the rebuild in progress.
  Future<PoolDetail> poolDetail(String name) async => PoolDetail.fromJson(
    await _api.get('$_base/pools/${Uri.encodeComponent(name)}'),
  );

  /// Plan to replace [member] with [newDiskId] (then `create`, as when creating).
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

/// A disk within a set.
class PoolMember {
  const PoolMember(this.id, this.name, this.state, this.ok);

  final String id;
  final String name;
  final String state;
  final bool ok;
}

/// The state of a set: the disks and the rebuild.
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
