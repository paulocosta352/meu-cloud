import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';

import '../../core/api/api_exception.dart';
import '../../core/format/format.dart';
import '../../core/platform/browser_download.dart';
import '../../l10n/l10n.dart';
import 'vault_crypto.dart';
import 'vault_repository.dart';

/// Tamanho máximo de cada ficheiro no cofre (é encriptado na memória da app).
const vaultMaxFileBytes = 100 * 1024 * 1024;

/// "Cofre": ficheiros encriptados na app com uma password à parte. Nem o servidor os lê.
/// Fecha-se sozinho ao sair do ecrã.
class VaultScreen extends StatefulWidget {
  const VaultScreen({
    super.key,
    required this.vault,
    this.pickFiles,
    this.saveFile,
  });

  final VaultRepository vault;

  /// Escolher ficheiros e guardar um ficheiro (os testes injetam falsos).
  final Future<List<PlatformFile>> Function()? pickFiles;
  final Future<void> Function(String name, List<int> bytes)? saveFile;

  @override
  State<VaultScreen> createState() => _VaultScreenState();
}

enum _Stage { loading, create, locked, open }

class _VaultScreenState extends State<VaultScreen> {
  _Stage _stage = _Stage.loading;
  VaultMetaData? _meta;
  String? _error;
  bool _busy = false;
  final _password = TextEditingController();
  final _confirm = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    // Sair do ecrã fecha o cofre: a chave deixa de estar na memória.
    widget.vault.lock();
    _password.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final meta = await widget.vault.meta();
      if (!mounted) return;
      setState(() {
        _meta = meta;
        _stage = meta == null
            ? _Stage.create
            : widget.vault.isOpen
            ? _Stage.open
            : _Stage.locked;
      });
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } on WrongVaultPassword {
      if (mounted) setState(() => _error = context.l10n.vaultWrongPassword);
    } on FormatException {
      if (mounted) setState(() => _error = context.l10n.vaultBrokenFile);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _create() async {
    final l = context.l10n;
    if (_password.text.length < 8) {
      setState(() => _error = l.passwordMinLength);
      return;
    }
    if (_password.text != _confirm.text) {
      setState(() => _error = l.forgotMismatch);
      return;
    }
    await _run(() async {
      await widget.vault.create(_password.text);
      _password.clear();
      _confirm.clear();
      if (mounted) setState(() => _stage = _Stage.open);
    });
  }

  Future<void> _unlock() => _run(() async {
    await widget.vault.unlock(_password.text, _meta!);
    _password.clear();
    if (mounted) setState(() => _stage = _Stage.open);
  });

  void _lock() => setState(() {
    widget.vault.lock();
    _stage = _Stage.locked;
  });

  Future<void> _add() async {
    final picked = await (widget.pickFiles ?? FilePicker.pickFiles)();
    if (picked.isEmpty || !mounted) return;
    final l = context.l10n;
    await _run(() async {
      for (final f in picked) {
        if (await f.xFile.length() > vaultMaxFileBytes) {
          setState(() => _error = l.vaultFileTooBig(f.name));
          continue;
        }
        await widget.vault.add(f.name, await f.xFile.readAsBytes());
        if (mounted) setState(() {});
      }
    });
  }

  Future<void> _save(VaultItem item) => _run(() async {
    final bytes = await widget.vault.open(item);
    final save = widget.saveFile;
    if (save != null) {
      await save(item.name, bytes);
    } else if (kIsWeb) {
      saveBytesInBrowser(bytes, item.name);
    } else {
      await FilePicker.saveFile(fileName: item.name, bytes: bytes);
    }
  });

  Future<void> _remove(VaultItem item) async {
    final ok = await _confirmDialog(
      context.l10n.vaultDeleteTitle(item.name),
      context.l10n.vaultDeleteText,
      context.l10n.delete,
    );
    if (ok) await _run(() async => widget.vault.remove(item));
  }

  Future<void> _destroy() async {
    final ok = await _confirmDialog(
      context.l10n.vaultDestroyTitle,
      context.l10n.vaultDestroyText,
      context.l10n.vaultDestroy,
    );
    if (!ok) return;
    await _run(() async {
      await widget.vault.destroy();
      if (mounted) setState(() => _stage = _Stage.create);
    });
  }

  Future<bool> _confirmDialog(String title, String text, String action) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(title),
          content: Text(text),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(context.l10n.cancel),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(action),
            ),
          ],
        ),
      ) ??
      false;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return Scaffold(
      appBar: AppBar(
        title: Text(l.vaultTitle),
        actions: [
          if (_stage == _Stage.open)
            IconButton(
              icon: const Icon(Icons.lock),
              tooltip: l.vaultLock,
              onPressed: _lock,
            ),
        ],
      ),
      floatingActionButton: _stage == _Stage.open
          ? FloatingActionButton.extended(
              onPressed: _busy ? null : _add,
              icon: const Icon(Icons.add),
              label: Text(l.vaultAdd),
            )
          : null,
      body: switch (_stage) {
        _Stage.loading => Center(
          child: _error != null
              ? Text(_error!)
              : const CircularProgressIndicator(),
        ),
        _Stage.create => _form(l, creating: true),
        _Stage.locked => _form(l, creating: false),
        _Stage.open => _list(l),
      },
    );
  }

  Widget _errorText() => _error == null
      ? const SizedBox.shrink()
      : Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Text(
            _error!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        );

  Widget _form(AppLocalizations l, {required bool creating}) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Icon(Icons.enhanced_encryption, size: 56),
            const SizedBox(height: 12),
            Text(
              creating ? l.vaultCreateExplain : l.vaultLockedExplain,
              textAlign: TextAlign.center,
            ),
            if (creating) ...[
              const SizedBox(height: 12),
              Text(
                l.vaultNoRecovery,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Theme.of(context).colorScheme.error,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
            const SizedBox(height: 16),
            TextField(
              controller: _password,
              obscureText: true,
              autofocus: true,
              enabled: !_busy,
              decoration: InputDecoration(labelText: l.vaultPassword),
              onSubmitted: (_) => creating ? null : _unlock(),
            ),
            if (creating) ...[
              const SizedBox(height: 12),
              TextField(
                controller: _confirm,
                obscureText: true,
                enabled: !_busy,
                decoration: InputDecoration(labelText: l.forgotRepeat),
                onSubmitted: (_) => _create(),
              ),
            ],
            _errorText(),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: _busy ? null : (creating ? _create : _unlock),
              child: _busy
                  ? const SizedBox.square(
                      dimension: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Text(creating ? l.vaultCreate : l.vaultUnlock),
            ),
            if (!creating) ...[
              const SizedBox(height: 8),
              TextButton(
                onPressed: _busy ? null : _destroy,
                child: Text(l.vaultForgot),
              ),
            ],
          ],
        ),
      ),
    ),
  );

  Widget _list(AppLocalizations l) {
    final items = widget.vault.items;
    return ListView(
      padding: const EdgeInsets.only(bottom: 96),
      children: [
        if (_busy) const LinearProgressIndicator(),
        Padding(
          padding: const EdgeInsets.all(16),
          child: Text(l.vaultOpenExplain),
        ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: _errorText(),
          ),
        if (items.isEmpty)
          Padding(padding: const EdgeInsets.all(16), child: Text(l.vaultEmpty)),
        for (final item in items)
          ListTile(
            leading: const Icon(Icons.lock_outline),
            title: Text(item.name),
            subtitle: Text(formatBytes(item.size)),
            onTap: _busy ? null : () => _save(item),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  icon: const Icon(Icons.download),
                  tooltip: l.download,
                  onPressed: _busy ? null : () => _save(item),
                ),
                IconButton(
                  icon: const Icon(Icons.delete_outline),
                  tooltip: l.delete,
                  onPressed: _busy ? null : () => _remove(item),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
