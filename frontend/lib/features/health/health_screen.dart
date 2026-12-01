import 'package:material_ui/material_ui.dart';

import '../../core/api/api_exception.dart';
import '../../core/format/format.dart';
import '../../l10n/l10n.dart';
import 'health_repository.dart';
import '../../theme/app_theme.dart';

String _when(DateTime d) {
  final l = d.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(l.day)}/${two(l.month)}/${l.year} ${two(l.hour)}:${two(l.minute)}';
}

/// Cor e ícone de cada estado.
(IconData, Color) _look(HealthStatus s, BuildContext context) {
  final c = Theme.of(context).colorScheme;
  final app = context.appColors;
  return switch (s) {
    HealthStatus.ok => (Icons.check_circle, app.success),
    HealthStatus.warning => (Icons.warning_amber_rounded, app.warning),
    HealthStatus.critical => (Icons.error, c.error),
    HealthStatus.unknown => (Icons.help_outline, c.outline),
  };
}

/// "Saúde dos discos" (admin): alertas, discos (SMART), pools ZFS e espaço livre.
/// O servidor verifica sozinho de tempos a tempos e manda email aos admins com problemas novos.
class HealthScreen extends StatefulWidget {
  const HealthScreen({super.key, required this.health});

  final HealthRepository health;

  @override
  State<HealthScreen> createState() => _HealthScreenState();
}

class _HealthScreenState extends State<HealthScreen> {
  HealthReport? _report;
  String? _error;
  bool _checking = false;

  @override
  void initState() {
    super.initState();
    _run(widget.health.report);
  }

  Future<void> _run(Future<HealthReport> Function() load) async {
    setState(() => _checking = true);
    try {
      final r = await load();
      if (mounted) {
        setState(() {
          _report = r;
          _error = null;
        });
      }
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final r = _report;
    return Scaffold(
      appBar: AppBar(
        title: Text(l.healthTitle),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: l.healthCheckNow,
            onPressed: _checking ? null : () => _run(widget.health.checkNow),
          ),
        ],
      ),
      body: r == null
          ? Center(
              child: _error != null
                  ? Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(_error!, textAlign: TextAlign.center),
                    )
                  : const CircularProgressIndicator(),
            )
          : _ReportView(report: r, checking: _checking, error: _error),
    );
  }
}

class _ReportView extends StatelessWidget {
  const _ReportView({
    required this.report,
    required this.checking,
    required this.error,
  });

  final HealthReport report;
  final bool checking;
  final String? error;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final r = report;
    final critical = r.active.any((a) => a.critical);
    final overall = r.active.isEmpty
        ? HealthStatus.ok
        : critical
        ? HealthStatus.critical
        : HealthStatus.warning;
    final (icon, color) = _look(overall, context);
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (checking) const LinearProgressIndicator(),
        if (error != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(error!, style: TextStyle(color: colors.error)),
          ),
        Card(
          child: ListTile(
            leading: Icon(icon, color: color, size: 36),
            title: Text(
              r.active.isEmpty
                  ? l.healthAllGood
                  : l.healthProblems(r.active.length),
              style: theme.textTheme.titleMedium,
            ),
            subtitle: Text(l.healthCheckedAt(_when(r.checkedAt))),
          ),
        ),
        for (final a in r.active) _AlertTile(alert: a),
        const SizedBox(height: 16),
        Text(l.healthDisks, style: theme.textTheme.titleMedium),
        const SizedBox(height: 4),
        if (r.source == null)
          Text(l.healthNoSmart)
        else if (r.disks.isEmpty)
          Text(l.healthNoDisks)
        else
          for (final d in r.disks) _DiskTile(disk: d),
        if (r.pools.isNotEmpty) ...[
          const SizedBox(height: 16),
          Text(l.healthPools, style: theme.textTheme.titleMedium),
          for (final p in r.pools)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(
                Icons.layers,
                color: _look(
                  p.state == 'ONLINE' ? HealthStatus.ok : HealthStatus.critical,
                  context,
                ).$2,
              ),
              title: Text(p.name),
              subtitle: Text(l.healthPoolLine(p.state, p.capacityPercent)),
            ),
        ],
        const SizedBox(height: 16),
        Text(l.healthSpace, style: theme.textTheme.titleMedium),
        if (!r.storageAvailable)
          Text(l.healthStorageMissing, style: TextStyle(color: colors.error)),
        for (final s in r.space) _SpaceTile(space: s),
        if (r.resolved.isNotEmpty) ...[
          const SizedBox(height: 8),
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            title: Text(l.healthHistory),
            children: [for (final a in r.resolved) _AlertTile(alert: a)],
          ),
        ],
        const SizedBox(height: 8),
        Text(l.healthEmailNote, style: theme.textTheme.bodySmall),
      ],
    );
  }
}

class _AlertTile extends StatelessWidget {
  const _AlertTile({required this.alert});

  final HealthAlert alert;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final resolved = alert.resolvedAt != null;
    final (icon, color) = _look(
      resolved
          ? HealthStatus.ok
          : alert.critical
          ? HealthStatus.critical
          : HealthStatus.warning,
      context,
    );
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(icon, color: color),
      title: Text(alert.message),
      subtitle: Text(
        resolved
            ? l.healthResolvedAt(_when(alert.resolvedAt!))
            : l.healthSince(_when(alert.firstSeen)),
      ),
    );
  }
}

class _DiskTile extends StatelessWidget {
  const _DiskTile({required this.disk});

  final DiskHealth disk;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final d = disk;
    final (icon, color) = _look(d.status, context);
    final details = [
      switch (d.kind) {
        'hdd' => 'HDD',
        'ssd' => 'SSD',
        'nvme' => 'NVMe',
        _ => null,
      },
      if (d.sizeBytes != null) formatBytes(d.sizeBytes!),
      if (d.temperatureC != null) '${d.temperatureC} °C',
      if (d.powerOnHours != null) l.healthHours(d.powerOnHours!),
      if (d.wearPercent != null) l.healthWear(d.wearPercent!),
      if (d.badSectors != null) l.healthBadSectors(d.badSectors!),
    ].whereType<String>().join(' · ');
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(d.kind == 'hdd' ? Icons.album : Icons.memory, color: color),
      title: Text(d.name),
      subtitle: Text(details),
      trailing: Icon(icon, color: color),
    );
  }
}

class _SpaceTile extends StatelessWidget {
  const _SpaceTile({required this.space});

  final SpaceHealth space;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final s = space;
    final used = s.totalBytes <= 0 ? 0.0 : 1 - s.freeBytes / s.totalBytes;
    final (_, color) = _look(s.status, context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(s.name),
          const SizedBox(height: 4),
          LinearProgressIndicator(value: used.clamp(0, 1), color: color),
          const SizedBox(height: 4),
          Text(
            l.healthFreeOf(formatBytes(s.freeBytes), formatBytes(s.totalBytes)),
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}
