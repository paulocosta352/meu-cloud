import 'package:material_ui/material_ui.dart';

import '../../core/api/api_exception.dart';
import '../../l10n/l10n.dart';
import 'server_backup_repository.dart';
import '../../core/ui/draft_guard.dart';

/// Add a backup destination: S3 cloud, folder/disk or SFTP, the backup password and the
/// schedule. The server connects to the destination right away to confirm it works.
class AddServerBackupScreen extends StatefulWidget {
  const AddServerBackupScreen({super.key, required this.backup});

  final ServerBackupRepository backup;

  @override
  State<AddServerBackupScreen> createState() => _AddServerBackupScreenState();
}

class _AddServerBackupScreenState extends State<AddServerBackupScreen> {
  final _form = GlobalKey<FormState>();
  ServerBackupKind _kind = ServerBackupKind.s3;
  final _name = TextEditingController();
  // S3
  final _endpoint = TextEditingController();
  final _region = TextEditingController();
  final _bucket = TextEditingController();
  final _prefix = TextEditingController(text: 'meu-cloud');
  final _accessKey = TextEditingController();
  final _secretKey = TextEditingController();
  // Folder
  final _path = TextEditingController();
  // SFTP
  final _host = TextEditingController();
  final _port = TextEditingController(text: '22');
  final _user = TextEditingController();
  final _sftpPassword = TextEditingController();
  final _privateKey = TextEditingController();
  // Backup
  final _password = TextEditingController();
  final _password2 = TextEditingController();

  /// Saved successfully: the screen closes without asking.
  bool _created = false;

  /// Anything filled in (default prefilled values don't count).
  bool get _isDirty =>
      !_created &&
      ([
            _name,
            _endpoint,
            _region,
            _bucket,
            _accessKey,
            _secretKey,
            _path,
            _host,
            _user,
            _sftpPassword,
            _privateKey,
            _password,
            _password2,
          ].any((c) => c.text.isNotEmpty) ||
          _prefix.text != 'meu-cloud' ||
          _port.text != '22');
  int? _hour = 3;
  bool _saved = false;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    for (final c in [
      _name,
      _endpoint,
      _region,
      _bucket,
      _prefix,
      _accessKey,
      _secretKey,
      _path,
      _host,
      _port,
      _user,
      _sftpPassword,
      _privateKey,
      _password,
      _password2,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  String? _required(String? v) =>
      (v ?? '').trim().isEmpty ? context.l10n.serverBackupRequired : null;

  Future<void> _submit() async {
    final l = context.l10n;
    if (!_form.currentState!.validate()) return;
    if (!_saved) {
      setState(() => _error = l.serverBackupConfirmSaved);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final (settings, secrets) = switch (_kind) {
      ServerBackupKind.s3 => (
        <String, dynamic>{
          'endpoint': _endpoint.text.trim(),
          'region': _region.text.trim(),
          'bucket': _bucket.text.trim(),
          'prefix': _prefix.text.trim(),
        },
        {
          'accessKeyId': _accessKey.text.trim(),
          'secretAccessKey': _secretKey.text.trim(),
        },
      ),
      ServerBackupKind.folder => (
        <String, dynamic>{'path': _path.text.trim()},
        <String, String>{},
      ),
      ServerBackupKind.sftp => (
        <String, dynamic>{
          'host': _host.text.trim(),
          'port': int.tryParse(_port.text.trim()) ?? 22,
          'username': _user.text.trim(),
          'path': _path.text.trim(),
        },
        {
          if (_sftpPassword.text.isNotEmpty) 'password': _sftpPassword.text,
          if (_privateKey.text.trim().isNotEmpty)
            'privateKey': _privateKey.text,
        },
      ),
    };
    try {
      final r = await widget.backup.create(
        name: _name.text.trim(),
        kind: _kind,
        settings: settings,
        secrets: secrets,
        password: _password.text,
        scheduleHour: _hour,
      );
      if (!mounted) return;
      if (r.existing) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(l.serverBackupFoundExisting(r.target.snapshots)),
          ),
        );
      }
      _created = true;
      Navigator.of(context).pop(true);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _field(
    TextEditingController c,
    String label, {
    String? hint,
    bool required = false,
    bool obscure = false,
    int maxLines = 1,
    TextInputType? keyboard,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: TextFormField(
      controller: c,
      obscureText: obscure,
      maxLines: obscure ? 1 : maxLines,
      keyboardType: keyboard,
      autocorrect: false,
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        border: const OutlineInputBorder(),
      ),
      validator: required ? _required : null,
    ),
  );

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final theme = Theme.of(context);
    return DraftGuard(
      isDirty: () => _isDirty,
      child: Scaffold(
        appBar: AppBar(title: Text(l.serverBackupAdd)),
        body: Form(
          key: _form,
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              SegmentedButton<ServerBackupKind>(
                segments: [
                  ButtonSegment(
                    value: ServerBackupKind.s3,
                    icon: const Icon(Icons.cloud_outlined),
                    label: Text(l.serverBackupKindS3),
                  ),
                  ButtonSegment(
                    value: ServerBackupKind.folder,
                    icon: const Icon(Icons.usb),
                    label: Text(l.serverBackupKindFolder),
                  ),
                  ButtonSegment(
                    value: ServerBackupKind.sftp,
                    icon: const Icon(Icons.dns_outlined),
                    label: Text(l.serverBackupKindSftp),
                  ),
                ],
                selected: {_kind},
                onSelectionChanged: (s) => setState(() => _kind = s.first),
              ),
              const SizedBox(height: 8),
              Text(switch (_kind) {
                ServerBackupKind.s3 => l.serverBackupS3Help,
                ServerBackupKind.folder => l.serverBackupFolderHelp,
                ServerBackupKind.sftp => l.serverBackupSftpHelp,
              }, style: theme.textTheme.bodySmall),
              const SizedBox(height: 16),
              _field(
                _name,
                l.serverBackupName,
                hint: l.serverBackupNameHint,
                required: true,
              ),
              ...switch (_kind) {
                ServerBackupKind.s3 => [
                  _field(
                    _endpoint,
                    l.serverBackupEndpoint,
                    hint: 'https://s3.eu-central-003.backblazeb2.com',
                    keyboard: TextInputType.url,
                  ),
                  _field(_region, l.serverBackupRegion, hint: 'eu-central-003'),
                  _field(_bucket, l.serverBackupBucket, required: true),
                  _field(_prefix, l.serverBackupPrefix),
                  _field(_accessKey, l.serverBackupAccessKey, required: true),
                  _field(
                    _secretKey,
                    l.serverBackupSecretKey,
                    required: true,
                    obscure: true,
                  ),
                ],
                ServerBackupKind.folder => [
                  _field(
                    _path,
                    l.serverBackupFolderPath,
                    hint: 'E:\\meu-cloud-backup  ·  /mnt/usb/meu-cloud-backup',
                    required: true,
                  ),
                ],
                ServerBackupKind.sftp => [
                  _field(
                    _host,
                    l.serverBackupHost,
                    required: true,
                    keyboard: TextInputType.url,
                  ),
                  _field(
                    _port,
                    l.serverBackupPort,
                    keyboard: TextInputType.number,
                  ),
                  _field(_user, l.serverBackupUser, required: true),
                  _field(
                    _sftpPassword,
                    l.serverBackupSftpPassword,
                    obscure: true,
                  ),
                  _field(
                    _privateKey,
                    l.serverBackupPrivateKey,
                    hint: '-----BEGIN OPENSSH PRIVATE KEY-----',
                    maxLines: 4,
                  ),
                  _field(
                    _path,
                    l.serverBackupRemotePath,
                    hint: 'backups/meu-cloud',
                  ),
                ],
              },
              const Divider(height: 24),
              Text(
                l.serverBackupPasswordTitle,
                style: theme.textTheme.titleMedium,
              ),
              const SizedBox(height: 4),
              Text(
                l.serverBackupPasswordHelp,
                style: theme.textTheme.bodySmall,
              ),
              const SizedBox(height: 12),
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: TextFormField(
                  controller: _password,
                  obscureText: true,
                  decoration: InputDecoration(
                    labelText: l.serverBackupPassword,
                    border: const OutlineInputBorder(),
                  ),
                  validator: (v) => (v ?? '').length < 10
                      ? l.serverBackupPasswordShort
                      : null,
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: TextFormField(
                  controller: _password2,
                  obscureText: true,
                  decoration: InputDecoration(
                    labelText: l.serverBackupPasswordRepeat,
                    border: const OutlineInputBorder(),
                  ),
                  validator: (v) => v != _password.text
                      ? l.serverBackupPasswordMismatch
                      : null,
                ),
              ),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: _saved,
                onChanged: (v) => setState(() => _saved = v ?? false),
                title: Text(l.serverBackupSavedPassword),
              ),
              const Divider(height: 24),
              DropdownButtonFormField<int?>(
                initialValue: _hour,
                decoration: InputDecoration(
                  labelText: l.serverBackupSchedule,
                  border: const OutlineInputBorder(),
                ),
                items: [
                  DropdownMenuItem(
                    value: null,
                    child: Text(l.serverBackupManualOnly),
                  ),
                  for (var h = 0; h < 24; h++)
                    DropdownMenuItem(
                      value: h,
                      child: Text(
                        l.serverBackupDailyAt(
                          '${h.toString().padLeft(2, '0')}:00',
                        ),
                      ),
                    ),
                ],
                onChanged: (v) => setState(() => _hour = v),
              ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(
                    _error!,
                    style: TextStyle(color: theme.colorScheme.error),
                  ),
                ),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: _busy ? null : _submit,
                icon: _busy
                    ? const SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.check),
                label: Text(
                  _busy ? l.serverBackupConnecting : l.serverBackupConnect,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
