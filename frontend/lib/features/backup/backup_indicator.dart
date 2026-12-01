import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../l10n/l10n.dart';
import 'backup_settings.dart';
import 'photo_backup.dart';

/// Indicador do backup de fotos para a barra da lista de ficheiros: só aparece
/// quando há fotos por enviar (a enviar, ou à espera de rede/Wi-Fi), com quantas
/// faltam. Um toque abre o ecrã "Backup de fotos".
class BackupIndicator extends StatefulWidget {
  const BackupIndicator({
    super.key,
    required this.backup,
    required this.onOpen,
    this.refreshEvery = const Duration(seconds: 3),
  });

  final PhotoBackup backup;
  final VoidCallback onOpen;
  final Duration refreshEvery;

  @override
  State<BackupIndicator> createState() => _BackupIndicatorState();
}

class _BackupIndicatorState extends State<BackupIndicator> {
  BackupStatus _status = const BackupStatus();
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _refresh();
    _timer = Timer.periodic(widget.refreshEvery, (_) => _refresh());
  }

  Future<void> _refresh() async {
    try {
      final status = await widget.backup.status();
      if (mounted) setState(() => _status = status);
    } on Object {
      // Sem estado legível: o indicador simplesmente não aparece.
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
    final waiting =
        s.phase == BackupPhase.waitingWifi ||
        s.phase == BackupPhase.waitingNetwork;
    if (!s.isRunning && !(waiting && s.remaining > 0)) {
      return const SizedBox.shrink();
    }
    final progress = s.total > 0 ? s.done / s.total : null;
    return IconButton(
      tooltip: context.l10n.backupIndicator(s.remaining),
      onPressed: widget.onOpen,
      icon: Badge(
        label: Text('${s.remaining}'),
        isLabelVisible: s.remaining > 0,
        child: waiting
            ? const Icon(Icons.cloud_off)
            : SizedBox(
                width: 24,
                height: 24,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    CircularProgressIndicator(strokeWidth: 2, value: progress),
                    const Icon(Icons.arrow_upward, size: 14),
                  ],
                ),
              ),
      ),
    );
  }
}
