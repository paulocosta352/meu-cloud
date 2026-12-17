import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../l10n/l10n.dart';
import 'updates_repository.dart';

/// Notice in the file list toolbar (admin only): shown when the server knows a new
/// version exists. Only reads the status (the server checks on its own once a day); tapping opens the
/// "Updates" screen.
class UpdateIndicator extends StatefulWidget {
  const UpdateIndicator({
    super.key,
    required this.updates,
    required this.onOpen,
    this.refreshEvery = const Duration(hours: 1),
  });

  final UpdatesRepository updates;
  final VoidCallback onOpen;
  final Duration refreshEvery;

  @override
  State<UpdateIndicator> createState() => UpdateIndicatorState();
}

class UpdateIndicatorState extends State<UpdateIndicator> {
  UpdateStatus? _status;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    refresh();
    _timer = Timer.periodic(widget.refreshEvery, (_) => refresh());
  }

  /// Re-reads the status (e.g. after leaving the "Updates" screen).
  Future<void> refresh() async {
    try {
      final status = await widget.updates.status();
      if (mounted) setState(() => _status = status);
    } on Object {
      // No status (no network, older server without this route): the notice doesn't show.
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = _status;
    if (s == null || !s.updateAvailable) return const SizedBox.shrink();
    return IconButton(
      tooltip: context.l10n.updatesAvailable(s.latestVersion ?? ''),
      onPressed: widget.onOpen,
      icon: Badge(
        smallSize: 8,
        child: Icon(s.installing ? Icons.downloading : Icons.system_update_alt),
      ),
    );
  }
}
