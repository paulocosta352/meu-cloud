import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../../l10n/l10n.dart';
import '../api/api_exception.dart';

/// A mensagem a mostrar ao utilizador para [error].
///
/// Uma frase já pronta (`String`) passa tal e qual. Os erros do servidor (`ApiException`) já trazem uma mensagem clara, na língua
/// da app. Qualquer outro (exceções do sistema, de plugins, bugs) nunca aparece
/// cru no ecrã: o detalhe técnico vai para o registo e mostra-se uma frase simples.
String friendlyError(Object error, [StackTrace? stack]) {
  if (error is ApiException) return error.message;
  if (error is String) return error; // já é uma frase para o utilizador
  debugPrint('Erro inesperado: $error');
  if (stack != null) debugPrint('$stack');
  return strings.errorUnexpected;
}

/// Rede de segurança global (chamada no arranque): os erros que nenhum ecrã
/// apanhou vão para o registo e nunca aparecem crus ao utilizador.
void installErrorHandlers() {
  // Erros assíncronos sem dono (um Future que falhou sem try/catch).
  PlatformDispatcher.instance.onError = (error, stack) {
    debugPrint('Erro não apanhado: $error\n$stack');
    return true;
  };
  // Um widget que falhou a desenhar: em desenvolvimento vê-se o erro (para corrigir);
  // na app instalada, uma frase simples no lugar dele.
  if (!kDebugMode) {
    ErrorWidget.builder = (details) => Center(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Text(
          strings.errorUnexpected,
          textAlign: TextAlign.center,
          textDirection: TextDirection.ltr,
        ),
      ),
    );
  }
}
