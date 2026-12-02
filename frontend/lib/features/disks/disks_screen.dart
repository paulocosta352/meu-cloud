import 'dart:async';
import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../../core/api/api_exception.dart';
import '../../core/format/format.dart';
import '../../l10n/l10n.dart';
import '../storage/migration_screen.dart';
import '../storage/storage_repository.dart';
import '../../theme/app_theme.dart';
import 'disks_repository.dart';

/// Espaço útil e avarias aguentadas (as mesmas contas do servidor; é só uma previsão).
(int usable, int tolerates) estimate(
  String platform,
  PoolLayout layout,
  List<int> sizes,
) {
  if (sizes.isEmpty) return (0, 0);
  final n = sizes.length;
  final smallest = sizes.reduce(min);
  return switch (layout) {
    PoolLayout.single => (sizes.first, 0),
    PoolLayout.mirror =>
      platform == 'win32' ? (smallest * n ~/ 2, 1) : (smallest, n - 1),
    PoolLayout.parity => (smallest * (n - 1), 1),
    PoolLayout.parity2 => (smallest * (n - 2), 2),
  };
}

/// "Discos" (admin): ver os discos físicos e os conjuntos, e criar um conjunto novo (um
/// disco, espelho ou paridade) com a ferramenta do próprio sistema. Apaga os discos
/// escolhidos, por isso tem várias confirmações (e o servidor volta a verificar tudo).
class DisksScreen extends StatefulWidget {
  const DisksScreen({
    super.key,
    required this.disks,
    required this.storage,
    this.pollEvery = const Duration(seconds: 1),
  });

  final DisksRepository disks;
  final StorageRepository storage;
  final Duration pollEvery;

  @override
  State<DisksScreen> createState() => _DisksScreenState();
}

class _DisksScreenState extends State<DisksScreen> {
  DisksOverview? _overview;
  PoolJob? _job;
  String? _error;
  bool _busy = false;
  final Set<String> _selected = {};
  final Set<String> _wipe = {};
  PoolLayout? _layout;
  final _name = TextEditingController(text: 'meucloud');
  Timer? _poll;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _poll?.cancel();
    _name.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final overview = await widget.disks.overview();
      final job = await widget.disks.job();
      if (!mounted) return;
      setState(() {
        _overview = overview;
        _job = job;
        _error = null;
        // Discos que deixaram de existir ou de estar livres saem da escolha.
        final free = {
          for (final d in overview.disks)
            if (d.blocked == null) d.id,
        };
        _selected.removeWhere((id) => !free.contains(id));
        _wipe.removeWhere((id) => !_selected.contains(id));
        _fixLayout();
      });
      if (job?.running ?? false) _startPolling();
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  void _startPolling() {
    _poll ??= Timer.periodic(widget.pollEvery, (_) async {
      try {
        final job = await widget.disks.job();
        if (!mounted) return;
        setState(() => _job = job);
        if (!(job?.running ?? false)) {
          _poll?.cancel();
          _poll = null;
          _load();
        }
      } on ApiException {
        // tenta no próximo
      }
    });
  }

  /// Mantém o tipo escolhido se ainda for possível; senão escolhe o mais seguro.
  void _fixLayout() {
    final options = availableLayouts(
      _overview?.platform ?? '',
      _selected.length,
    );
    if (!options.contains(_layout)) {
      _layout = options.contains(PoolLayout.mirror)
          ? PoolLayout.mirror
          : options.firstOrNull;
    }
  }

  String _layoutName(PoolLayout l) {
    final t = context.l10n;
    return switch (l) {
      PoolLayout.single => t.disksLayoutSingle,
      PoolLayout.mirror => t.disksLayoutMirror,
      PoolLayout.parity => t.disksLayoutParity,
      PoolLayout.parity2 => t.disksLayoutParity2,
    };
  }

  String _blockedReason(String reason) {
    final l = context.l10n;
    return switch (reason) {
      'system' => l.disksBlockedSystem,
      'mounted' => l.disksBlockedMounted,
      'pool' => l.disksBlockedPool,
      _ => l.disksBlockedOther,
    };
  }

  Future<void> _review() async {
    final l = context.l10n;
    final overview = _overview!;
    final layout = _layout;
    if (layout == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final plan = await widget.disks.plan(
        diskIds: [
          for (final d in overview.disks)
            if (_selected.contains(d.id)) d.id,
        ],
        layout: layout,
        name: _name.text.trim(),
        wipe: _wipe.toList(),
      );
      if (!mounted) return;
      final go = await Navigator.of(
        context,
      ).push<bool>(MaterialPageRoute(builder: (_) => _PlanScreen(plan: plan)));
      if (go != true || !mounted) return;
      final confirmed = await showDialog<(String, String)>(
        context: context,
        builder: (_) => _ConfirmDialog(name: plan.name),
      );
      if (confirmed == null || !mounted) return;
      final job = await widget.disks.create(
        planId: plan.planId,
        confirmName: confirmed.$1,
        password: confirmed.$2,
      );
      if (!mounted) return;
      setState(() {
        _job = job;
        _selected.clear();
        _wipe.clear();
      });
      _startPolling();
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(l.disksCreating)));
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _use() async {
    try {
      await widget.disks.useForStorage();
      if (!mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => MigrationScreen(storage: widget.storage),
        ),
      );
      _load();
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  Future<void> _dismiss() async {
    try {
      await widget.disks.dismiss();
      _load();
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final o = _overview;
    return Scaffold(
      appBar: AppBar(
        title: Text(l.disksTitle),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: l.disksRefresh,
            onPressed: _busy ? null : _load,
          ),
        ],
      ),
      body: o == null
          ? Center(
              child: _error != null
                  ? Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(_error!, textAlign: TextAlign.center),
                    )
                  : const CircularProgressIndicator(),
            )
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (_error != null)
                  _Banner(
                    icon: Icons.error_outline,
                    text: _error!,
                    error: true,
                  ),
                if (_job != null)
                  _JobCard(job: _job!, onUse: _use, onDismiss: _dismiss),
                if (!o.privileged)
                  _Banner(
                    icon: Icons.admin_panel_settings,
                    text: l.disksNotPrivileged,
                  ),
                if (o.missingTool == 'zfs')
                  _Banner(icon: Icons.build_outlined, text: l.disksMissingZfs),
                if (o.pools.isNotEmpty) ...[
                  Text(
                    l.disksPools,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  for (final p in o.pools)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.layers),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => Navigator.of(context)
                          .push(
                            MaterialPageRoute<void>(
                              builder: (_) => PoolScreen(
                                disks: widget.disks,
                                pool: p.name,
                                pollEvery: widget.pollEvery * 5,
                              ),
                            ),
                          )
                          .then((_) => _load()),
                      title: Text(p.name),
                      subtitle: Text(
                        [
                          p.health,
                          if (p.sizeBytes != null) formatBytes(p.sizeBytes!),
                          if (p.mount != null) p.mount!,
                        ].join(' · '),
                      ),
                    ),
                  const Divider(height: 24),
                ],
                Text(
                  l.disksPhysical,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 4),
                Text(
                  l.disksChooseHelp,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                for (final d in o.disks) _diskTile(d),
                if (_selected.isNotEmpty) _creator(o),
              ],
            ),
    );
  }

  Widget _diskTile(PhysicalDisk d) {
    final l = context.l10n;
    final selected = _selected.contains(d.id);
    final colors = Theme.of(context).colorScheme;
    final locked = d.blocked != null || (_job?.running ?? false);
    final details = [
      formatBytes(d.sizeBytes),
      switch (d.kind) {
        'hdd' => 'HDD',
        'ssd' => 'SSD',
        'nvme' => 'NVMe',
        'usb' => 'USB',
        _ => null,
      },
      if (d.serial != null) l.disksSerial(d.serial!),
    ].whereType<String>().join(' · ');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          value: selected,
          onChanged: locked
              ? null
              : (v) => setState(() {
                  if (v == true) {
                    _selected.add(d.id);
                  } else {
                    _selected.remove(d.id);
                    _wipe.remove(d.id);
                  }
                  _fixLayout();
                }),
          secondary: Icon(
            d.kind == 'usb' ? Icons.usb : Icons.storage,
            color: d.blocked != null ? colors.outline : null,
          ),
          title: Text(d.model),
          subtitle: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(details),
              if (d.blocked != null)
                Text(
                  _blockedReason(d.blocked!),
                  style: TextStyle(color: colors.outline),
                ),
              if (d.blocked == null && d.hasData)
                Text(
                  l.disksHasData(
                    d.partitions
                        .map(
                          (p) => [
                            p.label,
                            p.type,
                            formatBytes(p.sizeBytes),
                          ].whereType<String>().join(' '),
                        )
                        .join(', '),
                  ),
                  style: TextStyle(color: context.appColors.warning),
                ),
            ],
          ),
        ),
        if (selected && d.hasData)
          Padding(
            padding: const EdgeInsets.only(left: 40),
            child: CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: _wipe.contains(d.id),
              onChanged: (v) => setState(() {
                if (v == true) {
                  _wipe.add(d.id);
                } else {
                  _wipe.remove(d.id);
                }
              }),
              title: Text(
                l.disksWipeConfirm(d.model),
                style: TextStyle(color: colors.error),
              ),
            ),
          ),
      ],
    );
  }

  Widget _creator(DisksOverview o) {
    final l = context.l10n;
    final chosen = [
      for (final d in o.disks)
        if (_selected.contains(d.id)) d,
    ];
    final options = availableLayouts(o.platform, chosen.length);
    final layout = _layout;
    final needsWipe = chosen.any((d) => d.hasData && !_wipe.contains(d.id));
    final sizes = [for (final d in chosen) d.sizeBytes];
    final mixed = sizes.toSet().length > 1 && layout != PoolLayout.single;
    final (usable, tolerates) = layout == null
        ? (0, 0)
        : estimate(o.platform, layout, sizes);
    return Card(
      margin: const EdgeInsets.only(top: 16),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              l.disksNewSet(chosen.length),
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                for (final option in options)
                  ChoiceChip(
                    label: Text(_layoutName(option)),
                    selected: option == layout,
                    onSelected: (_) => setState(() => _layout = option),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            if (layout != null) ...[
              Text(l.disksEstimate(formatBytes(usable), tolerates)),
              if (tolerates == 0)
                Text(
                  l.disksNoRedundancy,
                  style: TextStyle(color: context.appColors.warning),
                ),
              if (mixed)
                Text(
                  l.disksMixedSizes,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
            ],
            const SizedBox(height: 12),
            TextField(
              controller: _name,
              decoration: InputDecoration(
                labelText: l.disksName,
                helperText: l.disksNameHelp,
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            if (needsWipe)
              Text(
                l.disksMarkWipe,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            FilledButton.icon(
              onPressed: _busy || layout == null || needsWipe || !o.privileged
                  ? null
                  : _review,
              icon: const Icon(Icons.fact_check_outlined),
              label: Text(l.disksReview),
            ),
          ],
        ),
      ),
    );
  }
}

class _Banner extends StatelessWidget {
  const _Banner({required this.icon, required this.text, this.error = false});

  final IconData icon;
  final String text;
  final bool error;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Card(
      color: error ? colors.errorContainer : colors.surfaceContainerHighest,
      child: ListTile(leading: Icon(icon), title: Text(text)),
    );
  }
}

class _JobCard extends StatelessWidget {
  const _JobCard({
    required this.job,
    required this.onUse,
    required this.onDismiss,
  });

  final PoolJob job;
  final VoidCallback onUse;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final colors = Theme.of(context).colorScheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              job.running
                  ? l.disksJobRunning(job.name)
                  : job.done
                  ? l.disksJobDone(job.name, job.mount ?? '')
                  : l.disksJobFailed(job.name),
              style: Theme.of(context).textTheme.titleMedium,
            ),
            if (job.running) ...[
              const SizedBox(height: 8),
              const LinearProgressIndicator(),
            ],
            if (job.error != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(job.error!, style: TextStyle(color: colors.error)),
              ),
            for (final e in job.log)
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  e.ok ? Icons.check : Icons.close,
                  color: e.ok ? context.appColors.success : colors.error,
                ),
                title: Text(e.label),
                subtitle: SelectableText(
                  e.command,
                  style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
                ),
              ),
            if (!job.running)
              Wrap(
                spacing: 8,
                children: [
                  if (job.done)
                    FilledButton.icon(
                      onPressed: onUse,
                      icon: const Icon(Icons.drive_file_move_outline),
                      label: Text(l.disksUseForCloud),
                    ),
                  TextButton(onPressed: onDismiss, child: Text(l.disksDismiss)),
                ],
              ),
            if (job.done)
              Text(
                l.disksUseHelp,
                style: Theme.of(context).textTheme.bodySmall,
              ),
          ],
        ),
      ),
    );
  }
}

/// O plano: o que vai ser apagado, o espaço útil e os comandos exatos.
class _PlanScreen extends StatelessWidget {
  const _PlanScreen({required this.plan, this.replacing = false});

  final PoolPlan plan;

  /// Troca de disco: sem o resumo do espaço útil (o conjunto fica igual).
  final bool replacing;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: Text(l.disksPlanTitle)),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            color: colors.errorContainer,
            child: ListTile(
              leading: Icon(Icons.warning_amber, color: colors.error),
              title: Text(l.disksPlanWarning(plan.disks.length)),
            ),
          ),
          for (final d in plan.disks)
            ListTile(
              leading: const Icon(Icons.storage),
              title: Text(d.model),
              subtitle: Text(
                [
                  d.id,
                  formatBytes(d.sizeBytes),
                  if (d.serial != null) l.disksSerial(d.serial!),
                  if (d.hasData) l.disksWillLoseData,
                ].join(' · '),
              ),
            ),
          const Divider(),
          if (!replacing)
            Text(
              l.disksPlanSummary(formatBytes(plan.usableBytes), plan.tolerates),
            ),
          if (plan.mount != null) Text(l.disksPlanMount(plan.mount!)),
          const SizedBox(height: 12),
          Text(
            l.disksPlanCommands,
            style: Theme.of(context).textTheme.titleSmall,
          ),
          for (final c in plan.commands)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: SelectableText(
                c,
                style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
              ),
            ),
          const SizedBox(height: 16),
          FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: colors.error),
            onPressed: () => Navigator.pop(context, true),
            icon: const Icon(Icons.delete_forever),
            label: Text(l.disksPlanContinue),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(l.cancel),
          ),
        ],
      ),
    );
  }
}

/// Última confirmação: escrever o nome do conjunto e a password do admin.
class _ConfirmDialog extends StatefulWidget {
  const _ConfirmDialog({required this.name});

  final String name;

  @override
  State<_ConfirmDialog> createState() => _ConfirmDialogState();
}

class _ConfirmDialogState extends State<_ConfirmDialog> {
  final _typed = TextEditingController();
  final _password = TextEditingController();

  @override
  void dispose() {
    _typed.dispose();
    _password.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final matches = _typed.text.trim() == widget.name;
    return AlertDialog(
      scrollable: true, // com o teclado aberto, o diálogo faz scroll
      title: Text(l.disksConfirmTitle),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(l.disksConfirmBody(widget.name)),
          const SizedBox(height: 12),
          TextField(
            controller: _typed,
            autocorrect: false,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(labelText: l.disksConfirmName),
          ),
          TextField(
            controller: _password,
            obscureText: true,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(labelText: l.disksConfirmPassword),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l.cancel),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: Theme.of(context).colorScheme.error,
          ),
          onPressed: matches && _password.text.isNotEmpty
              ? () =>
                    Navigator.pop(context, (_typed.text.trim(), _password.text))
              : null,
          child: Text(l.disksConfirmErase),
        ),
      ],
    );
  }
}

/// Um conjunto: os discos, a reconstrução em curso e "Trocar" em cada disco.
class PoolScreen extends StatefulWidget {
  const PoolScreen({
    super.key,
    required this.disks,
    required this.pool,
    this.pollEvery = const Duration(seconds: 5),
  });

  final DisksRepository disks;
  final String pool;
  final Duration pollEvery;

  @override
  State<PoolScreen> createState() => _PoolScreenState();
}

class _PoolScreenState extends State<PoolScreen> {
  PoolDetail? _detail;
  String? _error;
  bool _busy = false;
  Timer? _poll;

  @override
  void initState() {
    super.initState();
    _load();
    // Enquanto o ecrã está aberto vai atualizando (a reconstrução demora).
    _poll = Timer.periodic(widget.pollEvery, (_) => _load());
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final d = await widget.disks.poolDetail(widget.pool);
      if (mounted) {
        setState(() {
          _detail = d;
          _error = null;
        });
      }
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  Future<void> _replace(PoolMember member) async {
    final l = context.l10n;
    setState(() => _busy = true);
    try {
      final overview = await widget.disks.overview();
      if (!mounted) return;
      final free = [
        for (final d in overview.disks)
          if (d.blocked == null) d,
      ];
      final choice = await showDialog<(PhysicalDisk, bool)>(
        context: context,
        builder: (_) => _ChooseDiskDialog(member: member, free: free),
      );
      if (choice == null || !mounted) return;
      final plan = await widget.disks.planReplace(
        pool: widget.pool,
        member: member.id,
        newDiskId: choice.$1.id,
        wipe: choice.$2,
      );
      if (!mounted) return;
      final go = await Navigator.of(context).push<bool>(
        MaterialPageRoute(
          builder: (_) => _PlanScreen(plan: plan, replacing: true),
        ),
      );
      if (go != true || !mounted) return;
      final confirmed = await showDialog<(String, String)>(
        context: context,
        builder: (_) => _ConfirmDialog(name: plan.name),
      );
      if (confirmed == null || !mounted) return;
      await widget.disks.create(
        planId: plan.planId,
        confirmName: confirmed.$1,
        password: confirmed.$2,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(l.disksReplaceStarted)));
      await _load();
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final d = _detail;
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: Text(l.disksPoolTitle(widget.pool))),
      body: d == null
          ? Center(
              child: _error != null
                  ? Text(_error!)
                  : const CircularProgressIndicator(),
            )
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (_error != null)
                  Text(_error!, style: TextStyle(color: colors.error)),
                Text(
                  l.disksPoolState(d.state),
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                if (d.resilvering) ...[
                  const SizedBox(height: 8),
                  LinearProgressIndicator(
                    value: d.resilverPercent == null
                        ? null
                        : d.resilverPercent! / 100,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    d.resilverEta != null
                        ? l.disksResilver(
                            d.resilverPercent?.toStringAsFixed(1) ?? '?',
                            d.resilverEta!,
                          )
                        : l.disksResilverNoEta(
                            d.resilverPercent?.toStringAsFixed(1) ?? '?',
                          ),
                  ),
                  Text(
                    l.disksResilverHelp,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ] else if (d.degraded)
                  Card(
                    color: colors.errorContainer,
                    child: ListTile(
                      leading: Icon(Icons.warning_amber, color: colors.error),
                      title: Text(l.disksDegradedHelp),
                    ),
                  ),
                const SizedBox(height: 12),
                Text(
                  l.disksPoolMembers,
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                for (final m in d.members)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(
                      m.ok ? Icons.check_circle : Icons.error,
                      color: m.ok ? context.appColors.success : colors.error,
                    ),
                    title: Text(m.name),
                    subtitle: Text(m.state),
                    trailing: TextButton(
                      onPressed: _busy || d.resilvering
                          ? null
                          : () => _replace(m),
                      child: Text(l.disksReplace),
                    ),
                  ),
              ],
            ),
    );
  }
}

/// Escolher o disco novo para a troca (e confirmar que se pode apagar, se tiver dados).
class _ChooseDiskDialog extends StatefulWidget {
  const _ChooseDiskDialog({required this.member, required this.free});

  final PoolMember member;
  final List<PhysicalDisk> free;

  @override
  State<_ChooseDiskDialog> createState() => _ChooseDiskDialogState();
}

class _ChooseDiskDialogState extends State<_ChooseDiskDialog> {
  PhysicalDisk? _chosen;
  bool _wipe = false;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final chosen = _chosen;
    final ready = chosen != null && (!chosen.hasData || _wipe);
    return AlertDialog(
      title: Text(l.disksReplaceTitle(widget.member.name)),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.free.isEmpty ? l.disksReplaceNoFree : l.disksReplaceChoose,
            ),
            for (final d in widget.free)
              ListTile(
                contentPadding: EdgeInsets.zero,
                selected: chosen?.id == d.id,
                leading: Icon(
                  chosen?.id == d.id
                      ? Icons.radio_button_checked
                      : Icons.radio_button_unchecked,
                ),
                onTap: () => setState(() {
                  _chosen = d;
                  _wipe = false;
                }),
                title: Text(d.model),
                subtitle: Text('${d.id} · ${formatBytes(d.sizeBytes)}'),
              ),
            if (chosen != null && chosen.hasData)
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: _wipe,
                onChanged: (v) => setState(() => _wipe = v ?? false),
                title: Text(
                  l.disksWipeConfirm(chosen.model),
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l.cancel),
        ),
        FilledButton(
          onPressed: ready
              ? () => Navigator.pop(context, (chosen, _wipe))
              : null,
          child: Text(l.disksReview),
        ),
      ],
    );
  }
}
