import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/api_exception.dart';
import '../../l10n/l10n.dart';
import '../files/file_entry.dart';
import '../links/links_repository.dart';
import 'requests_repository.dart';
import '../../theme/app_theme.dart';

/// "Pedir ficheiros": criar o link para a pasta [path] e mostrá-lo para copiar.
class CreateRequestDialog extends StatefulWidget {
  const CreateRequestDialog({
    super.key,
    required this.requests,
    required this.space,
    required this.path,
    required this.folderName,
  });

  final FileRequestsRepository requests;
  final Space space;
  final String path;
  final String folderName;

  @override
  State<CreateRequestDialog> createState() => _CreateRequestDialogState();
}

class _CreateRequestDialogState extends State<CreateRequestDialog> {
  late final _title = TextEditingController(text: widget.folderName);
  final _password = TextEditingController();
  int? _days = 7;
  FileRequest? _created;
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _title.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    if (_title.text.trim().isEmpty) {
      setState(() => _error = context.l10n.requestTitleRequired);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final r = await widget.requests.create(
        space: widget.space,
        path: widget.path,
        title: _title.text.trim(),
        expiresInDays: _days,
        password: _password.text,
      );
      if (mounted) setState(() => _created = r);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _copy(String url) async {
    await Clipboard.setData(ClipboardData(text: url));
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(context.l10n.linkCopied)));
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final created = _created;
    return AlertDialog(
      scrollable: true, // com o teclado aberto, o diálogo faz scroll
      title: Text(l.requestCreateTitle(widget.folderName)),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: created == null
              ? Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(l.requestExplain),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _title,
                      decoration: InputDecoration(
                        labelText: l.requestTitleLabel,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(l.linkValidity),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      children: [
                        for (final d in linkExpiryOptions)
                          ChoiceChip(
                            label: Text(linkExpiryLabel(d)),
                            selected: _days == d,
                            onSelected: (_) => setState(() => _days = d),
                          ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _password,
                      obscureText: true,
                      decoration: InputDecoration(
                        labelText: l.linkPasswordOptional,
                        helperText: l.linkPasswordHelp,
                      ),
                    ),
                    if (_error != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: Text(
                          _error!,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                      ),
                  ],
                )
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SelectableText(widget.requests.urlOf(created)),
                    const SizedBox(height: 12),
                    Text(l.requestCreatedNote),
                  ],
                ),
        ),
      ),
      actions: created == null
          ? [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: Text(l.cancel),
              ),
              FilledButton(
                onPressed: _busy ? null : _create,
                child: Text(l.requestCreate),
              ),
            ]
          : [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: Text(l.close),
              ),
              FilledButton.icon(
                onPressed: () => _copy(widget.requests.urlOf(created)),
                icon: const Icon(Icons.copy),
                label: Text(l.linkCopy),
              ),
            ],
    );
  }
}

/// "Os meus pedidos": copiar o link de novo ou desativá-lo.
class MyRequestsScreen extends StatefulWidget {
  const MyRequestsScreen({super.key, required this.requests, this.now});

  final FileRequestsRepository requests;
  final DateTime Function()? now;

  @override
  State<MyRequestsScreen> createState() => _MyRequestsScreenState();
}

class _MyRequestsScreenState extends State<MyRequestsScreen> {
  List<FileRequest>? _items;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final items = await widget.requests.mine();
      if (mounted) setState(() => _items = items);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  void _message(String text) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));

  Future<void> _copy(FileRequest r) async {
    await Clipboard.setData(ClipboardData(text: widget.requests.urlOf(r)));
    if (mounted) _message(context.l10n.linkCopied);
  }

  Future<void> _revoke(FileRequest r) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(context.l10n.requestRevokeTitle),
        content: Text(context.l10n.requestRevokeText(r.title)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(context.l10n.cancel),
          ),
          FilledButton(
            style: destructiveButtonStyle(context),
            onPressed: () => Navigator.pop(context, true),
            child: Text(context.l10n.requestRevoke),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await widget.requests.revoke(r.id);
      if (!mounted) return;
      _message(context.l10n.requestRevoked);
      await _load();
    } on ApiException catch (e) {
      if (mounted) _message(e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final items = _items;
    final now = widget.now?.call() ?? DateTime.now();
    return Scaffold(
      appBar: AppBar(title: Text(l.myRequestsTitle)),
      body: items == null
          ? Center(
              child: _error != null
                  ? Text(_error!)
                  : const CircularProgressIndicator(),
            )
          : items.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(l.myRequestsEmpty, textAlign: TextAlign.center),
              ),
            )
          : ListView(
              children: [
                for (final r in items)
                  ListTile(
                    leading: const Icon(Icons.move_to_inbox),
                    title: Text(r.title),
                    subtitle: Text(
                      [
                        '${r.space == Space.shared ? l.spaceShared : l.spacePersonal}/${r.path}',
                        if (r.isExpired(now)) l.linkExpired,
                        if (r.hasPassword) l.linkWithPassword,
                      ].join(' · '),
                    ),
                    enabled: !r.isExpired(now),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (!r.isExpired(now))
                          IconButton(
                            icon: const Icon(Icons.copy),
                            tooltip: l.linkCopy,
                            onPressed: () => _copy(r),
                          ),
                        IconButton(
                          icon: const Icon(Icons.link_off),
                          tooltip: l.requestRevoke,
                          onPressed: () => _revoke(r),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
    );
  }
}

/// Página pública (web, `/r/<token>`): quem recebeu o link envia ficheiros sem conta.
class PublicRequestScreen extends StatefulWidget {
  const PublicRequestScreen({super.key, required this.client, this.pickFiles});

  final PublicRequestClient client;

  /// Escolher ficheiros (os testes injetam um falso).
  final Future<List<PlatformFile>> Function()? pickFiles;

  @override
  State<PublicRequestScreen> createState() => _PublicRequestScreenState();
}

class _PublicRequestScreenState extends State<PublicRequestScreen> {
  PublicRequestInfo? _info;
  String? _error;
  String? _passwordError;
  final _password = TextEditingController();
  final _from = TextEditingController();
  double? _progress;
  List<String>? _received;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _password.dispose();
    _from.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final info = await widget.client.info();
      if (mounted) setState(() => _info = info);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  Future<void> _unlock() async {
    try {
      await widget.client.unlock(_password.text);
      setState(() => _passwordError = null);
      await _load();
    } on ApiException catch (e) {
      if (mounted) setState(() => _passwordError = e.message);
    }
  }

  Future<void> _send() async {
    final picked = await (widget.pickFiles ?? FilePicker.pickFiles)();
    if (picked.isEmpty || !mounted) return;
    setState(() {
      _progress = 0;
      _error = null;
      _received = null;
    });
    try {
      final received = await widget.client.upload(
        [for (final f in picked) f.xFile],
        from: _from.text,
        onProgress: (sent, total) {
          if (mounted && total > 0) setState(() => _progress = sent / total);
        },
      );
      if (mounted) setState(() => _received = received);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _progress = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final info = _info;
    final Widget body;
    if (info == null) {
      body = _error != null
          ? Text(_error!, textAlign: TextAlign.center)
          : const CircularProgressIndicator();
    } else if (info.needsPassword) {
      body = Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.lock, size: 48),
          const SizedBox(height: 12),
          Text(l.requestNeedsPassword),
          const SizedBox(height: 12),
          SizedBox(
            width: 320,
            child: TextField(
              controller: _password,
              obscureText: true,
              autofocus: true,
              decoration: InputDecoration(
                labelText: l.password,
                errorText: _passwordError,
              ),
              onSubmitted: (_) => _unlock(),
            ),
          ),
          const SizedBox(height: 12),
          FilledButton(onPressed: _unlock, child: Text(l.linkOpen)),
        ],
      );
    } else {
      final sending = _progress != null;
      body = Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.move_to_inbox, size: 56),
          const SizedBox(height: 12),
          Text(info.title, style: Theme.of(context).textTheme.headlineSmall),
          const SizedBox(height: 4),
          Text(l.requestFrom(info.owner)),
          const SizedBox(height: 8),
          Text(l.requestPublicExplain, textAlign: TextAlign.center),
          const SizedBox(height: 16),
          SizedBox(
            width: 320,
            child: TextField(
              controller: _from,
              enabled: !sending,
              decoration: InputDecoration(labelText: l.requestYourName),
            ),
          ),
          const SizedBox(height: 16),
          if (sending) ...[
            SizedBox(
              width: 320,
              child: LinearProgressIndicator(value: _progress),
            ),
            const SizedBox(height: 8),
            Text(l.uploading),
          ] else
            FilledButton.icon(
              onPressed: _send,
              icon: const Icon(Icons.upload),
              label: Text(l.requestChooseFiles),
            ),
          if (_received != null) ...[
            const SizedBox(height: 16),
            Text(
              l.requestReceived(_received!.length),
              style: TextStyle(color: Theme.of(context).colorScheme.primary),
            ),
          ],
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ],
        ],
      );
    }
    return Scaffold(
      appBar: AppBar(leading: const Icon(Icons.cloud), title: Text(l.appTitle)),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: body,
        ),
      ),
    );
  }
}
