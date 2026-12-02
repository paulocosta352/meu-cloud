import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/api_exception.dart';
import '../files/file_entry.dart';
import 'links_repository.dart';
import '../../l10n/l10n.dart';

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
        .showSnackBar(SnackBar(content: Text(context.l10n.linkCopied)));
  }

  @override
  Widget build(BuildContext context) {
    final created = _created;
    return AlertDialog(
      scrollable: true, // com o teclado aberto, o diálogo faz scroll
      title: Text(context.l10n.shareTitle(widget.entry.name)),
      content: SizedBox(
        width: 420,
        child: created == null ? _form() : _result(created),
      ),
      actions: created == null
          ? [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: Text(context.l10n.cancel),
              ),
              FilledButton(
                onPressed: _busy ? null : _create,
                child: Text(context.l10n.linkCreate),
              ),
            ]
          : [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: Text(context.l10n.close),
              ),
              FilledButton.icon(
                onPressed: () => _copy(widget.links.urlOf(created)),
                icon: const Icon(Icons.copy),
                label: Text(context.l10n.linkCopy),
              ),
            ],
    );
  }

  Widget _form() => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(context.l10n.linkWhoCanSee),
      const SizedBox(height: 16),
      Text(context.l10n.linkValidity),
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
        decoration: InputDecoration(
          labelText: context.l10n.linkPasswordOptional,
          helperText: context.l10n.linkPasswordHelp,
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
            ? context.l10n.linkNeverExpires
            : context.l10n.linkExpiresIn(linkExpiryLabel(_days)),
      ),
      if (link.hasPassword) Text(context.l10n.linkProtected),
      const SizedBox(height: 8),
      Text(context.l10n.linkReachNote),
    ],
  );
}
