import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/api_exception.dart';
import '../files/file_entry.dart';
import 'links_repository.dart';

/// "Os meus links": os links públicos criados, para copiar ou revogar.
class MyLinksScreen extends StatefulWidget {
  const MyLinksScreen({super.key, required this.links, this.now});

  final LinksRepository links;
  final DateTime Function()? now;

  @override
  State<MyLinksScreen> createState() => _MyLinksScreenState();
}

class _MyLinksScreenState extends State<MyLinksScreen> {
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
    _message('Link copiado');
  }

  Future<void> _revoke(ShareLink link) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Revogar link?'),
        content: Text(
          'Quem tiver o link de "${link.name}" deixa de conseguir abri-lo.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Revogar'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await widget.links.revoke(link.id);
      _message('Link revogado');
      _reload();
    } on ApiException catch (e) {
      _message(e.message);
    }
  }

  String _subtitle(ShareLink link, DateTime now) {
    final where = link.space == Space.shared ? 'Partilhado' : 'Pessoal';
    final parts = [
      '$where/${link.path}',
      if (link.expiresAt == null)
        'sem fim'
      else if (link.isExpired(now))
        'expirado'
      else
        'expira a ${_date(link.expiresAt!)}',
      if (link.hasPassword) 'com password',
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
      appBar: AppBar(title: const Text('Os meus links')),
      body: FutureBuilder<List<ShareLink>>(
        future: _items,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            final error = snapshot.error;
            return Center(
              child: Text(
                error is ApiException ? error.message : 'Erro ao carregar',
              ),
            );
          }
          final items = snapshot.data;
          if (items == null) {
            return const Center(child: CircularProgressIndicator());
          }
          if (items.isEmpty) {
            return const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'Ainda não criaste links. Num ficheiro ou pasta, usa '
                  '"Partilhar link".',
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
                          tooltip: 'Copiar link',
                          onPressed: () => _copy(link),
                        ),
                      IconButton(
                        icon: const Icon(Icons.link_off),
                        tooltip: 'Revogar',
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
