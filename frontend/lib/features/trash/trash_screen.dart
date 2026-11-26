import 'package:material_ui/material_ui.dart';

import '../../core/api/api_exception.dart';
import '../../core/format/format.dart';
import '../files/file_entry.dart';
import 'trash_repository.dart';

/// Lixo de um espaço. Os itens são apagados de vez automaticamente ao fim do prazo
/// definido no servidor (TRASH_RETENTION_HOURS).
/// Permite selecionar (um a um ou todos), restaurar, apagar de vez e esvaziar.
class TrashScreen extends StatefulWidget {
  const TrashScreen({
    super.key,
    required this.trash,
    required this.space,
    this.clock = DateTime.now,
  });

  final TrashRepository trash;
  final Space space;

  /// Hora atual (injetável nos testes).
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

  /// Houve restauros: o ecrã de ficheiros deve recarregar ao voltar.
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
      '${ids.length} item(s) restaurado(s)',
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
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Apagar de vez'),
            ),
          ],
        ),
      ) ==
      true;

  Future<void> _deleteSelected() async {
    final ids = [..._selected];
    if (!await _confirm(
      'Apagar de vez?',
      '${ids.length} item(s) serão apagados do servidor. Não é possível desfazer.',
    )) {
      return;
    }
    await _run(
      () => widget.trash.deletePermanently(widget.space, ids),
      '${ids.length} item(s) apagado(s) de vez',
    );
  }

  Future<void> _empty() async {
    if (!await _confirm(
      'Esvaziar o Lixo?',
      'Todos os itens do Lixo serão apagados do servidor. Não é possível desfazer.',
    )) {
      return;
    }
    await _run(() => widget.trash.empty(widget.space), 'Lixo esvaziado');
  }

  @override
  Widget build(BuildContext context) {
    final items = _items;
    final selecting = _selected.isNotEmpty;
    final spaceName = widget.space == Space.shared ? 'partilhado' : 'pessoal';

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
        children: const [
          SizedBox(height: 120),
          Icon(Icons.delete_outline, size: 64),
          SizedBox(height: 8),
          Center(child: Text('O Lixo está vazio')),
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
                    ? 'Os itens são apagados de vez automaticamente passado algum tempo.'
                    : 'Os itens são apagados de vez automaticamente '
                          '${formatHours(hours)} depois de irem para o Lixo.',
              ),
            );
          }
          final item = items[i - 1];
          final where = item.originalFolder.isEmpty
              ? 'raiz'
              : item.originalFolder;
          final details = item.isFolder
              ? '${item.files} ficheiro(s) · ${formatBytes(item.size)}'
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
              '$details · estava em $where\n'
              'Apagado de vez dentro de ${formatRemaining(item.timeLeft(now))}',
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
                ? '${_selected.length} selecionado(s)'
                : 'Lixo ($spaceName)',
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
                    ? 'Desmarcar tudo'
                    : 'Selecionar tudo',
                onPressed: _busy ? null : _toggleAll,
              ),
            if (selecting) ...[
              IconButton(
                icon: const Icon(Icons.restore),
                tooltip: 'Restaurar',
                onPressed: _busy ? null : _restore,
              ),
              IconButton(
                icon: const Icon(Icons.delete_forever),
                tooltip: 'Apagar de vez',
                onPressed: _busy ? null : _deleteSelected,
              ),
            ] else if (items != null && items.isNotEmpty)
              IconButton(
                icon: const Icon(Icons.delete_sweep),
                tooltip: 'Esvaziar o Lixo',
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
        body: RefreshIndicator(onRefresh: _load, child: body),
      ),
    );
  }
}
