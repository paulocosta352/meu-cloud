import 'package:material_ui/material_ui.dart';

import '../../core/api/api_exception.dart';
import '../../core/format/format.dart';
import '../files/file_entry.dart';
import 'trash_repository.dart';
import '../../l10n/l10n.dart';
import '../../theme/fade_switch.dart';
import '../../theme/app_theme.dart';

/// A space's Trash. Items are permanently deleted automatically after the period
/// configured on the server (TRASH_RETENTION_HOURS).
/// Supports selecting (one by one or all), restoring, deleting permanently and emptying.
class TrashScreen extends StatefulWidget {
  const TrashScreen({
    super.key,
    required this.trash,
    required this.space,
    this.clock = DateTime.now,
  });

  final TrashRepository trash;
  final Space space;

  /// Current time (injectable in tests).
  final DateTime Function() clock;

  @override
  State<TrashScreen> createState() => _TrashScreenState();
}

class _TrashScreenState extends State<TrashScreen> {
  List<TrashItem>? _items;
  int? _retentionHours;
  String? _error;
  bool _busy = false;
  final _selected = <int>{};

  /// Items were restored: the files screen should reload on return.
  bool _changed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final listing = await widget.trash.list(widget.space);
      final items = listing.items;
      if (!mounted) return;
      setState(() {
        _items = items;
        _retentionHours = listing.retentionHours;
        _error = null;
        _selected.removeWhere((id) => !items.any((i) => i.id == id));
      });
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  void _toggle(int id) => setState(
    () => _selected.contains(id) ? _selected.remove(id) : _selected.add(id),
  );

  void _toggleAll() => setState(() {
    final all = _items!.map((i) => i.id);
    if (_selected.length == _items!.length) {
      _selected.clear();
    } else {
      _selected.addAll(all);
    }
  });

  Future<void> _run(Future<void> Function() action, String done) async {
    setState(() => _busy = true);
    try {
      await action();
      _selected.clear();
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(done)));
      }
    } on ApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
    } finally {
      await _load();
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _restore() {
    final ids = [..._selected];
    _changed = true;
    return _run(
      () => widget.trash.restore(widget.space, ids),
      context.l10n.trashRestored(ids.length),
    );
  }

  Future<bool> _confirm(String title, String message) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(title),
          content: Text(message),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(context.l10n.cancel),
            ),
            FilledButton(
              style: destructiveButtonStyle(context),
              onPressed: () => Navigator.pop(context, true),
              child: Text(context.l10n.trashDeleteForever),
            ),
          ],
        ),
      ) ==
      true;

  Future<void> _deleteSelected() async {
    final ids = [..._selected];
    if (!await _confirm(
      context.l10n.trashDeleteConfirm,
      context.l10n.trashDeleteText(ids.length),
    )) {
      return;
    }
    if (!mounted) return;
    await _run(
      () => widget.trash.deletePermanently(widget.space, ids),
      context.l10n.trashDeleted(ids.length),
    );
  }

  Future<void> _empty() async {
    if (!await _confirm(
      context.l10n.trashEmptyConfirm,
      context.l10n.trashEmptyText,
    )) {
      return;
    }
    if (!mounted) return;
    await _run(
      () => widget.trash.empty(widget.space),
      context.l10n.trashEmptied,
    );
  }

  @override
  Widget build(BuildContext context) {
    final items = _items;
    final selecting = _selected.isNotEmpty;
    final spaceName = widget.space == Space.shared
        ? context.l10n.spaceSharedLower
        : context.l10n.spacePersonalLower;

    final Widget body;
    if (items == null && _error == null) {
      body = const Center(child: CircularProgressIndicator());
    } else if (_error != null) {
      body = ListView(
        children: [
          const SizedBox(height: 120),
          Center(child: Text(_error!)),
        ],
      );
    } else if (items!.isEmpty) {
      body = ListView(
        children: [
          SizedBox(height: 120),
          Icon(Icons.delete_outline, size: 64),
          SizedBox(height: 8),
          Center(child: Text(context.l10n.trashIsEmpty)),
        ],
      );
    } else {
      final now = widget.clock();
      body = ListView.builder(
        itemCount: items.length + 1,
        itemBuilder: (context, i) {
          if (i == 0) {
            final hours = _retentionHours;
            return Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: Text(
                hours == null
                    ? context.l10n.trashAutoDeleteUnknown
                    : context.l10n.trashAutoDelete(formatHours(hours)),
              ),
            );
          }
          final item = items[i - 1];
          final where = item.originalFolder.isEmpty
              ? context.l10n.trashRoot
              : item.originalFolder;
          final details = item.isFolder
              ? '${context.l10n.storageFileCount(item.files)} · ${formatBytes(item.size)}'
              : formatBytes(item.size);
          return CheckboxListTile(
            value: _selected.contains(item.id),
            onChanged: _busy ? null : (_) => _toggle(item.id),
            controlAffinity: ListTileControlAffinity.leading,
            secondary: Icon(
              item.isFolder ? Icons.folder : Icons.insert_drive_file,
            ),
            title: Text(
              item.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            subtitle: Text(
              context.l10n.trashItemDetails(
                details,
                where,
                formatRemaining(item.timeLeft(now)),
              ),
            ),
            isThreeLine: true,
          );
        },
      );
    }

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) Navigator.of(context).pop(_changed);
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(
            selecting
                ? context.l10n.selectedCount(_selected.length)
                : context.l10n.trashTitle(spaceName),
          ),
          actions: [
            if (items != null && items.isNotEmpty)
              IconButton(
                icon: Icon(
                  _selected.length == items.length
                      ? Icons.deselect
                      : Icons.select_all,
                ),
                tooltip: _selected.length == items.length
                    ? context.l10n.deselectAll
                    : context.l10n.selectAll,
                onPressed: _busy ? null : _toggleAll,
              ),
            if (selecting) ...[
              IconButton(
                icon: const Icon(Icons.restore),
                tooltip: context.l10n.trashRestore,
                onPressed: _busy ? null : _restore,
              ),
              IconButton(
                icon: const Icon(Icons.delete_forever),
                tooltip: context.l10n.trashDeleteForever,
                onPressed: _busy ? null : _deleteSelected,
              ),
            ] else if (items != null && items.isNotEmpty)
              IconButton(
                icon: const Icon(Icons.delete_sweep),
                tooltip: context.l10n.trashEmpty,
                onPressed: _busy ? null : _empty,
              ),
          ],
          bottom: _busy
              ? const PreferredSize(
                  preferredSize: Size.fromHeight(4),
                  child: LinearProgressIndicator(),
                )
              : null,
        ),
        body: RefreshIndicator(
          onRefresh: _load,
          child: FadeSwitch(
            state: items == null && _error == null
                ? 'loading'
                : _error != null
                ? 'error'
                : items!.isEmpty
                ? 'empty'
                : 'list',
            child: body,
          ),
        ),
      ),
    );
  }
}
