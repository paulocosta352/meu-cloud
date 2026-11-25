import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';

import '../../core/api/api_exception.dart';
import '../../core/format/format.dart';
import '../../core/format/transfer_stats.dart';
import '../../core/platform/browser_download.dart';
import '../auth/auth_repository.dart';
import '../storage/storage_repository.dart';
import '../storage/storage_screen.dart';
import 'file_entry.dart';
import 'files_repository.dart';
import 'image_viewer_screen.dart';
import 'video_viewer_screen.dart';

class FilesScreen extends StatefulWidget {
  const FilesScreen({
    super.key,
    required this.files,
    required this.user,
    required this.onLogout,
    this.storage,
  });

  final FilesRepository files;
  final User user;
  final VoidCallback onLogout;

  /// Se definido, mostra o botão "Armazenamento".
  final StorageRepository? storage;

  @override
  State<FilesScreen> createState() => _FilesScreenState();
}

class _FilesScreenState extends State<FilesScreen> {
  Space _space = Space.personal;
  String _path = ''; // '' = raiz do espaço
  double? _uploadProgress; // null = nenhum envio a decorrer
  double? _downloadProgress; // null = nenhuma transferência a decorrer
  TransferStats?
  _transfer; // velocidade e tempo restante do envio/descarga atual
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

    // XFile funciona no telemóvel e no browser (no browser não há caminhos de ficheiros).
    final files = picked.map((f) => f.xFile).toList();

    setState(() {
      _uploadProgress = 0;
      _transfer = TransferStats();
    });
    try {
      await widget.files.upload(
        space: _space,
        path: _path,
        files: files,
        onProgress: (p) => setState(() => _uploadProgress = p),
        onBytes: (done, total) => _transfer?.update(done, total),
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${files.length} ficheiro(s) enviado(s)')),
      );
      await _refresh();
    } on ApiException catch (e) {
      _showError(e);
    } finally {
      if (mounted) {
        setState(() {
          _uploadProgress = null;
          _transfer = null;
        });
      }
    }
  }

  /// Toque numa linha: abre a pasta, mostra a imagem ou reproduz o vídeo.
  Future<void> _openEntry(FileEntry entry) async {
    if (entry.isFolder) return _open(entry.path);
    if (!entry.isImage && !entry.isVideo) return;

    // No browser o leitor não consegue enviar o token no cabeçalho: usa-se um link
    // assinado (só para este ficheiro, 15 min). No telemóvel usa-se o cabeçalho.
    Uri url;
    var headers = widget.files.authHeaders;
    if (kIsWeb) {
      try {
        final access = await widget.files.fileAccess(_space, entry.path);
        url = widget.files.viewUrl(_space, entry.path, access: access);
        headers = const {};
      } on ApiException catch (e) {
        return _showError(e);
      }
      if (!mounted) return;
    } else {
      url = widget.files.viewUrl(_space, entry.path);
    }
    final Widget? viewer = entry.isImage
        ? ImageViewerScreen(title: entry.name, url: url, headers: headers)
        : entry.isVideo
        ? VideoViewerScreen(title: entry.name, url: url, headers: headers)
        : null;
    if (viewer == null) return;
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => viewer));
  }

  /// Toque longo numa linha: menu de ações.
  Future<void> _showActions(FileEntry entry) async {
    final action = await showModalBottomSheet<String>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!entry.isFolder)
              ListTile(
                leading: const Icon(Icons.download),
                title: Text('Descarregar "${entry.name}"'),
                onTap: () => Navigator.pop(context, 'download'),
              ),
            ListTile(
              leading: const Icon(Icons.delete_outline),
              title: Text('Apagar "${entry.name}"'),
              onTap: () => Navigator.pop(context, 'delete'),
            ),
          ],
        ),
      ),
    );
    if (action == 'download') await _download(entry);
    if (action == 'delete') await _delete(entry);
  }

  /// Limite para guardar: o diálogo "Guardar como" do sistema recebe o ficheiro em
  /// memória, por isso ficheiros muito grandes podiam fechar a app.
  static const _maxSaveBytes = 300 * 1024 * 1024;

  /// Descarrega para uma pasta temporária (com progresso) e abre o "Guardar como"
  /// do sistema, onde o utilizador escolhe a pasta (por defeito, Transferências).
  Future<void> _download(FileEntry entry) async {
    // No browser é o próprio browser que descarrega (sem limite de tamanho).
    if (kIsWeb) {
      try {
        final access = await widget.files.fileAccess(_space, entry.path);
        startBrowserDownload(
          widget.files.downloadUrl(_space, entry.path, access: access),
          entry.name,
        );
      } on ApiException catch (e) {
        _showError(e);
      }
      return;
    }
    if ((entry.size ?? 0) > _maxSaveBytes) {
      _showError(
        'Ficheiro demasiado grande para guardar no telemóvel (máx. 300 MB, por agora).',
      );
      return;
    }
    final tempDir = await Directory.systemTemp.createTemp('meu-cloud-');
    final tempFile = File('${tempDir.path}/${entry.name}');
    setState(() {
      _downloadProgress = 0;
      _transfer = TransferStats();
    });
    try {
      await widget.files.download(
        space: _space,
        path: entry.path,
        savePath: tempFile.path,
        onProgress: (p) {
          if (mounted) setState(() => _downloadProgress = p);
        },
        onBytes: (done, total) => _transfer?.update(done, total),
      );
      if (mounted) {
        setState(() {
          _downloadProgress = null;
          _transfer = null;
        });
      }
      final saved = await FilePicker.saveFile(
        fileName: entry.name,
        bytes: await tempFile.readAsBytes(),
        mimeType: entry.mimeType ?? 'application/octet-stream',
      );
      if (saved != null && mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('"${entry.name}" guardado')));
      }
    } on ApiException catch (e) {
      _showError(e);
    } finally {
      if (mounted) {
        setState(() {
          _downloadProgress = null;
          _transfer = null;
        });
      }
      await tempDir.delete(recursive: true).catchError((_) => tempDir);
    }
  }

  Future<void> _delete(FileEntry entry) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Apagar?'),
        content: Text(
          entry.isFolder
              ? 'A pasta "${entry.name}" e TUDO o que tem dentro serão apagados.'
              : '"${entry.name}" será apagado.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Apagar'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await widget.files.delete(_space, entry.path);
      await _refresh();
    } on ApiException catch (e) {
      _showError(e);
    }
  }

  /// Ex.: "A enviar · 45% · 12,3 MB/s · faltam 20 s".
  static String _transferText(TransferStats t, {required bool upload}) {
    final parts = [upload ? 'A enviar' : 'A descarregar'];
    final fraction = t.fraction;
    if (fraction != null) parts.add('${(fraction * 100).round()}%');
    if (t.bytesPerSecond > 0) parts.add(formatSpeed(t.bytesPerSecond));
    final remaining = t.remaining;
    if (remaining != null) parts.add('faltam ${formatRemaining(remaining)}');
    return parts.join(' · ');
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
            if (widget.storage != null)
              IconButton(
                icon: const Icon(Icons.pie_chart),
                tooltip: 'Armazenamento',
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => StorageScreen(
                      storage: widget.storage!,
                      isAdmin: widget.user.isAdmin,
                    ),
                  ),
                ),
              ),
            IconButton(
              icon: const Icon(Icons.logout),
              tooltip: 'Sair (${widget.user.username})',
              onPressed: widget.onLogout,
            ),
          ],
          bottom: PreferredSize(
            preferredSize: Size.fromHeight(_transfer == null ? 60 : 80),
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
                  LinearProgressIndicator(value: _uploadProgress)
                else if (_downloadProgress != null)
                  LinearProgressIndicator(value: _downloadProgress),
                if (_transfer != null)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Text(
                      _transferText(
                        _transfer!,
                        upload: _uploadProgress != null,
                      ),
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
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
                  onTap: () => _openEntry(entries[i]),
                  onLongPress: () => _showActions(entries[i]),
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
  const _EntryTile({required this.entry, this.onTap, this.onLongPress});

  final FileEntry entry;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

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
      onLongPress: onLongPress,
      // Botão de ações visível: no PC (rato) o toque longo não é natural.
      trailing: onLongPress == null
          ? null
          : IconButton(
              icon: const Icon(Icons.more_vert),
              tooltip: 'Mais ações',
              onPressed: onLongPress,
            ),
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
