import 'dart:async';
import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../../core/api/api_exception.dart';
import '../../core/format/format.dart';
import '../../l10n/l10n.dart';
import 'network_repository.dart';

/// "Network" (admin): real-time server traffic (updated every second) and speed tests
/// between the app and the server and of the server's internet connection.
class NetworkScreen extends StatefulWidget {
  const NetworkScreen({
    super.key,
    required this.network,
    this.refreshEvery = const Duration(seconds: 1),
  });

  final NetworkRepository network;
  final Duration refreshEvery;

  @override
  State<NetworkScreen> createState() => _NetworkScreenState();
}

class _NetworkScreenState extends State<NetworkScreen> {
  Traffic? _traffic;
  String? _trafficError;
  Timer? _timer;

  SpeedResult? _appTest;
  SpeedResult? _internetTest;
  bool _testingApp = false;
  bool _testingInternet = false;
  String? _testError;

  @override
  void initState() {
    super.initState();
    _refresh();
    _timer = Timer.periodic(widget.refreshEvery, (_) => _refresh());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _refresh() async {
    try {
      final t = await widget.network.traffic();
      if (mounted) {
        setState(() {
          _traffic = t;
          _trafficError = null;
        });
      }
    } on ApiException catch (e) {
      if (mounted) setState(() => _trafficError = e.message);
    }
  }

  Future<void> _testApp() async {
    setState(() {
      _testingApp = true;
      _testError = null;
    });
    try {
      final r = await widget.network.testAppToServer();
      if (mounted) setState(() => _appTest = r);
    } on ApiException catch (e) {
      if (mounted) setState(() => _testError = e.message);
    } finally {
      if (mounted) setState(() => _testingApp = false);
    }
  }

  Future<void> _testInternet() async {
    setState(() {
      _testingInternet = true;
      _testError = null;
    });
    try {
      final r = await widget.network.testServerInternet();
      if (mounted) setState(() => _internetTest = r);
    } on ApiException catch (e) {
      if (mounted) setState(() => _testError = e.message);
    } finally {
      if (mounted) setState(() => _testingInternet = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final t = _traffic;
    final last = t == null || t.samples.isEmpty ? null : t.samples.last;
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: Text(l.networkTitle)),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            l.networkTraffic,
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          if (_trafficError != null)
            Text(_trafficError!)
          else if (t == null)
            const LinearProgressIndicator()
          else if (!t.available)
            Text(l.networkUnavailable)
          else ...[
            Row(
              children: [
                _Legend(
                  color: colors.primary,
                  label: l.networkReceiving(
                    formatSpeed(last?.rxPerSecond ?? 0),
                  ),
                ),
                const SizedBox(width: 16),
                _Legend(
                  color: colors.tertiary,
                  label: l.networkSending(formatSpeed(last?.txPerSecond ?? 0)),
                ),
              ],
            ),
            const SizedBox(height: 8),
            SizedBox(
              height: 140,
              child: CustomPaint(
                painter: _TrafficChart(
                  t.samples,
                  colors.primary,
                  colors.tertiary,
                ),
                size: Size.infinite,
              ),
            ),
            if (t.samples.isEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(l.networkWarmingUp),
              ),
          ],
          const Divider(height: 32),
          Text(
            l.networkAppTest,
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 4),
          Text(l.networkAppTestExplain),
          const SizedBox(height: 8),
          _ResultRow(result: _appTest, busy: _testingApp),
          Align(
            alignment: Alignment.centerLeft,
            child: FilledButton.tonalIcon(
              onPressed: _testingApp || _testingInternet ? null : _testApp,
              icon: const Icon(Icons.swap_vert),
              label: Text(l.networkRunTest),
            ),
          ),
          const Divider(height: 32),
          Text(
            l.networkInternetTest,
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 4),
          Text(l.networkInternetTestExplain),
          const SizedBox(height: 8),
          _ResultRow(result: _internetTest, busy: _testingInternet),
          Align(
            alignment: Alignment.centerLeft,
            child: FilledButton.tonalIcon(
              onPressed: _testingApp || _testingInternet ? null : _testInternet,
              icon: const Icon(Icons.public),
              label: Text(l.networkRunTest),
            ),
          ),
          if (_testError != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(_testError!, style: TextStyle(color: colors.error)),
            ),
        ],
      ),
    );
  }
}

class _Legend extends StatelessWidget {
  const _Legend({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(width: 12, height: 12, color: color),
      const SizedBox(width: 6),
      Text(label),
    ],
  );
}

class _ResultRow extends StatelessWidget {
  const _ResultRow({required this.result, required this.busy});

  final SpeedResult? result;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final r = result;
    if (busy) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Row(
          children: [
            const SizedBox.square(
              dimension: 16,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            const SizedBox(width: 8),
            Text(l.networkTesting),
          ],
        ),
      );
    }
    if (r == null) return const SizedBox(height: 8);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(
        [
          l.networkDownload(r.downloadMbps.toStringAsFixed(1)),
          l.networkUpload(r.uploadMbps.toStringAsFixed(1)),
          if (r.latencyMs != null) l.networkLatency(r.latencyMs!),
        ].join(' · '),
        style: Theme.of(context).textTheme.titleSmall,
      ),
    );
  }
}

/// Two lines (received and sent) over the last 60 s, scaled to the largest value.
class _TrafficChart extends CustomPainter {
  _TrafficChart(this.samples, this.rxColor, this.txColor);

  final List<TrafficSample> samples;
  final Color rxColor;
  final Color txColor;

  @override
  void paint(Canvas canvas, Size size) {
    final axis = Paint()
      ..color = rxColor.withValues(alpha: 0.15)
      ..strokeWidth = 1;
    canvas.drawLine(
      Offset(0, size.height),
      Offset(size.width, size.height),
      axis,
    );
    if (samples.length < 2) return;
    final top = samples.fold<double>(
      1,
      (m, s) => max(m, max(s.rxPerSecond, s.txPerSecond)),
    );
    void line(double Function(TrafficSample) value, Color color) {
      final path = Path();
      for (var i = 0; i < samples.length; i++) {
        final x = size.width * i / (60 - 1);
        final y = size.height - size.height * value(samples[i]) / top;
        i == 0 ? path.moveTo(x, y) : path.lineTo(x, y);
      }
      canvas.drawPath(
        path,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );
    }

    line((s) => s.rxPerSecond, rxColor);
    line((s) => s.txPerSecond, txColor);
  }

  @override
  bool shouldRepaint(_TrafficChart old) => old.samples != samples;
}
