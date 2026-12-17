import 'package:material_ui/material_ui.dart';

/// Per-action lock for screens: while an action is running (a server request,
/// a pending dialog...), a second tap on the same action is ignored.
///
/// ```dart
/// Future<void> _delete() => runLocked('delete', () async { ... });
/// FilledButton(onPressed: isRunning('delete') ? null : _delete, ...)
/// ```
/// The lock is always released at the end, even when the action fails.
mixin ActionLock<T extends StatefulWidget> on State<T> {
  final Set<Object> _running = {};

  /// Whether action [key] is running (to disable the button).
  bool isRunning(Object key) => _running.contains(key);

  /// Runs [action] if action [key] isn't already running; otherwise does nothing.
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
