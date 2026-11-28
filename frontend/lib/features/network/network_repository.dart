import 'dart:typed_data';

import '../../core/api/api_client.dart';

/// Um ponto do gráfico do tráfego: bytes por segundo nesse segundo.
class TrafficSample {
  const TrafficSample(this.at, this.rxPerSecond, this.txPerSecond);

  final DateTime at;
  final double rxPerSecond;
  final double txPerSecond;
}

/// Tráfego do servidor nos últimos 60 s (e se é possível medir no sistema dele).
class Traffic {
  const Traffic(this.available, this.samples);

  final bool available;
  final List<TrafficSample> samples;
}

/// Resultado de um teste de velocidade (Mbps).
class SpeedResult {
  const SpeedResult({
    required this.downloadMbps,
    required this.uploadMbps,
    this.latencyMs,
  });

  final double downloadMbps;
  final double uploadMbps;
  final int? latencyMs;
}

/// Rede do servidor: tráfego em tempo real e testes de velocidade.
class NetworkRepository {
  NetworkRepository(this._api, {DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  final ApiClient _api;
  final DateTime Function() _clock;

  /// Tamanho de cada teste entre a app e o servidor.
  static const testBytes = 10 * 1000 * 1000;

  Future<Traffic> traffic() async {
    final data = await _api.get('/network/traffic');
    return Traffic(data['available'] == true, [
      for (final s in data['samples'] as List)
        TrafficSample(
          DateTime.parse((s as Map)['at'] as String),
          (s['rxPerSecond'] as num).toDouble(),
          (s['txPerSecond'] as num).toDouble(),
        ),
    ]);
  }

  static double _mbps(int bytes, Duration took) => took.inMicroseconds <= 0
      ? 0
      : bytes * 8 / (took.inMicroseconds / 1e6) / 1e6;

  /// Mede a ligação entre esta app e o servidor: descarrega e envia [bytes] de teste.
  Future<SpeedResult> testAppToServer({int bytes = testBytes}) async {
    var t0 = _clock();
    final down = await _api.getBytes(
      '/network/speedtest/download',
      query: {'bytes': '$bytes'},
    );
    final downloadTook = _clock().difference(t0);
    t0 = _clock();
    await _api.putBytes('/network/speedtest/upload', Uint8List(bytes));
    final uploadTook = _clock().difference(t0);
    return SpeedResult(
      downloadMbps: _mbps(down.length, downloadTook),
      uploadMbps: _mbps(bytes, uploadTook),
    );
  }

  /// O servidor mede a internet dele (Cloudflare). Demora uns segundos.
  Future<SpeedResult> testServerInternet() async {
    final data = await _api.post('/network/internet-test');
    return SpeedResult(
      downloadMbps: (data['downloadMbps'] as num).toDouble(),
      uploadMbps: (data['uploadMbps'] as num).toDouble(),
      latencyMs: (data['latencyMs'] as num?)?.toInt(),
    );
  }
}
