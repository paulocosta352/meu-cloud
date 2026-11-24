import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/api_exception.dart';
import '../auth/auth_repository.dart';
import 'file_entry.dart';
import 'files_repository.dart';

class FilesScreen extends StatefulWidget {
  const FilesScreen({
    super.key,
    required this.files,
    required this.user,
    required this.onLogout,
  });

  final FilesRepository files;
  final User user;
  final VoidCallback onLogout;

  @override
  State<FilesScreen> createState() => _FilesScreenState();
}

class _FilesScreenState extends State<FilesScreen> {
  Space _space = Space.personal;
  String _path = ''; // '' = raiz do espaço
  double? _uploadProgress; // null = nenhum envio a decorrer
  late Future<List<FileEntry>> _entries;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    _entries = widget.files.list(_space, _path);
  }

  Future<void> _refresh() async {
    setState(_load);
    await _entries;
  }

  void _open(String path) => setState(() {
    _path = path;
    _load();
  });

  void _goUp() {
    final i = _path.lastIndexOf('/');
    _open(i < 0 ? '' : _path.substring(0, i));
  }

  void _switchSpace(Space space) => setState(() {
    _space = space;
    _path = '';
    _load();
  });

  void _showError(Object error) {
    final message = error is ApiException ? error.message : '$error';
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _createFolder() async {
    final name = await showDialog<String>(
      context: context,
      builder: (context) => const _NewFolderDialog(),
    );
    if (name == null || name.trim().isEmpty) return;
    try {
      await widget.files.createFolder(
        space: _space,
        path: _path,
        name: name.trim(),
      );
      await _refresh();
    } on ApiException catch (e) {
      _showError(e);
    }
  }

  Future<void> _upload() async {
    final picked = await FilePicker.pickFiles();
    if (picked.isEmpty) return; // cancelou

    final paths = picked.map((f) => f.path).whereType<String>().toList();
    if (paths.isEmpty) {
      _showError('Não foi possível aceder aos ficheiros escolhidos');
      return;
    }

    setState(() => _uploadProgress = 0);
    try {
      await widget.files.upload(
        space: _space,
        path: _path,
        filePaths: paths,
        onProgress: (p) => setState(() => _uploadProgress = p),
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${paths.length} ficheiro(s) enviado(s)')),
      );
      await _refresh();
    } on ApiException catch (e) {
      _showError(e);
    } finally {
      if (mounted) setState(() => _uploadProgress = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      // Botão "voltar" do Android: sobe uma pasta em vez de fechar a app.
      canPop: _path.isEmpty,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _goUp();
      },
      child: Scaffold(
        appBar: AppBar(
          leading: _path.isEmpty
              ? null
              : IconButton(
                  icon: const Icon(Icons.arrow_back),
                  onPressed: _goUp,
                ),
          title: Text(_path.isEmpty ? 'Meu Cloud' : _path.split('/').last),
          actions: [
            IconButton(
              icon: const Icon(Icons.create_new_folder),
              tooltip: 'Nova pasta',
              onPressed: _createFolder,
            ),
            IconButton(
              icon: const Icon(Icons.logout),
              tooltip: 'Sair (${widget.user.username})',
              onPressed: widget.onLogout,
            ),
          ],
          bottom: PreferredSize(
            preferredSize: const Size.fromHeight(60),
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: SegmentedButton<Space>(
                    segments: const [
                      ButtonSegment(
                        value: Space.personal,
                        label: Text('Pessoal'),
                        icon: Icon(Icons.person),
                      ),
                      ButtonSegment(
                        value: Space.shared,
                        label: Text('Partilhado'),
                        icon: Icon(Icons.group),
                      ),
                    ],
                    selected: {_space},
                    onSelectionChanged: (s) => _switchSpace(s.first),
                  ),
                ),
                if (_uploadProgress != null)
                  LinearProgressIndicator(value: _uploadProgress),
              ],
            ),
          ),
        ),
        floatingActionButton: FloatingActionButton.extended(
          onPressed: _uploadProgress == null ? _upload : null,
          icon: const Icon(Icons.upload),
          label: const Text('Enviar'),
        ),
        body: RefreshIndicator(
          onRefresh: _refresh,
          child: FutureBuilder<List<FileEntry>>(
            future: _entries,
            builder: (context, snapshot) {
              if (snapshot.connectionState != ConnectionState.done) {
                return const Center(child: CircularProgressIndicator());
              }
              if (snapshot.hasError) {
                final e = snapshot.error;
                return _Message(e is ApiException ? e.message : '$e');
              }
              final entries = snapshot.data!;
              if (entries.isEmpty) return const _Message('Pasta vazia');

              return ListView.builder(
                itemCount: entries.length,
                itemBuilder: (context, i) => _EntryTile(
                  entry: entries[i],
                  onTap: entries[i].isFolder
                      ? () => _open(entries[i].path)
                      : null,
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

/// Uma linha da lista: ícone, nome e detalhes.
class _EntryTile extends StatelessWidget {
  const _EntryTile({required this.entry, this.onTap});

  final FileEntry entry;
  final VoidCallback? onTap;

  IconData get _icon {
    if (entry.isFolder) return Icons.folder;
    if (entry.isImage) return Icons.image;
    if (entry.isVideo) return Icons.movie;
    return Icons.insert_drive_file;
  }

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: Icon(_icon),
      title: Text(entry.name, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: entry.isFolder ? null : Text(formatBytes(entry.size ?? 0)),
      onTap: onTap,
    );
  }
}

/// Mensagem centrada que também permite "puxar para atualizar".
class _Message extends StatelessWidget {
  const _Message(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return ListView(
      children: [
        const SizedBox(height: 120),
        Center(child: Text(text)),
      ],
    );
  }
}

class _NewFolderDialog extends StatefulWidget {
  const _NewFolderDialog();

  @override
  State<_NewFolderDialog> createState() => _NewFolderDialogState();
}

class _NewFolderDialogState extends State<_NewFolderDialog> {
  final _name = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Nova pasta'),
      content: TextField(
        controller: _name,
        autofocus: true,
        decoration: const InputDecoration(labelText: 'Nome'),
        onSubmitted: (v) => Navigator.pop(context, v),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, _name.text),
          child: const Text('Criar'),
        ),
      ],
    );
  }
}

/// 1536 -> "1.5 KB"
String formatBytes(int bytes) {
  const units = ['B', 'KB', 'MB', 'GB', 'TB'];
  var value = bytes.toDouble();
  var unit = 0;
  while (value >= 1024 && unit < units.length - 1) {
    value /= 1024;
    unit++;
  }
  return '${value.toStringAsFixed(unit == 0 ? 0 : 1)} ${units[unit]}';
}
