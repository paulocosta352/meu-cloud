import 'package:material_ui/material_ui.dart';

import '../../core/api/api_exception.dart';
import '../files/file_entry.dart';
import 'shares_repository.dart';
import '../../l10n/l10n.dart';

/// "Partilhar com pessoas": dar acesso a uma pasta do espaço pessoal a outras pessoas da
/// cloud, escolher se podem editar, mudar ou retirar o acesso.
class SharePeopleDialog extends StatefulWidget {
  const SharePeopleDialog({
    super.key,
    required this.shares,
    required this.folder,
  });

  final SharesRepository shares;
  final FileEntry folder;

  static Future<void> show(
    BuildContext context, {
    required SharesRepository shares,
    required FileEntry folder,
  }) => showDialog<void>(
    context: context,
    builder: (_) => SharePeopleDialog(shares: shares, folder: folder),
  );

  @override
  State<SharePeopleDialog> createState() => _SharePeopleDialogState();
}

class _SharePeopleDialogState extends State<SharePeopleDialog> {
  final _username = TextEditingController();
  bool _canEdit = false;
  bool _busy = false;
  String? _error;
  List<FolderShare>? _current;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  @override
  void dispose() {
    _username.dispose();
    super.dispose();
  }

  Future<void> _reload() async {
    try {
      final all = await widget.shares.outgoing();
      if (!mounted) return;
      setState(() {
        _current = [
          for (final s in all)
            if (s.path == widget.folder.path) s,
        ];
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
      await _reload();
    } on ApiException catch (e) {
      setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _add() async {
    final name = _username.text.trim();
    if (name.isEmpty) return;
    await _run(() async {
      await widget.shares.share(widget.folder.path, name, canEdit: _canEdit);
      _username.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    final current = _current;
    return AlertDialog(
      scrollable: true, // com o teclado aberto, o diálogo faz scroll
      title: Text(context.l10n.shareTitle(widget.folder.name)),
      content: SizedBox(
        width: 440,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _username,
                    decoration: InputDecoration(
                      labelText: context.l10n.shareUsername,
                    ),
                    onSubmitted: (_) => _add(),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: _busy ? null : _add,
                  child: Text(context.l10n.shareAction),
                ),
              ],
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(context.l10n.shareCanEdit),
              subtitle: Text(context.l10n.shareCanEditHelp),
              value: _canEdit,
              onChanged: (v) => setState(() => _canEdit = v),
            ),
            if (_error != null)
              Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            const Divider(),
            Text(
              context.l10n.shareWithAccess,
              style: Theme.of(context).textTheme.titleSmall,
            ),
            if (current == null)
              const Padding(
                padding: EdgeInsets.all(8),
                child: LinearProgressIndicator(),
              )
            else if (current.isEmpty)
              Padding(
                padding: EdgeInsets.symmetric(vertical: 8),
                child: Text(context.l10n.shareNobody),
              )
            else
              for (final s in current)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.person),
                  title: Text(s.user),
                  subtitle: Text(
                    s.canEdit
                        ? context.l10n.shareCanEdit
                        : context.l10n.shareViewOnly,
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Switch(
                        value: s.canEdit,
                        onChanged: _busy
                            ? null
                            : (v) =>
                                  _run(() => widget.shares.setCanEdit(s.id, v)),
                      ),
                      IconButton(
                        icon: const Icon(Icons.person_remove),
                        tooltip: context.l10n.shareRemoveAccess(s.user),
                        onPressed: _busy
                            ? null
                            : () => _run(() => widget.shares.remove(s.id)),
                      ),
                    ],
                  ),
                ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(context.l10n.close),
        ),
      ],
    );
  }
}
