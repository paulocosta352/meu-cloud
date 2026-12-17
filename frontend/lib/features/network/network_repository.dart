import 'dart:typed_data';

import '../../core/api/api_client.dart';

/// A traffic chart point: bytes per second in that second.
class TrafficSample {
  const TrafficSample(this.at, this.rxPerSecond, this.txPerSecond);

  final DateTime at;
  final double rxPerSecond;
  final double txPerSecond;
}

/// Server traffic over the last 60 s (and whether it can be measured on its OS).
class Traffic {
  const Traffic(this.available, this.samples);

  final bool available;
  final List<TrafficSample> samples;
}

/// Speed test result (Mbps).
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

/// Server network: real-time traffic and speed tests.
class NetworkRepository {
  NetworkRepository(this._api, {DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  final ApiClient _api;
  final DateTime Function() _clock;

  /// Size of each test between the app and the server.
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

  /// Measures the connection between this app and the server: downloads and uploads [bytes] of test data.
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

  /// The server measures its own internet connection (Cloudflare). Takes a few seconds.
  Future<SpeedResult> testServerInternet() async {
    final data = await _api.post('/network/internet-test');
    return SpeedResult(
      downloadMbps: (data['downloadMbps'] as num).toDouble(),
      uploadMbps: (data['uploadMbps'] as num).toDouble(),
      latencyMs: (data['latencyMs'] as num?)?.toInt(),
    );
  }
}
