import 'package:material_ui/material_ui.dart';

import '../../core/api/api_exception.dart';
import '../../core/format/format.dart';
import '../../l10n/l10n.dart';
import '../files/file_entry.dart';
import '../files/files_repository.dart';
import '../../core/ui/action_lock.dart';

/// Uma versão anterior de um ficheiro (espelha a API `/versions`).
class FileVersion {
  const FileVersion({
    required this.id,
    required this.size,
    required this.modifiedAt,
    required this.createdAt,
  });

  final int id;
  final int size;

  /// Data do ficheiro nessa versão.
  final DateTime modifiedAt;

  /// Quando foi substituído.
  final DateTime createdAt;

  factory FileVersion.fromJson(Map<String, dynamic> j) => FileVersion(
    id: j['id'] as int,
    size: (j['size'] as num).toInt(),
    modifiedAt: DateTime.parse(j['modifiedAt'] as String),
    createdAt: DateTime.parse(j['createdAt'] as String),
  );
}

/// "Versões" de um ficheiro: as anteriores (de quando foi substituído) e restaurar uma.
class VersionsScreen extends StatefulWidget {
  const VersionsScreen({
    super.key,
    required this.files,
    required this.space,
    required this.entry,
    this.readOnly = false,
  });

  final FilesRepository files;
  final Space space;
  final FileEntry entry;

  /// Pasta só para ver: não se restaura.
  final bool readOnly;

  @override
  State<VersionsScreen> createState() => _VersionsScreenState();
}

class _VersionsScreenState extends State<VersionsScreen> with ActionLock {
  List<FileVersion>? _versions;
  String? _error;
  bool _changed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final versions = await widget.files.versions(
        widget.space,
        widget.entry.path,
      );
      if (mounted) setState(() => _versions = versions);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  Future<void> _restore(FileVersion v) => runLocked('restore', () async {
    final l = context.l10n;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(context.l10n.versionsRestoreTitle),
        content: Text(context.l10n.versionsRestoreText(widget.entry.name)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(context.l10n.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(context.l10n.versionsRestore),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await widget.files.restoreVersion(widget.space, widget.entry.path, v.id);
      _changed = true;
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(l.versionsRestored)));
      await _load();
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  });

  static String _date(DateTime d) {
    final l = d.toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(l.day)}/${two(l.month)}/${l.year} ${two(l.hour)}:${two(l.minute)}';
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final versions = _versions;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) Navigator.of(context).pop(_changed);
      },
      child: Scaffold(
        appBar: AppBar(title: Text(l.versionsTitle(widget.entry.name))),
        body: versions == null
            ? Center(
                child: _error != null
                    ? Text(_error!)
                    : const CircularProgressIndicator(),
              )
            : ListView(
                children: [
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text(l.versionsExplain),
                  ),
                  if (_error != null)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: Text(
                        _error!,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ),
                  if (versions.isEmpty)
                    Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text(l.versionsEmpty),
                    ),
                  for (final v in versions)
                    ListTile(
                      leading: const Icon(Icons.history),
                      title: Text(l.versionsReplacedOn(_date(v.createdAt))),
                      subtitle: Text(
                        '${formatBytes(v.size)} · ${l.versionsFileDate(_date(v.modifiedAt))}',
                      ),
                      trailing: widget.readOnly
                          ? null
                          : TextButton(
                              onPressed: () => _restore(v),
                              child: Text(l.versionsRestore),
                            ),
                    ),
                ],
              ),
      ),
    );
  }
}
