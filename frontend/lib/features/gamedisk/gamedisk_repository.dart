import '../../core/api/api_client.dart';

/// A game disk (iSCSI) on the server.
class GameDisk {
  const GameDisk({
    required this.name,
    required this.target,
    required this.backingKind,
    required this.backingPath,
    required this.connected,
    this.sizeBytes,
    this.initiator,
  });

  factory GameDisk.fromJson(Map<String, dynamic> j) {
    final b = (j['backing'] as Map).cast<String, dynamic>();
    return GameDisk(
      name: j['name'] as String,
      target: j['target'] as String,
      backingKind: b['kind'] as String,
      backingPath: b['path'] as String,
      sizeBytes: (j['sizeBytes'] as num?)?.toInt(),
      initiator: j['initiator'] as String?,
      connected: j['connected'] == true,
    );
  }

  final String name;

  /// The disk's iSCSI name (the PC connects to it).
  final String target;

  /// zvol or file.
  final String backingKind;
  final String backingPath;
  final int? sizeBytes;

  /// The only authorized PC.
  final String? initiator;
  final bool connected;
}

class GameDiskOverview {
  const GameDiskOverview({
    required this.supported,
    required this.reason,
    required this.privileged,
    required this.disks,
    required this.pools,
    required this.addresses,
  });

  factory GameDiskOverview.fromJson(Map<String, dynamic> j) => GameDiskOverview(
    supported: j['supported'] == true,
    reason: j['reason'] as String?,
    privileged: j['privileged'] == true,
    disks: [
      for (final d in j['disks'] as List)
        GameDisk.fromJson((d as Map).cast<String, dynamic>()),
    ],
    pools: [for (final p in j['pools'] as List) p as String],
    addresses: [for (final a in j['addresses'] as List) a as String],
  );

  final bool supported;

  /// platform (Windows/macOS) or targetcli (needs installing).
  final String? reason;
  final bool privileged;
  final List<GameDisk> disks;
  final List<String> pools;
  final List<String> addresses;
}

/// What the PC needs to connect (the password is only shown on creation).
class GameDiskCreated {
  const GameDiskCreated(this.disk, this.secret, this.addresses);

  final GameDisk disk;
  final String secret;
  final List<String> addresses;
}

/// Game disks (admin only; Linux server).
class GameDiskRepository {
  GameDiskRepository(this._api);

  final ApiClient _api;
  static const _base = '/admin/game-disks';

  Future<GameDiskOverview> overview() async =>
      GameDiskOverview.fromJson(await _api.get(_base));

  /// [pool] = ZFS pool (ZFS volume); otherwise [dir] = folder (file).
  Future<GameDiskCreated> create({
    required String name,
    required int sizeGb,
    required String initiator,
    String? pool,
    String? dir,
  }) async {
    final data = await _api.post(
      _base,
      data: {
        'name': name,
        'sizeGb': sizeGb,
        'initiator': initiator,
        'backing': pool != null
            ? {'kind': 'zvol', 'pool': pool}
            : {'kind': 'file', 'dir': dir},
      },
    );
    return GameDiskCreated(
      GameDisk.fromJson((data['disk'] as Map).cast<String, dynamic>()),
      data['secret'] as String,
      [for (final a in data['addresses'] as List) a as String],
    );
  }

  Future<void> remove(String name, {required String password}) => _api.post(
    '$_base/$name/delete',
    data: {'confirmName': name, 'password': password},
  );
}
