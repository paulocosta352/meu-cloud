import 'package:material_ui/material_ui.dart';

import '../../l10n/l10n.dart';

/// Um ficheiro encontrado pelo texto que tem dentro (espelha `/content/search`).
class ContentHit {
  const ContentHit({
    required this.path,
    required this.name,
    required this.snippet,
  });

  final String path;
  final String name;

  /// Excerto com as palavras encontradas entre « e ».
  final String snippet;

  /// Pasta onde está ('' = raiz).
  String get folder {
    final i = path.lastIndexOf('/');
    return i < 0 ? '' : path.substring(0, i);
  }

  factory ContentHit.fromJson(Map<String, dynamic> j) => ContentHit(
    path: j['path'] as String,
    name: j['name'] as String,
    snippet: j['snippet'] as String? ?? '',
  );
}

/// Secção "Dentro dos ficheiros" nos resultados da pesquisa.
class ContentResults extends StatelessWidget {
  const ContentResults({super.key, required this.hits, required this.onOpen});

  final Future<List<ContentHit>> hits;

  /// Tocar num resultado (abre a pasta onde está).
  final void Function(ContentHit hit) onOpen;

  @override
  Widget build(BuildContext context) => FutureBuilder<List<ContentHit>>(
    future: hits,
    builder: (context, snapshot) {
      final l = context.l10n;
      final list = snapshot.data;
      // Sem resultados (ou com erro) a secção simplesmente não aparece.
      if (snapshot.hasError || (list != null && list.isEmpty)) {
        return const SizedBox.shrink();
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
            child: Text(
              l.contentResultsTitle,
              style: Theme.of(context).textTheme.titleSmall,
            ),
          ),
          if (list == null)
            const Padding(
              padding: EdgeInsets.all(16),
              child: LinearProgressIndicator(),
            )
          else
            for (final h in list)
              ListTile(
                leading: const Icon(Icons.description),
                title: Text(h.name),
                subtitle: Text.rich(
                  _highlight(context, h),
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                ),
                isThreeLine: true,
                onTap: () => onOpen(h),
              ),
        ],
      );
    },
  );

  /// O excerto, com as palavras encontradas («...») a negrito.
  static TextSpan _highlight(BuildContext context, ContentHit h) {
    final where = h.folder.isEmpty ? '' : '${h.folder} · ';
    final parts = <InlineSpan>[TextSpan(text: where)];
    final re = RegExp('«(.*?)»');
    var last = 0;
    for (final m in re.allMatches(h.snippet)) {
      parts.add(TextSpan(text: h.snippet.substring(last, m.start)));
      parts.add(
        TextSpan(
          text: m.group(1),
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
      );
      last = m.end;
    }
    parts.add(TextSpan(text: h.snippet.substring(last)));
    return TextSpan(children: parts);
  }
}
