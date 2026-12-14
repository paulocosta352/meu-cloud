import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/api_exception.dart';
import '../../core/format/format.dart';
import '../../core/platform/browser_download.dart';
import '../../l10n/l10n.dart';
import 'vault_crypto.dart';
import 'vault_repository.dart';
import '../../theme/app_theme.dart';

/// Tamanho máximo de cada ficheiro no cofre (é encriptado na memória da app).
/// Até 4 GB por ficheiro: é encriptado e enviado aos bocados (a memória não é o limite).
const vaultMaxFileBytes = 4 * 1024 * 1024 * 1024;

/// Ver dentro da app: fotos e texto até este tamanho (desencriptados só em memória).
const vaultMaxPreviewBytes = 50 * 1024 * 1024;
const _imageExts = {'jpg', 'jpeg', 'png', 'gif', 'webp', 'bmp'};
const _textExts = {'txt', 'md', 'csv', 'json', 'log', 'xml'};

String _ext(String name) {
  final dot = name.lastIndexOf('.');
  return dot < 0 ? '' : name.substring(dot + 1).toLowerCase();
}

bool vaultCanPreview(String name) =>
    _imageExts.contains(_ext(name)) || _textExts.contains(_ext(name));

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
    String? recovery;
    await _run(() async {
      recovery = await widget.vault.create(_password.text);
      _password.clear();
      _confirm.clear();
      if (mounted) setState(() => _stage = _Stage.open);
    });
    if (recovery != null && mounted) await _showRecovery(recovery!);
  }

  /// Mostra a chave de recuperação (só aparece uma vez) e só fecha depois de confirmar.
  Future<void> _showRecovery(String recovery) => showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _RecoveryKeyDialog(recovery: recovery),
  );

  Future<void> _newRecovery({required bool replacing}) async {
    final l = context.l10n;
    if (replacing) {
      final ok = await _confirmDialog(
        l.vaultRecoveryNew,
        l.vaultRecoveryNewConfirm,
        l.vaultRecoveryNew,
      );
      if (!ok) return;
    }
    String? recovery;
    await _run(() async {
      recovery = await widget.vault.newRecoveryKey();
      if (mounted) setState(() {});
    });
    if (recovery != null && mounted) await _showRecovery(recovery!);
  }

  Future<void> _changePassword() async {
    final l = context.l10n;
    final password = await showDialog<String>(
      context: context,
      builder: (_) => const _NewPasswordDialog(),
    );
    if (password == null || !mounted) return;
    await _run(() async {
      await widget.vault.changePassword(password);
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(l.vaultPasswordChanged)));
      }
    });
  }

  Future<void> _recover() async {
    final done = await showDialog<bool>(
      context: context,
      builder: (_) => _RecoverDialog(vault: widget.vault, meta: _meta!),
    );
    if (done == true && mounted) setState(() => _stage = _Stage.open);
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
        await widget.vault.addStream(
          f.name,
          f.readAsByteStream(),
          (await f.length())!,
        );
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

  /// Fotos e texto vistos na própria app: desencriptados só em memória, nada fica no disco.
  Future<void> _preview(VaultItem item) async {
    final l = context.l10n;
    if (item.size > vaultMaxPreviewBytes) {
      setState(() => _error = l.vaultPreviewTooBig);
      return;
    }
    Uint8List? bytes;
    await _run(() async => bytes = await widget.vault.open(item));
    final data = bytes;
    if (data == null || !mounted) return;
    final image = _imageExts.contains(_ext(item.name));
    await showDialog<void>(
      context: context,
      builder: (context) => Dialog(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppBar(
              title: Text(item.name),
              automaticallyImplyLeading: false,
              actions: [
                IconButton(
                  icon: const Icon(Icons.close),
                  tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
            Flexible(
              child: image
                  ? InteractiveViewer(child: Image.memory(data))
                  : SingleChildScrollView(
                      padding: const EdgeInsets.all(16),
                      child: SelectableText(
                        utf8.decode(data, allowMalformed: true),
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }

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
              style: destructiveButtonStyle(context),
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
          if (_stage == _Stage.open) ...[
            PopupMenuButton<String>(
              onSelected: (v) => v == 'password'
                  ? _changePassword()
                  : _newRecovery(replacing: widget.vault.hasRecovery),
              itemBuilder: (_) => [
                PopupMenuItem(
                  value: 'password',
                  child: Text(l.vaultChangePassword),
                ),
                PopupMenuItem(
                  value: 'recovery',
                  child: Text(
                    widget.vault.hasRecovery
                        ? l.vaultRecoveryNew
                        : l.vaultRecoveryCreate,
                  ),
                ),
              ],
            ),
            IconButton(
              icon: const Icon(Icons.lock),
              tooltip: l.vaultLock,
              onPressed: _lock,
            ),
          ],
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
              if (_meta?.hasRecovery ?? false) ...[
                TextButton(
                  onPressed: _busy ? null : _recover,
                  child: Text(l.vaultUseRecovery),
                ),
                TextButton(
                  onPressed: _busy ? null : _destroy,
                  child: Text(l.vaultDestroyInstead),
                ),
              ] else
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
                if (vaultCanPreview(item.name))
                  IconButton(
                    icon: const Icon(Icons.visibility_outlined),
                    tooltip: l.vaultPreview,
                    onPressed: _busy ? null : () => _preview(item),
                  ),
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

/// A chave de recuperação, com "copiar" e uma confirmação antes de fechar.
class _RecoveryKeyDialog extends StatefulWidget {
  const _RecoveryKeyDialog({required this.recovery});

  final String recovery;

  @override
  State<_RecoveryKeyDialog> createState() => _RecoveryKeyDialogState();
}

class _RecoveryKeyDialogState extends State<_RecoveryKeyDialog> {
  bool _saved = false;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    // A chave só se mostra uma vez: nem o "voltar" do Android fecha antes de "Guardei".
    return PopScope(
      canPop: _saved,
      child: AlertDialog(
        title: Text(l.vaultRecoveryTitle),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(l.vaultRecoveryExplain),
            const SizedBox(height: 16),
            SelectableText(
              widget.recovery,
              style: const TextStyle(
                fontFamily: 'monospace',
                fontSize: 18,
                fontWeight: FontWeight.bold,
              ),
            ),
            TextButton.icon(
              icon: const Icon(Icons.copy, size: 18),
              label: Text(l.vaultRecoveryCopy),
              onPressed: () =>
                  Clipboard.setData(ClipboardData(text: widget.recovery)),
            ),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: _saved,
              onChanged: (v) => setState(() => _saved = v ?? false),
              title: Text(l.vaultRecoverySaved),
            ),
          ],
        ),
        actions: [
          FilledButton(
            onPressed: _saved ? () => Navigator.pop(context) : null,
            child: Text(l.ok),
          ),
        ],
      ),
    );
  }
}

/// Password nova (duas vezes, mínimo 8).
class _NewPasswordDialog extends StatefulWidget {
  const _NewPasswordDialog();

  @override
  State<_NewPasswordDialog> createState() => _NewPasswordDialogState();
}

class _NewPasswordDialogState extends State<_NewPasswordDialog> {
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _password.dispose();
    _confirm.dispose();
    super.dispose();
  }

  void _submit() {
    final l = context.l10n;
    if (_password.text.length < 8) {
      setState(() => _error = l.passwordMinLength);
    } else if (_password.text != _confirm.text) {
      setState(() => _error = l.forgotMismatch);
    } else {
      Navigator.pop(context, _password.text);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return AlertDialog(
      scrollable: true, // com o teclado aberto, o diálogo faz scroll
      title: Text(l.vaultChangePassword),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _password,
            obscureText: true,
            autofocus: true,
            decoration: InputDecoration(labelText: l.vaultNewPassword),
          ),
          TextField(
            controller: _confirm,
            obscureText: true,
            decoration: InputDecoration(labelText: l.forgotRepeat),
            onSubmitted: (_) => _submit(),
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
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l.cancel),
        ),
        FilledButton(onPressed: _submit, child: Text(l.save)),
      ],
    );
  }
}

/// Esqueci-me da password: chave de recuperação + password nova.
class _RecoverDialog extends StatefulWidget {
  const _RecoverDialog({required this.vault, required this.meta});

  final VaultRepository vault;
  final VaultMetaData meta;

  @override
  State<_RecoverDialog> createState() => _RecoverDialogState();
}

class _RecoverDialogState extends State<_RecoverDialog> {
  final _recovery = TextEditingController();
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _recovery.dispose();
    _password.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final l = context.l10n;
    if (_password.text.length < 8) {
      setState(() => _error = l.passwordMinLength);
      return;
    }
    if (_password.text != _confirm.text) {
      setState(() => _error = l.forgotMismatch);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.vault.recover(_recovery.text, _password.text, widget.meta);
      if (mounted) Navigator.pop(context, true);
    } on WrongVaultPassword {
      if (mounted) setState(() => _error = l.vaultWrongRecovery);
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
      scrollable: true, // com o teclado aberto, o diálogo faz scroll
      title: Text(l.vaultRecoverTitle),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _recovery,
            autofocus: true,
            autocorrect: false,
            decoration: InputDecoration(
              labelText: l.vaultRecoveryField,
              hintText: 'XXXX-XXXX-XXXX-XXXX-XXXX-XXXX-XXXX-XXXX',
            ),
          ),
          TextField(
            controller: _password,
            obscureText: true,
            decoration: InputDecoration(labelText: l.vaultNewPassword),
          ),
          TextField(
            controller: _confirm,
            obscureText: true,
            decoration: InputDecoration(labelText: l.forgotRepeat),
            onSubmitted: (_) => _submit(),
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
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.pop(context, false),
          child: Text(l.cancel),
        ),
        FilledButton(
          onPressed: _busy ? null : _submit,
          child: Text(l.vaultRecoverAction),
        ),
      ],
    );
  }
}
