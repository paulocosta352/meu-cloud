import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/api_exception.dart';
import '../files/file_entry.dart';
import 'links_repository.dart';
import '../../l10n/l10n.dart';
import '../../theme/fade_switch.dart';
import '../../core/ui/action_lock.dart';
import '../../theme/app_theme.dart';

/// "Os meus links": os links públicos criados, para copiar ou revogar.
class MyLinksScreen extends StatefulWidget {
  const MyLinksScreen({super.key, required this.links, this.now});

  final LinksRepository links;
  final DateTime Function()? now;

  @override
  State<MyLinksScreen> createState() => _MyLinksScreenState();
}

class _MyLinksScreenState extends State<MyLinksScreen> with ActionLock {
  late Future<List<ShareLink>> _items;

  @override
  void initState() {
    super.initState();
    _items = widget.links.listMine();
  }

  void _reload() => setState(() {
    _items = widget.links.listMine();
  });

  void _message(String text) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));

  Future<void> _copy(ShareLink link) async {
    await Clipboard.setData(ClipboardData(text: widget.links.urlOf(link)));
    if (mounted) _message(context.l10n.linkCopied);
  }

  Future<void> _revoke(ShareLink link) => runLocked('revoke', () async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(context.l10n.linkRevokeTitle),
        content: Text(context.l10n.linkRevokeText(link.name)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(context.l10n.cancel),
          ),
          FilledButton(
            style: destructiveButtonStyle(context),
            onPressed: () => Navigator.pop(context, true),
            child: Text(context.l10n.linkRevoke),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await widget.links.revoke(link.id);
      if (!mounted) return;
      _message(context.l10n.linkRevoked);
      _reload();
    } on ApiException catch (e) {
      _message(e.message);
    }
  });

  String _subtitle(ShareLink link, DateTime now) {
    final l = context.l10n;
    final where = link.space == Space.shared ? l.spaceShared : l.spacePersonal;
    final parts = [
      '$where/${link.path}',
      if (link.expiresAt == null)
        context.l10n.linkNoEnd
      else if (link.isExpired(now))
        context.l10n.linkExpired
      else
        l.linkExpiresOn(_date(link.expiresAt!)),
      if (link.hasPassword) context.l10n.linkWithPassword,
    ];
    return parts.join(' · ');
  }

  static String _date(DateTime d) {
    final l = d.toLocal();
    return '${l.day.toString().padLeft(2, '0')}/${l.month.toString().padLeft(2, '0')}/${l.year}';
  }

  @override
  Widget build(BuildContext context) {
    final now = widget.now?.call() ?? DateTime.now();
    return Scaffold(
      appBar: AppBar(title: Text(context.l10n.myLinksTitle)),
      body: FadeFutureBuilder<List<ShareLink>>(
        future: _items,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            final error = snapshot.error;
            return Center(
              child: Text(
                error is ApiException ? error.message : context.l10n.loadError,
              ),
            );
          }
          final items = snapshot.data;
          if (items == null) {
            return const Center(child: CircularProgressIndicator());
          }
          if (items.isEmpty) {
            return Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  context.l10n.myLinksEmpty,
                  textAlign: TextAlign.center,
                ),
              ),
            );
          }
          return ListView(
            children: [
              for (final link in items)
                ListTile(
                  leading: Icon(
                    link.isFolder ? Icons.folder_shared : Icons.link,
                  ),
                  title: Text(link.name),
                  subtitle: Text(_subtitle(link, now)),
                  enabled: !link.isExpired(now),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (!link.isExpired(now))
                        IconButton(
                          icon: const Icon(Icons.copy),
                          tooltip: context.l10n.linkCopy,
                          onPressed: () => _copy(link),
                        ),
                      IconButton(
                        icon: const Icon(Icons.link_off),
                        tooltip: context.l10n.linkRevoke,
                        onPressed: () => _revoke(link),
                      ),
                    ],
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}
