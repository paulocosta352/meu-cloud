import 'package:material_ui/material_ui.dart';

import '../../core/api/api_exception.dart';
import '../../core/format/format.dart';
import 'storage_repository.dart';
import 'storage_status.dart';

/// Onde estão os ficheiros e quanto espaço está ocupado.
class StorageScreen extends StatefulWidget {
  const StorageScreen({super.key, required this.storage});

  final StorageRepository storage;

  @override
  State<StorageScreen> createState() => _StorageScreenState();
}

class _StorageScreenState extends State<StorageScreen> {
  StorageStatus? _status;
  String? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    setState(() => _loading = true);
    try {
      final status = await widget.storage.status();
      if (!mounted) return;
      setState(() {
        _status = status;
        _error = null;
      });
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final Widget body;
    if (_status == null && _loading) {
      body = const Center(child: CircularProgressIndicator());
    } else if (_error != null) {
      body = ListView(
        padding: const EdgeInsets.all(24),
        children: [
          const Icon(Icons.error_outline, size: 48),
          const SizedBox(height: 8),
          Text(_error!, textAlign: TextAlign.center),
        ],
      );
    } else {
      body = _StatusView(status: _status!);
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('Armazenamento'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: 'Atualizar',
            onPressed: _loading ? null : _refresh,
          ),
        ],
      ),
      body: RefreshIndicator(onRefresh: _refresh, child: body),
    );
  }
}

class _StatusView extends StatelessWidget {
  const _StatusView({required this.status});

  final StorageStatus status;

  @override
  Widget build(BuildContext context) {
    final s = status;
    final colors = Theme.of(context).colorScheme;
    final time = TimeOfDay.fromDateTime(s.computedAt.toLocal()).format(context);
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _Section(
          title: 'Local',
          icon: Icons.storage,
          children: [
            const _Row('Estado', 'Disponível', icon: Icons.check_circle),
            if (s.path != null) _Row('Pasta no servidor', s.path!),
          ],
        ),
        _Section(
          title: 'Disco do servidor',
          icon: Icons.album,
          children: [
            _UsageBar(
              segments: [
                (s.cloudUsed, colors.primary),
                (s.otherUsed, colors.tertiary),
              ],
              total: s.diskTotal,
            ),
            const SizedBox(height: 8),
            _Legend(
              color: colors.primary,
              label: 'Meu Cloud',
              value: s.cloudUsed,
            ),
            _Legend(
              color: colors.tertiary,
              label: 'Outros',
              value: s.otherUsed,
            ),
            _Legend(
              color: colors.surfaceContainerHighest,
              label: 'Livre',
              value: s.diskFree,
            ),
            _Row('Total', formatBytes(s.diskTotal)),
          ],
        ),
        _Section(
          title: 'Meu Cloud',
          icon: Icons.cloud,
          children: [
            _Row('Ocupado', formatBytes(s.cloudUsed)),
            _Row('Ficheiros', '${s.cloudFiles}'),
            _Row('Espaços pessoais', formatBytes(s.personalBytes)),
            _Row(
              'Espaço partilhado',
              '${formatBytes(s.sharedBytes)} · ${s.sharedFiles} ficheiro(s)',
            ),
            _Row('Utilizadores', '${s.userCount}'),
          ],
        ),
        _Section(
          title: 'O meu espaço',
          icon: Icons.person,
          children: [
            _Row('Ocupado', formatBytes(s.myBytes)),
            _Row('Ficheiros', '${s.myFiles}'),
          ],
        ),
        if (s.users.isNotEmpty)
          _Section(
            title: 'Por utilizador',
            icon: Icons.group,
            children: [
              for (final u in s.users) ...[
                _Row(
                  u.username,
                  '${formatBytes(u.bytes)} · ${u.files} ficheiro(s)',
                ),
                _UsageBar(
                  segments: [(u.bytes, colors.primary)],
                  total: s.cloudUsed,
                  height: 6,
                ),
                const SizedBox(height: 8),
              ],
            ],
          ),
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(
            'Atualizado às $time',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
      ],
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({
    required this.title,
    required this.icon,
    required this.children,
  });

  final String title;
  final IconData icon;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(icon, size: 20),
                const SizedBox(width: 8),
                Text(title, style: Theme.of(context).textTheme.titleMedium),
              ],
            ),
            const SizedBox(height: 12),
            ...children,
          ],
        ),
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row(this.label, this.value, {this.icon});

  final String label;
  final String value;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          Expanded(child: Text(label)),
          if (icon != null) ...[
            Icon(icon, size: 16, color: Colors.green),
            const SizedBox(width: 4),
          ],
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }
}

class _Legend extends StatelessWidget {
  const _Legend({
    required this.color,
    required this.label,
    required this.value,
  });

  final Color color;
  final String label;
  final int value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          Container(
            width: 12,
            height: 12,
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.circular(3),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(child: Text(label)),
          Text(formatBytes(value)),
        ],
      ),
    );
  }
}

/// Barra horizontal com vários segmentos (ex.: cloud + outros) sobre um fundo "livre".
class _UsageBar extends StatelessWidget {
  const _UsageBar({
    required this.segments,
    required this.total,
    this.height = 14,
  });

  final List<(int, Color)> segments;
  final int total;
  final double height;

  @override
  Widget build(BuildContext context) {
    final background = Theme.of(context).colorScheme.surfaceContainerHighest;
    return ClipRRect(
      borderRadius: BorderRadius.circular(height / 2),
      child: SizedBox(
        height: height,
        child: LayoutBuilder(
          builder: (context, constraints) => Stack(
            children: [
              Container(color: background),
              Row(
                children: [
                  for (final (value, color) in segments)
                    Container(
                      width: total > 0
                          ? constraints.maxWidth * (value / total).clamp(0, 1)
                          : 0,
                      color: color,
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
