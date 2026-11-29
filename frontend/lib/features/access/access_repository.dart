import '../../core/api/api_client.dart';

/// Estado de um pedido de certificado.
enum CertJob { idle, working, ok, error }

CertJob _job(Object? v) => switch (v) {
  'working' => CertJob.working,
  'ok' => CertJob.ok,
  'error' => CertJob.error,
  _ => CertJob.idle,
};

DateTime? _date(Object? v) => v == null ? null : DateTime.parse(v as String);

/// Acesso de fora de casa: Tailscale, domínio público e HTTPS.
class AccessStatus {
  const AccessStatus({
    required this.httpsListening,
    required this.httpsPort,
    required this.httpsError,
    required this.tailscaleEnabled,
    required this.tailscaleInstalled,
    required this.tailscaleRunning,
    required this.tailscaleHttpsEnabled,
    required this.tailscaleHost,
    required this.tailscaleJob,
    required this.tailscaleError,
    required this.tailscaleValidTo,
    required this.domain,
    required this.email,
    required this.domainPublicOnly,
    required this.domainJob,
    required this.domainError,
    required this.domainValidTo,
    required this.port80Listening,
    required this.port80Error,
    required this.resolvesTo,
    required this.publicUrl,
  });

  factory AccessStatus.fromJson(Map<String, dynamic> j) {
    final s = (j['settings'] as Map).cast<String, dynamic>();
    final h = (j['https'] as Map).cast<String, dynamic>();
    final t = (j['tailscale'] as Map).cast<String, dynamic>();
    final d = (j['domain'] as Map).cast<String, dynamic>();
    final p80 = (d['port80'] as Map).cast<String, dynamic>();
    return AccessStatus(
      httpsListening: h['listening'] == true,
      httpsPort: (h['port'] as num).toInt(),
      httpsError: h['error'] as String?,
      tailscaleEnabled: s['tailscale'] == true,
      tailscaleInstalled: t['installed'] == true,
      tailscaleRunning: t['backendState'] == 'Running',
      tailscaleHttpsEnabled: t['httpsEnabled'] == true,
      tailscaleHost: t['hostname'] as String?,
      tailscaleJob: _job(t['state']),
      tailscaleError: t['error'] as String?,
      tailscaleValidTo: _date(t['validTo']),
      domain: s['domain'] as String?,
      email: s['email'] as String?,
      domainPublicOnly: s['domainPublicOnly'] != false,
      domainJob: _job(d['state']),
      domainError: d['error'] as String?,
      domainValidTo: _date(d['validTo']),
      port80Listening: p80['listening'] == true,
      port80Error: p80['error'] as String?,
      resolvesTo: [for (final ip in d['resolvesTo'] as List) ip as String],
      publicUrl: j['publicUrl'] as String?,
    );
  }

  final bool httpsListening;
  final int httpsPort;
  final String? httpsError;
  final bool tailscaleEnabled;
  final bool tailscaleInstalled;
  final bool tailscaleRunning;
  final bool tailscaleHttpsEnabled;
  final String? tailscaleHost;
  final CertJob tailscaleJob;
  final String? tailscaleError;
  final DateTime? tailscaleValidTo;
  final String? domain;
  final String? email;
  final bool domainPublicOnly;
  final CertJob domainJob;
  final String? domainError;
  final DateTime? domainValidTo;
  final bool port80Listening;
  final String? port80Error;
  final List<String> resolvesTo;
  final String? publicUrl;

  /// Algum certificado a ser pedido agora (a app vai perguntando).
  bool get busy =>
      tailscaleJob == CertJob.working || domainJob == CertJob.working;
}

/// Ecrã "Acesso" (só o admin).
class AccessRepository {
  AccessRepository(this._api);

  final ApiClient _api;
  static const _base = '/admin/access';

  Future<AccessStatus> status() async =>
      AccessStatus.fromJson(await _api.get(_base));

  Future<AccessStatus> setTailscale(bool enabled) async =>
      AccessStatus.fromJson(
        await _api.put('$_base/tailscale', data: {'enabled': enabled}),
      );

  Future<AccessStatus> setDomain({
    required String domain,
    required String email,
    required bool publicOnly,
  }) async => AccessStatus.fromJson(
    await _api.put(
      '$_base/domain',
      data: {'domain': domain, 'email': email, 'publicOnly': publicOnly},
    ),
  );

  Future<AccessStatus> removeDomain() async =>
      AccessStatus.fromJson(await _api.delete('$_base/domain'));

  Future<AccessStatus> update({bool? domainPublicOnly, int? httpsPort}) async =>
      AccessStatus.fromJson(
        await _api.patch(
          _base,
          data: {
            'domainPublicOnly': ?domainPublicOnly,
            'httpsPort': ?httpsPort,
          },
        ),
      );
}
