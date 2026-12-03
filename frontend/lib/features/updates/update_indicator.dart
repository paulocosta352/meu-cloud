import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../l10n/l10n.dart';
import 'updates_repository.dart';

/// Aviso na barra da lista de ficheiros (só admin): aparece quando o servidor sabe que há uma
/// versão nova. Só lê o estado (o servidor procura sozinho uma vez por dia); um toque abre o
/// ecrã "Atualizações".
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

  /// Volta a ler o estado (ex.: depois de sair do ecrã "Atualizações").
  Future<void> refresh() async {
    try {
      final status = await widget.updates.status();
      if (mounted) setState(() => _status = status);
    } on Object {
      // Sem estado (sem rede, servidor antigo sem esta rota): o aviso não aparece.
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
        child: Icon(
          s.installing ? Icons.downloading : Icons.system_update_alt,
        ),
      ),
    );
  }
}
