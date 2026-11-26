import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../core/format/format.dart';
import 'backup_settings.dart';
import 'media_library.dart';
import 'photo_backup.dart';
import '../../l10n/l10n.dart';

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
              content: Text(strings.backupNoAccessSnack),
              action: SnackBarAction(
                label: strings.settings,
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
      appBar: AppBar(title: Text(strings.backupTitle)),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              children: [
                SwitchListTile(
                  title: Text(strings.backupAuto),
                  subtitle: Text(
                    context.l10n.backupAutoHelp(
                      '${context.l10n.spacePersonal}/${BackupSettings.baseFolder}',
                    ),
                  ),
                  value: _enabled,
                  onChanged: _busy ? null : _toggle,
                ),
                if (_enabled) ..._enabledSections(context),
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(context.l10n.backupBackgroundNote),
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
          title: Text(strings.backupAppNoAccess),
          trailing: TextButton(
            onPressed: _askAccess,
            child: Text(strings.backupGrantAccess),
          ),
        ),
      if (_access == MediaAccess.limited)
        ListTile(
          leading: Icon(Icons.info_outline),
          title: Text(strings.backupLimited),
          subtitle: Text(strings.backupLimitedHelp),
        ),
      _Header(strings.backupOptions),
      SwitchListTile(
        title: Text(strings.backupIncludeVideos),
        value: _settings.includeVideos,
        onChanged: (v) => _update(_settings.copyWith(includeVideos: v)),
      ),
      SwitchListTile(
        title: Text(strings.backupMobileData),
        subtitle: Text(strings.backupMobileDataHelp),
        value: _settings.allowMobileData,
        onChanged: (v) => _update(_settings.copyWith(allowMobileData: v)),
      ),
      _Header(strings.backupAlbums),
      if (albums.isEmpty) ListTile(title: Text(strings.backupNoAlbums)),
      for (final album in albums)
        CheckboxListTile(
          title: Text(album.name),
          subtitle: Text(context.l10n.backupAlbumCount(album.count)),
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
            ? strings.backupCurrentProgress(
                status.currentName!,
                formatBytes(status.currentSent),
                formatBytes(status.currentSize),
              )
            : status.currentName!,
      if (!status.isRunning && status.message != null) status.message!,
      if (status.lastRunAt != null)
        strings.backupLastCheck(_ago(status.lastRunAt!)),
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
                strings.backupNotCopied(status.failures.length),
                style: Theme.of(context).textTheme.labelLarge,
              ),
              for (final f in status.failures) Text('• $f'),
            ],
            const SizedBox(height: 12),
            FilledButton.tonalIcon(
              onPressed: onRunNow,
              icon: const Icon(Icons.backup),
              label: Text(strings.backupRunNow),
            ),
          ],
        ),
      ),
    );
  }

  (IconData, String) _headline() => switch (status.phase) {
    BackupPhase.running => (
      Icons.cloud_upload,
      strings.backupCopying(
        status.done + 1 > status.total ? status.total : status.done + 1,
        status.total,
      ),
    ),
    BackupPhase.waitingWifi => (
      Icons.wifi_off,
      strings.backupWaitingWifi(_pending()),
    ),
    BackupPhase.waitingNetwork => (
      Icons.cloud_off,
      strings.backupNoServer(_pending()),
    ),
    BackupPhase.noPermission => (Icons.no_photography, strings.backupNoAccess),
    BackupPhase.sessionExpired => (
      Icons.lock_clock,
      strings.backupSessionExpired,
    ),
    BackupPhase.error => (Icons.error_outline, strings.backupStoppedError),
    BackupPhase.idle when status.lastRunAt == null => (
      Icons.schedule,
      strings.backupNeverRan,
    ),
    BackupPhase.idle when status.remaining == 0 => (
      Icons.cloud_done,
      strings.backupAllCopied,
    ),
    BackupPhase.idle => (
      Icons.cloud_queue,
      strings.backupRemaining(status.remaining),
    ),
  };

  String _pending() =>
      status.remaining > 0 ? strings.backupPending(status.remaining) : '';

  String _ago(DateTime at) {
    final d = now.difference(at);
    if (d.inMinutes < 1) return strings.agoNow;
    if (d.inHours < 1) return strings.agoMinutes(d.inMinutes);
    if (d.inDays < 1) return strings.agoHours(d.inHours);
    return strings.agoDays(d.inDays);
  }
}
