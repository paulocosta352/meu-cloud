import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../core/api/api_exception.dart';
import '../../core/format/format.dart';
import '../../l10n/l10n.dart';
import '../setup/setup_repository.dart';
import '../setup/setup_screen.dart';
import 'storage_repository.dart';

/// "Mudar de disco" (admin): escolher o disco novo, acompanhar a cópia e a verificação.
/// O disco antigo fica intacto; a cloud fica só de leitura enquanto copia.
class MigrationScreen extends StatefulWidget {
  const MigrationScreen({
    super.key,
    required this.storage,
    this.pollEvery = const Duration(seconds: 1),
  });

  final StorageRepository storage;
  final Duration pollEvery;

  @override
  State<MigrationScreen> createState() => _MigrationScreenState();
}

class _MigrationScreenState extends State<MigrationScreen> {
  MigrationDisks? _disks;
  MigrationStatus? _status;
  SetupDisk? _disk;
  bool _other = false;
  final _customPath = TextEditingController();
  String? _error;
  bool _busy = false;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _customPath.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final disks = await widget.storage.disks();
      final status = await widget.storage.migration();
      if (!mounted) return;
      setState(() {
        _disks = disks;
        _status = status;
        final options = disks.disks
            .where((d) => !_isCurrent(d, disks))
            .toList();
        _disk =
            options.where((d) => d.recommended).firstOrNull ??
            options.firstOrNull;
        _other = _disk == null;
      });
      if (status.running) _poll();
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  /// O disco onde a cloud já está (não se pode escolher).
  static bool _isCurrent(SetupDisk d, MigrationDisks disks) =>
      disks.current.toLowerCase().startsWith(d.mount.toLowerCase()) &&
      d.mount.length > 1;

  /// Pergunta ao servidor como vai, até acabar. Durante a troca final o servidor reabre
  /// a partir do disco novo e não responde por um instante: continua a perguntar.
  void _poll() {
    _timer?.cancel();
    _timer = Timer.periodic(widget.pollEvery, (_) async {
      try {
        final status = await widget.storage.migration();
        if (!mounted) return;
        setState(() => _status = status);
        if (!status.running) {
          _timer?.cancel();
          if (status.state != 'failed') await _load();
        }
      } on ApiException {
        // A trocar de disco: ainda não responde.
      }
    });
  }

  Future<void> _start() async {
    final l = context.l10n;
    final path = _other ? _customPath.text.trim() : _disk?.suggestedPath ?? '';
    if (path.isEmpty) {
      setState(() => _error = l.setupPathRequired);
      return;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(context.l10n.migrationConfirmTitle),
        content: Text(context.l10n.migrationConfirmText(path)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(context.l10n.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(context.l10n.migrationStart),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final status = await widget.storage.startMigration(path);
      if (!mounted) return;
      setState(() => _status = status);
      _poll();
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _cancel() async {
    try {
      await widget.storage.cancelMigration();
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  Future<void> _dismiss() async {
    try {
      await widget.storage.dismissMigration();
      await _load();
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final disks = _disks;
    final status = _status;
    final Widget body;
    if (disks == null || status == null) {
      body = _error != null
          ? Center(child: Text(_error!))
          : const Center(child: CircularProgressIndicator());
    } else if (disks.fixedByEnv) {
      body = _Padded([Text(l.migrationFixedByEnv(disks.current))]);
    } else if (status.running) {
      body = _progress(l, status);
    } else {
      body = _choose(l, disks, status);
    }
    return Scaffold(
      appBar: AppBar(title: Text(l.migrationTitle)),
      body: body,
    );
  }

  Widget _progress(AppLocalizations l, MigrationStatus s) => _Padded([
    Text(
      s.state == 'verifying' ? l.migrationVerifying : l.migrationCopying,
      style: Theme.of(context).textTheme.titleMedium,
    ),
    const SizedBox(height: 12),
    LinearProgressIndicator(value: s.state == 'verifying' ? null : s.fraction),
    const SizedBox(height: 8),
    Text(
      l.migrationProgress(
        formatBytes(s.copiedBytes),
        formatBytes(s.totalBytes),
        s.copiedFiles,
        s.totalFiles,
      ),
    ),
    if (s.current != null)
      Text(s.current!, maxLines: 1, overflow: TextOverflow.ellipsis),
    const SizedBox(height: 12),
    Text(l.migrationReadOnlyNote),
    if (_error != null)
      Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Text(
          _error!,
          style: TextStyle(color: Theme.of(context).colorScheme.error),
        ),
      ),
    const SizedBox(height: 16),
    OutlinedButton(onPressed: _cancel, child: Text(l.cancel)),
  ]);

  Widget _choose(AppLocalizations l, MigrationDisks disks, MigrationStatus s) {
    final options = disks.disks.where((d) => !_isCurrent(d, disks)).toList();
    return _Padded([
      if (s.state == 'failed')
        _Banner(
          icon: Icons.error_outline,
          text: l.migrationFailed(s.error ?? ''),
          action: TextButton(onPressed: _dismiss, child: Text(l.ok)),
        )
      else if (s.previous != null)
        _Banner(
          icon: Icons.check_circle_outline,
          text: l.migrationDone(disks.current, s.previous!),
          action: TextButton(onPressed: _dismiss, child: Text(l.ok)),
        ),
      Text(l.migrationCurrent(disks.current)),
      const SizedBox(height: 8),
      Text(l.migrationExplain),
      const SizedBox(height: 16),
      RadioGroup<Object>(
        groupValue: _other ? 'other' : _disk,
        onChanged: (v) => setState(() {
          _other = v == 'other';
          if (v is SetupDisk) _disk = v;
        }),
        child: Column(
          children: [
            for (final d in options) DiskTile(disk: d),
            RadioListTile<Object>(
              value: 'other',
              title: Text(l.setupOtherFolder),
              subtitle: Text(l.setupOtherFolderHelp),
            ),
          ],
        ),
      ),
      if (_other)
        TextField(
          controller: _customPath,
          autocorrect: false,
          decoration: InputDecoration(
            labelText: l.setupFolderPath,
            hintText: l.setupFolderPathHint,
          ),
        )
      else if (_disk != null)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(l.setupWillCreate(_disk!.suggestedPath)),
        ),
      if (_error != null)
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Text(
            _error!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        ),
      const SizedBox(height: 16),
      FilledButton.icon(
        onPressed: _busy ? null : _start,
        icon: const Icon(Icons.drive_file_move_outline),
        label: Text(l.migrationStart),
      ),
    ]);
  }
}

class _Padded extends StatelessWidget {
  const _Padded(this.children);

  final List<Widget> children;

  @override
  Widget build(BuildContext context) =>
      ListView(padding: const EdgeInsets.all(24), children: children);
}

class _Banner extends StatelessWidget {
  const _Banner({required this.icon, required this.text, required this.action});

  final IconData icon;
  final String text;
  final Widget action;

  @override
  Widget build(BuildContext context) => Card(
    margin: const EdgeInsets.only(bottom: 16),
    child: ListTile(leading: Icon(icon), title: Text(text), trailing: action),
  );
}
