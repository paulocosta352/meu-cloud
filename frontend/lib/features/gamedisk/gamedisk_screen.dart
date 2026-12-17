import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/api_exception.dart';
import '../../core/format/format.dart';
import '../../l10n/l10n.dart';
import 'gamedisk_repository.dart';
import '../../theme/app_theme.dart';

/// "Game disk" (admin): a disk on the server that the PC sees as its own over the network (iSCSI),
/// for installing games. The game runs on the PC; the server only stores the files.
class GameDiskScreen extends StatefulWidget {
  const GameDiskScreen({super.key, required this.games});

  final GameDiskRepository games;

  @override
  State<GameDiskScreen> createState() => _GameDiskScreenState();
}

class _GameDiskScreenState extends State<GameDiskScreen> {
  GameDiskOverview? _overview;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final o = await widget.games.overview();
      if (mounted) {
        setState(() {
          _overview = o;
          _error = null;
        });
      }
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  Future<void> _create(GameDiskOverview o) async {
    final created = await showDialog<GameDiskCreated>(
      context: context,
      builder: (_) => _CreateDialog(games: widget.games, pools: o.pools),
    );
    if (created == null || !mounted) return;
    await showDialog<void>(
      context: context,
      builder: (_) => _InstructionsDialog(created: created),
    );
    _load();
  }

  Future<void> _remove(GameDisk d) async {
    final l = context.l10n;
    final password = await showDialog<String>(
      context: context,
      builder: (_) => _DeleteDialog(name: d.name),
    );
    if (password == null || !mounted) return;
    try {
      await widget.games.remove(d.name, password: password);
      _load();
    } on ApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('${l.gameDiskDeleteFailed}: ${e.message}')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final o = _overview;
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(l.gameDiskTitle)),
      floatingActionButton: o != null && o.supported && o.privileged
          ? FloatingActionButton.extended(
              onPressed: () => _create(o),
              icon: const Icon(Icons.add),
              label: Text(l.gameDiskNew),
            )
          : null,
      body: o == null
          ? Center(
              child: _error != null
                  ? Text(_error!)
                  : const CircularProgressIndicator(),
            )
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
                children: [
                  Text(l.gameDiskExplain, style: theme.textTheme.bodyMedium),
                  const SizedBox(height: 12),
                  if (!o.supported)
                    _Banner(
                      text: o.reason == 'platform'
                          ? l.gameDiskOnlyLinux
                          : l.gameDiskNeedsTargetcli,
                    ),
                  if (o.supported && !o.privileged)
                    _Banner(text: l.disksNotPrivileged),
                  if (o.supported && o.disks.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 24),
                      child: Text(l.gameDiskEmpty, textAlign: TextAlign.center),
                    ),
                  for (final d in o.disks)
                    Card(
                      child: ListTile(
                        leading: Icon(
                          Icons.sports_esports,
                          color: d.connected ? context.appColors.success : null,
                        ),
                        title: Text(d.name),
                        subtitle: Text(
                          [
                            if (d.sizeBytes != null) formatBytes(d.sizeBytes!),
                            d.connected
                                ? l.gameDiskConnected
                                : l.gameDiskNotConnected,
                            if (d.initiator != null)
                              l.gameDiskForPc(d.initiator!),
                          ].join(' · '),
                        ),
                        trailing: IconButton(
                          icon: const Icon(Icons.delete_outline),
                          tooltip: l.gameDiskDelete,
                          onPressed: () => _remove(d),
                        ),
                      ),
                    ),
                  const SizedBox(height: 8),
                  Text(l.gameDiskCaution, style: theme.textTheme.bodySmall),
                ],
              ),
            ),
    );
  }
}

class _Banner extends StatelessWidget {
  const _Banner({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) => Card(
    color: Theme.of(context).colorScheme.surfaceContainerHighest,
    child: ListTile(leading: const Icon(Icons.info_outline), title: Text(text)),
  );
}

class _CreateDialog extends StatefulWidget {
  const _CreateDialog({required this.games, required this.pools});

  final GameDiskRepository games;
  final List<String> pools;

  @override
  State<_CreateDialog> createState() => _CreateDialogState();
}

class _CreateDialogState extends State<_CreateDialog> {
  final _name = TextEditingController(text: 'jogos');
  final _size = TextEditingController(text: '500');
  final _dir = TextEditingController(text: '/srv/jogos');
  final _initiator = TextEditingController();
  late String? _pool = widget.pools.firstOrNull;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    for (final c in [_name, _size, _dir, _initiator]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final created = await widget.games.create(
        name: _name.text.trim(),
        sizeGb: int.tryParse(_size.text.trim()) ?? 0,
        initiator: _initiator.text.trim(),
        pool: _pool,
        dir: _pool == null ? _dir.text.trim() : null,
      );
      if (mounted) Navigator.pop(context, created);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return AlertDialog(
      scrollable: true, // with the keyboard open, the dialog scrolls
      title: Text(l.gameDiskNew),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _name,
              decoration: InputDecoration(
                labelText: l.disksName,
                helperText: l.disksNameHelp,
              ),
            ),
            TextField(
              controller: _size,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(labelText: l.gameDiskSize),
            ),
            const SizedBox(height: 8),
            DropdownButtonFormField<String?>(
              initialValue: _pool,
              decoration: InputDecoration(labelText: l.gameDiskWhere),
              items: [
                for (final p in widget.pools)
                  DropdownMenuItem(value: p, child: Text(l.gameDiskInPool(p))),
                DropdownMenuItem(value: null, child: Text(l.gameDiskInFolder)),
              ],
              onChanged: (v) => setState(() => _pool = v),
            ),
            if (_pool == null)
              TextField(
                controller: _dir,
                decoration: InputDecoration(labelText: l.gameDiskFolder),
              ),
            TextField(
              controller: _initiator,
              autocorrect: false,
              decoration: InputDecoration(
                labelText: l.gameDiskPcName,
                hintText: 'iqn.1991-05.com.microsoft:o-meu-pc',
                helperText: l.gameDiskPcNameHelp,
                helperMaxLines: 4,
              ),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.pop(context),
          child: Text(l.cancel),
        ),
        FilledButton(
          onPressed: _busy ? null : _submit,
          child: Text(_busy ? l.gameDiskCreating : l.gameDiskCreate),
        ),
      ],
    );
  }
}

/// After creation: what to enter in the Windows iSCSI Initiator (the password is only shown now).
class _InstructionsDialog extends StatelessWidget {
  const _InstructionsDialog({required this.created});

  final GameDiskCreated created;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    Widget field(String label, String value) => ListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      title: Text(label),
      subtitle: SelectableText(
        value,
        style: const TextStyle(fontFamily: 'monospace'),
      ),
      trailing: IconButton(
        icon: const Icon(Icons.copy, size: 18),
        tooltip: l.accessCopy,
        onPressed: () => Clipboard.setData(ClipboardData(text: value)),
      ),
    );
    return AlertDialog(
      title: Text(l.gameDiskReadyTitle),
      content: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            field(l.gameDiskServerAddress, created.addresses.join('  ·  ')),
            field(l.gameDiskTarget, created.disk.target),
            field(l.gameDiskChapName, created.disk.name),
            field(l.gameDiskChapSecret, created.secret),
            const SizedBox(height: 8),
            Text(
              l.gameDiskSecretOnce,
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            Text(l.gameDiskWindowsSteps),
          ],
        ),
      ),
      actions: [
        FilledButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l.ok),
        ),
      ],
    );
  }
}

class _DeleteDialog extends StatefulWidget {
  const _DeleteDialog({required this.name});

  final String name;

  @override
  State<_DeleteDialog> createState() => _DeleteDialogState();
}

class _DeleteDialogState extends State<_DeleteDialog> {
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
    final ok = _typed.text.trim() == widget.name && _password.text.isNotEmpty;
    return AlertDialog(
      scrollable: true, // with the keyboard open, the dialog scrolls
      title: Text(l.gameDiskDeleteTitle(widget.name)),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(l.gameDiskDeleteBody),
          TextField(
            controller: _typed,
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
          onPressed: ok ? () => Navigator.pop(context, _password.text) : null,
          child: Text(l.gameDiskDelete),
        ),
      ],
    );
  }
}
