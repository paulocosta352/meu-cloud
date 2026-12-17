import 'package:material_ui/material_ui.dart';

import '../../core/api/api_exception.dart';
import '../../core/format/format.dart';
import '../../l10n/l10n.dart';
import 'external_repository.dart';
import '../../theme/app_theme.dart';

/// "Disk folders" (admin): add folders that already exist on the server's disks to the cloud,
/// without copying or deleting them, and choose who can see them.
class ExternalFoldersScreen extends StatefulWidget {
  const ExternalFoldersScreen({super.key, required this.repository});

  final ExternalRepository repository;

  @override
  State<ExternalFoldersScreen> createState() => _ExternalFoldersScreenState();
}

class _ExternalFoldersScreenState extends State<ExternalFoldersScreen> {
  List<ExternalFolder>? _folders;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final folders = await widget.repository.list();
      if (mounted) setState(() => _folders = folders);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  Future<void> _add() async {
    final path = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (_) => FolderBrowserScreen(repository: widget.repository),
      ),
    );
    if (path == null || !mounted) return;
    final created = await showDialog<ExternalFolder>(
      context: context,
      builder: (_) =>
          _AddFolderDialog(repository: widget.repository, path: path),
    );
    if (created == null || !mounted) return;
    await _load();
    if (mounted) await _open(created);
  }

  Future<void> _open(ExternalFolder folder) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) =>
            ExternalFolderScreen(repository: widget.repository, folder: folder),
      ),
    );
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final folders = _folders;
    return Scaffold(
      appBar: AppBar(title: Text(l.externalTitle)),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _add,
        icon: const Icon(Icons.create_new_folder_outlined),
        label: Text(l.externalAdd),
      ),
      body: folders == null
          ? Center(
              child: _error != null
                  ? Text(_error!)
                  : const CircularProgressIndicator(),
            )
          : ListView(
              padding: const EdgeInsets.only(bottom: 96),
              children: [
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(l.externalExplain),
                ),
                if (folders.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text(l.externalEmpty),
                  ),
                for (final f in folders)
                  ListTile(
                    leading: Icon(
                      f.available ? Icons.storage : Icons.portable_wifi_off,
                    ),
                    title: Text(f.name),
                    subtitle: Text(
                      f.available
                          ? '${f.path}\n${_who(l, f)}'
                          : '${f.path}\n${l.externalUnavailable}',
                    ),
                    isThreeLine: true,
                    onTap: () => _open(f),
                  ),
              ],
            ),
    );
  }

  static String _who(AppLocalizations l, ExternalFolder f) =>
      switch (f.everyone) {
        EveryoneAccess.view => l.externalEveryoneView,
        EveryoneAccess.edit => l.externalEveryoneEdit,
        EveryoneAccess.none =>
          f.access.isEmpty
              ? l.externalNobody
              : l.externalPeople(f.access.length),
      };
}

/// Choose the folder: first the disk, then drill into subfolders to the right one.
class FolderBrowserScreen extends StatefulWidget {
  const FolderBrowserScreen({super.key, required this.repository});

  final ExternalRepository repository;

  @override
  State<FolderBrowserScreen> createState() => _FolderBrowserScreenState();
}

class _FolderBrowserScreenState extends State<FolderBrowserScreen> {
  /// Folders entered so far (empty = disk list).
  final _stack = <String>[];
  List<({String name, String path, String? detail})>? _items;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _items = null;
      _error = null;
    });
    try {
      final List<({String name, String path, String? detail})> items;
      if (_stack.isEmpty) {
        final disks = await widget.repository.disks();
        items = [
          for (final d in disks)
            (
              name: d.mount,
              path: d.mount,
              detail: strings.setupDiskFree(
                formatBytes(d.freeBytes),
                formatBytes(d.totalBytes),
              ),
            ),
        ];
      } else {
        final subs = await widget.repository.subfolders(_stack.last);
        items = [
          for (final s in subs) (name: s.name, path: s.path, detail: null),
        ];
      }
      if (mounted) setState(() => _items = items);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  void _enter(String path) {
    _stack.add(path);
    _load();
  }

  bool _back() {
    if (_stack.isEmpty) return true;
    _stack.removeLast();
    _load();
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final items = _items;
    final here = _stack.isEmpty ? null : _stack.last;
    return PopScope(
      canPop: _stack.isEmpty,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back();
      },
      child: Scaffold(
        appBar: AppBar(title: Text(here ?? l.externalPickDisk)),
        bottomNavigationBar: here == null
            ? null
            : SafeArea(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: FilledButton.icon(
                    onPressed: () => Navigator.pop(context, here),
                    icon: const Icon(Icons.check),
                    label: Text(l.externalUseThisFolder),
                  ),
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
                  if (items.isEmpty)
                    Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text(l.externalNoSubfolders),
                    ),
                  for (final i in items)
                    ListTile(
                      leading: Icon(
                        here == null ? Icons.storage : Icons.folder,
                      ),
                      title: Text(i.name),
                      subtitle: i.detail == null ? null : Text(i.detail!),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => _enter(i.path),
                    ),
                ],
              ),
      ),
    );
  }
}

class _AddFolderDialog extends StatefulWidget {
  const _AddFolderDialog({required this.repository, required this.path});

  final ExternalRepository repository;
  final String path;

  @override
  State<_AddFolderDialog> createState() => _AddFolderDialogState();
}

class _AddFolderDialogState extends State<_AddFolderDialog> {
  late final _name = TextEditingController(
    text:
        widget.path
            .split(RegExp(r'[\\/]'))
            .where((p) => p.isNotEmpty)
            .lastOrNull ??
        '',
  );
  EveryoneAccess _everyone = EveryoneAccess.none;
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final folder = await widget.repository.create(
        name: _name.text.trim(),
        path: widget.path,
        everyone: _everyone,
      );
      if (mounted) Navigator.pop(context, folder);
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
      title: Text(l.externalAdd),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(widget.path),
          const SizedBox(height: 12),
          TextField(
            controller: _name,
            decoration: InputDecoration(labelText: l.externalName),
          ),
          const SizedBox(height: 12),
          _EveryonePicker(
            value: _everyone,
            onChanged: (v) => setState(() => _everyone = v),
          ),
          const SizedBox(height: 8),
          Text(l.externalFilesStay),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l.cancel),
        ),
        FilledButton(
          onPressed: _busy ? null : _save,
          child: Text(l.externalAddConfirm),
        ),
      ],
    );
  }
}

class _EveryonePicker extends StatelessWidget {
  const _EveryonePicker({required this.value, required this.onChanged});

  final EveryoneAccess value;
  final ValueChanged<EveryoneAccess> onChanged;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return DropdownButtonFormField<EveryoneAccess>(
      initialValue: value,
      decoration: InputDecoration(labelText: l.externalEveryone),
      items: [
        DropdownMenuItem(
          value: EveryoneAccess.none,
          child: Text(l.externalEveryoneNone),
        ),
        DropdownMenuItem(
          value: EveryoneAccess.view,
          child: Text(l.externalEveryoneView),
        ),
        DropdownMenuItem(
          value: EveryoneAccess.edit,
          child: Text(l.externalEveryoneEdit),
        ),
      ],
      onChanged: (v) => onChanged(v ?? EveryoneAccess.none),
    );
  }
}

/// A folder: who can see it, and removing it from the cloud.
class ExternalFolderScreen extends StatefulWidget {
  const ExternalFolderScreen({
    super.key,
    required this.repository,
    required this.folder,
  });

  final ExternalRepository repository;
  final ExternalFolder folder;

  @override
  State<ExternalFolderScreen> createState() => _ExternalFolderScreenState();
}

/// A person's access in the picker: no access, view only, can edit.
enum _Access { none, view, edit }

class _ExternalFolderScreenState extends State<ExternalFolderScreen> {
  late ExternalFolder _folder = widget.folder;
  List<CloudUser>? _users;
  String? _error;

  @override
  void initState() {
    super.initState();
    widget.repository.users().then(
      (u) {
        if (mounted) setState(() => _users = u);
      },
      onError: (Object e) {
        if (mounted && e is ApiException) setState(() => _error = e.message);
      },
    );
  }

  Future<void> _run(Future<ExternalFolder> Function() action) async {
    try {
      final folder = await action();
      if (mounted) setState(() => _folder = folder);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  _Access _accessOf(int userId) {
    final a = _folder.access.where((a) => a.userId == userId).firstOrNull;
    if (a == null) return _Access.none;
    return a.canEdit ? _Access.edit : _Access.view;
  }

  Future<void> _remove() async {
    final l = context.l10n;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l.externalRemoveTitle),
        content: Text(l.externalRemoveText(_folder.path)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(l.cancel),
          ),
          FilledButton(
            style: destructiveButtonStyle(context),
            onPressed: () => Navigator.pop(context, true),
            child: Text(l.externalRemove),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await widget.repository.remove(_folder.id);
      if (mounted) Navigator.pop(context);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final users = _users;
    return Scaffold(
      appBar: AppBar(
        title: Text(_folder.name),
        actions: [
          IconButton(
            icon: const Icon(Icons.link_off),
            tooltip: l.externalRemove,
            onPressed: _remove,
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(_folder.path),
          if (!_folder.available)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(l.externalUnavailable),
            ),
          const SizedBox(height: 16),
          _EveryonePicker(
            value: _folder.everyone,
            onChanged: (v) =>
                _run(() => widget.repository.update(_folder.id, everyone: v)),
          ),
          const SizedBox(height: 24),
          Text(
            l.externalPerPerson,
            style: Theme.of(context).textTheme.titleSmall,
          ),
          if (users == null)
            const Padding(
              padding: EdgeInsets.all(16),
              child: LinearProgressIndicator(),
            )
          else
            for (final u in users)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.person),
                title: Text(u.username),
                trailing: DropdownButton<_Access>(
                  value: _accessOf(u.id),
                  items: [
                    DropdownMenuItem(
                      value: _Access.none,
                      child: Text(l.externalNoAccess),
                    ),
                    DropdownMenuItem(
                      value: _Access.view,
                      child: Text(l.accessViewOnly),
                    ),
                    DropdownMenuItem(
                      value: _Access.edit,
                      child: Text(l.accessCanEdit),
                    ),
                  ],
                  onChanged: (v) => _run(
                    () => widget.repository.setAccess(
                      _folder.id,
                      u.id,
                      switch (v) {
                        _Access.edit => true,
                        _Access.view => false,
                        _ => null,
                      },
                    ),
                  ),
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
          const SizedBox(height: 16),
          Text(l.externalEditNote),
        ],
      ),
    );
  }
}
