import '../../core/api/api_client.dart';

/// Estado de um disco, de um espaço ou de um alerta.
enum HealthStatus { ok, warning, critical, unknown }

HealthStatus _status(Object? value) => switch (value) {
  'ok' => HealthStatus.ok,
  'warning' => HealthStatus.warning,
  'critical' => HealthStatus.critical,
  _ => HealthStatus.unknown,
};

/// Um disco físico do servidor. Os campos `null` são os que o sistema não deu.
class DiskHealth {
  const DiskHealth({
    required this.name,
    required this.kind,
    required this.status,
    this.serial,
    this.sizeBytes,
    this.temperatureC,
    this.powerOnHours,
    this.wearPercent,
    this.badSectors,
  });

  factory DiskHealth.fromJson(Map<String, dynamic> j) => DiskHealth(
    name: j['name'] as String,
    kind: j['kind'] as String? ?? 'unknown',
    status: _status(j['status']),
    serial: j['serial'] as String?,
    sizeBytes: (j['sizeBytes'] as num?)?.toInt(),
    temperatureC: (j['temperatureC'] as num?)?.toInt(),
    powerOnHours: (j['powerOnHours'] as num?)?.toInt(),
    wearPercent: (j['wearPercent'] as num?)?.toInt(),
    badSectors: (j['badSectors'] as num?)?.toInt(),
  );

  final String name;

  /// hdd, ssd, nvme ou unknown.
  final String kind;
  final HealthStatus status;
  final String? serial;
  final int? sizeBytes;
  final int? temperatureC;
  final int? powerOnHours;
  final int? wearPercent;
  final int? badSectors;
}

/// Um pool ZFS.
class PoolHealth {
  const PoolHealth(this.name, this.state, this.capacityPercent);

  final String name;

  /// ONLINE, DEGRADED, FAULTED, ...
  final String state;
  final int capacityPercent;
}

/// Espaço livre num disco onde o meu-cloud guarda coisas.
class SpaceHealth {
  const SpaceHealth(this.name, this.totalBytes, this.freeBytes, this.status);

  final String name;
  final int totalBytes;
  final int freeBytes;
  final HealthStatus status;
}

/// Um alerta (ativo ou já resolvido). A mensagem vem do servidor, na língua da app.
class HealthAlert {
  const HealthAlert({
    required this.critical,
    required this.message,
    required this.firstSeen,
    this.resolvedAt,
  });

  factory HealthAlert.fromJson(Map<String, dynamic> j) => HealthAlert(
    critical: j['severity'] == 'critical',
    message: j['message'] as String,
    firstSeen: DateTime.parse(j['firstSeen'] as String),
    resolvedAt: j['resolvedAt'] == null
        ? null
        : DateTime.parse(j['resolvedAt'] as String),
  );

  final bool critical;
  final String message;
  final DateTime firstSeen;
  final DateTime? resolvedAt;
}

/// O que a última verificação viu.
class HealthReport {
  const HealthReport({
    required this.checkedAt,
    required this.source,
    required this.storageAvailable,
    required this.disks,
    required this.pools,
    required this.space,
    required this.active,
    required this.resolved,
  });

  factory HealthReport.fromJson(Map<String, dynamic> j) {
    final alerts = j['alerts'] as Map<String, dynamic>;
    List<Map<String, dynamic>> list(Object? v) =>
        (v as List).cast<Map<String, dynamic>>();
    return HealthReport(
      checkedAt: DateTime.parse(j['checkedAt'] as String),
      source: j['source'] as String?,
      storageAvailable: j['storageAvailable'] == true,
      disks: list(j['disks']).map(DiskHealth.fromJson).toList(),
      pools: [
        for (final p in list(j['pools']))
          PoolHealth(
            p['name'] as String,
            p['state'] as String,
            (p['capacityPercent'] as num).toInt(),
          ),
      ],
      space: [
        for (final s in list(j['space']))
          SpaceHealth(
            s['name'] as String,
            (s['totalBytes'] as num).toInt(),
            (s['freeBytes'] as num).toInt(),
            _status(s['status']),
          ),
      ],
      active: list(alerts['active']).map(HealthAlert.fromJson).toList(),
      resolved: list(alerts['resolved']).map(HealthAlert.fromJson).toList(),
    );
  }

  final DateTime checkedAt;

  /// smartctl, windows, ou `null` (o servidor não consegue ler os discos).
  final String? source;
  final bool storageAvailable;
  final List<DiskHealth> disks;
  final List<PoolHealth> pools;
  final List<SpaceHealth> space;
  final List<HealthAlert> active;
  final List<HealthAlert> resolved;
}

/// Quantos alertas ativos há.
class AlertCounts {
  const AlertCounts(this.warning, this.critical);

  final int warning;
  final int critical;

  int get total => warning + critical;
}

/// Saúde dos discos do servidor (só o admin).
class HealthRepository {
  HealthRepository(this._api);

  final ApiClient _api;

  Future<HealthReport> report() async =>
      HealthReport.fromJson(await _api.get('/admin/health'));

  /// Verifica agora (lê os discos outra vez; pode demorar uns segundos).
  Future<HealthReport> checkNow() async =>
      HealthReport.fromJson(await _api.post('/admin/health/check'));

  Future<AlertCounts> counts() async {
    final data = await _api.get('/admin/health/alerts/count');
    return AlertCounts(
      (data['warning'] as num).toInt(),
      (data['critical'] as num).toInt(),
    );
  }
}
