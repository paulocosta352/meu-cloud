import 'package:material_ui/material_ui.dart';

import '../../core/api/api_exception.dart';
import '../../core/format/format.dart';
import '../../l10n/l10n.dart';
import 'server_backup_repository.dart';
import 'server_backup_screen.dart';
import '../../core/ui/action_lock.dart';

/// Os backups de um destino, do mais recente para o mais antigo.
class ServerSnapshotsScreen extends StatefulWidget {
  const ServerSnapshotsScreen({
    super.key,
    required this.backup,
    required this.target,
  });

  final ServerBackupRepository backup;
  final ServerBackupTarget target;

  @override
  State<ServerSnapshotsScreen> createState() => _ServerSnapshotsScreenState();
}

class _ServerSnapshotsScreenState extends State<ServerSnapshotsScreen> {
  List<ServerSnapshot>? _list;
  String? _error;

  @override
  void initState() {
    super.initState();
    widget.backup
        .snapshots(widget.target.id)
        .then(
          (list) {
            if (mounted) setState(() => _list = list);
          },
          onError: (Object e) {
            if (mounted && e is ApiException) {
              setState(() => _error = e.message);
            }
          },
        );
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final list = _list;
    return Scaffold(
      appBar: AppBar(title: Text(widget.target.name)),
      body: list == null
          ? Center(
              child: _error != null
                  ? Text(_error!)
                  : const CircularProgressIndicator(),
            )
          : ListView(
              children: [
                for (final s in list)
                  ListTile(
                    leading: const Icon(Icons.history),
                    title: Text(serverBackupWhen(s.createdAt)),
                    subtitle: Text(
                      l.serverBackupSnapshotLine(s.files, formatBytes(s.bytes)),
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => ServerBackupBrowseScreen(
                          backup: widget.backup,
                          target: widget.target,
                          snapshot: s,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
    );
  }
}

/// O que está dentro de um backup, pasta a pasta, com "Restaurar" em cada item.
class ServerBackupBrowseScreen extends StatefulWidget {
  const ServerBackupBrowseScreen({
    super.key,
    required this.backup,
    required this.target,
    required this.snapshot,
    this.path = '',
    this.title,
  });

  final ServerBackupRepository backup;
  final ServerBackupTarget target;
  final ServerSnapshot snapshot;
  final String path;
  final String? title;

  @override
  State<ServerBackupBrowseScreen> createState() =>
      _ServerBackupBrowseScreenState();
}

class _ServerBackupBrowseScreenState extends State<ServerBackupBrowseScreen>
    with ActionLock {
  List<ServerBackupItem>? _items;
  String? _error;

  @override
  void initState() {
    super.initState();
    widget.backup
        .browse(widget.target.id, widget.snapshot.id, widget.path)
        .then(
          (items) {
            if (mounted) setState(() => _items = items);
          },
          onError: (Object e) {
            if (mounted && e is ApiException) {
              setState(() => _error = e.message);
            }
          },
        );
  }

  /// Nomes do topo do backup em linguagem de gente.
  String _label(ServerBackupItem i) {
    final l = context.l10n;
    if (widget.path.isEmpty) {
      return switch (i.name) {
        'cloud' => l.serverBackupRootCloud,
        'external' => l.serverBackupRootExternal,
        'database' => l.serverBackupRootDatabase,
        _ => i.name,
      };
    }
    if (widget.path == 'cloud') {
      return switch (i.name) {
        'users' => l.serverBackupRootUsers,
        'shared' => l.serverBackupRootShared,
        'system' => l.serverBackupRootSystem,
        _ => i.name,
      };
    }
    return i.name;
  }

  bool _restorable(ServerBackupItem i) =>
      i.path.startsWith('cloud/') || i.path.startsWith('external/');

  Future<void> _restore(ServerBackupItem i) => runLocked('restore', () async {
    final l = context.l10n;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l.serverBackupRestoreTitle(_label(i))),
        content: Text(l.serverBackupRestoreBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(l.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(l.serverBackupRestore),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      await widget.backup.restore(widget.target.id, widget.snapshot.id, i.path);
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(l.serverBackupRestoreStarted)));
      // De volta ao ecrã do backup, que mostra o progresso.
      Navigator.of(context).popUntil(
        (route) =>
            route.settings.name == ServerBackupScreen.routeName ||
            route.isFirst,
      );
    } on ApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
    }
  });

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final items = _items;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.title ?? serverBackupWhen(widget.snapshot.createdAt),
        ),
      ),
      body: items == null
          ? Center(
              child: _error != null
                  ? Text(_error!)
                  : const CircularProgressIndicator(),
            )
          : ListView(
              children: [
                if (widget.path.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text(
                      l.serverBackupBrowseHelp,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                for (final i in items)
                  ListTile(
                    leading: Icon(
                      i.folder
                          ? Icons.folder
                          : Icons.insert_drive_file_outlined,
                    ),
                    title: Text(_label(i)),
                    subtitle: Text(formatBytes(i.size)),
                    onTap: i.folder
                        ? () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => ServerBackupBrowseScreen(
                                backup: widget.backup,
                                target: widget.target,
                                snapshot: widget.snapshot,
                                path: i.path,
                                title: _label(i),
                              ),
                            ),
                          )
                        : null,
                    trailing: _restorable(i)
                        ? IconButton(
                            icon: const Icon(Icons.settings_backup_restore),
                            tooltip: l.serverBackupRestore,
                            onPressed: () => _restore(i),
                          )
                        : null,
                  ),
              ],
            ),
    );
  }
}
