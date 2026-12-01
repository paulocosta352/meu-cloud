import 'dart:async';
import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';

import '../../core/api/api_exception.dart';
import '../../core/format/format.dart';
import '../../core/platform/browser_download.dart';
import '../../l10n/l10n.dart';
import 'add_server_backup_screen.dart';
import 'server_backup_browse_screen.dart';
import 'server_backup_repository.dart';
import '../../theme/app_theme.dart';
import '../../core/ui/action_lock.dart';

String serverBackupWhen(DateTime d) {
  final l = d.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(l.day)}/${two(l.month)}/${l.year} ${two(l.hour)}:${two(l.minute)}';
}

IconData serverBackupKindIcon(ServerBackupKind k) => switch (k) {
  ServerBackupKind.s3 => Icons.cloud_outlined,
  ServerBackupKind.folder => Icons.usb,
  ServerBackupKind.sftp => Icons.dns_outlined,
};

/// "Backup para fora" (admin): os destinos, o que está a decorrer, fazer backup agora,
/// ver/restaurar backups antigos e verificar que se conseguem restaurar.
class ServerBackupScreen extends StatefulWidget {
  const ServerBackupScreen({
    super.key,
    required this.backup,
    this.pollEvery = const Duration(seconds: 1),
    this.saveFile,
  });

  final ServerBackupRepository backup;
  final Duration pollEvery;

  /// Para os testes: grava um ficheiro em vez de abrir o diálogo do sistema.
  final Future<void> Function(String name, List<int> bytes)? saveFile;

  /// Nome da rota (o restauro volta para aqui para mostrar o progresso).
  static const routeName = 'server-backup';

  @override
  State<ServerBackupScreen> createState() => _ServerBackupScreenState();
}

class _ServerBackupScreenState extends State<ServerBackupScreen>
    with ActionLock {
  List<ServerBackupTarget>? _targets;
  ServerBackupJob? _job;
  ServerBackupResult? _last;
  String? _error;
  Timer? _poll;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final targets = await widget.backup.targets();
      final status = await widget.backup.status();
      if (!mounted) return;
      setState(() {
        _targets = targets;
        _job = status.job;
        _last = status.last;
        _error = null;
      });
      if (status.job != null) _startPolling();
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  /// Enquanto há um trabalho a decorrer, pergunta o estado a cada segundo.
  void _startPolling() {
    _poll ??= Timer.periodic(widget.pollEvery, (_) async {
      try {
        final status = await widget.backup.status();
        if (!mounted) return;
        setState(() {
          _job = status.job;
          _last = status.last;
        });
        if (status.job == null) {
          _poll?.cancel();
          _poll = null;
          _load();
        }
      } on ApiException {
        // tenta outra vez no próximo segundo
      }
    });
  }

  void _snack(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  Future<void> _run(ServerBackupTarget t) => runLocked('run', () async {
    try {
      await widget.backup.run(t.id);
      final status = await widget.backup.status();
      if (!mounted) return;
      setState(() => _job = status.job);
      _startPolling();
    } on ApiException catch (e) {
      _snack(e.message);
    }
  });

  Future<void> _add() => runLocked('add', () async {
    final added = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => AddServerBackupScreen(backup: widget.backup),
      ),
    );
    if (added == true) _load();
  });

  /// Kit de recuperação: explica, pede a password da conta e grava o ficheiro.
  Future<void> _recoveryKit(ServerBackupTarget t) =>
      runLocked('recoveryKit', () async {
        final l = context.l10n;
        final controller = TextEditingController();
        final password = await showDialog<String>(
          context: context,
          builder: (context) => AlertDialog(
            scrollable: true, // com o teclado aberto, o diálogo faz scroll
            icon: const Icon(Icons.medical_services_outlined),
            title: Text(l.serverBackupKitTitle),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(l.serverBackupKitExplain),
                  const SizedBox(height: 16),
                  TextField(
                    controller: controller,
                    obscureText: true,
                    autofocus: true,
                    decoration: InputDecoration(
                      labelText: l.serverBackupKitAccountPassword,
                    ),
                    onSubmitted: (v) => Navigator.pop(context, v),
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
                onPressed: () => Navigator.pop(context, controller.text),
                child: Text(l.serverBackupKitDownload),
              ),
            ],
          ),
        );
        controller.dispose();
        if (password == null || password.isEmpty || !mounted) return;
        try {
          final kit = await widget.backup.recoveryKit(t.id, password);
          final bytes = utf8.encode(kit.json);
          final save = widget.saveFile;
          if (save != null) {
            await save(kit.fileName, bytes);
          } else if (kIsWeb) {
            saveBytesInBrowser(bytes, kit.fileName);
          } else {
            final saved = await FilePicker.saveFile(
              fileName: kit.fileName,
              bytes: bytes,
              mimeType: 'application/json',
            );
            if (saved == null) return;
          }
          if (mounted) _snack(l.savedNamed(kit.fileName));
        } on ApiException catch (e) {
          _snack(e.message);
        }
      });

  Future<void> _verify(ServerBackupTarget t) => runLocked('verify', () async {
    final l = context.l10n;
    _snack(l.serverBackupVerifying);
    try {
      final r = await widget.backup.verify(t.id);
      if (!mounted) return;
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          icon: Icon(
            r.ok ? Icons.verified : Icons.error,
            color: r.ok
                ? context.appColors.success
                : Theme.of(context).colorScheme.error,
          ),
          title: Text(r.ok ? l.serverBackupVerifyOk : l.serverBackupVerifyBad),
          content: Text(
            l.serverBackupVerifyDetails(
              r.chunks,
              r.missing,
              r.checked,
              r.damaged,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(l.ok),
            ),
          ],
        ),
      );
    } on ApiException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      _snack(e.message);
    }
  });

  Future<void> _schedule(ServerBackupTarget t) =>
      runLocked('schedule', () async {
        final l = context.l10n;
        final hour = await showDialog<int>(
          context: context,
          builder: (context) => SimpleDialog(
            title: Text(l.serverBackupSchedule),
            children: [
              SimpleDialogOption(
                onPressed: () => Navigator.pop(context, -1),
                child: Text(l.serverBackupManualOnly),
              ),
              for (var h = 0; h < 24; h++)
                SimpleDialogOption(
                  onPressed: () => Navigator.pop(context, h),
                  child: Text(
                    l.serverBackupDailyAt('${h.toString().padLeft(2, '0')}:00'),
                  ),
                ),
            ],
          ),
        );
        if (hour == null) return;
        try {
          await widget.backup.update(
            t.id,
            scheduleHour: hour < 0 ? null : hour,
            manualOnly: hour < 0,
          );
          _load();
        } on ApiException catch (e) {
          _snack(e.message);
        }
      });

  Future<void> _remove(ServerBackupTarget t) => runLocked('remove', () async {
    final l = context.l10n;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l.serverBackupRemoveTitle(t.name)),
        content: Text(l.serverBackupRemoveBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(l.cancel),
          ),
          FilledButton(
            style: destructiveButtonStyle(context),
            onPressed: () => Navigator.pop(context, true),
            child: Text(l.serverBackupRemove),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await widget.backup.remove(t.id);
      _load();
    } on ApiException catch (e) {
      _snack(e.message);
    }
  });

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final targets = _targets;
    return Scaffold(
      appBar: AppBar(title: Text(l.serverBackupTitle)),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _add,
        icon: const Icon(Icons.add),
        label: Text(l.serverBackupAdd),
      ),
      body: targets == null
          ? Center(
              child: _error != null
                  ? Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(_error!, textAlign: TextAlign.center),
                    )
                  : const CircularProgressIndicator(),
            )
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
                children: [
                  if (_job != null) _JobCard(job: _job!, targets: targets),
                  if (_job == null && _last != null)
                    _LastResult(result: _last!, targets: targets),
                  if (targets.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 24),
                      child: Text(
                        l.serverBackupEmpty,
                        textAlign: TextAlign.center,
                      ),
                    ),
                  for (final t in targets)
                    _TargetCard(
                      target: t,
                      busy: _job != null,
                      onRun: () => _run(t),
                      onBrowse: () => Navigator.of(context)
                          .push(
                            MaterialPageRoute<void>(
                              builder: (_) => ServerSnapshotsScreen(
                                backup: widget.backup,
                                target: t,
                              ),
                            ),
                          )
                          .then((_) => _load()),
                      onVerify: () => _verify(t),
                      onRecoveryKit: () => _recoveryKit(t),
                      onSchedule: () => _schedule(t),
                      onRemove: () => _remove(t),
                    ),
                  const SizedBox(height: 8),
                  Text(
                    l.serverBackupExplain,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
    );
  }
}

class _JobCard extends StatelessWidget {
  const _JobCard({required this.job, required this.targets});

  final ServerBackupJob job;
  final List<ServerBackupTarget> targets;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final name =
        targets.where((t) => t.id == job.targetId).firstOrNull?.name ?? '';
    final phase = switch (job.phase) {
      'connecting' => l.serverBackupPhaseConnecting,
      'scanning' => l.serverBackupPhaseScanning,
      'database' => l.serverBackupPhaseDatabase,
      'finishing' => l.serverBackupPhaseFinishing,
      'restoring' => l.serverBackupPhaseRestoring,
      _ => l.serverBackupPhaseUploading,
    };
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              job.restore
                  ? l.serverBackupRestoringTo(name)
                  : l.serverBackupRunningTo(name),
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 4),
            Text(phase),
            const SizedBox(height: 8),
            LinearProgressIndicator(value: job.progress),
            const SizedBox(height: 8),
            if (job.filesTotal > 0)
              Text(
                l.serverBackupProgress(
                  job.filesDone,
                  job.filesTotal,
                  formatBytes(job.bytesDone),
                  formatBytes(job.bytesTotal),
                ),
              ),
            if (!job.restore && job.bytesUploaded > 0)
              Text(l.serverBackupUploaded(formatBytes(job.bytesUploaded))),
          ],
        ),
      ),
    );
  }
}

class _LastResult extends StatelessWidget {
  const _LastResult({required this.result, required this.targets});

  final ServerBackupResult result;
  final List<ServerBackupTarget> targets;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final r = result;
    final colors = Theme.of(context).colorScheme;
    final String text;
    if (!r.ok) {
      text =
          '${r.restore ? l.serverBackupRestoreFailed : l.serverBackupFailed}: ${r.error ?? ''}';
    } else if (r.restore) {
      text = l.serverBackupRestoreDone(r.restored, r.unchanged, r.renamed);
    } else {
      text = l.serverBackupDone;
    }
    return Card(
      color: r.ok ? null : colors.errorContainer,
      child: ListTile(
        leading: Icon(
          r.ok ? Icons.check_circle : Icons.error,
          color: r.ok ? context.appColors.success : colors.error,
        ),
        title: Text(text),
        subtitle: Text(serverBackupWhen(r.finishedAt)),
      ),
    );
  }
}

class _TargetCard extends StatelessWidget {
  const _TargetCard({
    required this.target,
    required this.busy,
    required this.onRun,
    required this.onBrowse,
    required this.onVerify,
    required this.onRecoveryKit,
    required this.onSchedule,
    required this.onRemove,
  });

  final ServerBackupTarget target;
  final bool busy;
  final VoidCallback onRun;
  final VoidCallback onBrowse;
  final VoidCallback onVerify;
  final VoidCallback onRecoveryKit;
  final VoidCallback onSchedule;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final t = target;
    final colors = Theme.of(context).colorScheme;
    final last = t.lastSnapshot;
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(serverBackupKindIcon(t.kind)),
              title: Text(t.name),
              subtitle: Text(
                t.where,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              trailing: PopupMenuButton<String>(
                onSelected: (v) => switch (v) {
                  'verify' => onVerify(),
                  'kit' => onRecoveryKit(),
                  'schedule' => onSchedule(),
                  _ => onRemove(),
                },
                itemBuilder: (_) => [
                  PopupMenuItem(
                    value: 'schedule',
                    child: Text(l.serverBackupSchedule),
                  ),
                  PopupMenuItem(
                    value: 'verify',
                    enabled: !busy && t.snapshots > 0,
                    child: Text(l.serverBackupVerify),
                  ),
                  PopupMenuItem(value: 'kit', child: Text(l.serverBackupKit)),
                  PopupMenuItem(
                    value: 'remove',
                    enabled: !busy,
                    child: Text(l.serverBackupRemove),
                  ),
                ],
              ),
            ),
            Text(
              t.scheduleHour == null
                  ? l.serverBackupManualOnly
                  : l.serverBackupDailyAt(
                      '${t.scheduleHour.toString().padLeft(2, '0')}:00',
                    ),
            ),
            Text(
              last == null
                  ? l.serverBackupNever
                  : l.serverBackupLast(
                      serverBackupWhen(last.createdAt),
                      last.files,
                      formatBytes(last.bytes),
                    ),
            ),
            Text(l.serverBackupCount(t.snapshots, t.keep)),
            if (t.lastError != null)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  l.serverBackupLastError(t.lastError!),
                  style: TextStyle(color: colors.error),
                ),
              ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                FilledButton.tonalIcon(
                  onPressed: busy ? null : onRun,
                  icon: const Icon(Icons.backup),
                  label: Text(l.serverBackupRunNow),
                ),
                OutlinedButton.icon(
                  onPressed: t.snapshots == 0 ? null : onBrowse,
                  icon: const Icon(Icons.history),
                  label: Text(l.serverBackupSeeBackups),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
