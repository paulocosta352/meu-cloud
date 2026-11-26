import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/api_exception.dart';
import '../files/file_entry.dart';
import 'links_repository.dart';

/// Diálogo "Partilhar link": escolher a validade e uma password opcional, criar o link e
/// mostrá-lo com um botão para copiar.
class ShareLinkDialog extends StatefulWidget {
  const ShareLinkDialog({
    super.key,
    required this.links,
    required this.space,
    required this.entry,
  });

  final LinksRepository links;
  final Space space;
  final FileEntry entry;

  static Future<void> show(
    BuildContext context, {
    required LinksRepository links,
    required Space space,
    required FileEntry entry,
  }) => showDialog<void>(
    context: context,
    builder: (_) => ShareLinkDialog(links: links, space: space, entry: entry),
  );

  @override
  State<ShareLinkDialog> createState() => _ShareLinkDialogState();
}

class _ShareLinkDialogState extends State<ShareLinkDialog> {
  int? _days = 7;
  final _password = TextEditingController();
  bool _busy = false;
  String? _error;
  ShareLink? _created;

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final link = await widget.links.create(
        widget.space,
        widget.entry.path,
        expiresInDays: _days,
        password: _password.text.trim(),
      );
      setState(() => _created = link);
    } on ApiException catch (e) {
      setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _copy(String url) async {
    await Clipboard.setData(ClipboardData(text: url));
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('Link copiado')));
  }

  @override
  Widget build(BuildContext context) {
    final created = _created;
    return AlertDialog(
      title: Text('Partilhar "${widget.entry.name}"'),
      content: SizedBox(
        width: 420,
        child: created == null ? _form() : _result(created),
      ),
      actions: created == null
          ? [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Cancelar'),
              ),
              FilledButton(
                onPressed: _busy ? null : _create,
                child: const Text('Criar link'),
              ),
            ]
          : [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Fechar'),
              ),
              FilledButton.icon(
                onPressed: () => _copy(widget.links.urlOf(created)),
                icon: const Icon(Icons.copy),
                label: const Text('Copiar link'),
              ),
            ],
    );
  }

  Widget _form() => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const Text('Quem tiver o link pode ver e descarregar, sem conta.'),
      const SizedBox(height: 16),
      const Text('Validade'),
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
      const SizedBox(height: 16),
      TextField(
        controller: _password,
        obscureText: true,
        decoration: const InputDecoration(
          labelText: 'Password (opcional)',
          helperText: 'Se definires, quem abre o link tem de a escrever.',
        ),
      ),
      if (_error != null) ...[
        const SizedBox(height: 12),
        Text(
          _error!,
          style: TextStyle(color: Theme.of(context).colorScheme.error),
        ),
      ],
    ],
  );

  Widget _result(ShareLink link) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      SelectableText(widget.links.urlOf(link)),
      const SizedBox(height: 12),
      Text(
        link.expiresAt == null
            ? 'Não expira.'
            : 'Expira em ${linkExpiryLabel(_days)}.',
      ),
      if (link.hasPassword) const Text('Protegido por password.'),
      const SizedBox(height: 8),
      const Text(
        'Só funciona para quem consegue chegar ao servidor (hoje: pela Tailscale ou '
        'pela rede de casa). Podes revogá-lo em "Os meus links".',
      ),
    ],
  );
}
