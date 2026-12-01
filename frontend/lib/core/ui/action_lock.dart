import 'package:material_ui/material_ui.dart';

/// Trinco por ação para ecrãs: enquanto uma ação está a correr (um pedido ao
/// servidor, um diálogo à espera...), um segundo toque na mesma ação é ignorado.
///
/// ```dart
/// Future<void> _delete() => runLocked('delete', () async { ... });
/// FilledButton(onPressed: isRunning('delete') ? null : _delete, ...)
/// ```
/// O trinco abre-se sempre no fim, mesmo quando a ação falha.
mixin ActionLock<T extends StatefulWidget> on State<T> {
  final Set<Object> _running = {};

  /// A ação [key] está a correr (para desativar o botão).
  bool isRunning(Object key) => _running.contains(key);

  /// Corre [action] se a ação [key] ainda não estiver a correr; se estiver, não faz nada.
  Future<void> runLocked(Object key, Future<void> Function() action) async {
    if (!_running.add(key)) return;
    if (mounted) setState(() {});
    try {
      await action();
    } finally {
      _running.remove(key);
      if (mounted) setState(() {});
    }
  }
}
