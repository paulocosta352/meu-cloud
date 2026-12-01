import 'package:material_ui/material_ui.dart';

import '../../l10n/l10n.dart';

/// Protege um formulário em ecrã inteiro: com alguma coisa escrita ([isDirty]),
/// o "Voltar" (botão, gesto ou tecla) pergunta antes de descartar o que se escreveu.
class DraftGuard extends StatelessWidget {
  const DraftGuard({super.key, required this.isDirty, required this.child});

  /// Há alguma coisa por guardar. Deve devolver `false` depois de guardar, para o
  /// ecrã poder fechar-se sozinho sem perguntar.
  final bool Function() isDirty;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return PopScope<Object?>(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop) return;
        final navigator = Navigator.of(context);
        if (!isDirty() || await _confirmDiscard(context)) navigator.pop(result);
      },
      child: child,
    );
  }

  static Future<bool> _confirmDiscard(BuildContext context) async {
    final l = context.l10n;
    final discard = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l.discardTitle),
        content: Text(l.discardBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(l.keepEditing),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(l.discard),
          ),
        ],
      ),
    );
    return discard ?? false;
  }
}
