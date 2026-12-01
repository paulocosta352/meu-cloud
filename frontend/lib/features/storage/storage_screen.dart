import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/api_exception.dart';
import '../../core/format/format.dart';
import '../external/external_folders_screen.dart';
import '../external/external_repository.dart';
import '../access/access_repository.dart';
import '../disks/disks_repository.dart';
import '../gamedisk/gamedisk_repository.dart';
import '../gamedisk/gamedisk_screen.dart';
import '../disks/disks_screen.dart';
import '../access/access_screen.dart';
import '../health/health_repository.dart';
import '../server_backup/server_backup_repository.dart';
import '../server_backup/server_backup_screen.dart';
import '../health/health_screen.dart';
import '../network/network_repository.dart';
import '../network/network_screen.dart';
import 'migration_screen.dart';
import 'server_settings_screen.dart';
import 'storage_repository.dart';
import 'storage_status.dart';
import '../../l10n/l10n.dart';
import '../../theme/fade_switch.dart';
import '../../theme/app_theme.dart';

const _gb = 1024 * 1024 * 1024;

/// Onde estão os ficheiros, quanto espaço está ocupado e as quotas.
/// O admin pode definir a quota da cloud e a de cada utilizador.
class StorageScreen extends StatefulWidget {
  const StorageScreen({
    super.key,
    required this.storage,
    this.isAdmin = false,
    this.external,
    this.network,
    this.health,
    this.serverBackup,
    this.access,
    this.disks,
    this.games,
  });

  final StorageRepository storage;

  /// Rede do servidor (admin). Se definido, mostra o botão.
  final NetworkRepository? network;

  /// Saúde dos discos (admin). Se definido, mostra o botão (com o número de alertas).
  final HealthRepository? health;

  /// Backup do servidor para fora (admin). Se definido, mostra o botão.
  final ServerBackupRepository? serverBackup;

  /// Acesso de fora de casa e HTTPS (admin). Se definido, mostra o botão.
  final AccessRepository? access;

  /// Discos e redundância (admin). Se definido, mostra o botão.
  final DisksRepository? disks;

  /// Disco de jogos (admin). Se definido, mostra o botão.
  final GameDiskRepository? games;
  final bool isAdmin;

  /// Pastas dos discos (admin). Se definido, mostra o botão.
  final ExternalRepository? external;

  @override
  State<StorageScreen> createState() => _StorageScreenState();
}

class _StorageScreenState extends State<StorageScreen> {
  StorageStatus? _status;
  String? _error;
  bool _loading = true;
  AlertCounts? _alerts;

  @override
  void initState() {
    super.initState();
    _load();
    _loadAlerts();
  }

  /// Quantos alertas de saúde dos discos há (para o número no botão).
  Future<void> _loadAlerts() async {
    final health = widget.health;
    if (!widget.isAdmin || health == null) return;
    try {
      final counts = await health.counts();
      if (mounted) setState(() => _alerts = counts);
    } on ApiException {
      // Sem número: o botão continua lá.
    }
  }

  /// [refresh] = o servidor recalcula tudo (botão Atualizar / puxar para baixo).
  Future<void> _load({bool refresh = false}) async {
    setState(() => _loading = true);
    try {
      final status = await widget.storage.status(refresh: refresh);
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

  Future<void> _editQuota({
    required String title,
    required int? current,
    required Future<void> Function(int? bytes) save,
  }) async {
    final choice = await showDialog<_QuotaChoice>(
      context: context,
      builder: (_) => _QuotaDialog(title: title, current: current),
    );
    if (choice == null) return; // cancelou
    try {
      await save(choice.bytes);
      await _load();
    } on ApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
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
      final s = _status!;
      body = _StatusView(
        status: s,
        onEditCloudQuota: widget.isAdmin
            ? () => _editQuota(
                title: context.l10n.storageCloudQuota,
                current: s.cloudQuota,
                save: widget.storage.setCloudQuota,
              )
            : null,
        onEditUserQuota: widget.isAdmin
            ? (u) => _editQuota(
                title: context.l10n.storageUserQuota(u.username),
                current: u.quotaBytes,
                save: (bytes) => widget.storage.setUserQuota(u.id, bytes),
              )
            : null,
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(context.l10n.storageTitle),
        actions: [
          if (widget.isAdmin && widget.games != null)
            IconButton(
              icon: const Icon(Icons.sports_esports_outlined),
              tooltip: context.l10n.gameDiskTitle,
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => GameDiskScreen(games: widget.games!),
                ),
              ),
            ),
          if (widget.isAdmin && widget.disks != null)
            IconButton(
              icon: const Icon(Icons.dns_outlined),
              tooltip: context.l10n.disksTitle,
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => DisksScreen(
                    disks: widget.disks!,
                    storage: widget.storage,
                  ),
                ),
              ),
            ),
          if (widget.isAdmin && widget.access != null)
            IconButton(
              icon: const Icon(Icons.public),
              tooltip: context.l10n.accessTitle,
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => AccessScreen(access: widget.access!),
                ),
              ),
            ),
          if (widget.isAdmin && widget.serverBackup != null)
            IconButton(
              icon: const Icon(Icons.cloud_sync_outlined),
              tooltip: context.l10n.serverBackupTitle,
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  settings: const RouteSettings(
                    name: ServerBackupScreen.routeName,
                  ),
                  builder: (_) =>
                      ServerBackupScreen(backup: widget.serverBackup!),
                ),
              ),
            ),
          if (widget.isAdmin && widget.health != null)
            IconButton(
              icon: Badge(
                isLabelVisible: (_alerts?.total ?? 0) > 0,
                label: Text('${_alerts?.total ?? 0}'),
                backgroundColor: (_alerts?.critical ?? 0) > 0
                    ? Theme.of(context).colorScheme.error
                    : context.appColors.warning,
                child: const Icon(Icons.monitor_heart_outlined),
              ),
              tooltip: context.l10n.healthTitle,
              onPressed: () async {
                await Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => HealthScreen(health: widget.health!),
                  ),
                );
                _loadAlerts();
              },
            ),
          if (widget.isAdmin && widget.network != null)
            IconButton(
              icon: const Icon(Icons.network_check),
              tooltip: context.l10n.networkTitle,
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => NetworkScreen(network: widget.network!),
                ),
              ),
            ),
          if (widget.isAdmin && widget.external != null)
            IconButton(
              icon: const Icon(Icons.storage),
              tooltip: context.l10n.externalTitle,
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) =>
                      ExternalFoldersScreen(repository: widget.external!),
                ),
              ),
            ),
          if (widget.isAdmin)
            IconButton(
              icon: const Icon(Icons.drive_file_move_outline),
              tooltip: context.l10n.migrationOpen,
              onPressed: () async {
                await Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => MigrationScreen(storage: widget.storage),
                  ),
                );
                if (mounted) await _load(refresh: true);
              },
            ),
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: context.l10n.refresh,
            onPressed: _loading ? null : () => _load(refresh: true),
          ),
        ],
      ),
      body: Column(
        children: [
          // Admin: todas as ferramentas do servidor numa lista clara.
          if (widget.isAdmin)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton.tonalIcon(
                  icon: const Icon(Icons.settings),
                  label: Text(context.l10n.serverSettingsTitle),
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => ServerSettingsScreen(
                        storage: widget.storage,
                        disks: widget.disks,
                        external: widget.external,
                        health: widget.health,
                        serverBackup: widget.serverBackup,
                        access: widget.access,
                        network: widget.network,
                        games: widget.games,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          Expanded(
            child: RefreshIndicator(
              onRefresh: () => _load(refresh: true),
              child: FadeSwitch(
                state: _status == null && _loading
                    ? 'loading'
                    : _error != null
                    ? 'error'
                    : 'status',
                child: body,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _StatusView extends StatelessWidget {
  const _StatusView({
    required this.status,
    this.onEditCloudQuota,
    this.onEditUserQuota,
  });

  final StorageStatus status;

  /// Só definidos para o admin.
  final VoidCallback? onEditCloudQuota;
  final void Function(UserUsage user)? onEditUserQuota;

  @override
  Widget build(BuildContext context) {
    final s = status;
    final colors = Theme.of(context).colorScheme;
    final time = TimeOfDay.fromDateTime(s.computedAt.toLocal()).format(context);
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _Section(
          title: context.l10n.storageLocal,
          icon: Icons.storage,
          children: [
            _Row(
              context.l10n.storageStatus,
              context.l10n.storageAvailable,
              icon: Icons.check_circle,
            ),
            if (s.path != null) _Row(context.l10n.storageServerFolder, s.path!),
          ],
        ),
        _Section(
          title: context.l10n.storageServerDisk,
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
              label: context.l10n.appTitle,
              value: s.cloudUsed,
            ),
            _Legend(
              color: colors.tertiary,
              label: context.l10n.storageOthers,
              value: s.otherUsed,
            ),
            _Legend(
              color: colors.surfaceContainerHighest,
              label: context.l10n.storageFree,
              value: s.diskFree,
            ),
            _Row(context.l10n.storageTotal, formatBytes(s.diskTotal)),
          ],
        ),
        _Section(
          title: context.l10n.appTitle,
          icon: Icons.cloud,
          trailing: onEditCloudQuota == null
              ? null
              : _EditButton(
                  tooltip: context.l10n.storageEditCloudQuota,
                  onPressed: onEditCloudQuota!,
                ),
          children: [
            _QuotaRow(used: s.cloudUsed, quota: s.cloudQuota),
            _Row(context.l10n.storageFiles, '${s.cloudFiles}'),
            _Row(
              context.l10n.storagePersonalSpaces,
              formatBytes(s.personalBytes),
            ),
            _Row(
              context.l10n.storageSharedSpace,
              '${formatBytes(s.sharedBytes)} · ${context.l10n.storageFileCount(s.sharedFiles)}',
            ),
            _Row(context.l10n.storageUsers, '${s.userCount}'),
          ],
        ),
        _Section(
          title: context.l10n.storageMySpace,
          icon: Icons.person,
          children: [
            _QuotaRow(used: s.myBytes, quota: s.myQuota),
            _Row(context.l10n.storageFiles, '${s.myFiles}'),
          ],
        ),
        if (s.users.isNotEmpty)
          _Section(
            title: context.l10n.storagePerUser,
            icon: Icons.group,
            children: [
              for (final u in s.users)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _Row(
                              u.username,
                              context.l10n.storageFileCount(u.files),
                            ),
                            _QuotaRow(used: u.bytes, quota: u.quotaBytes),
                          ],
                        ),
                      ),
                      if (onEditUserQuota != null)
                        _EditButton(
                          tooltip: context.l10n.storageEditUserQuota(
                            u.username,
                          ),
                          onPressed: () => onEditUserQuota!(u),
                        ),
                    ],
                  ),
                ),
            ],
          ),
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(
            context.l10n.storageUpdatedAt(time),
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
      ],
    );
  }
}

/// "X de Y (Z%)" com barra, ou "X · sem limite".
class _QuotaRow extends StatelessWidget {
  const _QuotaRow({required this.used, required this.quota});

  final int used;
  final int? quota;

  @override
  Widget build(BuildContext context) {
    final q = quota;
    if (q == null) {
      return _Row(
        context.l10n.storageUsed,
        context.l10n.storageUsedNoLimit(formatBytes(used)),
      );
    }
    final fraction = q > 0 ? used / q : 1.0;
    final colors = Theme.of(context).colorScheme;
    // Perto do limite (90%), a barra fica vermelha.
    final color = fraction >= 0.9 ? colors.error : colors.primary;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Row(
          context.l10n.storageUsed,
          context.l10n.storageUsedOf(
            formatBytes(used),
            formatBytes(q),
            (fraction * 100).clamp(0, 999).round(),
          ),
        ),
        const SizedBox(height: 4),
        _UsageBar(segments: [(used, color)], total: q, height: 8),
        const SizedBox(height: 4),
      ],
    );
  }
}

class _EditButton extends StatelessWidget {
  const _EditButton({required this.tooltip, required this.onPressed});

  final String tooltip;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => IconButton(
    icon: const Icon(Icons.edit, size: 20),
    tooltip: tooltip,
    onPressed: onPressed,
  );
}

/// Resultado do diálogo: `bytes == null` = sem limite.
class _QuotaChoice {
  const _QuotaChoice(this.bytes);
  final int? bytes;
}

/// Pede a quota em GB (aceita vírgula ou ponto) ou "Sem limite".
class _QuotaDialog extends StatefulWidget {
  const _QuotaDialog({required this.title, required this.current});

  final String title;
  final int? current;

  @override
  State<_QuotaDialog> createState() => _QuotaDialogState();
}

class _QuotaDialogState extends State<_QuotaDialog> {
  late final _controller = TextEditingController(
    text: widget.current == null
        ? ''
        : _trimZeros((widget.current! / _gb).toStringAsFixed(2)),
  );
  String? _error;

  static String _trimZeros(String s) => s
      .replaceFirst(RegExp(r'\.?0+$'), '')
      .replaceAll('.', strings.decimalSeparator);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _save() {
    final gb = double.tryParse(_controller.text.trim().replaceAll(',', '.'));
    if (gb == null || gb <= 0) {
      setState(() => _error = context.l10n.storageQuotaInvalid);
      return;
    }
    Navigator.pop(context, _QuotaChoice((gb * _gb).round()));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      scrollable: true, // com o teclado aberto, o diálogo faz scroll
      title: Text(widget.title),
      content: TextField(
        controller: _controller,
        autofocus: true,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        inputFormatters: [
          FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
        ],
        decoration: InputDecoration(
          labelText: context.l10n.storageLimit,
          suffixText: 'GB',
          errorText: _error,
        ),
        onSubmitted: (_) => _save(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(context.l10n.cancel),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context, const _QuotaChoice(null)),
          child: Text(context.l10n.storageNoLimit),
        ),
        FilledButton(onPressed: _save, child: Text(context.l10n.save)),
      ],
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({
    required this.title,
    required this.icon,
    required this.children,
    this.trailing,
  });

  final String title;
  final IconData icon;
  final List<Widget> children;
  final Widget? trailing;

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
                Expanded(
                  child: Text(
                    title,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                ?trailing,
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
            Icon(icon, size: 16, color: context.appColors.success),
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
