import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/api_client.dart';
import '../../l10n/l10n.dart';

/// Os documentos legais que o servidor serve em `GET /legal/<doc>`.
/// - `license`: Licença entre o vendedor e quem instala (aceite no assistente).
/// - `terms`: Termos de utilização e privacidade deste servidor (todas as contas).
enum LegalDoc { license, terms }

/// Lê o texto (Markdown) de um documento na língua pedida.
typedef LegalLoader = Future<String> Function(LegalDoc doc, String lang);

/// Pede o texto ao servidor (não precisa de sessão).
Future<String> loadLegal(ApiClient api, LegalDoc doc, String lang) async {
  final data = await api.get('/legal/${doc.name}', query: {'lang': lang});
  return data['text'] as String;
}

String _title(BuildContext context, LegalDoc doc) => switch (doc) {
  LegalDoc.license => context.l10n.legalLicense,
  LegalDoc.terms => context.l10n.legalTerms,
};

/// Abre um documento num ecrã próprio, para ler.
Future<void> showLegalDocument(
  BuildContext context,
  LegalLoader load,
  LegalDoc doc,
) {
  final lang = Localizations.localeOf(context).languageCode;
  final title = _title(context, doc);
  return Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => Scaffold(
        appBar: AppBar(title: Text(title)),
        body: FutureBuilder<String>(
          future: load(doc, lang),
          builder: (context, snap) {
            if (snap.hasError) {
              return Center(child: Text(context.l10n.legalLoadError));
            }
            if (!snap.hasData) {
              return const Center(child: CircularProgressIndicator());
            }
            return SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 720),
                  child: LegalMarkdown(snap.data!),
                ),
              ),
            );
          },
        ),
      ),
    ),
  );
}

/// Mostra o Markdown simples dos textos legais: títulos, listas, tabelas e **negrito**.
class LegalMarkdown extends StatelessWidget {
  const LegalMarkdown(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final children = <Widget>[];
    for (final raw in text.split('\n')) {
      final line = raw.trimRight();
      if (line.isEmpty) continue;
      if (line.startsWith('# ')) {
        children.add(_block(_rich(line.substring(2), theme.headlineSmall)));
      } else if (line.startsWith('## ')) {
        children.add(
          _block(_rich(line.substring(3), theme.titleMedium), top: 16),
        );
      } else if (RegExp(r'^\|\s*-').hasMatch(line)) {
        continue; // linha de separação da tabela
      } else if (line.startsWith('|')) {
        final cells = line
            .split('|')
            .map((c) => c.trim())
            .where((c) => c.isNotEmpty)
            .toList();
        children.add(_block(_rich('• ${cells.join(' — ')}', theme.bodyMedium)));
      } else if (line.startsWith('- ')) {
        children.add(_block(_rich('• ${line.substring(2)}', theme.bodyMedium)));
      } else if (line.startsWith('  ') && children.isNotEmpty) {
        // Continuação de um item de lista: junta-se ao anterior.
        children.add(_block(_rich('   ${line.trim()}', theme.bodyMedium)));
      } else {
        children.add(_block(_rich(line, theme.bodyMedium)));
      }
    }
    return SelectionArea(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: children,
      ),
    );
  }

  Widget _block(Widget child, {double top = 4}) => Padding(
    padding: EdgeInsets.only(top: top),
    child: child,
  );

  /// Texto com as partes entre `**` a negrito.
  Widget _rich(String s, TextStyle? style) {
    final parts = s.split('**');
    return Text.rich(
      TextSpan(
        style: style,
        children: [
          for (var i = 0; i < parts.length; i++)
            TextSpan(
              text: parts[i],
              style: i.isOdd
                  ? const TextStyle(fontWeight: FontWeight.bold)
                  : null,
            ),
        ],
      ),
    );
  }
}

/// Caixa "Li e aceito …" com links para ler cada documento. Num [Form], não deixa
/// continuar sem estar marcada.
class LegalAcceptField extends FormField<bool> {
  LegalAcceptField({
    super.key,
    required LegalLoader load,
    required List<LegalDoc> docs,
  }) : super(
         initialValue: false,
         validator: (v) => v == true ? null : '',
         builder: (state) {
           final context = state.context;
           final l = context.l10n;
           final link = TextStyle(
             color: Theme.of(context).colorScheme.primary,
             decoration: TextDecoration.underline,
           );
           final spans = <InlineSpan>[TextSpan(text: l.legalAcceptPrefix)];
           for (var i = 0; i < docs.length; i++) {
             if (i > 0) spans.add(TextSpan(text: l.legalAnd));
             spans.add(
               TextSpan(
                 text: _title(context, docs[i]),
                 style: link,
                 recognizer: TapGestureRecognizer()
                   ..onTap = () => showLegalDocument(context, load, docs[i]),
               ),
             );
           }
           return Column(
             crossAxisAlignment: CrossAxisAlignment.start,
             children: [
               // MergeSemantics: o leitor de ecrã anuncia a caixa com o texto ao
               // lado ("Li e aceito os Termos…"), não uma caixa sem nome.
               MergeSemantics(
                 child: Row(
                   children: [
                     Checkbox(
                       value: state.value ?? false,
                       onChanged: (v) => state.didChange(v ?? false),
                     ),
                     Expanded(child: Text.rich(TextSpan(children: spans))),
                   ],
                 ),
               ),
               if (state.hasError)
                 Padding(
                   padding: const EdgeInsets.only(left: 12),
                   child: Text(
                     l.legalMustAccept,
                     style: TextStyle(
                       color: Theme.of(context).colorScheme.error,
                       fontSize: 12,
                     ),
                   ),
                 ),
             ],
           );
         },
       );
}

/// Antes de continuar: contas que ainda não aceitaram a versão atual dos Termos
/// (contas antigas, ou os Termos mudaram).
class LegalGateScreen extends StatefulWidget {
  const LegalGateScreen({
    super.key,
    required this.load,
    required this.onAccept,
    required this.onLogout,
  });

  final LegalLoader load;
  final Future<void> Function() onAccept;
  final Future<void> Function() onLogout;

  @override
  State<LegalGateScreen> createState() => _LegalGateScreenState();
}

class _LegalGateScreenState extends State<LegalGateScreen> {
  bool _busy = false;
  String? _error;
  // A caixa "Li e aceito": o botão Aceito só fica ativo depois de marcada.
  final _acceptKey = GlobalKey<FormFieldState<bool>>();
  bool get _ticked => _acceptKey.currentState?.value == true;

  Future<void> _accept() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.onAccept();
    } on Exception catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return Scaffold(
      appBar: AppBar(
        title: Text(l.legalTerms),
        automaticallyImplyLeading: false,
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: ListView(
            padding: const EdgeInsets.all(24),
            shrinkWrap: true,
            children: [
              Text(l.legalGateExplain),
              const SizedBox(height: 16),
              OutlinedButton.icon(
                icon: const Icon(Icons.description_outlined),
                label: Text(l.legalRead),
                onPressed: () =>
                    showLegalDocument(context, widget.load, LegalDoc.terms),
              ),
              const SizedBox(height: 16),
              Form(
                onChanged: () => setState(() {}),
                child: LegalAcceptField(
                  key: _acceptKey,
                  load: widget.load,
                  docs: const [LegalDoc.terms],
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: 16),
                Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ],
              const SizedBox(height: 24),
              FilledButton(
                onPressed: _busy || !_ticked ? null : _accept,
                child: Text(l.legalAccept),
              ),
              const SizedBox(height: 8),
              TextButton(
                onPressed: _busy ? null : widget.onLogout,
                child: Text(l.legalDecline),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
