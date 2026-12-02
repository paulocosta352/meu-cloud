import 'package:material_ui/material_ui.dart';

import '../../core/api/api_exception.dart';
import '../../core/format/format.dart';
import '../files/file_entry.dart';
import 'links_repository.dart';
import '../../l10n/l10n.dart';
import '../../core/ui/action_lock.dart';

/// Página de um link público (`/s/<token>` na versão web): sem conta nem login.
/// Pede a password se for preciso; mostra o ficheiro ou navega na pasta partilhada.
class PublicShareScreen extends StatefulWidget {
  const PublicShareScreen({
    super.key,
    required this.client,
    required this.onDownload,
  });

  final PublicLinkClient client;

  /// Descarrega um URL com este nome (na web, pelo browser).
  final void Function(Uri url, String name) onDownload;

  @override
  State<PublicShareScreen> createState() => _PublicShareScreenState();
}

class _PublicShareScreenState extends State<PublicShareScreen> with ActionLock {
  PublicItem? _item;
  String? _error;
  String _path = '';
  Future<List<FileEntry>>? _entries;
  final _password = TextEditingController();
  String? _passwordError;

  PublicLinkClient get _client => widget.client;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final item = await _client.info();
      setState(() {
        _item = item;
        _error = null;
        if (!item.needsPassword && item.isFolder) {
          _entries = _client.list(_path);
        }
      });
    } on ApiException catch (e) {
      setState(() => _error = e.message);
    }
  }

  Future<void> _unlock() => runLocked('unlock', () async {
    try {
      await _client.unlock(_password.text);
      setState(() => _passwordError = null);
      await _load();
    } on ApiException catch (e) {
      setState(() => _passwordError = e.message);
    }
  });

  void _open(String path) => setState(() {
    _path = path;
    _entries = _client.list(path);
  });

  void _up() {
    final i = _path.lastIndexOf('/');
    _open(i < 0 ? '' : _path.substring(0, i));
  }

  @override
  Widget build(BuildContext context) {
    final item = _item;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          item == null || item.needsPassword
              ? context.l10n.appTitle
              : item.name,
        ),
        leading: _path.isEmpty
            ? const Icon(Icons.cloud)
            : IconButton(
                icon: const Icon(Icons.arrow_upward),
                tooltip: context.l10n.folderUp,
                onPressed: _up,
              ),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 800),
          child: _body(item),
        ),
      ),
    );
  }

  Widget _body(PublicItem? item) {
    if (_error != null) {
      return Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.link_off, size: 48),
            const SizedBox(height: 12),
            Text(_error!, textAlign: TextAlign.center),
          ],
        ),
      );
    }
    if (item == null) return const CircularProgressIndicator();
    if (item.needsPassword) return _passwordForm();
    if (!item.isFolder) return _singleFile(item);
    return FutureBuilder<List<FileEntry>>(
      future: _entries,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          final e = snapshot.error;
          return Text(e is ApiException ? e.message : context.l10n.loadError);
        }
        final entries = snapshot.data;
        if (entries == null) return const CircularProgressIndicator();
        if (entries.isEmpty) return Text(context.l10n.folderEmpty);
        return ListView(
          children: [
            if (_path.isNotEmpty)
              Padding(
                padding: const EdgeInsets.all(12),
                child: Text('${item.name}/$_path'),
              ),
            for (final e in entries) _entryTile(e),
          ],
        );
      },
    );
  }

  Widget _passwordForm() => Padding(
    padding: const EdgeInsets.all(24),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Icon(Icons.lock, size: 48),
        const SizedBox(height: 12),
        Text(context.l10n.linkNeedsPassword),
        const SizedBox(height: 12),
        SizedBox(
          width: 320,
          child: TextField(
            controller: _password,
            obscureText: true,
            autofocus: true,
            decoration: InputDecoration(
              labelText: context.l10n.password,
              errorText: _passwordError,
            ),
            onSubmitted: (_) => _unlock(),
          ),
        ),
        const SizedBox(height: 12),
        FilledButton(onPressed: _unlock, child: Text(context.l10n.linkOpen)),
      ],
    ),
  );

  Widget _singleFile(PublicItem item) => Padding(
    padding: const EdgeInsets.all(24),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (item.mimeType?.startsWith('image/') ?? false)
          Flexible(
            child: Image.network(
              _client.viewUrl().toString(),
              fit: BoxFit.contain,
              errorBuilder: (_, _, _) => const Icon(Icons.image, size: 64),
            ),
          )
        else
          const Icon(Icons.insert_drive_file, size: 64),
        const SizedBox(height: 12),
        Text(item.name, style: Theme.of(context).textTheme.titleMedium),
        if (item.size != null) Text(formatBytes(item.size!)),
        const SizedBox(height: 16),
        FilledButton.icon(
          onPressed: () => widget.onDownload(_client.downloadUrl(), item.name),
          icon: const Icon(Icons.download),
          label: Text(context.l10n.download),
        ),
      ],
    ),
  );

  Widget _entryTile(FileEntry e) => ListTile(
    leading: e.isFolder
        ? const Icon(Icons.folder)
        : e.hasPreview
        ? SizedBox(
            width: 40,
            height: 40,
            child: Image.network(
              _client.thumbnailUrl(e.path).toString(),
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => const Icon(Icons.image),
            ),
          )
        : const Icon(Icons.insert_drive_file),
    title: Text(e.name),
    subtitle: e.isFolder ? null : Text(formatBytes(e.size ?? 0)),
    onTap: e.isFolder ? () => _open(e.path) : null,
    trailing: e.isFolder
        ? null
        : IconButton(
            icon: const Icon(Icons.download),
            tooltip: context.l10n.download,
            onPressed: () =>
                widget.onDownload(_client.downloadUrl(e.path), e.name),
          ),
  );
}
