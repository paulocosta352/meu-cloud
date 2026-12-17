import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../../l10n/l10n.dart';
import '../api/api_exception.dart';

/// The message to show the user for [error].
///
/// A ready-made sentence (`String`) is passed through as is. Server errors (`ApiException`) already carry a clear message in the
/// app's language. Anything else (system exceptions, plugins, bugs) is never shown
/// raw: the technical detail goes to the log and a simple sentence is shown.
String friendlyError(Object error, [StackTrace? stack]) {
  if (error is ApiException) return error.message;
  if (error is String) return error; // already a user-facing sentence
  debugPrint('Erro inesperado: $error');
  if (stack != null) debugPrint('$stack');
  return strings.errorUnexpected;
}

/// Global safety net (called at startup): errors no screen caught
/// go to the log and are never shown raw to the user.
void installErrorHandlers() {
  // Unowned async errors (a Future that failed without try/catch).
  PlatformDispatcher.instance.onError = (error, stack) {
    debugPrint('Erro não apanhado: $error\n$stack');
    return true;
  };
  // A widget that failed to build: in development the error is shown (to fix it);
  // in the installed app, a simple sentence replaces it.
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
