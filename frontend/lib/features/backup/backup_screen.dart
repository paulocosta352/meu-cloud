import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../core/format/format.dart';
import 'backup_settings.dart';
import 'media_library.dart';
import 'photo_backup.dart';

/// Ecrã "Backup de fotos": ligar/desligar, estado, álbuns e opções de rede.
class BackupScreen extends StatefulWidget {
  const BackupScreen({
    super.key,
    required this.backup,
    this.refreshEvery = const Duration(seconds: 1),
    this.now,
  });

  final PhotoBackup backup;

  /// De quanto em quanto tempo se relê o estado (o backup pode estar a correr noutro
  /// processo, em segundo plano).
  final Duration refreshEvery;
  final DateTime Function()? now;

  @override
  State<BackupScreen> createState() => _BackupScreenState();
}

class _BackupScreenState extends State<BackupScreen> {
  PhotoBackup get _backup => widget.backup;

  bool _loading = true;
  bool _enabled = false;
  bool _busy = false; // a ligar/desligar
  BackupSettings _settings = const BackupSettings();
  BackupStatus _status = const BackupStatus();
  MediaAccess _access = MediaAccess.denied;
  List<MediaAlbum>? _albums;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _load();
    _timer = Timer.periodic(widget.refreshEvery, (_) => _refreshStatus());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    final enabled = await _backup.isEnabled();
    final settings = await _backup.settings();
    final status = await _backup.status();
    final access = await _backup.access();
    final albums = access == MediaAccess.denied ? null : await _backup.albums();
    if (!mounted) return;
    setState(() {
      _enabled = enabled;
      _settings = settings;
      _status = status;
      _access = access;
      _albums = albums;
      _loading = false;
    });
  }

  Future<void> _refreshStatus() async {
    final status = await _backup.status();
    if (mounted) setState(() => _status = status);
  }

  Future<void> _toggle(bool on) async {
    setState(() => _busy = true);
    try {
      if (on) {
        final ok = await _backup.enable();
        if (!ok && mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: const Text(
                'Sem acesso às fotos, o backup não pode ser ligado.',
              ),
              action: SnackBarAction(
                label: 'Definições',
                onPressed: _backup.openSettings,
              ),
            ),
          );
        }
      } else {
        await _backup.disable();
      }
      await _load();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _update(BackupSettings next) async {
    setState(() => _settings = next);
    await _backup.update(next);
  }

  Future<void> _askAccess() async {
    final access = await _backup.access(request: true);
    if (access == MediaAccess.denied) {
      await _backup.openSettings();
    }
    await _load();
  }

  Future<void> _runNow() async {
    // Mostra logo "a decorrer"; o estado verdadeiro chega no próximo refresh.
    unawaited(_backup.runNow().then((_) => _refreshStatus()));
    await Future<void>.delayed(const Duration(milliseconds: 100));
    await _refreshStatus();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Backup de fotos')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              children: [
                SwitchListTile(
                  title: const Text('Backup automático'),
                  subtitle: const Text(
                    'Copia as fotos e vídeos do telemóvel para '
                    '"Pessoal/${BackupSettings.baseFolder}", por ano e mês.',
                  ),
                  value: _enabled,
                  onChanged: _busy ? null : _toggle,
                ),
                if (_enabled) ..._enabledSections(context),
                const Padding(
                  padding: EdgeInsets.all(16),
                  child: Text(
                    'Com a app fechada, o Android faz o backup mais ou menos de '
                    '30 em 30 minutos, quando há rede e bateria suficiente. Ao abrir '
                    'a app, faz logo uma passagem. Se um envio ficar a meio, continua '
                    'de onde parou.',
                  ),
                ),
              ],
            ),
    );
  }

  List<Widget> _enabledSections(BuildContext context) {
    final albums = _albums ?? const <MediaAlbum>[];
    return [
      _StatusCard(
        status: _status,
        now: widget.now?.call() ?? DateTime.now(),
        onRunNow: _status.isRunning ? null : _runNow,
      ),
      if (_access == MediaAccess.denied)
        ListTile(
          leading: const Icon(Icons.no_photography),
          title: const Text('A app não tem acesso às fotos'),
          trailing: TextButton(
            onPressed: _askAccess,
            child: const Text('Dar acesso'),
          ),
        ),
      if (_access == MediaAccess.limited)
        const ListTile(
          leading: Icon(Icons.info_outline),
          title: Text('Acesso só a algumas fotos'),
          subtitle: Text(
            'Só as fotos que escolheste ao dar acesso entram no backup.',
          ),
        ),
      const _Header('Opções'),
      SwitchListTile(
        title: const Text('Incluir vídeos'),
        value: _settings.includeVideos,
        onChanged: (v) => _update(_settings.copyWith(includeVideos: v)),
      ),
      SwitchListTile(
        title: const Text('Usar dados móveis'),
        subtitle: const Text('Desligado: só envia com Wi-Fi.'),
        value: _settings.allowMobileData,
        onChanged: (v) => _update(_settings.copyWith(allowMobileData: v)),
      ),
      const _Header('Álbuns a copiar'),
      if (albums.isEmpty)
        const ListTile(title: Text('Nenhum álbum encontrado.')),
      for (final album in albums)
        CheckboxListTile(
          title: Text(album.name),
          subtitle: Text('${album.count} itens'),
          value: _settings.albumIds.contains(album.id),
          onChanged: (v) => _update(
            _settings.copyWith(
              albumIds: v == true
                  ? [..._settings.albumIds, album.id]
                  : [
                      for (final id in _settings.albumIds)
                        if (id != album.id) id,
                    ],
            ),
          ),
        ),
    ];
  }
}

class _Header extends StatelessWidget {
  const _Header(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
    child: Text(
      text,
      style: Theme.of(context).textTheme.titleSmall
          ?.copyWith(color: Theme.of(context).primaryColor),
    ),
  );
}

/// Cartão com o estado: a copiar, tudo copiado, à espera de Wi-Fi, erro...
class _StatusCard extends StatelessWidget {
  const _StatusCard({
    required this.status,
    required this.now,
    required this.onRunNow,
  });

  final BackupStatus status;
  final DateTime now;
  final VoidCallback? onRunNow;

  @override
  Widget build(BuildContext context) {
    final (icon, title) = _headline();
    final details = <String>[
      if (status.isRunning && status.currentName != null)
        status.currentSize > 0
            ? '${status.currentName} · ${formatBytes(status.currentSent)} de ${formatBytes(status.currentSize)}'
            : status.currentName!,
      if (!status.isRunning && status.message != null) status.message!,
      if (status.lastRunAt != null)
        'Última verificação: ${_ago(status.lastRunAt!)}',
    ];
    return Card(
      margin: const EdgeInsets.all(16),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    title,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
              ],
            ),
            if (status.isRunning) ...[
              const SizedBox(height: 12),
              LinearProgressIndicator(
                value: status.total == 0 ? null : status.done / status.total,
              ),
            ],
            for (final d in details)
              Padding(padding: const EdgeInsets.only(top: 8), child: Text(d)),
            if (status.failures.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                'Não copiados (${status.failures.length}):',
                style: Theme.of(context).textTheme.labelLarge,
              ),
              for (final f in status.failures) Text('• $f'),
            ],
            const SizedBox(height: 12),
            FilledButton.tonalIcon(
              onPressed: onRunNow,
              icon: const Icon(Icons.backup),
              label: const Text('Fazer backup agora'),
            ),
          ],
        ),
      ),
    );
  }

  (IconData, String) _headline() => switch (status.phase) {
    BackupPhase.running => (
      Icons.cloud_upload,
      'A copiar ${status.done + 1 > status.total ? status.total : status.done + 1} de ${status.total}',
    ),
    BackupPhase.waitingWifi => (
      Icons.wifi_off,
      'À espera de Wi-Fi${_pending()}',
    ),
    BackupPhase.waitingNetwork => (
      Icons.cloud_off,
      'Sem ligação ao servidor${_pending()}',
    ),
    BackupPhase.noPermission => (Icons.no_photography, 'Sem acesso às fotos'),
    BackupPhase.sessionExpired => (Icons.lock_clock, 'Sessão expirada'),
    BackupPhase.error => (Icons.error_outline, 'O backup parou com um erro'),
    BackupPhase.idle when status.lastRunAt == null => (
      Icons.schedule,
      'Ainda não correu',
    ),
    BackupPhase.idle when status.remaining == 0 => (
      Icons.cloud_done,
      'Tudo copiado',
    ),
    BackupPhase.idle => (
      Icons.cloud_queue,
      'Faltam ${status.remaining} — continua na próxima passagem',
    ),
  };

  String _pending() =>
      status.remaining > 0 ? ' (${status.remaining} por copiar)' : '';

  String _ago(DateTime at) {
    final d = now.difference(at);
    if (d.inMinutes < 1) return 'agora mesmo';
    if (d.inHours < 1) return 'há ${d.inMinutes} min';
    if (d.inDays < 1) return 'há ${d.inHours} h';
    return 'há ${d.inDays} dia(s)';
  }
}
